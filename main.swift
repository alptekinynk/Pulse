import Cocoa
import WebKit
import CryptoKit
import Security
import LocalAuthentication

func validUser(_ user:String)->Bool {
    user.range(of:"\\A[A-Za-z0-9_][A-Za-z0-9._-]{0,127}\\z",options:.regularExpression) != nil
}
func validPassword(_ password:String)->Bool {
    !password.contains(where:{$0.isNewline || $0.asciiValue == 0})
}
struct Credential: Codable {
    var id,name,user,password:String
}
struct Inventory: Codable {
    var hosts:[Host]
    var credentials:[Credential]
    var catalog:Catalog?
    var history:[Activity]?
}
struct Activity:Codable {
    let time:Double
    let message:String
    init(_ message:String){self.message=message;time=Date().timeIntervalSince1970}
}
struct Role:Codable {
    var name:String
    var clustered:Bool
}
struct Catalog:Codable {
    static let kube="Kubernetes Node"
    var clients=[String]()
    var clusters=[String:[String]]()
    var roles=[Role(name:kube,clustered:true)]+["PostgreSQL","Redis","Elasticsearch","Load Balancer","Monitoring","Bastion","Diğer"].map{Role(name:$0,clustered:false)}

    init(legacy:[Host]=[]) {
        for h in legacy {
            if !clients.contains(h.client){clients.append(h.client)}
            if !h.cluster.isEmpty && !(clusters[h.client] ?? []).contains(h.cluster){
                clusters[h.client,default:[]].append(h.cluster)
            }
            if !h.role.isEmpty && !roles.contains(where:{$0.name==h.role}){
                roles.append(Role(name:h.role,clustered:!h.cluster.isEmpty))
            }
        }
    }
    func validate(_ item:Host,others:[Host]) throws {
        guard clients.contains(item.client),let role=roles.first(where:{$0.name==item.role}) else{throw Failure("Müşteri ve rol seçin.")}
        if role.clustered || !item.cluster.isEmpty {
            guard clusters[item.client]?.contains(item.cluster)==true else{throw Failure("Müşteriye ait bir cluster seçin.")}
        }
        if role.name==Self.kube {
            guard let kind=item.nodeType,["master","worker"].contains(kind),let number=item.nodeNumber,(0...999999).contains(number) else{throw Failure("Node tipi ve numarası seçin.")}
            guard !others.contains(where:{$0.client==item.client && $0.cluster==item.cluster && $0.nodeType==kind && $0.nodeNumber==number}) else{throw Failure("Bu node numarası cluster içinde kullanılıyor.")}
        } else if item.nodeType != nil || item.nodeNumber != nil {throw Failure("Node bilgileri yalnızca Kubernetes için geçerli.")}
    }
    mutating func change(kind:String,old:String,name:String,client:String,clustered:Bool,hosts:inout [Host]) throws {
        let deleting=name.isEmpty
        guard !deleting || !old.isEmpty else{throw Failure("Bir ad girin.")}
        func update(_ values:inout [String],used:Bool) throws {
            if !old.isEmpty {
                guard let index=values.firstIndex(of:old) else{throw Failure("Kayıt bulunamadı.")}
                if deleting && used {throw Failure("Kullanılan bir kayıt silinemez.")}
                values.remove(at:index)
            }
            if !deleting {
                guard !values.contains(where:{$0.localizedCaseInsensitiveCompare(name) == .orderedSame}) else{throw Failure("Bu ad zaten kullanılıyor.")}
                values.append(name)
            }
        }
        switch kind {
        case "client":
            try update(&clients,used:false)
            if !old.isEmpty {
                let previous=clusters.removeValue(forKey:old)
                if deleting {
                    hosts.removeAll{$0.client==old}
                    return
                }
                clusters[name]=previous
                for i in hosts.indices where hosts[i].client==old {hosts[i].client=name}
            }
        case "cluster":
            guard clients.contains(client) else{throw Failure("Önce müşteri seçin.")}
            try update(&clusters[client,default:[]],used:hosts.contains{$0.client==client && $0.cluster==old})
            if !old.isEmpty {
                for i in hosts.indices where hosts[i].client==client && hosts[i].cluster==old {hosts[i].cluster=name}
            }
        case "role":
            guard old != Self.kube else{throw Failure("Kubernetes sistem rolü değiştirilemez.")}
            var names=roles.map(\.name)
            let used=hosts.contains{$0.role==old}
            try update(&names,used:used)
            if !old.isEmpty {
                if used && roles.first(where:{$0.name==old})?.clustered != clustered {throw Failure("Kullanılan rolün cluster türü değiştirilemez.")}
                roles.removeAll{$0.name==old}
                for i in hosts.indices where hosts[i].role==old {hosts[i].role=name}
            }
            if !deleting {roles.append(Role(name:name,clustered:clustered))}
        default:throw Failure("Geçersiz kayıt türü.")
        }
    }
}
struct Host: Codable {
    var id, name, client, cluster, role, host, user, port: String
    var password: String?
    var star: Bool
    var credentialID:String?
    var nodeType:String?
    var nodeNumber:Int?
    var valid: Bool {
        func matches(_ s:String,_ p:String)->Bool { s.range(of:p,options:.regularExpression) != nil }
        return UUID(uuidString:id) != nil && !name.isEmpty && !client.isEmpty &&
            matches(host,"\\A[A-Za-z0-9:][A-Za-z0-9._:-]{0,252}\\z") &&
            (validUser(user) || (user.isEmpty && credentialID==nil && password==nil)) &&
            (1...65535).contains(Int(port) ?? 0) && port.allSatisfy({$0.isNumber}) &&
            validPassword(password ?? "")
    }
}
struct Failure: LocalizedError {
    let errorDescription:String?
    init(_ s:String){ errorDescription=s }
}
class Vault {
    var service="local.pulse.sshmanager"
    var file=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("PulseSSH/vault.bin")
    var hosts=[Host]()
    var credentials=[Credential]()
    var catalog=Catalog()
    var history=[Activity]()
    func password(for target:Host)->String? {
        guard let h=hosts.first(where:{$0.id==target.id && $0.host==target.host && $0.user==target.user && $0.port==target.port && $0.credentialID==target.credentialID}) else{return nil}
        guard let id=h.credentialID else{return h.password}
        return credentials.first{$0.id==id}?.password
    }
    var key:SymmetricKey?
    func unlock() throws -> SymmetricKey {
        if let key {return key}
        var q:[String:Any]=[kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:service,kSecAttrAccount as String:"vault-v1",kSecAttrSynchronizable as String:false]
        var result:CFTypeRef?
        var status=SecItemCopyMatching(q.merging([kSecReturnData as String:true]){$1} as CFDictionary,&result)
        if status == errSecItemNotFound && !FileManager.default.fileExists(atPath:file.path) {
            let k=SymmetricKey(size:.bits256)
            q[kSecValueData as String]=k.withUnsafeBytes{Data($0)}
            q[kSecAttrAccessible as String]=kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            status=SecItemAdd(q as CFDictionary,nil)
            if status == errSecSuccess {key=k;return k}
        }
        guard status == errSecSuccess, let d=result as? Data,d.count==32 else {throw Failure("Anahtar Zinciri açılamadı (\(status)).")}
        let k=SymmetricKey(data:d);key=k;return k
    }
    func verify() throws {
        let temp=Vault()
        temp.service="local.pulse.test."+UUID().uuidString
        temp.file=FileManager.default.temporaryDirectory.appendingPathComponent(temp.service+"/vault.bin")
        defer {
            try? FileManager.default.removeItem(at:temp.file.deletingLastPathComponent())
            SecItemDelete([kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:temp.service,kSecAttrAccount as String:"vault-v1"] as CFDictionary)
        }
        let record=Host(id:UUID().uuidString,name:"test",client:"lab",cluster:"test",role:"web",host:"example.test",user:"demo",port:"22",password:UUID().uuidString,star:false)
        guard record.valid else {throw Failure("validation")}
        let legacy=try AES.GCM.seal(JSONEncoder().encode([record]),using:temp.unlock()).combined!
        try FileManager.default.createDirectory(at:temp.file.deletingLastPathComponent(),withIntermediateDirectories:true)
        try legacy.write(to:temp.file)
        try temp.load()
        guard temp.hosts.first?.password==record.password,temp.catalog.clusters["lab"]==["test"] else{throw Failure("legacy")}
        var sample=temp.catalog,examples=[record]
        try sample.change(kind:"client",old:"lab",name:"Lab 2",client:"",clustered:false,hosts:&examples)
        try sample.change(kind:"cluster",old:"test",name:"prod",client:"Lab 2",clustered:false,hosts:&examples)
        var node=examples[0]
        node.role=Catalog.kube;node.nodeType="master";node.nodeNumber=0
        try sample.validate(node,others:examples)
        guard (try? sample.validate(node,others:[node]))==nil else{throw Failure("duplicate node")}
        try sample.change(kind:"role",old:"",name:"Standalone",client:"",clustered:false,hosts:&examples)
        var standalone=examples[0]
        standalone.role="Standalone";standalone.cluster=""
        try sample.validate(standalone,others:examples)
        try sample.change(kind:"client",old:"Lab 2",name:"",client:"",clustered:false,hosts:&examples)
        guard examples.isEmpty,sample.clusters.isEmpty,sample.clients.isEmpty else{throw Failure("cascade")}
        var c=Credential(id:UUID().uuidString,name:"shared",user:"admin",password:UUID().uuidString)
        var linked=record
        linked.id=UUID().uuidString;linked.credentialID=c.id
        try temp.save([record,linked],credentials:[c])
        temp.key=nil;temp.hosts=[]
        try temp.load()
        var bytes=try Data(contentsOf:temp.file)
        let target=temp.hosts[1]
        guard temp.hosts.first?.password==record.password, bytes.range(of:Data(record.password!.utf8))==nil,
              target.password==nil,target.user==c.user,temp.password(for:target)==c.password,
              bytes.range(of:Data(c.password.utf8))==nil else{throw Failure("vault")}
        guard (try? temp.save(temp.hosts,credentials:[]))==nil else{throw Failure("in use")}
        c.password=UUID().uuidString
        try temp.save(temp.hosts,credentials:[c])
        guard temp.password(for:target)==c.password else{throw Failure("rotation")}
        c.user="other"
        try temp.save(temp.hosts,credentials:[c])
        guard temp.password(for:target)==nil else{throw Failure("stale session")}
        try temp.verifyTransfers()
        bytes[15] ^= 1
        try bytes.write(to:temp.file)
        if (try? temp.load()) != nil {throw Failure("integrity")}
        print("Vault PASS")
    }
    func load() throws {
        guard FileManager.default.fileExists(atPath:file.path) else{return}
        let data=try AES.GCM.open(AES.GCM.SealedBox(combined:Data(contentsOf:file)),using:unlock())
        let decoder=JSONDecoder()
        if let legacy=try? decoder.decode([Host].self,from:data) {
            hosts=legacy;credentials=[];catalog=Catalog(legacy:legacy);history=[]
        } else {
            let inventory=try decoder.decode(Inventory.self,from:data)
            hosts=inventory.hosts;credentials=inventory.credentials
            catalog=inventory.catalog ?? Catalog(legacy:hosts)
            history=inventory.history ?? []
        }
    }
    func save(_ list:[Host],credentials updated:[Credential]?=nil,catalog changed:Catalog?=nil,event:String?=nil) throws {
        let pool=updated ?? credentials
        var log=history
        if let event {log.append(Activity(event))}
        var inventory=Inventory(hosts:list,credentials:pool,catalog:changed ?? catalog,history:log)
        for i in list.indices {
            guard let id=list[i].credentialID else{continue}
            guard let c=pool.first(where:{$0.id==id}) else{throw Failure("Bağlı kimlik bilgisi bulunamadı.")}
            inventory.hosts[i].user=c.user
            inventory.hosts[i].password=nil
        }
        let dir=file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        let data=try AES.GCM.seal(JSONEncoder().encode(inventory),using:unlock()).combined!
        try data.write(to:file,options:.atomic)
        hosts=inventory.hosts;credentials=pool;history=log
        if let changed {catalog=changed}
    }
}
class Session {
    let pid:Int32, fd:Int32, target:Host?
    let queue=DispatchQueue(label:"pulse.input")
    var closed=false
    var listener:DispatchSourceRead?
    init(_ h:Host?,password:String?=nil) throws {
        target=h
        var f:Int32 = -1
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent("p-"+UUID().uuidString.prefix(16))
        let path=dir.appendingPathComponent("s").path
        var socketFD:Int32 = -1
        if let password,!password.isEmpty,password.utf8.count<1024 {
            try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
            socketFD=listenPassword(path)
            if socketFD<0 {try? FileManager.default.removeItem(at:dir);throw Failure("SSH parola kanalı açılamadı.")}
        }
        pid=launch(&f,h?.host ?? "",h?.user ?? "",h?.port ?? "",NSHomeDirectory(),Bundle.main.executablePath!,socketFD<0 ? "" : path)
        fd=f
        if let password,socketFD>=0 {
            let server=socketFD
            let source=DispatchSource.makeReadSource(fileDescriptor:server,queue:.main)
            source.setCancelHandler{close(server);try? FileManager.default.removeItem(at:dir)}
            source.setEventHandler{[weak self] in
                guard let self,!self.closed,let listener=self.listener else{return}
                let client=passwordClient(server,self.pid)
                guard client>=0 else{return}
                defer {close(client)}
                listener.cancel()
                self.listener=nil
                let data=Data((password+"\n").utf8)
                data.withUnsafeBytes{_ = write(client,$0.baseAddress!,data.count)}
            }
            listener=source;source.resume()
            DispatchQueue.main.asyncAfter(deadline:.now()+120){[weak self] in
                self?.listener?.cancel();self?.listener=nil
            }
        }
        if pid<=0 {throw Failure("Terminal başlatılamadı.")}
    }
    func pump(_ output:@escaping(String?)->Void){
        DispatchQueue.global().async {
            var buf=[UInt8](repeating:0,count:32768)
            let pending=DispatchSemaphore(value:8)
            while true {
                let n=read(self.fd,&buf,buf.count)
                if n<0 && errno==EINTR {continue}
                if n<=0 {break}
                let chunk=Data(buf.prefix(n)).base64EncodedString()
                pending.wait()
                DispatchQueue.main.async {output(chunk);pending.signal()}
            }
            var status:Int32=0
            while waitpid(self.pid,&status,0)<0 && errno==EINTR {}
            DispatchQueue.main.async {self.closed=true;output(nil)}
        }
    }
    func send(_ s:String){
        queue.async {
            Data(s.utf8).withUnsafeBytes { b in
                var i=0
                while i<b.count {
                    let n=write(self.fd,b.baseAddress!+i,b.count-i)
                    if n<=0 {break}
                    i+=n
                }
            }
        }
    }
    func stop(){listener?.cancel();if !closed {kill(pid,SIGHUP)}}
    deinit {listener?.cancel();close(fd)}
}
class App:NSObject, NSApplicationDelegate, WKScriptMessageHandler, WKNavigationDelegate, NSWindowDelegate {
    var window:NSWindow!,web:WKWebView!
    var sessions=[String:Session]()
    let vault=Vault()
    var pendingImport:PulseArchive?
    var ready=false
    let testing=CommandLine.arguments.contains("--self-test")
    func applicationDidFinishLaunching(_ notification:Notification){
        setenv("TERM","xterm-256color",1)
        setenv("COLORTERM","truecolor",1)
        setenv("LANG","en_US.UTF-8",1)
        setenv("SSH_ASKPASS_REQUIRE","never",1)
        let menu=NSMenu()
        for (name,items) in [("Pulse",[("Pulse’u Kapat","terminate:","q")]),("Düzen",[("Geri Al","undo:","z"),("Kes","cut:","x"),("Kopyala","copy:","c"),("Yapıştır","paste:","v"),("Tümünü Seç","selectAll:","a")]),("Pencere",[("Küçült","performMiniaturize:","m"),("Kapat","performClose:","w")])] {
            let sub=NSMenu(title:name)
            menu.addItem(withTitle:name,action:nil,keyEquivalent:"").submenu=sub
            for (title,sel,key) in items {sub.addItem(withTitle:title,action:Selector(sel),keyEquivalent:key)}
        }
        NSApp.mainMenu=menu
        let config=WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.add(self,name:"pulse")
        let frame=NSScreen.main?.visibleFrame ?? NSRect(x:0,y:0,width:1200,height:800)
        window=NSWindow(contentRect:NSRect(x:0,y:0,width:min(1360,frame.width-40),height:min(860,frame.height-60)),styleMask:[.closable,.resizable,.titled,.miniaturizable,.fullSizeContentView],backing:.buffered,defer:false)
        window.title="Pulse"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent=true
        window.appearance=NSAppearance(named:.darkAqua)
        window.minSize=NSSize(width:900,height:610)
        window.delegate=self
        web=WKWebView(frame:window.contentView!.bounds,configuration:config)
        web.navigationDelegate=self
        web.underPageBackgroundColor=NSColor.black
        window.contentView=web
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
        let url=Bundle.main.url(forResource:"index",withExtension:"html")!
        web.loadFileURL(url,allowingReadAccessTo:url.deletingLastPathComponent())
        if testing {DispatchQueue.main.asyncAfter(deadline:.now()+20){exit(2)}}
    }
    func webView(_ webView:WKWebView,decidePolicyFor action:WKNavigationAction,decisionHandler:@escaping(WKNavigationActionPolicy)->Void){
        decisionHandler(action.request.url == Bundle.main.url(forResource:"index",withExtension:"html") ? .allow:.cancel)
    }
    func emit(_ type:String,_ data:Any){
        web.callAsyncJavaScript("window.receive(type,data)",arguments:["type":type,"data":data],in:nil,in:.page){result in
            if case .failure(let error)=result {print(error)}
        }
    }
    func refresh() throws {
        let list=try vault.hosts.map {h -> [String:Any] in
            var copy=h;copy.password=nil
            var obj=try JSONSerialization.jsonObject(with:JSONEncoder().encode(copy)) as! [String:Any]
            obj["saved"] = h.credentialID != nil || !(h.password ?? "").isEmpty
            return obj
        }
        emit("credentials",vault.credentials.map{["id":$0.id,"name":$0.name,"user":$0.user]})
        emit("catalog",try JSONSerialization.jsonObject(with:JSONEncoder().encode(vault.catalog)))
        emit("hosts",list)
    }
    func confirm(_ title:String,_ message:String,_ action:String)->Bool {
        let a=NSAlert();a.messageText=title;a.informativeText=message
        a.addButton(withTitle:"İptal");a.addButton(withTitle:action)
        return a.runModal() == .alertSecondButtonReturn
    }
    func userContentController(_ controller:WKUserContentController,didReceive message:WKScriptMessage){
        guard message.frameInfo.isMainFrame,let args=message.body as? [String:Any],let op=args["op"] as? String else{return}
        let id=args["id"] as? String ?? ""
        let h=vault.hosts.first{$0.id==id}
        do {
            switch op {
            case "init":
                if testing {do {try vault.verify()} catch {print(error);exit(3)};emit("test",true);return}
                try vault.load();ready=true;try refresh()
            case "catalog":
                guard ready,let kind=args["kind"] as? String,let old=args["old"] as? String,let name=args["name"] as? String else{return}
                var catalog=vault.catalog,list=vault.hosts
                let label=["client":"Müşteri","role":"Rol","cluster":"Cluster"][kind] ?? "Kayıt"
                var event=old.isEmpty ? "\(label) eklendi: \(name)" : "\(label) düzenlendi: \(old) → \(name)"
                if kind=="cluster" {event+=" · \(args["client"] as? String ?? "")"}
                if name.isEmpty {
                    event="\(label) silindi: \(old)"
                    var detail=old
                    if kind=="client" {
                        let machines=list.filter{$0.client==old}.count,clusters=catalog.clusters[old]?.count ?? 0
                        detail="\(old) müşterisi kalıcı olarak silinecek."
                        if machines+clusters>0 {
                            detail+="\n\nBu müşteriye ait \(machines) makine ve \(clusters) cluster da silinecek. Ortak kimlik bilgileri ve roller korunacak. Açık oturumlar devam edecek.\n\nBu işlem geri alınamaz."
                            event+=" · \(machines) makine, \(clusters) cluster"
                        }
                    } else if kind=="cluster" {event+=" · \(args["client"] as? String ?? "")"}
                    guard confirm("\(label) silinsin mi?",detail,"Sil") else{return}
                }
                try catalog.change(kind:kind,old:old,name:name,client:args["client"] as? String ?? "",clustered:args["clustered"] as? Bool ?? false,hosts:&list)
                try vault.save(list,catalog:catalog,event:event);try refresh();emit("catalogSaved",["kind":kind,"old":old,"name":name])
            case "history":
                guard ready else{return}
                emit("history",try JSONSerialization.jsonObject(with:JSONEncoder().encode(Array(vault.history.reversed()))))
            case "export","openImport","applyImport","cancelImport":
                guard ready else{throw Failure("Kasa kilitli.")}
                try transfer(op,args)
            case "reveal":
                guard ready,let token=args["token"] as? String,let c=vault.credentials.first(where:{$0.id==id}) else{return}
                let context=LAContext()
                context.evaluatePolicy(.deviceOwnerAuthentication,localizedReason:"\(c.name) kaydının parolasını görüntüleyin.") {ok,_ in
                    DispatchQueue.main.async {
                        guard ok,self.window.isKeyWindow,self.vault.credentials.contains(where:{$0.id==id && $0.password==c.password}) else{
                            self.emit("error","Parola gösterilmedi.");return
                        }
                        self.emit("revealed",["token":token,"password":c.password])
                    }
                }
            case "saveCredential","deleteCredential":
                guard ready,UUID(uuidString:id) != nil else{throw Failure("Kasa kilitli veya kayıt geçersiz.")}
                let old=vault.credentials.first{$0.id==id}
                var pool=vault.credentials.filter{$0.id != id}
                let count=vault.hosts.filter{$0.credentialID==id}.count
                if op=="deleteCredential" {
                    guard let old else{return}
                    guard count==0 else{throw Failure("Bu kaydı kullanan \(count) makine var. Önce bağlantılarını kaldırın.")}
                    guard confirm("Kimlik bilgisi silinsin mi?",old.name,"Sil") else{return}
                } else {
                    var c=try JSONDecoder().decode(Credential.self,from:JSONSerialization.data(withJSONObject:args))
                    if c.password.isEmpty {c.password=old?.password ?? ""}
                    guard !c.name.isEmpty,validUser(c.user),!c.password.isEmpty,validPassword(c.password) else{throw Failure("Kayıt adı, kullanıcı veya parola geçersiz.")}
                    guard !pool.contains(where:{$0.name.localizedCaseInsensitiveCompare(c.name) == .orderedSame}) else{throw Failure("Bu kayıt adı zaten kullanılıyor.")}
                    if count>0 && (c.user != old?.user || c.password != old?.password) {
                        guard confirm("Kimlik bilgileri güncellensin mi?","Bu değişiklik \(count) makineyi etkiler.","Güncelle") else{return}
                    }
                    pool.append(c)
                }
                let action=op=="deleteCredential" ? "silindi" : old==nil ? "eklendi" : "düzenlendi"
                let label=op=="deleteCredential" ? old?.name : pool.last?.name
                try vault.save(vault.hosts,credentials:pool,event:"Kimlik bilgisi \(action): \(label ?? "")");try refresh();emit("credentialSaved",id)
            case "save","delete","star":
                guard ready else{throw Failure("Kasa kilitli. Uygulamayı yeniden açın.")}
                var list=vault.hosts.filter{$0.id != id}
                if op=="save" {
                    var item=try JSONDecoder().decode(Host.self,from:JSONSerialization.data(withJSONObject:args))
                    try vault.catalog.validate(item,others:list)
                    if let cid=item.credentialID {
                        guard let c=vault.credentials.first(where:{$0.id==cid}) else{throw Failure("Kimlik bilgisi bulunamadı.")}
                        item.user=c.user;item.password=nil
                        if !(h?.password ?? "").isEmpty {
                            guard confirm("Makineye özel parola silinsin mi?","Bu makine artık \(c.name) kaydını kullanacak.","Değiştir") else{return}
                        }
                    } else if let h,h.credentialID==nil,!h.user.isEmpty {
                        item.user=h.user;item.password=h.password
                    } else {throw Failure("Kimlik bilgisi seçin.")}
                    guard item.valid else{throw Failure("Adres, kullanıcı adı veya port geçersiz.")}
                    if let h, item.credentialID==h.credentialID, (item.credentialID != nil || (item.password != nil && item.password==h.password)), (item.host != h.host || item.user != h.user || item.port != h.port) {
                        guard confirm("Parola yeni adrese taşınsın mı?","\(item.user)@\(item.host):\(item.port)","Taşı") else{return}
                    }
                    list.append(item)
                } else if op=="star",var item=h {item.star.toggle();list.append(item)}
                else if op=="delete" {
                    guard confirm("Makineyi sil?","Makine ve varsa makineye özel parolası silinir. Açık oturumlar devam eder.","Sil") else{return}
                }
                guard let item=op=="delete" ? h : list.last else{return}
                let action=op=="delete" ? "silindi" : op=="star" ? (item.star ? "favorilere eklendi":"favorilerden çıkarıldı") : h==nil ? "eklendi":"düzenlendi"
                try vault.save(list,event:"Makine \(action): \(item.client) / \(item.name)");try refresh();emit("saved",op)
            case "start":
                guard let sid=args["sid"] as? String, sessions[sid]==nil, id.isEmpty || h != nil else{return}
                if h?.user.isEmpty==true {throw Failure("Önce makineye kimlik bilgisi bağlayın.")}
                let session=try Session(h,password:h.flatMap{vault.password(for:$0)})
                sessions[sid]=session
                session.pump { [weak self,weak session] chunk in
                    guard let self, self.sessions[sid] === session else{return}
                    if let chunk {self.emit("out",[sid,chunk])}
                    else {self.sessions[sid]=nil;self.emit("end",sid)}
                }
            case "stop":sessions.removeValue(forKey:id)?.stop()
            case "input":if let s=args["s"] as? String {sessions[id]?.send(s)}
            case "resize":if let s=sessions[id],let c=args["cols"] as? Int,let r=args["rows"] as? Int {resizeShell(s.fd,Int32(c),Int32(r))}
            case "password":
                guard let s=sessions[id],let t=s.target,let p=vault.password(for:t),!p.isEmpty,echoOff(s.fd) != 0 else{throw Failure("Parola istemini bekleyin veya kaydı kontrol edin.")}
                s.send(p+"\r")
            case "copy":if let s=args["s"] as? String {NSPasteboard.general.clearContents();NSPasteboard.general.setString(s,forType:.string)}
            case "pass":if testing {print("PASS");sessions.values.forEach{$0.stop()};exit(0)}
            case "log":if testing {print(args["s"] ?? "")}
            default:break
            }
        } catch {emit("error",error.localizedDescription)}
    }
    func applicationDidResignActive(_ notification:Notification){web?.evaluateJavaScript("window.disarm?.();window.hidePassword?.()")}
    func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply{
        sessions.isEmpty || confirm("Pulse kapatılsın mı?","\(sessions.count) açık oturum sonlandırılacak.","Kapat") ? .terminateNow:.terminateCancel
    }
    func windowShouldClose(_ sender:NSWindow)->Bool {NSApp.terminate(nil);return false}
    func applicationWillTerminate(_ notification:Notification){sessions.values.forEach{$0.stop()}}
}
if getenv("PULSE_ENDPOINT") != nil,CommandLine.arguments.count==2 {
    exit(askPassword(CommandLine.arguments[1]))
}
let app=NSApplication.shared
let delegate=App()
app.delegate=delegate
app.setActivationPolicy(.regular)
app.run()
