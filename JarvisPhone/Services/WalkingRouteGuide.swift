import CoreLocation
import MapKit
import SwiftUI

struct WalkingLeg {
    let instruction:String
    let points:[MKMapPoint]
    init(instruction:String, points:[MKMapPoint]) { self.instruction=instruction;self.points=points }
    init?(_ step:MKRoute.Step) {
        let line=step.polyline
        guard line.pointCount>=2,step.distance>1 else { return nil }
        points=Array(UnsafeBufferPointer(start:line.points(),count:line.pointCount))
        instruction=step.instructions.isEmpty ? "Siga pelo caminho" : step.instructions
    }

    // Match this GPS fix to a segment of the walking path. The arrow aims a
    // short distance along that path, including around curved streets.
    func guidance(from point:MKMapPoint)->(distance:Double,remaining:Double,target:MKMapPoint)? {
        guard points.count>1 else { return nil }
        var best=Double.infinity,nearest=0,fraction=0.0
        for i in 0..<(points.count-1) {
            let a=points[i],b=points[i+1],dx=b.x-a.x,dy=b.y-a.y
            let t=min(1,max(0,((point.x-a.x)*dx+(point.y-a.y)*dy)/max(0.00001,dx*dx+dy*dy)))
            let distance=point.distance(to:MKMapPoint(x:a.x+t*dx,y:a.y+t*dy))
            if distance<best { best=distance;nearest=i;fraction=t }
        }
        var remaining=0.0,lookAhead=25.0,target=points.last!
        for i in nearest..<(points.count-1) {
            let a=points[i],b=points[i+1],start=i==nearest ? fraction:0
            let length=a.distance(to:b),left=length*(1-start)
            remaining+=left
            if lookAhead>=0,lookAhead<=left,length>0 {
                let f=start+lookAhead/length
                target=MKMapPoint(x:a.x+f*(b.x-a.x),y:a.y+f*(b.y-a.y));lookAhead = -1
            } else if lookAhead>=0 { lookAhead-=left }
        }
        return (best,remaining,target)
    }
}

struct WalkingVoiceCue: Identifiable {
    let id = UUID()
    let text: String
    let createdAt = Date()
}

struct WalkingVoiceGuidance {
    private var lastLongPreview = -1
    private var lastPreview = -1
    private var lastTurn = -1
    private var nextQuip = 0
    private var quipAfter = -Double.infinity
    private var lastQuipLeg = -1
    static let quips = ["Antes que você invente um atalho.",
                        "Seu senso de direção está oficialmente de folga.",
                        "O passeio pelo bairro errado fica para outro dia."]

    mutating func replaceItinerary() {
        lastLongPreview = -1; lastPreview = -1; lastTurn = -1; lastQuipLeg = -1
    }

    mutating func instruction(leg: Int, remaining: Double, turnRadius: Double,
                              next: String?, time: Double = ProcessInfo.processInfo.systemUptime) -> String? {
        guard let next, remaining.isFinite, remaining >= 0 else { return nil }
        let action = Self.spokenAction(next)
        guard lastTurn != leg else { return nil }
        if remaining <= turnRadius {
            lastTurn = leg
            lastPreview = leg
            return action + "."
        }
        let meters: Int
        if (290...310).contains(remaining), lastLongPreview != leg, lastPreview != leg {
            lastLongPreview = leg
            meters = 300
        } else if remaining <= 105, lastPreview != leg {
            lastPreview = leg
            meters = max(10, Int((remaining / 10).rounded()) * 10)
        } else { return nil }
        let prompt = "Em \(meters) metros, " + action.prefix(1).lowercased() + action.dropFirst() + "."
        guard (meters == 100 || meters == 300), lastQuipLeg != leg, time >= quipAfter,
              ["Vire à esquerda","Vire à direita","Siga em frente"].contains(action) else { return prompt }
        let comment = Self.quips[nextQuip]
        nextQuip = (nextQuip+1) % Self.quips.count
        lastQuipLeg = leg; quipAfter = time+180
        return prompt+" "+comment
    }

    private static func spokenAction(_ instruction: String) -> String {
        let trimmed = instruction.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        let key = trimmed.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "pt_BR")).lowercased()
        if key.contains("rotatoria") || key.contains("roundabout") {
            for (index, ordinal) in ["primeira","segunda","terceira","quarta"].enumerated() {
                if key.contains(ordinal+" saida") || key.contains(["first exit","second exit","third exit","fourth exit"][index]) ||
                    key.contains(["1st exit","2nd exit","3rd exit","4th exit"][index]) ||
                    key.contains("\(index+1)ª saida") { return "Pegue a "+ordinal+" saída da rotatória" }
            }
            if key.hasPrefix("saia") || key.hasPrefix("exit") { return "Saia da rotatória" }
            if key.hasPrefix("entre") || key.hasPrefix("enter") { return "Entre na rotatória" }
        }
        for (prefix, spoken) in [
            ("mantenha-se a esquerda","Mantenha-se à esquerda"), ("keep left","Mantenha-se à esquerda"),
            ("mantenha-se a direita","Mantenha-se à direita"), ("keep right","Mantenha-se à direita"),
            ("vire ligeiramente a esquerda","Faça uma curva suave à esquerda"), ("turn slightly left","Faça uma curva suave à esquerda"), ("slight left","Faça uma curva suave à esquerda"),
            ("vire ligeiramente a direita","Faça uma curva suave à direita"), ("turn slightly right","Faça uma curva suave à direita"), ("slight right","Faça uma curva suave à direita"),
            ("turn sharp left","Faça uma curva fechada à esquerda"), ("turn sharply left","Faça uma curva fechada à esquerda"),
            ("turn sharp right","Faça uma curva fechada à direita"), ("turn sharply right","Faça uma curva fechada à direita"),
            ("faca o retorno","Faça o retorno"), ("make a u-turn","Faça o retorno"),
            ("atravesse","Atravesse a via"), ("cross the street","Atravesse a via"), ("cross the road","Atravesse a via"),
            ("suba as escadas","Suba as escadas"), ("desca as escadas","Desça as escadas"),
            ("take the stairs","Pegue as escadas"), ("pegue as escadas","Pegue as escadas"),
            ("siga pela passarela","Siga pela passarela"), ("siga pelo tunel","Siga pelo túnel"),
            ("vire a esquerda", "Vire à esquerda"), ("vire a direita", "Vire à direita"),
            ("vire para a esquerda", "Vire à esquerda"), ("vire para a direita", "Vire à direita"),
            ("turn left", "Vire à esquerda"), ("turn right", "Vire à direita"),
            ("continue straight", "Siga em frente"), ("siga em frente", "Siga em frente")
        ] where key == prefix || key.hasPrefix(prefix + " ") {
            return spoken
        }
        return "Confira a próxima instrução no visor"
    }
}

@MainActor final class WalkingRouteGuide:NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var title=""
    @Published private(set) var message=""
    @Published private(set) var arrow:Double?
    @Published private(set) var voiceCue: WalkingVoiceCue?
    private var narration = WalkingVoiceGuidance()
    private let manager=CLLocationManager()
    private var query="",destination:MKMapItem?,legs:[WalkingLeg]=[],index=0
    private var task:Task<Void,Never>?, search:MKLocalSearch?,engine:MKDirections?
    private var session=UUID(),running=false,heading:Double?,bearing:Double?
    private var nextAttempt=Date.distantPast
    private var offRouteSince:Date?
    private var announcedReroute=false
    private var lastReportedIssue: String?
    private var lastFix=Date.distantPast
    var active:Bool { !query.isEmpty }

    override init() {
        super.init()
        manager.delegate=self;manager.desiredAccuracy=kCLLocationAccuracyBest
        manager.activityType = .fitness;manager.distanceFilter=2
    }
    func begin(_ name:String) {
        end();query=name;title=name;message="Localizando ponto de partida…"
        voiceCue=WalkingVoiceCue(text:"Buscando o caminho a pé.");resume()
    }
    func begin(_ name:String,coordinate:CLLocationCoordinate2D) {
        guard CLLocationCoordinate2DIsValid(coordinate) else {return}
        end();query=name;title=name
        let item=MKMapItem(placemark:MKPlacemark(coordinate:coordinate));item.name=name;destination=item
        message="Localizando ponto de partida…";voiceCue=WalkingVoiceCue(text:"Buscando o caminho a pé.");resume()
    }
    func end(announce: Bool = false) {
        pause();query="";title="";message="";destination=nil;legs=[];index=0
        nextAttempt = .distantPast;offRouteSince=nil;announcedReroute=false;lastReportedIssue=nil;narration=WalkingVoiceGuidance()
        if announce { voiceCue=WalkingVoiceCue(text:"Rota encerrada.") }
    }
    func pause() {
        session=UUID();running=false;manager.stopUpdatingLocation()
        search?.cancel();engine?.cancel();task?.cancel();search=nil;engine=nil;task=nil
        heading=nil;bearing=nil;arrow=nil;voiceCue=nil
    }
    func finishVoiceCue(_ id: UUID) {
        if voiceCue?.id == id { voiceCue=nil }
    }
    func resume() {
        guard active,!running else { return }
        running=true
        switch manager.authorizationStatus {
        case .notDetermined:manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse,.authorizedAlways:manager.startUpdatingLocation()
        default:report("Permita a localização para iniciar a rota.")
        }
    }
    private func report(_ text:String) {
        if lastReportedIssue != text { voiceCue=WalkingVoiceCue(text:text);lastReportedIssue=text }
        message=text
    }
    nonisolated func locationManagerDidChangeAuthorization(_ manager:CLLocationManager) {
        Task { @MainActor [weak self] in
            guard let self,self.running else { return }
            if [.authorizedAlways,.authorizedWhenInUse].contains(self.manager.authorizationStatus) { self.manager.startUpdatingLocation() }
            else if self.manager.authorizationStatus != .notDetermined { self.arrow=nil;self.bearing=nil;self.report("Permita a localização para iniciar a rota.") }
        }
    }
    nonisolated func locationManager(_ manager:CLLocationManager,didUpdateLocations locations:[CLLocation]) {
        guard let fix=locations.last else { return }
        Task { @MainActor [weak self] in self?.update(fix) }
    }
    nonisolated func locationManager(_ manager:CLLocationManager,didFailWithError error:Error) {
        Task { @MainActor [weak self] in
            guard let self,self.running else { return }
            self.bearing=nil;self.arrow=nil;self.report("Aguardando sinal de GPS.")
        }
    }
    func setHeading(_ value:Double?) {
        heading=value
        if bearing != nil,Date().timeIntervalSince(lastFix)>18 {
            bearing=nil;message="Aguardando atualização do GPS"
        }
        let next=value.flatMap { h in bearing.map { ($0-h).remainder(dividingBy:360).rounded() } }
        if next != arrow { arrow=next }
    }
    private func update(_ fix:CLLocation) {
        guard active,running else { return }
        guard (0...40).contains(fix.horizontalAccuracy),abs(fix.timestamp.timeIntervalSinceNow)<15 else {
            bearing=nil;arrow=nil;message="Aguardando GPS preciso";return
        }
        if legs.isEmpty { calculate(from:fix);return }
        lastFix=fix.timestamp
        let point=MKMapPoint(fix.coordinate)
        guard var info=legs[index].guidance(from:point) else { return }
        // A pedestrian can already be past the corner when the next fix arrives.
        var alreadyAdvanced=false
        if index+1<legs.count,info.remaining<20,let next=legs[index+1].guidance(from:point),
           next.distance<12,info.distance>next.distance+6 {
            index+=1;info=next;voiceCue=nil;alreadyAdvanced=true
        }
        if info.distance>max(32,fix.horizontalAccuracy*1.5) {
            bearing=nil;arrow=nil;message="Fora do caminho · conferindo a rota"
            if offRouteSince==nil { offRouteSince=Date();voiceCue=nil }
            if let start=offRouteSince,Date().timeIntervalSince(start)>5 { calculate(from:fix) }
            return
        }
        offRouteSince=nil;announcedReroute=false;lastReportedIssue=nil
        let threshold=max(6,min(14,fix.horizontalAccuracy))
        if !alreadyAdvanced,info.distance<=threshold,fix.horizontalAccuracy<=20,
           let text=narration.instruction(leg:index,remaining:info.remaining,turnRadius:threshold,
                                         next:index+1<legs.count ? legs[index+1].instruction:nil) {
            voiceCue=WalkingVoiceCue(text:text)
        }
        if info.remaining<=threshold,info.distance<=threshold {
            if index==legs.count-1 {
                let reached=title;end();title=reached;message="Você chegou ao destino."
                voiceCue=WalkingVoiceCue(text:message);return
            }
            index+=1
            guard let next=legs[index].guidance(from:point) else { return };info=next
        }
        let lat=fix.coordinate.latitude*Double.pi/180,target=info.target.coordinate
        let north=(target.latitude-fix.coordinate.latitude),east=(target.longitude-fix.coordinate.longitude)*cos(lat)
        bearing=atan2(east,north)*180 / .pi;setHeading(heading)
        let turn=index+1<legs.count ? legs[index+1].instruction : "Chegada ao destino"
        let meters=Int(info.remaining.rounded())
        message="\(meters) m · \(turn)"
    }
    private func calculate(from fix:CLLocation) {
        guard task==nil,Date()>=nextAttempt else { return }
        nextAttempt=Date().addingTimeInterval(20);let ticket=session
        let rerouting = !legs.isEmpty
        if rerouting, !announcedReroute {
            announcedReroute=true
            voiceCue=WalkingVoiceCue(text:"Recalculando a rota.")
        }
        message=legs.isEmpty ? "Procurando rota a pé…":"Recalculando rota a pé…"
        task=Task { [weak self] in
            guard let self else { return }
            defer { if session==ticket { task=nil;engine=nil;search=nil } }
            do {
                let item:MKMapItem
                if let destination { item=destination }
                else {
                    let request=MKLocalSearch.Request()
                    request.naturalLanguageQuery=query
                    request.region=MKCoordinateRegion(center:fix.coordinate,latitudinalMeters:12_000,longitudinalMeters:12_000)
                    let lookup=MKLocalSearch(request:request);search=lookup
                    let response=try await lookup.start()
                    guard session==ticket,!Task.isCancelled else { return }
                    guard let first=response.mapItems.first else { report("Destino não encontrado. Diga o nome e o bairro.");return }
                    item=first;destination=first;title=first.name ?? query
                }
                let request=MKDirections.Request()
                request.source=MKMapItem(placemark:MKPlacemark(coordinate:fix.coordinate))
                request.destination=item;request.transportType = .walking
                let directions=MKDirections(request:request);engine=directions
                let response=try await directions.calculate()
                guard session==ticket,!Task.isCancelled else { return }
                guard let route=response.routes.first else { report("Não encontrei um caminho a pé.");return }
                let parts=route.steps.compactMap(WalkingLeg.init)
                guard !parts.isEmpty else { report("Não encontrei um caminho a pé.");return }
                legs=parts;index=0;offRouteSince=nil;narration.replaceItinerary()
                if !rerouting { voiceCue=WalkingVoiceCue(text:"Rota iniciada.") }
                update(manager.location ?? fix)
            } catch {
                guard session==ticket,!Task.isCancelled else { return }
                bearing=nil;arrow=nil
                if let error=error as? MKError,error.code == .directionsNotFound { report("Não encontrei um caminho a pé.") }
                else if let error=error as? MKError,error.code == .placemarkNotFound { report("Destino não encontrado. Diga o nome e o bairro.") }
                else { report("Confira a conexão para calcular a rota.") }
            }
        }
    }
}

struct WalkingRouteHUD:View {
    @ObservedObject var route:WalkingRouteGuide
    var body:some View {
        if !route.title.isEmpty {
            HStack(spacing:7) {
                if let angle=route.arrow {
                    Image(systemName:"arrow.up.circle.fill").font(.title2).rotationEffect(.degrees(angle)).foregroundStyle(.mint)
                } else { Image(systemName:"figure.walk").foregroundStyle(.mint) }
                VStack(alignment:.leading,spacing:2) {
                    Text(route.title).font(.caption.bold()).lineLimit(1)
                    Text(route.message).font(.caption2).lineLimit(2)
                }
            }.padding(7).background(.black.opacity(0.8),in:RoundedRectangle(cornerRadius:9))
                .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.bottomLeading)
                .padding(.leading,10).padding(.bottom,48).allowsHitTesting(false)
        }
    }
}
