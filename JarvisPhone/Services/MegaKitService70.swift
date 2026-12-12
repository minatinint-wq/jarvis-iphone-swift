import ARKit
import AVFoundation
import CoreLocation
import Observation
import SceneKit

struct MegaChoice70:Identifiable {
    let id=UUID().uuidString.replacingOccurrences(of:"-",with:"").lowercased()
    let title:String
    let run:@MainActor ()->Void
}

@MainActor @Observable final class MegaKitService70 {
    var title="Mega Kit"
    var status="14 poderes e 21 integrações. Selecione pelo catálogo ou por voz."
    var source="Local"
    var busy=false
    var configuration=false
    var changed=Date.distantPast
    var choices:[MegaChoice70]=[]
    var currentIntegration:Integration70?
    var currentPower:Power70?
    var group:String?
    var confirming=false
    var onMenu:(()->Void)?
    var onChange:(()->Void)?
    var speak:((String)->Void)?
    var geometry:((SCNNode,Bool)->Void)?
    var power:((Power70?)->Void)?
    var clearScene:(()->Void)?
    var cast:(()->Void)?
    var localGame:(()->Void)?
    var bodyEnabled=false
    var bodyPose:(([CGPoint?])->Void)?
    let location=LocationService()
    let peers=MegaPeers70()
    let audio=MegaAudio70.shared
    private(set) var generation=UUID()
    private var task:Task<Void,Never>?
    private var player:AVPlayer?
    private var head=MegaHead70()
    private var headIndex=0
    private var watchedAudio=false
    private var lastBody:Double=0
    private var bodyBusy=false
    func present(_ text:String,announce:Bool=false) {
        status=String(text.prefix(900));changed=Date();onChange?()
        if announce {speak?(String(text.prefix(350)))}
    }
    func stop() {
        generation=UUID();task?.cancel();task=nil;busy=false
        audio.stop();peers.stop();head.stop();player?.pause();player=nil;bodyEnabled=false
        currentPower=nil;power?(nil);choices=[];currentIntegration=nil
        present("Mão livre. Os gestos do computador continuam disponíveis.")
    }
    func suspend() {
        generation=UUID();task?.cancel();task=nil;busy=false
        audio.stop();peers.stop();head.stop();player?.pause();bodyEnabled=false
        power?(nil);currentPower=nil
    }
    @discardableResult func handle(_ text:String)->Bool {
        guard let command=MegaCommand70.parse(text) else{return false}
        switch command {
        case .choose(let id):choices.first{$0.id.lowercased()==id.lowercased()}?.run()
        case .confirm:if confirming {confirming=false;choices.first?.run()}
        case .cancel:if confirming {confirming=false;choices=[];present("Ação cancelada.")}
        case .stopRadio:player?.pause();present("Rádio pausada.")
        case .group(let value):group=value;choices=[];confirming=false;onMenu?();onChange?()
        case .catalog:
            group=nil;confirming=false;choices=[];currentIntegration=nil;title="Mega Kit";present("14 poderes + 21 integrações. Indicador parado por dois segundos escolhe; pinça arrasta.");onMenu?()
        case .configuration:configuration=true
        case .stop:stop()
        case .clear:stop();clearScene?();present("Efeitos e objetos do Mega Kit removidos.")
        case .cast:cast?()
        case .power(let value):select(value)
        case .item(let number,let argument):
            guard let e=MegaCommand70.entries.first(where:{$0.number==number}) else{return true}
            if let p=e.power {select(p)} else if let i=e.integration {open(i,argument:argument)}
        }
        return true
    }
    func select(_ value:Power70) {
        task?.cancel();generation=UUID();busy=false;currentPower=value;title=value.title;source="Efeito local";currentIntegration=nil;choices=[]
        power?(value);present(value.instructions);onChange?()
    }
    func open(_ item:Integration70,argument:String="") {
        task?.cancel();generation=UUID();let stamp=generation
        title=item.title;source=item.source;currentIntegration=item;choices=[];confirming=false;busy=true
        present("Preparando…")
        task=Task { [weak self] in
            guard let self else{return}
            do {
                try await self.perform(item,argument:argument)
                try Task.checkCancellation()
            } catch is CancellationError {} catch {
                guard self.generation==stamp else{return}
                self.present(error.localizedDescription)
            }
            guard self.generation==stamp else{return}
            self.busy=false;self.onChange?()
        }
    }
    func choose(_ title:String,_ run:@escaping @MainActor ()->Void) {choices.append(.init(title:title,run:run));onChange?()}
    func work(_ operation:@escaping @MainActor () async throws ->Void) {
        task?.cancel();generation=UUID();let epoch=generation;busy=true
        task=Task{[weak self] in
            do {try await operation()} catch is CancellationError {} catch {if self?.generation==epoch {self?.present(error.localizedDescription)}}
            if self?.generation==epoch {self?.busy=false;self?.onChange?()}
        }
    }
    func perform(_ item:Integration70,argument:String) async throws {
        switch item {
        case .music:
            audio.onResult={ [weak self] message in self?.present(message,announce:true) }
            audio.recognize(custom:false);present("Ouvindo pelo microfone que o Jarvis já utiliza. O catálogo Apple requer ShazamKit habilitado na assinatura.")
        case .audioCues:
            audio.onResult={ [weak self] message in self?.present(message,announce:true) }
            audio.onCue={ [weak self] in self?.cast?() }
            present("Cadastre dez segundos de um trecho identificável ou ouça os trechos já salvos. A comparação usa um catálogo local.")
            choose("Cadastrar trecho de dez segundos"){[weak self] in self?.audio.record()}
            choose("Reconhecer trechos salvos"){[weak self] in self?.audio.recognize(custom:true)}
            choose("Apagar catálogo de sons"){[weak self] in self?.audio.erase()}
        case .museum:try await museum(argument)
        case .panoramas:try await panoramas(argument)
        case .games:localGame?();present("Alvos físicos locais. Se o piso não estiver confirmado, a montagem aguarda uma superfície. Repulsor derruba; telecinese segura.")
        case .molecules:try await molecule(argument.isEmpty ? "caffeine":argument)
        case .terrain:try await terrain()
        case .streets:try await streets()
        case .nature:try await nature()
        case .body:
            bodyEnabled.toggle();present(bodyEnabled ? "Avatar corporal ativo. Enquadre outra pessoa de corpo inteiro; leitura local limitada a uma análise por segundo.":"Avatar corporal desligado.")
        case .nearby:
            peers.onUpdate={ [weak self] text in self?.present(text) }
            peers.start();present(peers.status)
        case .headphones:
            head.onMove={ [weak self] move in self?.headMove(move) }
            head.start();present(head.status)
        case .books:try await books(argument.isEmpty ? "Machado de Assis":argument)
        case .chargers:try await chargers()
        case .marine:try await marine()
        case .radar:try await radar()
        case .radio:try await radio(argument.isEmpty ? "jazz":argument)
        case .wled:try await wled()
        case .home:try await home()
        case .series:try await series(argument.isEmpty ? "The Expanse":argument)
        case .solar:try await solar()
        }
    }
    private func headMove(_ move:String) {
        if move=="next" {headIndex=(headIndex+1)%max(1,choices.count);present(choices.isEmpty ? "Abra um resultado ou o catálogo para navegar.":"Selecionado: "+choices[headIndex].title)}
        else if move=="previous" {headIndex=(headIndex+max(1,choices.count)-1)%max(1,choices.count);present(choices.isEmpty ? "Nenhuma opção aberta.":"Selecionado: "+choices[headIndex].title)}
        else if !choices.isEmpty {choices[min(headIndex,choices.count-1)].run()}
    }
    func frame(_ frame:ARFrame,allowed:Bool,orientation:CGImagePropertyOrientation) {
        guard bodyEnabled,allowed,!bodyBusy,frame.timestamp-lastBody>1 else{return}
        lastBody=frame.timestamp;bodyBusy=true
        let image=frame.capturedImage,epoch=generation
        Task {
            let points=await MegaBody70.detect(image,orientation:orientation)
            bodyBusy=false
            guard bodyEnabled,generation==epoch else{return}
            if let points {bodyPose?(points)}
        }
    }
    func scene(_ node:SCNNode,movable:Bool=true) {geometry?(node,movable)}
    func startRadio(_ url:URL,name:String) {
        guard url.scheme=="https",url.user==nil,url.password==nil else{present("Esta rádio não oferece um stream HTTPS compatível.");return}
        player?.pause();player=AVPlayer(url:url);player?.volume=0.4;player?.play()
        present("Rádio: "+name+". Transmissão online; usa dados móveis.")
        choices=[];choose("Parar rádio"){[weak self] in self?.player?.pause();self?.present("Rádio pausada.")}
    }
    func coordinate() async throws->CLLocationCoordinate2D {
        let p=try await location.currentCoordinate()
        // API discovery needs neighbourhood accuracy, not a person's exact spot.
        return CLLocationCoordinate2D(latitude:(p.latitude*1000).rounded()/1000,longitude:(p.longitude*1000).rounded()/1000)
    }
    func json(_ base:String,_ query:[String:String]=[:],ttl:TimeInterval=3600,headers:[String:String]=[:],body:[String:Any]?=nil) async throws->Any {
        try await MegaNetwork70.shared.json(base,query,ttl:ttl,headers:headers,body:body)
    }
}
