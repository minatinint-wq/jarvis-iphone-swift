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
    private var lastPreview = -1
    private var lastTurn = -1

    mutating func instruction(leg: Int, remaining: Double, turnRadius: Double,
                              next: String?) -> String? {
        guard let next, remaining.isFinite, remaining >= 0 else { return nil }
        let action = Self.spokenAction(next)
        if remaining <= turnRadius {
            guard lastTurn != leg else { return nil }
            lastTurn = leg
            lastPreview = leg
            return action + "."
        }
        guard remaining <= 105, lastPreview != leg else { return nil }
        lastPreview = leg
        let meters = max(10, Int((remaining / 10).rounded()) * 10)
        return "Em \(meters) metros, " + action.prefix(1).lowercased() + action.dropFirst() + "."
    }

    private static func spokenAction(_ instruction: String) -> String {
        let trimmed = instruction.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        let key = trimmed.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "pt_BR")).lowercased()
        for (prefix, spoken) in [
            ("vire a esquerda", "Vire à esquerda"), ("vire a direita", "Vire à direita"),
            ("vire para a esquerda", "Vire à esquerda"), ("vire para a direita", "Vire à direita"),
            ("turn left", "Vire à esquerda"), ("turn right", "Vire à direita"),
            ("continue straight", "Siga em frente"), ("siga em frente", "Siga em frente")
        ] where key == prefix || key.hasPrefix(prefix + " ") {
            return spoken
        }
        return trimmed.isEmpty ? "Siga pelo caminho indicado" : trimmed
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
    private var lastFix=Date.distantPast
    var active:Bool { !query.isEmpty }

    override init() {
        super.init()
        manager.delegate=self;manager.desiredAccuracy=kCLLocationAccuracyBest
        manager.activityType = .fitness;manager.distanceFilter=2
    }
    func begin(_ name:String) {
        end();query=name;title=name;message="Localizando ponto de partida…";resume()
    }
    func end() {
        pause();query="";title="";message="";destination=nil;legs=[];index=0
        nextAttempt = .distantPast;offRouteSince=nil;announcedReroute=false;narration=WalkingVoiceGuidance()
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
        default:message="Permita a localização para iniciar a rota."
        }
    }
    nonisolated func locationManagerDidChangeAuthorization(_ manager:CLLocationManager) {
        Task { @MainActor [weak self] in
            guard let self,self.running else { return }
            if [.authorizedAlways,.authorizedWhenInUse].contains(self.manager.authorizationStatus) { self.manager.startUpdatingLocation() }
            else if self.manager.authorizationStatus != .notDetermined { self.arrow=nil;self.message="Localização desativada para a rota." }
        }
    }
    nonisolated func locationManager(_ manager:CLLocationManager,didUpdateLocations locations:[CLLocation]) {
        guard let fix=locations.last else { return }
        Task { @MainActor [weak self] in self?.update(fix) }
    }
    nonisolated func locationManager(_ manager:CLLocationManager,didFailWithError error:Error) {
        Task { @MainActor [weak self] in
            guard let self,self.running else { return }
            self.bearing=nil;self.arrow=nil;self.message="Aguardando sinal de GPS"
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
        offRouteSince=nil;announcedReroute=false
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
                    guard let first=response.mapItems.first else { message="Destino não encontrado. Diga o nome e o bairro.";return }
                    item=first;destination=first;title=first.name ?? query
                }
                let request=MKDirections.Request()
                request.source=MKMapItem(placemark:MKPlacemark(coordinate:fix.coordinate))
                request.destination=item;request.transportType = .walking
                let directions=MKDirections(request:request);engine=directions
                let response=try await directions.calculate()
                guard session==ticket,!Task.isCancelled else { return }
                guard let route=response.routes.first else { message="Não encontrei um caminho a pé.";return }
                let parts=route.steps.compactMap(WalkingLeg.init)
                guard !parts.isEmpty else { message="O mapa não retornou trechos a pé.";return }
                legs=parts;index=0;offRouteSince=nil;narration=WalkingVoiceGuidance()
                if !rerouting { voiceCue=WalkingVoiceCue(text:"Rota iniciada.") }
                update(manager.location ?? fix)
            } catch {
                guard session==ticket,!Task.isCancelled else { return }
                bearing=nil;arrow=nil;message="Rota indisponível. Confira a conexão ou diga outro destino."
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
