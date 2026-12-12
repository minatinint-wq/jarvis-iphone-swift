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
    var conjuring71=false
    private(set) var jutsuHUD71=JutsuHUD71()
    private(set) var jutsuHUD73=JutsuHUD73()
    func ritualHUD73(_ state:JutsuHUD73) {
        guard conjuring71,state != jutsuHUD73 else{return};jutsuHUD73=state
    }
    var conjuration71:((Bool)->Void)?
    var jutsuGuide71:((Power70)->Void)?
    var group:String?
    var confirming=false
    var confirmationDeadline=Date.distantPast
    var onMenu:(()->Void)?
    var closeMenu:(()->Void)?
    var onChange:(()->Void)?
    var speak:((String)->Void)?
    var geometry:((SCNNode,Bool)->Void)?
    var power:((Power70?)->Void)?
    var clearScene:(()->Void)?
    var cast:(()->Void)?
    var localGame:(()->Void)?
    var bodyEnabled=false
    var bookArmed=false
    private var seenISBN:String?
    private var seenISBNAt=Date.distantPast
    var bodyPose:(([CGPoint?])->Void)?
    var route:((String,CLLocationCoordinate2D)->Void)?
    let location=LocationService()
    let peers=MegaPeers70()
    let audio=MegaAudio70.shared
    private(set) var generation=UUID()
    private var task:Task<Void,Never>?
    private var player:AVPlayer?
    private var radioObservation:NSKeyValueObservation?
    private var head=MegaHead70()
    private var headIndex=0
    private var watchedAudio=false
    private var lastBody:Double=0
    private var bodyBusy=false
    func present(_ text:String,announce:Bool=false) {
        guard !Task.isCancelled else{return}
        status=String(text.prefix(900));changed=Date();onChange?()
        if announce {speak?(String(text.prefix(350)))}
    }
    func stop() {
        jutsuHUD73=JutsuHUD73()
        jutsuHUD71=JutsuHUD71()
        generation=UUID();task?.cancel();task=nil;busy=false
        audio.stop();peers.stop();head.stop();player?.pause();player=nil;radioObservation=nil;bodyEnabled=false
        conjuring71=false;conjuration71?(false);currentPower=nil;power?(nil);choices=[];currentIntegration=nil;bookArmed=false;confirming=false
        present("Mão livre. Os gestos do computador continuam disponíveis.")
    }
    func suspend() {
        jutsuHUD73=JutsuHUD73()
        jutsuHUD71=JutsuHUD71()
        generation=UUID();task?.cancel();task=nil;busy=false
        audio.stop();peers.stop();head.stop();player?.pause();player=nil;radioObservation=nil;bodyEnabled=false;bookArmed=false
        conjuring71=false;conjuration71?(false);power?(nil);currentPower=nil
    }
    @discardableResult func handle(_ text:String)->Bool {
        let normalized=PhoneIntentPhrases.normalized(text)
        if normalized.hasPrefix("jutsu selo "),let seal=JutsuSeal73(rawValue:String(normalized.dropFirst(11))) {present(seal.title+": "+seal.instructions);return true}
        if let workspace=SpatialWorkspace72.parse(text) {
            if workspace == .jutsu {beginConjurations71()}
            else {stop();group=nil;title="Modo normal";present("Modo normal. Interfaces e módulos disponíveis.",announce:true)}
            return true
        }
        guard let command=MegaCommand70.parse(text) else{return false}
        switch command {
        case .conjurations:beginConjurations71()
        case .jutsuGuide(let power):beginConjurations71();jutsuGuide71?(power);present(power.title+" · "+JutsuRecipe73.recipe(power).sequence+". Depois abra uma palma.")
        case .sealGuide(let seal):present(seal.title+": "+seal.instructions)
        case .choose(let id):choices.first{$0.id.lowercased()==id.lowercased()}?.run()
        case .confirm:
            if confirming && Date()<confirmationDeadline {confirming=false;choices.first?.run()}
            else if confirming {confirming=false;choices=[];present("Confirmação vencida. Escolha a ação novamente.")}
        case .cancel:if confirming {confirming=false;choices=[];present("Ação cancelada.")}
        case .stopRadio:player?.pause();player=nil;radioObservation=nil;present("Rádio pausada.")
        case .group(let value):task?.cancel();generation=UUID();busy=false;group=value;choices=[];confirming=false;onMenu?();onChange?()
        case .catalog:
            task?.cancel();generation=UUID();busy=false;group=nil;confirming=false;choices=[];currentIntegration=nil;title="Mega Kit";present("14 poderes + 21 integrações. Indicador parado por dois segundos escolhe; pinça arrasta.");onMenu?()
        case .configuration:task?.cancel();generation=UUID();busy=false;confirming=false;choices=[];head.stop();audio.stop();jutsuHUD71=JutsuHUD71();conjuring71=false;conjuration71?(false);power?(nil);currentPower=nil;configuration=true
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
        jutsuHUD71=JutsuHUD71()
        conjuring71=false;conjuration71?(false)
        task?.cancel();generation=UUID();busy=false;currentPower=value;title=value.title;source="Efeito local";currentIntegration=nil;choices=[];bookArmed=false
        power?(value);present(value.title+". "+value.instructions,announce:true);onChange?()
    }
    func beginConjurations71() {
        jutsuHUD73=JutsuHUD73()
        let announce = !conjuring71
        audio.stop();peers.stop();head.stop();player?.pause();player=nil;radioObservation=nil;bodyEnabled=false;bookArmed=false
        jutsuHUD71=JutsuHUD71()
        task?.cancel();generation=UUID();busy=false;choices=[];confirming=false;currentPower=nil;currentIntegration=nil;conjuring71=true
        title="Modo Jutsu";source="Selos locais · duas mãos";power?(nil);conjuration71?(true);closeMenu?()
        present("Modo Jutsu. Faça três selos com as mãos encaixadas e abra uma palma para conjurar.",announce:announce)
    }
    func ritualState71(_ power:Power70?,message:String,enabled:Bool) {
        let changedMode=conjuring71 != enabled
        if changedMode {conjuration71?(enabled)}
        if !enabled {jutsuHUD71=JutsuHUD71()}
        currentPower=power;conjuring71=enabled;title=power.map{JutsuRecipe71.recipe($0).title} ?? "Modo Jutsu";source="Selos locais · duas mãos";present(message,announce:changedMode && !enabled)
    }
    func ritualHUD71(_ state:JutsuHUD71) {
        guard conjuring71,state != jutsuHUD71 else{return}
        jutsuHUD71=state
    }
    func open(_ item:Integration70,argument:String="") {
        if conjuring71 {conjuring71=false;conjuration71?(false);power?(nil);currentPower=nil;jutsuHUD71=JutsuHUD71()}
        task?.cancel();generation=UUID();let stamp=generation
        title=item.title;source=item.source;currentIntegration=item;choices=[];confirming=false;busy=true;bookArmed=false
        present("Preparando…");onMenu?()
        task=Task { [weak self] in
            guard let self else{return}
            do {
                try await self.perform(item,argument:argument)
                try Task.checkCancellation()
                if self.choices.isEmpty {self.closeMenu?()}
                if item != .music && item != .audioCues {self.speak?(String(self.status.prefix(170)))}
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
            if argument.hasPrefix("gravar") {audio.record();return}
            if argument.hasPrefix("ouvir") {audio.recognize(custom:true);return}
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
            bodyEnabled.toggle();present(bodyEnabled ? "Avatar corporal ativo. Enquadre outra pessoa de corpo inteiro; pose local limitada a uma análise a cada dois segundos.":"Avatar corporal desligado.")
        case .nearby:
            peers.onUpdate={ [weak self] text in self?.present(text) }
            peers.start();present(peers.status)
        case .headphones:
            head.onMove={ [weak self] move in self?.headMove(move) }
            head.start();present(head.status)
        case .books:
            if argument=="biblioteca local" {savedBooks()}
            else if !argument.isEmpty {try await books(argument)}
            else if let isbn=seenISBN,Date().timeIntervalSince(seenISBNAt)<6 {try await books(isbn)}
            else {
                bookArmed=true;present("Aponte para o ISBN/código de barras do livro. Ou diga buscar livro seguido do título.")
                choose("Minha biblioteca local"){[weak self] in self?.savedBooks()}
            }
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
        guard bodyEnabled,allowed,!bodyBusy,frame.timestamp-lastBody>2 else{return}
        lastBody=frame.timestamp;bodyBusy=true
        let image=frame.capturedImage,epoch=generation
        Task {
            let points=await MegaBody70.detect(image,orientation:orientation)
            bodyBusy=false
            guard bodyEnabled,generation==epoch else{return}
            if let points {bodyPose?(points)}
        }
    }
    func scene(_ node:SCNNode,movable:Bool=true) {if !Task.isCancelled {geometry?(node,movable)}}
    func observeCode(_ code:String?) {
        guard let code,code.count==13,code.hasPrefix("978") || code.hasPrefix("979") else{return}
        seenISBN=code;seenISBNAt=Date()
        if bookArmed {bookArmed=false;open(.books,argument:code)}
    }
    func startRadio(_ url:URL,name:String) {
        guard url.scheme=="https",url.user==nil,url.password==nil else{present("Esta rádio não oferece um stream HTTPS compatível.");return}
        player?.pause();radioObservation=nil
        let item=AVPlayerItem(url:url);player=AVPlayer(playerItem:item);player?.volume=0.4
        present("Conectando à rádio "+name+". Transmissão online; usa dados móveis.")
        radioObservation=item.observe(\.status,options:[.initial,.new]){[weak self] item,_ in Task{@MainActor in
            guard let self,self.player?.currentItem===item else{return}
            if item.status == .readyToPlay {self.player?.play();self.present("Rádio pronta: "+name+". Streaming online.")}
            else if item.status == .failed {self.present("A estação não conseguiu iniciar a reprodução. Escolha outra rádio.")}
        }}
        choices=[];choose("Parar rádio"){[weak self] in _=self?.handle("parar rádio")}
    }
    func coordinate() async throws->CLLocationCoordinate2D {
        let p=try await location.currentCoordinate()
        // API discovery needs neighbourhood accuracy, not a person's exact spot.
        return CLLocationCoordinate2D(latitude:(p.latitude*1000).rounded()/1000,longitude:(p.longitude*1000).rounded()/1000)
    }
    func json(_ base:String,_ query:[String:String]=[:],ttl:TimeInterval=3600,headers:[String:String]=[:],body:[String:Any]?=nil) async throws->Any {
        let value=try await MegaNetwork70.shared.json(base,query,ttl:ttl,headers:headers,body:body)
        try Task.checkCancellation();return value
    }
}
