import Cocoa
import CommonCrypto
import CryptoKit
import LocalAuthentication
import UniformTypeIdentifiers

// This format is independent of the local Keychain and never carries the activity log.
struct PulseArchive:Codable {
    var catalog:Catalog
    var credentials:[Credential]
    var hosts:[Host]

    var containsPasswords:Bool {!credentials.isEmpty || hosts.contains{!($0.password ?? "").isEmpty}}
    var summary:String {
        "\(catalog.clients.count) müşteri, \(catalog.clusters.values.reduce(0){$0+$1.count}) cluster, \(catalog.roles.count) rol, \(credentials.count) kimlik bilgisi, \(hosts.count) makine"
    }

    func validate() throws {
        let invalid=Failure("Dosya geçersiz veya ilişkili kayıtlar eksik.")
        func unique(_ values:[String])->Bool {
            Set(values).count==values.count && values.allSatisfy{!$0.isEmpty && $0.count<=512 && !$0.contains(where:\.isNewline)}
        }
        guard unique(catalog.clients),unique(catalog.roles.map(\.name)),
              unique(credentials.map(\.id)),unique(credentials.map(\.name)),unique(hosts.map(\.id)),
              !catalog.roles.contains(where:{$0.name==Catalog.kube && !$0.clustered}) else{throw invalid}
        for (client,names) in catalog.clusters {
            guard catalog.clients.contains(client),unique(names) else{throw invalid}
        }
        for c in credentials {
            guard UUID(uuidString:c.id) != nil,validUser(c.user),!c.password.isEmpty,validPassword(c.password) else{throw invalid}
        }
        let pool=Dictionary(uniqueKeysWithValues:credentials.map{($0.id,$0.user)})
        var nodes=Set<[String]>()
        for h in hosts {
            guard h.valid,h.name.count<=512,!h.name.contains(where:\.isNewline),
                  catalog.clients.contains(h.client),h.cluster.isEmpty || catalog.clusters[h.client]?.contains(h.cluster)==true,
                  h.role.isEmpty || catalog.roles.contains(where:{$0.name==h.role}) else{throw invalid}
            if let id=h.credentialID {
                guard pool[id]==h.user,h.password==nil else{throw invalid}
            }
            // Legacy machines may not have a role or Kubernetes node metadata yet.
            if h.nodeType != nil || h.nodeNumber != nil {
                try catalog.validate(h,others:[])
                guard nodes.insert([h.client,h.cluster,h.nodeType!,String(h.nodeNumber!)]).inserted else{throw invalid}
            }
        }
    }
}

struct PulseFile:Codable {
    let format:String
    let version:Int
    let salt:Data?
    let payload:Data
    let checksum:Data
    static let maxBytes=32*1024*1024

    private static func key(_ password:String,_ salt:Data)throws->SymmetricKey {
        var bytes=[UInt8](repeating:0,count:32)
        let status=salt.withUnsafeBytes { raw in
            CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2),password,password.utf8.count,
                raw.bindMemory(to:UInt8.self).baseAddress,salt.count,CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),600_000,&bytes,32)
        }
        guard status==kCCSuccess else{throw Failure("Dosya anahtarı oluşturulamadı.")}
        return SymmetricKey(data:bytes)
    }
    static func encode(_ archive:PulseArchive,password:String)throws->Data {
        try archive.validate()
        var data=try JSONEncoder().encode(archive)
        var salt:Data?
        if !password.isEmpty {
            let random=SymmetricKey(size:.bits128).withUnsafeBytes{Data($0)}
            salt=random
            data=try AES.GCM.seal(data,using:key(password,random)).combined!
        }
        let file=PulseFile(format:"Pulse",version:1,salt:salt,payload:data,checksum:Data(SHA256.hash(data:data)))
        let result=try JSONEncoder().encode(file)
        guard result.count<=maxBytes else{throw Failure("Dosya 32 MB sınırını aşıyor. Daha az kayıt seçin.")}
        return result
    }
    static func parse(_ data:Data)throws->PulseFile {
        guard data.count<=maxBytes,let file=try? JSONDecoder().decode(Self.self,from:data),
              file.format=="Pulse",file.version==1,file.salt==nil || file.salt?.count==16,
              file.checksum==Data(SHA256.hash(data:file.payload)) else{throw Failure("Dosya bozuk veya desteklenmeyen bir Pulse sürümüne ait.")}
        return file
    }
    func unpack(password:String)throws->PulseArchive {
        var data=payload
        if let salt {
            do {data=try AES.GCM.open(AES.GCM.SealedBox(combined:payload),using:Self.key(password,salt))}
            catch {throw Failure("Dosya parolası yanlış veya dosya bozuk.")}
        }
        guard let archive=try? JSONDecoder().decode(PulseArchive.self,from:data) else{throw Failure("Dosya içeriği geçersiz.")}
        try archive.validate()
        return archive
    }
}

extension Vault {
    private func matchingHost(_ item:Host)->Int? {
        if let index=hosts.firstIndex(where:{$0.id==item.id}){return index}
        return hosts.firstIndex { h in
            guard h.client==item.client else{return false}
            if let type=item.nodeType,h.cluster==item.cluster,h.nodeType==type,h.nodeNumber==item.nodeNumber{return true}
            return h.name==item.name && h.host==item.host && h.port==item.port
        }
    }
    private func matchingCredential(_ item:Credential)->Int? {
        credentials.firstIndex{$0.id==item.id} ?? credentials.firstIndex{$0.name.localizedCaseInsensitiveCompare(item.name) == .orderedSame}
    }
    func overlaps(_ archive:PulseArchive)->(Int,Int) {
        (archive.hosts.filter{matchingHost($0) != nil}.count,archive.credentials.filter{matchingCredential($0) != nil}.count)
    }
    func archive(all:Bool,clients:Set<String>=[],credentialIDs:Set<String>=[],hostIDs:Set<String>=[])->PulseArchive {
        if all {return PulseArchive(catalog:catalog,credentials:credentials,hosts:hosts)}
        var subset=catalog
        subset.clients.removeAll{!clients.contains($0)}
        let pool=credentials.filter{credentialIDs.contains($0.id)}
        var machines=hosts.filter{clients.contains($0.client) && hostIDs.contains($0.id)}
        for i in machines.indices {
            // Custom exports must also exclude old per-machine passwords.
            if !credentialIDs.contains(machines[i].credentialID ?? "") {
                machines[i].credentialID=nil;machines[i].password=nil;machines[i].user=""
            }
        }
        subset.roles.removeAll{role in !machines.contains{$0.role==role.name}}
        subset.clusters=[:]
        for h in machines where !h.cluster.isEmpty {
            if !(subset.clusters[h.client] ?? []).contains(h.cluster){subset.clusters[h.client,default:[]].append(h.cluster)}
        }
        return PulseArchive(catalog:subset,credentials:pool,hosts:machines)
    }

    func merge(_ incoming:PulseArchive,mode:String)throws->(PulseArchive,String) {
        guard ["keep","update","copy"].contains(mode) else{throw Failure("Aktarım seçeneği geçersiz.")}
        var result=archive(all:true)
        let update=mode=="update",copy=mode=="copy"
        func unused(_ name:String,_ names:[String])->String {
            var candidate=name,index=2
            while names.contains(where:{$0.localizedCaseInsensitiveCompare(candidate) == .orderedSame}) {
                candidate="\(name) (\(index))";index+=1
            }
            return candidate
        }
        var customers=[String:String](),roles=[String:String](),links=[String:String]()
        for name in incoming.catalog.clients {
            let target=copy ? unused(name,result.catalog.clients):name
            customers[name]=target
            if !result.catalog.clients.contains(target){result.catalog.clients.append(target)}
            for cluster in incoming.catalog.clusters[name] ?? [] where !(result.catalog.clusters[target] ?? []).contains(cluster) {
                result.catalog.clusters[target,default:[]].append(cluster)
            }
        }
        for var role in incoming.catalog.roles {
            let original=role.name
            if let existing=result.catalog.roles.first(where:{$0.name==original}) {
                if existing.clustered==role.clustered {continue}
                role.name=unused(original,result.catalog.roles.map(\.name))
                roles[original]=role.name
            }
            result.catalog.roles.append(role)
        }
        var skipped=0,updated=0,added=0,changedCredentials=0
        for var c in incoming.credentials {
            let source=c.id
            let index=matchingCredential(c)
            if let i=index,!copy {
                let old=result.credentials[i]
                if update {
                    c.id=old.id
                    c.name=unused(c.name,result.credentials.filter{$0.id != old.id}.map(\.name))
                    result.credentials[i]=c
                    changedCredentials+=1
                } else if old.user != c.user || old.password != c.password {
                    // Never attach a different local secret to a host from a file.
                    continue
                }
                links[source]=old.id
            } else {
                if copy {c.id=UUID().uuidString}
                c.name=unused(c.name,result.credentials.map(\.name))
                result.credentials.append(c);links[source]=c.id
            }
        }
        var unlinked=0
        for var h in incoming.hosts {
            h.client=customers[h.client] ?? h.client
            h.role=roles[h.role] ?? h.role
            if let id=h.credentialID {
                h.credentialID=links[id]
                if h.credentialID==nil {h.user=""}
            }
            if copy {h.id=UUID().uuidString}
            if let i=matchingHost(h) {
                if !update {skipped+=1;continue}
                h.id=result.hosts[i].id
                result.hosts[i]=h;updated+=1
            } else {
                result.hosts.append(h);added+=1
            }
            if h.user.isEmpty {unlinked+=1}
        }
        let users=Dictionary(uniqueKeysWithValues:result.credentials.map{($0.id,$0.user)})
        for i in result.hosts.indices {
            if let id=result.hosts[i].credentialID,let user=users[id]{result.hosts[i].user=user}
        }
        try result.validate()
        var summary="\(added) makine eklendi, \(updated) güncellendi, \(skipped) atlandı. \(result.catalog.clients.count-catalog.clients.count) müşteri ve \(result.credentials.count-credentials.count) kimlik bilgisi eklendi. \(changedCredentials) kimlik bilgisi güncellendi."
        if unlinked>0 {summary+=" \(unlinked) makineye kimlik bilgisi bağlayın."}
        return (result,summary)
    }

    func verifyTransfers() throws {
        let full=archive(all:true)
        for password in ["","fixture"] {
            let file=try PulseFile.parse(PulseFile.encode(full,password:password))
            let damaged=PulseFile(format:file.format,version:file.version,salt:file.salt,payload:file.payload.dropLast(),checksum:file.checksum)
            guard (try? PulseFile.parse(JSONEncoder().encode(damaged)))==nil else{throw Failure("checksum")}
            let loaded=try file.unpack(password:password)
            guard loaded.credentials.first?.password==credentials.first?.password,loaded.hosts.first?.password==hosts.first?.password else{throw Failure("transfer")}
            if !password.isEmpty && (try? file.unpack(password:"wrong")) != nil {throw Failure("wrong password")}
            let (repeatImport,_)=try merge(loaded,mode:"keep")
            guard repeatImport.hosts.count==hosts.count,repeatImport.credentials.count==credentials.count else{throw Failure("duplicate import")}
        }
        let subset=archive(all:false,clients:["lab"],hostIDs:Set(hosts.map(\.id)))
        guard subset.hosts.count==2,subset.hosts.allSatisfy({$0.user.isEmpty && $0.password==nil && $0.credentialID==nil}),subset.credentials.isEmpty else{throw Failure("excluded password")}
        let (copied,_)=try merge(subset,mode:"copy")
        guard copied.hosts.count==4,copied.catalog.clients.count==2 else{throw Failure("copy")}
        let (merged,_)=try Vault().merge(full,mode:"keep")
        guard merged.hosts.count==2,merged.hosts[1].credentialID==merged.credentials.first?.id else{throw Failure("credential link")}
        var different=full
        different.hosts[1].host="another.test";different.hosts[1].id=UUID().uuidString
        different.credentials[0].password="changed"
        let (kept,_)=try merge(different,mode:"keep")
        guard kept.hosts.last?.user=="",kept.hosts.last?.credentialID==nil else{throw Failure("unexpected local password")}
        let (updated,_)=try merge(different,mode:"update")
        guard updated.credentials.first?.password=="changed",updated.hosts.last?.credentialID==credentials.first?.id else{throw Failure("update")}
        var node=hosts[0]
        node.role=Catalog.kube;node.nodeType="master";node.nodeNumber=0
        let local=Vault()
        local.hosts=[node];local.catalog=catalog
        node.id=UUID().uuidString;node.host="new.test"
        let (nodes,_)=try local.merge(PulseArchive(catalog:catalog,credentials:[],hosts:[node]),mode:"keep")
        guard nodes.hosts.count==1,nodes.hosts.first?.host != node.host else{throw Failure("duplicate Kubernetes node")}
        var changed=catalog,list=hosts
        try changed.change(kind:"client",old:"lab",name:"",client:"",clustered:false,hosts:&list)
        try save(list,catalog:changed,event:"test")
        try load()
        guard hosts.isEmpty,catalog.clusters.isEmpty,credentials.count==1,history.last?.message=="test" else{throw Failure("delete persistence")}
        print("Transfer PASS")
    }
}

extension App {
    func transfer(_ op:String,_ args:[String:Any])throws {
        switch op {
        case "export":
            let archive=vault.archive(all:args["all"] as? Bool == true,
                clients:Set(args["clients"] as? [String] ?? []),
                credentialIDs:Set(args["credentials"] as? [String] ?? []),
                hostIDs:Set(args["hosts"] as? [String] ?? []))
            let password=args["password"] as? String ?? ""
            if archive.containsPasswords {
                let warning=password.isEmpty ? "Dosya şifrelenmeyecek. Dosyayı alan herkes kayıtlı parolaları okuyabilir." : "Kayıtlı parolalar dosyaya dahil edilecek."
                guard confirm("Parolalar dışa aktarılsın mı?",archive.summary+"\n\n"+warning,"Devam et") else{return}
                let auth=LAContext()
                auth.evaluatePolicy(.deviceOwnerAuthentication,localizedReason:"Kayıtlı parolaları Pulse dosyasına aktarın.") {ok,_ in
                    DispatchQueue.main.async {
                        guard ok else{self.emit("error","Doğrulama tamamlanmadı. Dosya oluşturulmadı.");return}
                        do {try self.writeExport(archive,password:password)}
                        catch {self.emit("error",error.localizedDescription)}
                    }
                }
            } else {try writeExport(archive,password:password)}
        case "openImport":
            pendingImport=nil
            let panel=NSOpenPanel()
            panel.allowedContentTypes=[UTType(filenameExtension:"pulse") ?? .data]
            panel.allowsMultipleSelection=false
            guard panel.runModal() == .OK,let url=panel.url else{return}
            let input=try FileHandle(forReadingFrom:url)
            defer {try? input.close()}
            let file=try PulseFile.parse(input.read(upToCount:PulseFile.maxBytes+1) ?? Data())
            var password=""
            if file.salt != nil {
                let alert=NSAlert(),field=NSSecureTextField(frame:NSRect(x:0,y:0,width:280,height:24))
                alert.messageText="Dosya parolasını girin"
                alert.accessoryView=field;alert.window.initialFirstResponder=field
                alert.addButton(withTitle:"Aç");alert.addButton(withTitle:"İptal")
                guard alert.runModal() == .alertFirstButtonReturn else{return}
                password=field.stringValue
            }
            let archive=try file.unpack(password:password)
            pendingImport=archive
            let (existing,overlaps)=vault.overlaps(archive)
            emit("importPreview",["summary":archive.summary,"existing":existing,"credentials":overlaps,
                "machines":archive.hosts.map{"\($0.client) / \($0.name) · \($0.host):\($0.port)"+($0.user.isEmpty ? " · Kimlik bilgisi yok":"")}])
        case "applyImport":
            guard let archive=pendingImport,let mode=args["mode"] as? String else{return}
            let (merged,summary)=try vault.merge(archive,mode:mode)
            if mode=="update" && !confirm("Mevcut kayıtlar güncellensin mi?","Eşleşen makine ve kimlik bilgileri dosyadaki kayıtlarla değiştirilecek. Ortak bir parolanın değişmesi diğer makineleri de etkiler.","Güncelle"){return}
            try vault.save(merged.hosts,credentials:merged.credentials,catalog:merged.catalog,event:"İçe aktarıldı: "+summary)
            pendingImport=nil;try refresh();emit("imported",summary)
        default:pendingImport=nil
        }
    }

    private func writeExport(_ archive:PulseArchive,password:String)throws {
        let panel=NSSavePanel()
        panel.allowedContentTypes=[UTType(filenameExtension:"pulse") ?? .data]
        let date=ISO8601DateFormatter().string(from:Date()).prefix(10)
        panel.nameFieldStringValue="Pulse-\(date).pulse"
        guard panel.runModal() == .OK,let url=panel.url else{return}
        let bytes=try PulseFile.encode(archive,password:password)
        let temp=url.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString)")
        let fd=open(temp.path,O_WRONLY|O_CREAT|O_EXCL,0o600)
        guard fd>=0 else{throw Failure("Dosya oluşturulamadı.")}
        let handle=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
        defer {try? FileManager.default.removeItem(at:temp)}
        try handle.write(contentsOf:bytes);try handle.close()
        guard rename(temp.path,url.path)==0 else{throw Failure("Dosya kaydedilemedi.")}
        do {try vault.save(vault.hosts,event:"Dışa aktarıldı: "+archive.summary)}
        catch {throw Failure("Dosya kaydedildi ancak işlem geçmişine yazılamadı.")}
        emit("exported",archive.summary)
    }
}
