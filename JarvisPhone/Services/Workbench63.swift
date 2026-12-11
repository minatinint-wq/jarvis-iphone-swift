import ARKit
import SwiftUI

enum WorkbenchAction: Equatable {
    case pinHelp, pin(String), registerPin(String), confirmPin, storeLight, storeCoffee, showCoffee, heatCoffee, fitHelp, furniture(Int,Int,Int), rotate, close

    static func parse(_ text: String) -> Self? {
        let s = PhoneIntentPhrases.normalized(text)
        switch s {
        case "confirma o pino", "confirme o pino", "confirmar pino": return .confirmPin
        case "onde liga esse fio", "onde ligo esse fio", "mostrar pinagem": return .pinHelp
        case "marca a luminaria", "marcar a luminaria", "marque a luminaria", "marca a lampada": return .storeLight
        case "marque a cafeteira", "marcar cafeteira", "marca a cafeteira", "registre a cafeteira": return .storeCoffee
        case "mostrar controle da cafeteira", "abrir controle da cafeteira": return .showCoffee
        case "esquenta um cafe", "esquente um cafe", "esquentar um cafe": return .heatCoffee
        case "isso cabe la em casa", "isso cabe no quarto", "isso cabe em casa": return .fitHelp
        case "gira o movel", "girar movel", "gira a estante": return .rotate
        case "fechar bancada", "ocultar controle da cafeteira", "fechar miniatura", "fechar pinagem": return .close
        default: break
        }
        let pinNames = ["3v3":"3V3","3 v 3":"3V3","tres v tres":"3V3","gnd":"GND","terra":"GND","5v":"5V","5 volts":"5V","cinco volts":"5V"]
        for (spoken,pin) in pinNames {
            if ["mostra o ", "me mostra o ", "mostre o ", "onde fica o ", "localizar o "].contains(where: { s == $0 + spoken }) { return .pin(pin) }
            if ["cadastra o pino ", "cadastrar pino ", "cadastra pino ", "cadastre o pino "].contains(where: { s == $0 + spoken }) { return .registerPin(pin) }
        }
        let dimensionsPattern = #"^(?:simular|simula|testa) (?:um |uma |a |o )?(?:movel|estante) (\d{1,3}) (?:por|x) (\d{1,3}) (?:por|x) (\d{1,3})(?: cm| centimetros)?$"#
        guard text.range(of:#"[-−]\s*\d|\d[.,]\d"#,options:.regularExpression)==nil,
              s.range(of: dimensionsPattern, options:.regularExpression) != nil else { return nil }
        let d = s.split(separator:" ").compactMap { Int($0) }
        guard d.count == 3, d.allSatisfy({ (1...600).contains($0) }) else { return nil }
        return .furniture(d[0],d[1],d[2])
    }
}

/// Local overlay for room dimensions, silkscreen and an explicitly marked smart appliance.
@MainActor final class Workbench63: ObservableObject {
    struct Room {
        let width, depth, height: Double
        let door: CGPoint
        let doorWidth: Double
        let hingeAxis: CGPoint
        var silhouette: [Float] = []
        static let cells = 40

        static func elevations(_ manifest:RoomCyberpunkScene.Manifest, width:Double, depth:Double)->[Float] {
            guard let url=Bundle.main.url(forResource:"RoomScanManifest",withExtension:"json"),
                  let m=try? JSONDecoder().decode(ScannedRoomManifest.self,from:Data(contentsOf:url)),
                  m.sourceSHA256==manifest.sourceSHA256, !m.mesh.contains("/"), !m.mesh.contains(".."),
                  let model=Bundle.main.url(forResource:m.mesh,withExtension:nil),
                  let data=try? Data(contentsOf:model,options:.mappedIfSafe),data.count>=12,data.prefix(4)==Data("JSP1".utf8),
                  let transform=SpatialArchive.matrix(manifest.captureTransform) else { return [] }
            let inverse=simd_inverse(transform)
            return data.withUnsafeBytes { (raw:UnsafeRawBufferPointer)->[Float] in
                let count=Int(raw.loadUnaligned(fromByteOffset:4,as:UInt32.self))
                guard count>0,count<300000,12+count*32<=raw.count else {return []}
                var heights=[Float](repeating:0,count:cells*cells)
                for i in 0..<count {
                    let p=12+i*32
                    let point=inverse*SIMD4(raw.loadUnaligned(fromByteOffset:p,as:Float.self),raw.loadUnaligned(fromByteOffset:p+4,as:Float.self),raw.loadUnaligned(fromByteOffset:p+8,as:Float.self),1)
                    guard point.y>0.12,point.y<1.95,point.x>=0,Double(point.x)<width,point.z>=0,Double(point.z)<depth else {continue}
                    let index=Int(Double(point.z)/depth*Double(cells))*cells+Int(Double(point.x)/width*Double(cells))
                    heights[index]=max(heights[index],point.y)
                }
                return heights
            }
        }

        static func bundled() -> Room? {
            guard let url = Bundle.main.url(forResource:"CyberRoomManifest",withExtension:"json"),
                  let m = try? JSONDecoder().decode(RoomCyberpunkScene.Manifest.self,from:Data(contentsOf:url)),
                  m.dimensions.count == 3, m.dimensions.allSatisfy({$0.isFinite && $0 > 0 && $0 < 25}),
                  m.doorSize.count == 2, m.doorTransform.count == 16, m.doorSize[0] > 0 else { return nil }
            return Room(width:Double(m.dimensions[0]),depth:Double(m.dimensions[2]),height:Double(m.dimensions[1]),
                        door:CGPoint(x:CGFloat(m.doorTransform[12]),y:CGFloat(m.doorTransform[14])),doorWidth:Double(m.doorSize[0]),
                        hingeAxis:CGPoint(x:CGFloat(m.doorTransform[0]),y:CGFloat(m.doorTransform[2])), silhouette:elevations(m,width:Double(m.dimensions[0]),depth:Double(m.dimensions[2])))
        }
    }
    enum Tool: Equatable { case none, pin(String), enroll(String), coffee, furniture }
    @Published private(set) var tool = Tool.none
    @Published private(set) var marker: CGRect?
    @Published private(set) var label = ""
    @Published private(set) var ends: Date?
    @Published private(set) var item = SIMD3<Double>(repeating:0)
    @Published private(set) var position = CGPoint(x:0.5,y:0.5)
    @Published private(set) var quarterTurn = false
    lazy var room = Room.bundled()
    var onSpeech: ((String)->Void)?
    var onHome: ((String)->Void)?
    private weak var view: ARSCNView?
    private var coffeeAnchor: UUID?
    private var lightAnchor: UUID?
    private var lastProjection = -Double.infinity
    private var coffeeOn: Bool?
    private var lastState = Date.distantPast
    private var pendingHome: String?
    private var pendingSince = Date.distantPast
    private var dwell: Double?
    private var fired = false
    private var pinchHeld = false
    private var pinFrames = 0
    private var lastPin: CGRect?
    let board = BoardPin63()
    private var lastPinTime = -Double.infinity
    private var ocrCamera: simd_float4x4?
    var needsOCR: Bool { if case .pin = tool { return true }; return false }

    nonisolated static func pinLabel(_ pin: String, lines:[RealLifeText]) -> CGRect? {
        let found = lines.filter { $0.confidence >= 0.80 && $0.text.trimmingCharacters(in:.whitespacesAndNewlines).uppercased() == pin }
        return found.count == 1 ? found.first?.box : nil
    }
    func receive(_ lines:[RealLifeText],camera:simd_float4x4) {
        guard case .pin(let pin) = tool else { return }
        if let current=view?.session.currentFrame {
            guard case .normal = current.camera.trackingState,
                  simd_distance(camera.columns.3,current.camera.transform.columns.3)<=0.015,
                  simd_dot(camera.columns.2,current.camera.transform.columns.2)>=0.998 else {
                marker=nil;lastPin=nil;pinFrames=0;return
            }
        }
        let result: CGRect?
        if board.hasReference {
            result = board.locate(lines).map { CGRect(x:$0.x-0.0075,y:$0.y-0.0075,width:0.015,height:0.015) }
        } else { result=Self.pinLabel(pin,lines:lines) }
        guard let box = result else {
            marker=nil;lastPin=nil;pinFrames=0;return
        }
        let stability:CGFloat = board.hasReference ? 0.010 : 0.035
        if let prev=lastPin,hypot(prev.midX-box.midX,prev.midY-box.midY)<stability { pinFrames += 1 } else { pinFrames=1 }
        lastPin=box;ocrCamera=camera;lastPinTime=ProcessInfo.processInfo.systemUptime;marker=pinFrames >= 2 ? box : nil
    }
    func lightTarget(at point:CGPoint)->Bool {
        guard let view,let frame=view.session.currentFrame,case .normal = frame.camera.trackingState,
              let anchor=frame.anchors.first(where:{$0.identifier==lightAnchor}),
              view.bounds.contains(point) else {return false}
        let p=anchor.transform.columns.3,local=simd_inverse(frame.camera.transform)*p
        guard local.z < -0.1 else {return false}
        let projected=frame.camera.projectPoint(SIMD3(p.x,p.y,p.z),orientation:view.window?.windowScene?.interfaceOrientation ?? .portrait,viewportSize:view.bounds.size)
        return hypot(projected.x-point.x,projected.y-point.y)<min(view.bounds.width,view.bounds.height)*0.075
    }
    func perform(_ action:WorkbenchAction) -> String? {
        switch action {
        case .pinHelp:
            return "Para marcar o contato físico, confira sua placa e diga cadastrar pino 3V3, GND ou 5V. Para procurar uma marcação, diga mostra o 3V3."
        case .registerPin(let pin):
            resetInteraction();tool = .enroll(pin)
            board.onSpeech = { [weak self] in self?.onSpeech?($0) }
            return board.enroll(pin,view:view)
        case .confirmPin:
            guard case .enroll = tool else { return "Inicie com cadastrar pino e o nome do pino." }
            let hadSelection = board.chosen != nil
            let answer = board.confirm()
            if hadSelection && board.photo == nil { tool = .none }
            return answer
        case .pin(let pin):
            resetInteraction();tool = .pin(pin)
            if board.activate(pin) {
                label="Contato cadastrado · "+pin
                return "Mostre a mesma placa com as inscrições visíveis para localizar o contato "+pin+"."
            }
            label="Inscrição "+pin
            return "Vou destacar a inscrição "+pin+". Diga cadastrar pino "+pin+" para marcar o contato físico."
        case .fitHelp: return "Diga, por exemplo, simular estante 80 por 30 por 180 centímetros. A ordem é largura, profundidade e altura."
        case .furniture(let w,let d,let h):
            guard room != nil else { return "O mapa privado do seu quarto precisa estar neste pacote para comparar as medidas." }
            resetInteraction();item=SIMD3(Double(w),Double(d),Double(h))/100;position=CGPoint(x:0.5,y:0.5);quarterTurn=false
            tool = .furniture;return "Sua estante está na miniatura. Arraste com a pinça ou diga gira a estante."
        case .rotate:
            guard tool == .furniture else {return nil};quarterTurn.toggle();return nil
        case .storeLight,.storeCoffee:
            guard let view,let frame=view.session.currentFrame,case .normal = frame.camera.trackingState,
                  let q=view.raycastQuery(from:CGPoint(x:view.bounds.midX,y:view.bounds.midY),allowing:.existingPlaneGeometry,alignment:.any),
                  let hit=view.session.raycast(q).first else { return "Mire na base do aparelho e repita quando a superfície estiver localizada." }
            if action == .storeLight {
                if let old=frame.anchors.first(where:{$0.identifier==lightAnchor}) {view.session.remove(anchor:old)}
                let a=ARAnchor(name:"JarvisLight63",transform:hit.worldTransform);lightAnchor=a.identifier;view.session.add(anchor:a)
                return "Luminária marcada. Solte a cor aqui para pedir a troca."
            }
            if let old=frame.anchors.first(where:{$0.identifier==coffeeAnchor}) { view.session.remove(anchor:old) }
            let a=ARAnchor(name:"JarvisCoffee63",transform:hit.worldTransform);coffeeAnchor=a.identifier;view.session.add(anchor:a)
            resetInteraction();tool = .coffee;requestHome("status");return "Controle vinculado a este ponto. Consultando a cafeteira."
        case .showCoffee:
            resetInteraction();tool = .coffee;requestHome("status")
            return coffeeAnchor == nil ? "Para fixar o controle, mire na base e diga marca a cafeteira." : nil
        case .heatCoffee:
            tool = .coffee;requestHome("heat");return nil
        case .close: resetInteraction();tool = .none;return nil
        }
    }
    private func resetInteraction() {
        board.reset();marker=nil;pinFrames=0;lastPin=nil;ocrCamera=nil;lastPinTime = -.infinity;dwell=nil;fired=false;pinchHeld=false
    }
    func frame(_ frame:ARFrame,view:ARSCNView) {
        self.view=view
        guard tool != .none,frame.timestamp-lastProjection > 0.09 else { return }
        lastProjection=frame.timestamp
        if pendingHome != nil,Date().timeIntervalSince(pendingSince)>28 {
            pendingHome=nil;coffeeOn=nil;ends=nil;label="Sem confirmação · consulte novamente"
        }
        if needsOCR {
            if case .normal = frame.camera.trackingState {} else { marker=nil;lastPin=nil;pinFrames=0 }
            if frame.timestamp-lastPinTime > 0.8 { marker=nil;lastPin=nil;pinFrames=0 }
        }
        if needsOCR, let pose=ocrCamera {
            let a=pose.columns.3,b=frame.camera.transform.columns.3
            if simd_distance(a,b)>0.015 || simd_dot(pose.columns.2,frame.camera.transform.columns.2)<0.998 {
                marker=nil;lastPin=nil;pinFrames=0
            }
        }
        guard tool == .coffee else { return }
        guard case .normal = frame.camera.trackingState,let a=frame.anchors.first(where:{$0.identifier==coffeeAnchor || ($0.name=="JarvisCoffee63" && coffeeAnchor==nil)}) else { marker=nil;dwell=nil;return }
        coffeeAnchor=a.identifier
        let p=a.transform.columns.3, local=simd_inverse(frame.camera.transform)*p
        guard local.z < -0.08,view.bounds.width>0,view.bounds.height>0 else {marker=nil;return}
        let v=frame.camera.projectPoint(SIMD3(p.x,p.y,p.z),orientation:view.window?.windowScene?.interfaceOrientation ?? .portrait,viewportSize:view.bounds.size)
        let x=v.x/view.bounds.width,y=v.y/view.bounds.height
        let next=CGRect(x:x-0.12,y:y-0.055,width:0.24,height:0.11)
        marker = (0...1).contains(x) && (0...1).contains(y) ? next : nil
        if let until=ends,until <= Date(),pendingHome==nil { ends=nil;requestHome("status") }
    }
    private func requestHome(_ action:String) {
        guard pendingHome==nil || Date().timeIntervalSince(pendingSince)>28 else {return}
        pendingHome=action;pendingSince=Date();coffeeOn=nil;label="Consultando a Tuya…"
        onHome?(action)
    }
    func homeReply(_ text:String,on:Bool?,duration:Int?) {
        pendingHome=nil;label=text;coffeeOn=on;lastState=Date()
        if on != true {ends=nil}
        if let duration,on==true {ends=Date().addingTimeInterval(Double(duration))}
        onSpeech?(text)
    }
    func hand(_ sample:SpatialHandSample?,size:CGSize)->Bool {
        if case .enroll = tool { return board.hand(sample,size:size) }
        guard let s=sample,size.width>0,size.height>0 else {dwell=nil;fired=false;pinchHeld=false;return false}
        let p=CGPoint(x:s.point.x/size.width,y:s.point.y/size.height)
        if tool == .furniture {
            let pinched = s.ratio.isFinite && s.ratio < (pinchHeld ? 0.48 : 0.28)
            pinchHeld=pinched
            if pinched { position=CGPoint(x:min(1,max(0,(p.x-0.2)/0.6)),y:min(1,max(0,(p.y-0.2)/0.6))) }
            return pinched
        }
        guard tool == .coffee,let marker,s.pointing,marker.contains(p) else {dwell=nil;fired=false;return false}
        if dwell==nil {dwell=s.time}
        if !fired,pendingHome==nil,s.time-(dwell ?? s.time)>=2 {
            fired=true
            if let on=coffeeOn, Date().timeIntervalSince(lastState)<30 { requestHome(on ? "off":"on") } else { requestHome("status") }
        }
        return true
    }
    func suspend() {resetInteraction();tool = .none;pendingHome=nil;coffeeOn=nil;ends=nil}
}
