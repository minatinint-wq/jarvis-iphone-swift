import ARKit
import CoreImage
import SwiftUI
import Vision

/// Registers an explicitly identified, planar board from its printed legends.
/// The contact is a separate point supplied by its owner. OCR alone identifies a legend.
enum BoardLayout63 {
    typealias Points = [String:CGPoint]
    // Per-eye card leaves the live camera visible around the frozen reference.
    static let card = CGRect(x:0.11,y:0.09,width:0.78,height:0.78)
    static func inCard(_ p:CGPoint) -> CGPoint? {
        guard card.contains(p) else {return nil}
        return CGPoint(x:(p.x-card.minX)/card.width,y:(p.y-card.minY)/card.height)
    }

    static func anchors(_ lines:[RealLifeText]) -> Points {
        var groups = [String:[CGPoint]]()
        for line in lines where line.confidence >= 0.83 {
            let key = line.text.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            guard key.range(of: #"^(?:[0-4]?[0-9]|(?:GPIO|IO|D|A)[0-9]{1,2}|3V3|3\.3V|5V|GND|EN|RST|BOOT|USB|SDA|SCL|TXD?|RXD?|MISO|MOSI|SCK|CLK|VIN|VCC|VBUS)$"#, options: .regularExpression) != nil,
                  line.box.width > 0, line.box.height > 0 else { continue }
            let canonical = key == "3.3V" ? "3V3" : key
            groups[canonical, default: []].append(CGPoint(x:line.box.midX,y:line.box.midY))
        }
        // Repeated legends, common on power rails, cannot establish correspondence.
        return groups.compactMapValues { $0.count == 1 ? $0[0] : nil }
    }

    static func project(_ point:CGPoint, reference:Points, live:Points) -> CGPoint? {
        guard point.x.isFinite, point.y.isFinite else { return nil }
        let keys = Array(reference.keys.filter { live[$0] != nil }.sorted().prefix(22))
        guard keys.count >= 4 else { return nil }
        let r = keys.compactMap { reference[$0] }, l = keys.compactMap { live[$0] }
        let indices = Array(keys.indices)
        func cross(_ a:CGPoint,_ b:CGPoint,_ c:CGPoint) -> CGFloat {
            (b.x-a.x)*(c.y-a.y) - (b.y-a.y)*(c.x-a.x)
        }
        func coefficients(_ p:CGPoint,_ i:Int,_ j:Int,_ k:Int) -> (CGFloat,CGFloat,CGFloat) {
            let det = cross(r[i],r[j],r[k])
            let v = cross(r[i],p,r[k])/det, w = cross(r[i],r[j],p)/det
            return (1-v-w,v,w)
        }
        var best:(Int,Int,Int)?
        var area:CGFloat = 0
        var inRange = false
        for i in indices {
            for j in indices where j > i {
                for k in indices where k > j {
                    let a = abs(cross(r[i],r[j],r[k]))
                    if a > area { best=(i,j,k);area=a }
                    if !inRange, a > 0.007 {
                        let (u,v,w) = coefficients(point,i,j,k)
                        // Pads may sit just outside their silkscreen row.
                        inRange = min(u,v,w) >= -0.18 && max(u,v,w) <= 1.18
                    }
                }
            }
        }
        guard area > 0.007, inRange, let (i,j,k) = best else { return nil }
        let determinant = cross(l[i],l[j],l[k])/cross(r[i],r[j],r[k])
        guard (0.25...4.0).contains(determinant), abs(cross(l[i],l[j],l[k])) > 0.006 else { return nil }
        func mapped(_ p:CGPoint) -> CGPoint {
            let (a,b,c)=coefficients(p,i,j,k)
            return CGPoint(x:a*l[i].x+b*l[j].x+c*l[k].x,y:a*l[i].y+b*l[j].y+c*l[k].y)
        }
        var spacing:CGFloat = 1
        for i in indices {
            for j in indices where j > i {
                spacing=min(spacing,hypot(l[i].x-l[j].x,l[i].y-l[j].y))
            }
        }
        guard spacing > 0.012 else { return nil }
        let tolerance = min(0.008,spacing*0.16)
        // The largest triangle fixes the affine map; all remaining anchors
        // are independent measurements. Foreshortened or stale frames can fail.
        for n in indices {
            let p = mapped(r[n])
            guard hypot(p.x-l[n].x,p.y-l[n].y) <= tolerance else { return nil }
        }
        let result = mapped(point)
        return CGRect(x:0,y:0,width:1,height:1).contains(result) ? result : nil
    }
}

private struct BoardReference63: Codable {
    let pin: String
    let point: CGPoint
    let anchors: BoardLayout63.Points
    let jpeg: Data
}

/// A voice request freezes one local image. A two-second dwell marks a pad on that
/// same image; the spoken confirmation is the only operation which writes a reference.
@MainActor final class BoardPin63: ObservableObject {
    private struct Snapshot {
        let jpeg: Data
        let anchors: BoardLayout63.Points
    }
    @Published private(set) var photo: UIImage?
    @Published private(set) var cursor: CGPoint?
    @Published private(set) var chosen: CGPoint?
    @Published private(set) var prompt = ""
    var onSpeech: ((String)->Void)?
    private var reference: BoardReference63?
    private var snapshot: Snapshot?
    private var pin: String?
    private var epoch = UUID()
    private var origin: CGPoint?
    private var since: Double?
    private var lastHand: Double?
    private var frozenAspect: CGFloat = 1
    private let renderer = CIContext(options:[.cacheIntermediates:false])
    private let worker = DispatchQueue(label:"jarvis.board-reference",qos:.userInitiated)
    private let folder: URL

    init() {
        folder = FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
            .appendingPathComponent("BoardPins63",isDirectory:true)
    }

    private func url(_ pin:String) -> URL? {
        guard ["3V3","GND","5V"].contains(pin) else { return nil }
        return folder.appendingPathComponent(pin+".json")
    }
    func reset() {
        epoch = UUID(); photo=nil; snapshot=nil; cursor=nil; chosen=nil; prompt=""; pin=nil; reference=nil
        origin=nil; since=nil; lastHand=nil
    }
    func activate(_ pin:String) -> Bool {
        reset()
        guard let file = url(pin), let size = try? file.resourceValues(forKeys:[.fileSizeKey]).fileSize, size <= 2_500_000,
              let bytes = try? Data(contentsOf:file), let saved = try? JSONDecoder().decode(BoardReference63.self,from:bytes),
              saved.pin == pin, (4...22).contains(saved.anchors.count), saved.jpeg.count <= 1_400_000,
              BoardLayout63.project(saved.point,reference:saved.anchors,live:saved.anchors) != nil else { return false }
        reference=saved;return true
    }
    var hasReference: Bool { reference != nil }
    func locate(_ lines:[RealLifeText]) -> CGPoint? {
        guard let reference else { return nil }
        return BoardLayout63.project(reference.point,reference:reference.anchors,live:BoardLayout63.anchors(lines))
    }

    func enroll(_ pin:String, view:ARSCNView?) -> String {
        reset()
        guard url(pin) != nil, let view, view.bounds.width > 0, view.bounds.height > 0,
              let frame=view.session.currentFrame else { return "Aguarde a câmera ficar pronta e repita o pedido." }
        self.pin=pin
        let aspect=view.bounds.width/view.bounds.height, orientation:CGImagePropertyOrientation
        frozenAspect=aspect
        switch view.window?.windowScene?.interfaceOrientation {
        case .landscapeRight: orientation = .up
        case .landscapeLeft: orientation = .down
        case .portraitUpsideDown: orientation = .left
        default: orientation = .right
        }
        let image=CIImage(cvPixelBuffer:frame.capturedImage).oriented(orientation)
        let token=epoch,renderer=renderer
        prompt = "Lendo as inscrições da placa…"
        worker.async { [weak self] in
            let capture: (Data,CGImage,BoardLayout63.Points)? = autoreleasepool {
                var rect=image.extent
                if rect.width/rect.height>aspect {
                    let w=rect.height*aspect;rect.origin.x+=(rect.width-w)/2;rect.size.width=w
                } else {
                    let h=rect.width/aspect;rect.origin.y+=(rect.height-h)/2;rect.size.height=h
                }
                let scale=min(1,1400/max(rect.width,rect.height))
                let compact=image.cropped(to:rect).transformed(by:CGAffineTransform(translationX:-rect.minX,y:-rect.minY))
                    .transformed(by:CGAffineTransform(scaleX:scale,y:scale))
                guard let cg=renderer.createCGImage(compact,from:compact.extent),
                      let jpeg=UIImage(cgImage:cg).jpegData(compressionQuality:0.78),jpeg.count<=1_400_000 else {return nil}
                let read=VNRecognizeTextRequest();read.recognitionLevel = .accurate
                read.usesLanguageCorrection=false;read.minimumTextHeight=0.006
                guard (try? VNImageRequestHandler(cgImage:cg).perform([read])) != nil else {return nil}
                let rows:[RealLifeText] = (read.results ?? []).compactMap { observation in
                    guard let line=observation.topCandidates(1).first else {return nil}
                    let box=observation.boundingBox
                    return RealLifeText(text:line.string,box:CGRect(x:box.minX,y:1-box.maxY,width:box.width,height:box.height),confidence:line.confidence)
                }
                let points=BoardLayout63.anchors(rows)
                guard (4...22).contains(points.count) else {return nil}
                let center=CGPoint(x:points.values.map(\.x).reduce(0,+)/CGFloat(points.count),y:points.values.map(\.y).reduce(0,+)/CGFloat(points.count))
                guard BoardLayout63.project(center,reference:points,live:points) != nil else {return nil}
                return (jpeg,cg,points)
            }
            Task { @MainActor [weak self] in
                guard let self,self.epoch==token else {return}
                guard let (jpeg,cg,points)=capture else {
                    self.prompt="Deixe quatro inscrições diferentes visíveis em duas fileiras. Aproxime a placa e repita cadastrar pino "+pin+"."
                    self.onSpeech?(self.prompt);return
                }
                let photo=UIImage(cgImage:cg)
                self.snapshot=Snapshot(jpeg:jpeg,anchors:points);self.photo=photo
                self.prompt="Aponte para o contato \(pin) que você verificou. Segure dois segundos e diga confirma o pino."
                self.onSpeech?(self.prompt)
            }
        }
        return "Lendo a placa para cadastrar o contato " + pin + "."
    }

    func hand(_ s:SpatialHandSample?,size:CGSize) -> Bool {
        guard let snapshot,size.width>0,size.height>0 else { return false }
        guard abs(size.width/size.height-frozenAspect)<0.10 else {
            reset(); prompt="A orientação mudou. Enquadre de novo e repita o cadastro.";onSpeech?(prompt);return true
        }
        guard let s,s.pointing else { origin=nil;since=nil;lastHand=nil;return true }
        let hand=CGPoint(x:s.point.x/size.width,y:s.point.y/size.height)
        guard let p=BoardLayout63.inCard(hand) else {cursor=nil;origin=nil;since=nil;return true}
        cursor=p
        let interrupted = lastHand.map { s.time-$0 > 0.35 || s.time < $0 } ?? true
        lastHand=s.time
        if interrupted || origin.map({hypot(p.x-$0.x,p.y-$0.y)>0.012}) != false {
            origin=p;since=s.time;return true
        }
        guard let since,s.time-since>=2, let origin, chosen.map({hypot($0.x-origin.x,$0.y-origin.y)>0.005}) != false else {return true}
        guard BoardLayout63.project(origin,reference:snapshot.anchors,live:snapshot.anchors) != nil else {
            prompt="O ponto está fora da área verificada pelas inscrições.";return true
        }
        chosen=origin;prompt="Contato marcado. Diga confirma o pino para guardar."
        return true
    }
    func confirm() -> String {
        guard let pin,let snapshot,let chosen,let file=url(pin) else {return "Primeiro aponte por dois segundos para o contato verificado na foto."}
        do {
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
            let record=BoardReference63(pin:pin,point:chosen,anchors:snapshot.anchors,jpeg:snapshot.jpeg)
            try JSONEncoder().encode(record).write(to:file,options:[.atomic,.completeFileProtection])
            var attrs=URLResourceValues();attrs.isExcludedFromBackup=true
            var local=file;try? local.setResourceValues(attrs)
            reset()
            return "Contato "+pin+" cadastrado. Diga mostra o "+pin+" para localizar na placa."
        } catch {return "Não consegui gravar a referência no iPhone."}
    }
}

@MainActor struct BoardEnrollmentHUD63: View {
    @ObservedObject var board: BoardPin63
    var body: some View {
        GeometryReader { area in
            if let image=board.photo {
                let card=BoardLayout63.card
                Image(uiImage:image).resizable().frame(width:area.size.width*card.width,height:area.size.height*card.height)
                    .clipShape(RoundedRectangle(cornerRadius:8)).overlay { RoundedRectangle(cornerRadius:8).stroke(.white.opacity(0.6)) }
                    .position(x:card.midX*area.size.width,y:card.midY*area.size.height)
                if let p=board.cursor {
                    Circle().stroke(.cyan,lineWidth:2).frame(width:13,height:13).position(x:(card.minX+p.x*card.width)*area.size.width,y:(card.minY+p.y*card.height)*area.size.height)
                }
                if let selected=board.chosen {
                    Circle().stroke(.yellow,lineWidth:3).frame(width:12,height:12).position(x:(card.minX+selected.x*card.width)*area.size.width,y:(card.minY+selected.y*card.height)*area.size.height)
                }
            }
            if !board.prompt.isEmpty {
                VStack {Spacer();Text(board.prompt).font(.caption.bold()).multilineTextAlignment(.center).padding(7)
                        .foregroundStyle(.white).background(.black.opacity(0.8),in:RoundedRectangle(cornerRadius:9))}
                    .padding(.horizontal,10).padding(.bottom,area.size.height*0.13).frame(width:area.size.width,height:area.size.height)
            }
        }.allowsHitTesting(false)
    }
}
