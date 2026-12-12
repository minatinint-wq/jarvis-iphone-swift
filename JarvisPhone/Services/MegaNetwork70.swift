import Foundation
import CryptoKit
import Security

enum MegaError70: LocalizedError {
    case message(String)
    var errorDescription:String? {if case .message(let text)=self{return text};return nil}
}

enum MegaSecrets70 {
    static func read(_ name:String)->String {
        let q:[String:Any]=[kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:"jarvis.megakit70",kSecAttrAccount as String:name,kSecReturnData as String:true]
        var result:CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary,&result)==errSecSuccess,let d=result as? Data else{return ""}
        return String(data:d,encoding:.utf8) ?? ""
    }
    static func save(_ value:String,_ name:String) throws {
        var q:[String:Any]=[kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:"jarvis.megakit70",kSecAttrAccount as String:name]
        SecItemDelete(q as CFDictionary)
        guard !value.isEmpty else{return}
        q[kSecValueData as String]=Data(value.utf8);q[kSecAttrAccessible as String]=kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        guard SecItemAdd(q as CFDictionary,nil)==errSecSuccess else{throw MegaError70.message("Não consegui guardar a configuração no Chaves.")}
    }
}

/// Auth headers never follow redirects to another host. A small shared cache is
/// keyed by a digest, not by URLs containing API credentials.
private final class MegaRedirect70:NSObject,URLSessionTaskDelegate,@unchecked Sendable {
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,newRequest request:URLRequest,completionHandler:@escaping(URLRequest?)->Void) {
        let original=task.originalRequest?.url
        let same=original?.host==request.url?.host && original?.scheme==request.url?.scheme && original?.port==request.url?.port
        let assets=["3d-api.si.edu","dl.polyhaven.org","api.panoramax.xyz"]
        let publicAsset=assets.contains(original?.host ?? "") && request.url?.scheme=="https" && task.originalRequest?.value(forHTTPHeaderField:"Authorization")==nil
        completionHandler(same || publicAsset ? request:nil)
    }
}

actor MegaNetwork70 {
    static let shared=MegaNetwork70()
    private let cache=FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask)[0].appendingPathComponent("Mega70")
    private let session:URLSession
    init() {
        let c=URLSessionConfiguration.ephemeral;c.timeoutIntervalForRequest=20;c.timeoutIntervalForResource=60;c.httpMaximumConnectionsPerHost=2
        session=URLSession(configuration:c,delegate:MegaRedirect70(),delegateQueue:nil)
    }
    static func url(_ base:String,_ query:[String:String]=[:])->URL {
        var u=URLComponents(string:base)!
        u.queryItems=query.sorted{$0.key<$1.key}.map{URLQueryItem(name:$0.key,value:$0.value)}
        return u.url!
    }
    static func localBase(_ raw:String)->URL? {
        guard let u=URL(string:raw.trimmingCharacters(in:.whitespacesAndNewlines)),["http","https"].contains(u.scheme ?? ""),u.user==nil,u.password==nil,u.query==nil,u.fragment==nil,let host=u.host else{return nil}
        let a=host.split(separator:".").compactMap{Int($0)}
        let local=host.hasSuffix(".local") || host=="localhost" || (a.count==4 && a.allSatisfy{(0...255).contains($0)} && (a[0]==10 || a[0]==127 || (a[0]==192 && a[1]==168) || (a[0]==172 && (16...31).contains(a[1]))))
        return local ? u:nil
    }
    func data(_ url:URL,ttl:TimeInterval=3600,maxBytes:Int=2_000_000,headers:[String:String]=[:],body:Data?=nil) async throws ->Data {
        guard url.scheme=="https" || Self.localBase(url.deletingLastPathComponent().absoluteString) != nil else{throw MegaError70.message("Esta origem precisa de HTTPS ou de um endereço da rede local.")}
        let key=SHA256.hash(data:Data((url.absoluteString+headers.sorted{$0.key<$1.key}.map{$0.key+$0.value}.joined()).utf8)+(body ?? Data())).map{String(format:"%02x",$0)}.joined()
        try FileManager.default.createDirectory(at:cache,withIntermediateDirectories:true)
        let file=cache.appendingPathComponent(key)
        if ttl>0,let a=try? file.resourceValues(forKeys:[.contentModificationDateKey,.fileSizeKey]),let date=a.contentModificationDate,Date().timeIntervalSince(date)>=0,Date().timeIntervalSince(date)<ttl,(a.fileSize ?? Int.max)<=maxBytes,let d=try? Data(contentsOf:file) {return d}
        var r=URLRequest(url:url);r.setValue("JARVIS-MegaKit/70 personal-ar",forHTTPHeaderField:"User-Agent")
        for (k,v) in headers{r.setValue(v,forHTTPHeaderField:k)}
        if let body {r.httpMethod="POST";r.httpBody=body;r.setValue("application/json",forHTTPHeaderField:"Content-Type")}
        let (stream,response)=try await session.bytes(for:r)
        guard let http=response as? HTTPURLResponse,(200...299).contains(http.statusCode) else {
            let status=(response as? HTTPURLResponse)?.statusCode ?? 0
            throw MegaError70.message(status==429 ? "Limite da fonte atingido. Aguarde antes de repetir.":status==401 || status==403 ? "A fonte não aceitou a credencial ou o acesso.":"Fonte indisponível (HTTP \(status)).")
        }
        guard response.expectedContentLength<=Int64(maxBytes) else {throw MegaError70.message("O arquivo é grande demais para este kit no iPhone.")}
        var result=Data();result.reserveCapacity(min(maxBytes,max(1024,Int(response.expectedContentLength))))
        for try await byte in stream {
            if result.count>=maxBytes {throw MegaError70.message("O arquivo ultrapassou o limite do kit.")}
            result.append(byte)
            if result.count%65536==0 {try Task.checkCancellation()}
        }
        if ttl>0 {try result.write(to:file,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication]);trim()}
        return result
    }
    func json(_ base:String,_ query:[String:String]=[:],ttl:TimeInterval=3600,headers:[String:String]=[:],body:[String:Any]?=nil) async throws ->Any {
        let payload=try body.map{try JSONSerialization.data(withJSONObject:$0)}
        let bytes=try await data(Self.url(base,query),ttl:ttl,headers:headers,body:payload)
        return try JSONSerialization.jsonObject(with:bytes)
    }
    func asset(_ url:URL,ext:String,maxBytes:Int=16_000_000) async throws ->URL {
        guard ["usdz","jpg","png","hdr","json"].contains(ext),url.scheme=="https" else{throw MegaError70.message("Formato ou origem não permitido.")}
        let bytes=try await data(url,ttl:30*86400,maxBytes:maxBytes)
        let key=SHA256.hash(data:bytes).map{String(format:"%02x",$0)}.joined(),file=cache.appendingPathComponent(key+"."+ext)
        try bytes.write(to:file,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication]);trim()
        return file
    }
    private func trim() {
        let files=(try? FileManager.default.contentsOfDirectory(at:cache,includingPropertiesForKeys:[.fileSizeKey,.contentModificationDateKey])) ?? []
        let sorted=files.sorted{((try? $0.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate) ?? .distantPast)>((try? $1.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate) ?? .distantPast)}
        var total=0
        for (i,f) in sorted.enumerated() {
            let size=(try? f.resourceValues(forKeys:[.fileSizeKey]).fileSize) ?? 0
            if i>=120 || total+size>64*1024*1024 {try? FileManager.default.removeItem(at:f)} else {total+=size}
        }
    }
}
