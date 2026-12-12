import Foundation
import UIKit
import ImageIO
import CryptoKit
import Security

private final class DesktopTrust72:NSObject,URLSessionTaskDelegate,@unchecked Sendable {
    let pin:String
    init(_ pin:String) {self.pin=pin}
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,newRequest request:URLRequest,completionHandler:@escaping (URLRequest?)->Void) {completionHandler(nil)}
    func urlSession(_ session:URLSession,didReceive challenge:URLAuthenticationChallenge,completionHandler:@escaping (URLSession.AuthChallengeDisposition,URLCredential?)->Void) {
        guard challenge.previousFailureCount==0,challenge.protectionSpace.authenticationMethod==NSURLAuthenticationMethodServerTrust,
              let trust=challenge.protectionSpace.serverTrust,let cert=SecTrustGetCertificateAtIndex(trust,0) else{completionHandler(.cancelAuthenticationChallenge,nil);return}
        let data=SecCertificateCopyData(cert) as Data
        let actual=SHA256.hash(data:data).map{String(format:"%02x",$0)}.joined()
        guard actual==pin else{completionHandler(.cancelAuthenticationChallenge,nil);return}
        completionHandler(.useCredential,URLCredential(trust:trust))
    }
}

struct DesktopDecodedFrame72:@unchecked Sendable {
    let image:UIImage
    let sequence:Int
    let width:Int
    let height:Int
    let focus:[String:Any]
}

/// One current image at a time. Network waits and JPEG decompression never block
/// the hand detector or the main render loop. Inputs use a separate HTTP lane.
@MainActor final class SpatialDesktopLAN72 {
    private(set) var active=false
    var canActivate:(()->Bool)?
    var onFrame:((DesktopDecodedFrame72)->Void)?
    var onReply:(([String:Any])->Void)?
    var onDisconnect:(()->Void)?
    private var session:URLSession
    private var epoch=UUID(),token=""
    private var base:URL?
    private var cooldown=Date.distantPast
    private var task:Task<Void,Never>?,inputTask:Task<Void,Never>?
    private var inputs:[[String:Any]]=[]
    private(set) var roundTrip=LatencySamples72(),decode=LatencySamples72()
    init() {
        session=Self.makeSession(pin:"")
    }
    private static func makeSession(pin:String)->URLSession {
        let config=URLSessionConfiguration.ephemeral
        config.urlCache=nil;config.httpCookieStorage=nil;config.httpShouldSetCookies=false
        config.httpMaximumConnectionsPerHost=2;config.timeoutIntervalForRequest=1.5;config.timeoutIntervalForResource=2
        config.waitsForConnectivity=false;config.allowsCellularAccess=false
        return URLSession(configuration:config,delegate:DesktopTrust72(pin),delegateQueue:nil)
    }
    private func request(_ url:URL,token:String)->URLRequest {
        var r=URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:1.5)
        r.setValue("Bearer "+token,forHTTPHeaderField:"Authorization");return r
    }
    func offer(_ value:[String:Any]) {
        guard !active,task==nil,Date()>=cooldown,value["protocol"] as? Int==72,
              let key=value["token"] as? String,DesktopNetwork72.token(key),
              let raw=value["urls"] as? [String],let pin=value["certificateSHA256"] as? String,
              pin.count==64,pin.allSatisfy({$0.isASCII && $0.isHexDigit}) else{return}
        let urls=Array(raw.compactMap(DesktopNetwork72.endpoint).prefix(4));guard !urls.isEmpty else{return}
        let own=epoch
        session.invalidateAndCancel();session=Self.makeSession(pin:pin.lowercased())
        task=Task { [weak self] in
            guard let self else{return}
            let picked=await self.probe(urls,token:key)
            guard !Task.isCancelled,self.epoch==own,let picked else {
                if self.epoch==own {self.task=nil;self.cooldown=Date().addingTimeInterval(8)}
                return
            }
            self.base=picked;self.token=key
            do {
                while !Task.isCancelled,self.epoch==own {
                    if !self.active,self.canActivate?()==false {try await Task.sleep(for:.milliseconds(50));continue}
                    let start=ProcessInfo.processInfo.systemUptime
                    var frameRequest=self.request(picked.appendingPathComponent("frame"),token:key)
                    if let value=self.roundTrip.values.last {frameRequest.setValue(String(Int(value.rounded())),forHTTPHeaderField:"X-Jarvis-Client-Request-MS")}
                    if let value=self.decode.values.last {frameRequest.setValue(String(Int(value.rounded())),forHTTPHeaderField:"X-Jarvis-Client-Decode-MS")}
                    let (bytes,response)=try await self.session.data(for:frameRequest)
                    let received=ProcessInfo.processInfo.systemUptime
                    guard let http=response as? HTTPURLResponse,http.statusCode==200,bytes.count<=240000,
                          http.mimeType=="image/jpeg",
                          let seq=Int(http.value(forHTTPHeaderField:"X-Jarvis-Sequence") ?? ""),seq>0,
                          let w=Int(http.value(forHTTPHeaderField:"X-Jarvis-Width") ?? ""),let h=Int(http.value(forHTTPHeaderField:"X-Jarvis-Height") ?? ""),
                          w>0,h>0,w<=1920,h<=1200 else{throw URLError(.badServerResponse)}
                    let image=await Task.detached(priority:.userInitiated) { ()->UIImage? in
                        guard let source=CGImageSourceCreateWithData(bytes as CFData,nil),
                              let cg=CGImageSourceCreateImageAtIndex(source,0,[kCGImageSourceShouldCacheImmediately:true] as CFDictionary),
                              cg.width==w,cg.height==h else{return nil}
                        return UIImage(cgImage:cg)
                    }.value
                    guard !Task.isCancelled,self.epoch==own,let image else{throw CancellationError()}
                    self.roundTrip.observe((received-start)*1000)
                    self.decode.observe((ProcessInfo.processInfo.systemUptime-received)*1000)
                    if self.active || self.canActivate?() != false {
                        self.active=true
                        var focus:[String:Any]=["focusKnown":http.value(forHTTPHeaderField:"X-Jarvis-FocusKnown")=="1","focusEditable":http.value(forHTTPHeaderField:"X-Jarvis-FocusEditable")=="1"]
                        if let key=http.value(forHTTPHeaderField:"X-Jarvis-FocusToken") {focus["focusToken"]=key}
                        self.onFrame?(.init(image:image,sequence:seq,width:w,height:h,focus:focus))
                    }
                    let wait=DesktopNetwork72.frameInterval(elapsed:ProcessInfo.processInfo.systemUptime-start)
                    try await Task.sleep(for:.seconds(wait))
                }
            } catch {
                if self.epoch==own {
                    let wasActive=self.active;self.active=false;self.task=nil;self.base=nil;self.token="";self.inputs=[];self.inputTask?.cancel();self.inputTask=nil
                    self.cooldown=Date().addingTimeInterval(8)
                    if wasActive {self.onDisconnect?()}
                }
            }
        }
    }
    private func probe(_ urls:[URL],token:String) async -> URL? {
        let session=self.session
        return await withTaskGroup(of:URL?.self) { group in
            for url in urls {
                var r=request(url.appendingPathComponent("ping"),token:token);r.timeoutInterval=0.8
                let probeRequest=r
                group.addTask {
                    guard let (bytes,response)=try? await session.data(for:probeRequest),
                          (response as? HTTPURLResponse)?.statusCode==200,bytes.count<=1024,
                          let o=try? JSONSerialization.jsonObject(with:bytes) as? [String:Any],o["protocol"] as? Int==72 else{return nil}
                    return url
                }
            }
            for await found in group {if let found {group.cancelAll();return found}}
            return nil
        }
    }
    func input(_ job:[String:Any]) {
        guard active,base != nil else{return}
        guard inputs.count<16 else{onReply?(["ok":false,"message":"O PC está ocupado. Aguarde antes do próximo comando."]);return}
        inputs.append(job);guard inputTask==nil else{return}
        let own=epoch
        inputTask=Task { [weak self] in
            guard let self else{return}
            defer{if self.epoch==own {self.inputTask=nil}}
            while !Task.isCancelled,self.epoch==own,self.active,!self.inputs.isEmpty,let base=self.base {
                let job=self.inputs.removeFirst()
                do {
                    var r=self.request(base.appendingPathComponent("input"),token:self.token)
                    r.httpMethod="POST";r.networkServiceType = .responsiveData;r.setValue("application/json",forHTTPHeaderField:"Content-Type")
                    r.httpBody=try JSONSerialization.data(withJSONObject:job)
                    let (bytes,response)=try await self.session.data(for:r)
                    guard (response as? HTTPURLResponse)?.statusCode==200,bytes.count<=8192,
                          let value=try JSONSerialization.jsonObject(with:bytes) as? [String:Any] else{throw URLError(.badServerResponse)}
                    guard !Task.isCancelled,self.epoch==own else{return}
                    self.onReply?(value)
                } catch {
                    guard self.epoch==own else{return}
                    // Never replay a click or typed text after an uncertain response.
                    self.inputs=[];self.onReply?(["ok":false,"message":"Não confirmei o comando. Ele não foi repetido."]);return
                }
            }
        }
    }
    func stop() {
        epoch=UUID();task?.cancel();task=nil;inputTask?.cancel();inputTask=nil
        active=false;base=nil;token="";inputs=[];cooldown = .distantPast
    }
}
