import Cocoa
import WebKit
import CryptoKit
import Security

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
}
struct Host: Codable {
    var id, name, client, cluster, role, host, user, port: String
    var password: String?
    var star: Bool
    var credentialID:String?
    var valid: Bool {
        func matches(_ s:String,_ p:String)->Bool { s.range(of:p,options:.regularExpression) != nil }
        return UUID(uuidString:id) != nil && !name.isEmpty && !client.isEmpty && !cluster.isEmpty &&
            matches(host,"\\A[A-Za-z0-9:][A-Za-z0-9._:-]{0,252}\\z") &&
            validUser(user) &&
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
        guard temp.hosts.first?.password==record.password else{throw Failure("legacy")}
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
            hosts=legacy;credentials=[]
        } else {
            let inventory=try decoder.decode(Inventory.self,from:data)
            hosts=inventory.hosts;credentials=inventory.credentials
        }
    }
    func save(_ list:[Host],credentials updated:[Credential]?=nil) throws {
        let pool=updated ?? credentials
        var inventory=Inventory(hosts:list,credentials:pool)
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
        hosts=inventory.hosts;credentials=pool
    }
}
class Session {
    let pid:Int32, fd:Int32, target:Host?
    let queue=DispatchQueue(label:"pulse.input")
    var closed=false
    init(_ h:Host?) throws {
        target=h
        var f:Int32 = -1
        pid=launch(&f,h?.host ?? "",h?.user ?? "",h?.port ?? "",NSHomeDirectory())
        fd=f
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
    func stop(){if !closed {kill(pid,SIGHUP)}}
    deinit {close(fd)}
}
class App:NSObject, NSApplicationDelegate, WKScriptMessageHandler, WKNavigationDelegate, NSWindowDelegate {
    var window:NSWindow!,web:WKWebView!
    var sessions=[String:Session]()
    let vault=Vault()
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
                try vault.save(vault.hosts,credentials:pool);try refresh();emit("credentialSaved",id)
            case "save","delete","star":
                guard ready else{throw Failure("Kasa kilitli. Uygulamayı yeniden açın.")}
                var list=vault.hosts.filter{$0.id != id}
                if op=="save" {
                    var item=try JSONDecoder().decode(Host.self,from:JSONSerialization.data(withJSONObject:args))
                    if let cid=item.credentialID {
                        guard let c=vault.credentials.first(where:{$0.id==cid}) else{throw Failure("Kimlik bilgisi bulunamadı.")}
                        item.user=c.user;item.password=nil
                        if !(h?.password ?? "").isEmpty {
                            guard confirm("Makineye özel parola silinsin mi?","Bu makine artık \(c.name) kaydını kullanacak.","Değiştir") else{return}
                        }
                    }
                    guard item.valid else{throw Failure("Adres, kullanıcı adı veya port geçersiz.")}
                    if item.password=="" && args["clear"] as? Bool != true {item.password=h?.password}
                    if let h, item.credentialID==h.credentialID, (item.credentialID != nil || (item.password != nil && item.password==h.password)), (item.host != h.host || item.user != h.user || item.port != h.port) {
                        guard confirm("Parola yeni adrese taşınsın mı?","\(item.user)@\(item.host):\(item.port)","Taşı") else{return}
                    }
                    list.append(item)
                } else if op=="star",var item=h {item.star.toggle();list.append(item)}
                else if op=="delete" {
                    guard confirm("Makineyi sil?","Makine ve varsa makineye özel parolası silinir. Açık oturumlar devam eder.","Sil") else{return}
                }
                try vault.save(list);try refresh();emit("saved",op)
            case "start":
                guard let sid=args["sid"] as? String, sessions[sid]==nil, id.isEmpty || h != nil else{return}
                let session=try Session(h)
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
                guard let s=sessions[id],let t=s.target,let p=vault.password(for:t),!p.isEmpty,echoOff(s.fd) != 0 else{throw Failure("SSH parola istemini bekleyin veya kaydı kontrol edin.")}
                if confirm("Parola gönderilsin mi?","\(t.user)@\(t.host):\(t.port) için SSH parola istemini gördüğünüzden emin olun.","Gönder"),echoOff(s.fd) != 0 {s.send(p+"\r")}
            case "copy":if let s=args["s"] as? String {NSPasteboard.general.clearContents();NSPasteboard.general.setString(s,forType:.string)}
            case "pass":if testing {print("PASS");sessions.values.forEach{$0.stop()};exit(0)}
            case "log":if testing {print(args["s"] ?? "")}
            default:break
            }
        } catch {emit("error",error.localizedDescription)}
    }
    func applicationDidResignActive(_ notification:Notification){web?.evaluateJavaScript("window.disarm?.()")}
    func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply{
        sessions.isEmpty || confirm("Pulse kapatılsın mı?","\(sessions.count) açık oturum sonlandırılacak.","Kapat") ? .terminateNow:.terminateCancel
    }
    func windowShouldClose(_ sender:NSWindow)->Bool {NSApp.terminate(nil);return false}
    func applicationWillTerminate(_ notification:Notification){sessions.values.forEach{$0.stop()}}
}
let app=NSApplication.shared
let delegate=App()
app.delegate=delegate
app.setActivationPolicy(.regular)
app.run()
