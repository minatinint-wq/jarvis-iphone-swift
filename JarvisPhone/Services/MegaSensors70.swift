import CoreMotion
import CoreVideo
import ImageIO
import Vision
import NearbyInteraction
import MultipeerConnectivity

enum MegaBody70 {
    static func detect(_ image:CVPixelBuffer,orientation:CGImagePropertyOrientation) async->[CGPoint?]? {
        await Task.detached(priority:.utility) { ()->[CGPoint?]? in
            let request=VNDetectHumanBodyPoseRequest()
            request.preferBackgroundProcessing=true
            do {
                try VNImageRequestHandler(cvPixelBuffer:image,orientation:orientation).perform([request])
                guard let result=request.results?.first else{return nil}
                let names:[VNHumanBodyPoseObservation.JointName]=[.nose,.neck,.leftShoulder,.leftElbow,.leftWrist,.rightShoulder,.rightElbow,.rightWrist,.root,.leftHip,.leftKnee,.leftAnkle,.rightHip,.rightKnee,.rightAnkle]
                return names.map{name in guard let p=try? result.recognizedPoint(name),p.confidence>0.35 else{return nil};return p.location}
            } catch{return nil}
        }.value
    }
}

@MainActor final class MegaHead70 {
    var onMove:((String)->Void)?
    private(set) var status="Fone com sensor de movimento necessário."
    private var manager:CMHeadphoneMotionManager?
    private var center:(Double,Double)?
    private var last:Double = -.infinity
    private var armed=false
    func stop() {manager?.stopDeviceMotionUpdates();manager=nil;center=nil;armed=false}
    func start() {
        stop()
        let manager=CMHeadphoneMotionManager();self.manager=manager
        guard manager.isDeviceMotionAvailable else{status="Este fone não disponibiliza movimentos ao Jarvis. Use um modelo compatível.";return}
        status="Fique olhando para frente para calibrar. Depois gire levemente para passar opções; abaixe e retorne para confirmar."
        manager.startDeviceMotionUpdates(to:.main){[weak self] motion,error in
            guard let self else{return}
            if error != nil {self.status="Não consegui acessar o sensor do fone.";self.stop();return}
            guard let motion else{return}
            let yaw=motion.attitude.yaw,pitch=motion.attitude.pitch
            guard let base=self.center else{self.center=(yaw,pitch);return}
            let dy=atan2(sin(yaw-base.0),cos(yaw-base.0)),dp=pitch-base.1,now=ProcessInfo.processInfo.systemUptime
            if abs(dy)<0.1 && abs(dp)<0.1 {self.armed=true}
            guard self.armed,now-self.last>1.5 else{return}
            let move=dp < -0.28 ? "confirm":dy>0.3 ? "next":dy < -0.3 ? "previous":nil
            if let move {self.armed=false;self.last=now;self.onMove?(move)}
        }
    }
}

/// Both users explicitly start this feature. Tokens travel in an encrypted
/// one-peer session; ranging stops with the feature/app foreground lifetime.
@MainActor final class MegaPeers70:NSObject,MCSessionDelegate,MCNearbyServiceBrowserDelegate,MCNearbyServiceAdvertiserDelegate,NISessionDelegate {
    var onUpdate:((String)->Void)?
    private(set) var status="Ative o localizador nos dois iPhones compatíveis."
    private var active=false
    private lazy var peer=MCPeerID(displayName:"Jarvis-"+String(UUID().uuidString.prefix(5)))
    private var mc:MCSession?
    private var browser:MCNearbyServiceBrowser?
    private var advertiser:MCNearbyServiceAdvertiser?
    private var ni:NISession?
    private var last:Double=0
    private var timeout:Task<Void,Never>?
    func start() {
        stop()
        guard NISession.isSupported else{status="Este aparelho não oferece UWB ao app.";return}
        active=true
        let session=MCSession(peer:peer,securityIdentity:nil,encryptionPreference:.required);session.delegate=self;mc=session
        let n=NISession();n.delegate=self;ni=n
        advertiser=MCNearbyServiceAdvertiser(peer:peer,discoveryInfo:["version":"70"],serviceType:"jarvis-kit70");advertiser?.delegate=self;advertiser?.startAdvertisingPeer()
        browser=MCNearbyServiceBrowser(peer:peer,serviceType:"jarvis-kit70");browser?.delegate=self;browser?.startBrowsingForPeers()
        status="Procurando outro Jarvis com localizador ativo. Autorize rede local e interação por perto nos dois aparelhos."
        timeout=Task{[weak self] in
            try? await Task.sleep(for:.seconds(20))
            guard !Task.isCancelled,let self,self.active,self.mc?.connectedPeers.isEmpty==true else{return}
            self.stop();self.report("Nenhum participante encontrado em vinte segundos. Ative nos dois aparelhos e tente novamente.")
        }
    }
    func stop() {active=false;timeout?.cancel();timeout=nil;browser?.stopBrowsingForPeers();advertiser?.stopAdvertisingPeer();mc?.disconnect();ni?.invalidate();browser=nil;advertiser=nil;mc=nil;ni=nil}
    private func report(_ value:String) {status=value;onUpdate?(value)}
    nonisolated func browser(_ browser:MCNearbyServiceBrowser,foundPeer peerID:MCPeerID,withDiscoveryInfo info:[String:String]?) {
        Task{@MainActor in guard self.active,self.mc?.connectedPeers.isEmpty==true,info?["version"]=="70",self.peer.displayName<peerID.displayName,let mc=self.mc else{return};browser.invitePeer(peerID,to:mc,withContext:Data("70".utf8),timeout:12)}
    }
    nonisolated func browser(_ browser:MCNearbyServiceBrowser,lostPeer peerID:MCPeerID) {}
    nonisolated func advertiser(_ advertiser:MCNearbyServiceAdvertiser,didReceiveInvitationFromPeer peerID:MCPeerID,withContext context:Data?,invitationHandler:@escaping(Bool,MCSession?)->Void) {
        Task{@MainActor in invitationHandler(self.active && context==Data("70".utf8) && self.mc?.connectedPeers.isEmpty==true,self.mc)}
    }
    nonisolated func session(_ session:MCSession,peer peerID:MCPeerID,didChange state:MCSessionState) {
        Task{@MainActor in
            guard self.active,session===self.mc else{return}
            if state == .connected,let token=self.ni?.discoveryToken,let data=try? NSKeyedArchiver.archivedData(withRootObject:token,requiringSecureCoding:true) {try? session.send(data,toPeers:[peerID],with:.reliable)}
            if state == .notConnected {self.report("Outro aparelho desconectado. Ative novamente para procurar.")}
        }
    }
    nonisolated func session(_ session:MCSession,didReceive data:Data,fromPeer peerID:MCPeerID) {
        guard data.count<16384 else{return}
        Task{@MainActor in guard self.active,session===self.mc,let token=try? NSKeyedUnarchiver.unarchivedObject(ofClass:NIDiscoveryToken.self,from:data) else{return};self.ni?.run(NINearbyPeerConfiguration(peerToken:token));self.report("Aparelho conectado. Medindo distância e direção por UWB…")}
    }
    nonisolated func session(_ session:MCSession,didReceive stream:InputStream,withName streamName:String,fromPeer peerID:MCPeerID) {stream.close()}
    nonisolated func session(_ session:MCSession,didStartReceivingResourceWithName resourceName:String,fromPeer peerID:MCPeerID,with progress:Progress) {progress.cancel()}
    nonisolated func session(_ session:MCSession,didFinishReceivingResourceWithName resourceName:String,fromPeer peerID:MCPeerID,at localURL:URL?,withError error:Error?) {}
    nonisolated func session(_ session:NISession,didUpdate nearbyObjects:[NINearbyObject]) {
        Task{@MainActor in
            guard self.active,session===self.ni,let object=nearbyObjects.first,let distance=object.distance,ProcessInfo.processInfo.systemUptime-self.last>0.25 else{return}
            self.last=ProcessInfo.processInfo.systemUptime
            let side=object.direction.map{d in d.z>0.3 ? "↶ atrás":d.y>0.45 ? "↑ acima":d.x>0.2 ? "→ direita":d.x < -0.2 ? "← esquerda":"↑ à frente"} ?? "direção não confirmada"
            self.report(String(format:"Outro Jarvis · %.2f m · ",distance)+side)
        }
    }
    nonisolated func session(_ session:NISession,didInvalidateWith error:Error) {Task{@MainActor in guard self.active,session===self.ni else{return};self.stop();self.report("UWB interrompido. Confira a permissão Interações por Perto e ative novamente.")}}
}
