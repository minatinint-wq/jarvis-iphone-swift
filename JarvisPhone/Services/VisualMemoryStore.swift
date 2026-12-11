import ARKit
import CoreImage
import SwiftUI

enum VisualMemoryCommand: Equatable {
    case search(String), remember(String?), recall(String)
    case enable, disable, replay, freeze, resume, saveBench, compareBench, dismiss, erase

    static func parse(_ text: String) -> Self? {
        let s = PhoneIntentPhrases.normalized(text)
        let fixed: [String: Self] = [
            "ativa a memoria curta": .enable, "ativar memoria curta": .enable, "liga a memoria curta": .enable,
            "ative a memoria curta": .enable, "desliga a memoria curta": .disable, "desative a memoria curta": .disable,
            "desativar memoria curta": .disable, "desativa a memoria curta": .disable,
            "repete o que eu vi": .replay, "repita o que eu vi": .replay, "repetir os ultimos 15 segundos": .replay,
            "congela o replay": .freeze, "continua o replay": .resume,
            "salva a bancada": .saveBench, "guarda a bancada": .saveBench, "salva o antes da bancada": .saveBench,
            "salvar referencia da bancada": .saveBench, "salva a referencia da bancada": .saveBench,
            "me mostra o que mudou": .compareBench, "mostra o que mudou": .compareBench, "compara a bancada": .compareBench,
            "fecha a comparacao": .dismiss, "fecha o replay": .dismiss, "fecha a memoria": .dismiss,
            "para de procurar": .dismiss, "parar de procurar": .dismiss, "apaga a memoria visual": .erase
        ]
        if let command = fixed[s] { return command }
        func subject(after prefixes: [String]) -> String? {
            guard let prefix = prefixes.first(where: { s.hasPrefix($0 + " ") }) else { return nil }
            return String(s.dropFirst(prefix.count + 1)).replacingOccurrences(
                of: #"^(?:(?:a|o|um|uma|meu|minha|este|esta|esse|essa) )+"#, with: "", options: .regularExpression)
        }
        if let name = subject(after: ["lembra onde deixei", "lembre onde deixei", "guarda onde deixei", "marca onde deixei"]),
           ["isso", "isto"].contains(name) || VisualObjectQuery(name).supported {
            return .remember(["isso","isto"].contains(name) ? nil : name)
        }
        if let name = subject(after: ["onde deixei", "onde eu deixei", "onde guardei"]), VisualObjectQuery(name).supported { return .recall(name) }
        if let name = subject(after: ["cade", "procura", "procure", "encontra", "encontre", "busca", "busque"]),
           VisualObjectQuery(name).supported { return .search(name) }
        return nil
    }
}

/// Vocabulary is derived from the installed detector, including its Portuguese UI labels.
struct VisualObjectQuery {
    let label: String?
    let color: String?
    var supported: Bool { label != nil }

    private static let aliases: [String: String] = {
        let classes = "bicycle|car|motorcycle|airplane|bus|train|truck|boat|traffic light|fire hydrant|stop sign|parking meter|bench|bird|cat|dog|horse|sheep|cow|elephant|bear|zebra|giraffe|backpack|umbrella|handbag|tie|suitcase|frisbee|skis|snowboard|sports ball|kite|baseball bat|baseball glove|skateboard|surfboard|tennis racket|bottle|wine glass|cup|fork|knife|spoon|bowl|banana|apple|sandwich|orange|broccoli|carrot|hot dog|pizza|donut|cake|chair|couch|potted plant|bed|dining table|toilet|tv|laptop|mouse|remote|keyboard|cell phone|microwave|oven|toaster|sink|refrigerator|book|clock|vase|scissors|teddy bear|hair drier|toothbrush"
        var result = ["controle":"remote", "computador":"laptop", "televisao":"tv", "monitor":"tv", "tv":"tv", "planta":"potted plant", "bike":"bicycle", "garrafinha":"bottle", "cachorro":"dog", "caixa de controle":"remote", "telefone":"cell phone"]
        for item in classes.components(separatedBy: "|") {
            result[PhoneIntentPhrases.normalized(RealLifeDetection(label: item, box: .zero, confidence: 1).title)] = item
        }
        return result
    }()
    private static let colors = ["preta":"preto","preto":"preto","azul":"azul","verde":"verde","vermelho":"vermelho","vermelha":"vermelho","branco":"branco","branca":"branco","amarelo":"amarelo","amarela":"amarelo","cinza":"cinza","marrom":"marrom","roxa":"roxo","roxo":"roxo","bege":"bege","laranja":"laranja","prata":"prata"]

    init(_ phrase: String) {
        let words = PhoneIntentPhrases.normalized(phrase).components(separatedBy: " ")
        let full = words.joined(separator: " ")
        if let exact = Self.aliases[full] { label = exact; color = nil; return }
        let tone = words.last.flatMap { Self.colors[$0] }
        let noun = tone != nil ? words.dropLast().joined(separator: " ") : full
        label = Self.aliases[noun]
        color = tone
    }

    func accepts(_ row: RealLifeDetection) -> Bool {
        supported && row.visibleEvidence && RealLifeDetection.canonical(row.label) == label && (color == nil || color == row.color)
    }
}

struct VisualFrameRing {
    struct Sample { let time: Double; let jpeg: Data }
    static let capacity = 92
    private(set) var frames: [Sample] = []
    mutating func append(_ jpeg: Data, time: Double) {
        guard time.isFinite, !jpeg.isEmpty else { return }
        if let last = frames.last, time < last.time { frames.removeAll() }
        if frames.last?.time == time { return }
        frames.removeAll { time - $0.time > 15 }
        frames.append(Sample(time: time, jpeg: jpeg))
        if frames.count > Self.capacity { frames.removeFirst(frames.count - Self.capacity) }
    }
    func live(at time: Double) -> [Sample] { frames.filter { (0...15).contains(time - $0.time) } }
}

/// Photos are only persisted on an explicit bookmark. The replay buffer is RAM-only.
private struct VisualBookmark: Codable {
    var name: String
    var label: String
    var color: String?
    var jpeg: Data
    var signature: [UInt8]?
    var anchor: UUID?
    var date: Date
}

private struct VisualArchive: Codable {
    var bookmarks: [VisualBookmark] = []
    var bench: Data?
}

private struct VisualPhotoRenderer {
    let context = CIContext(options: [.cacheIntermediates: false])
    func image(_ sensor: CIImage, orientation: CGImagePropertyOrientation, aspect: CGFloat, maximum: CGFloat) -> CGImage? {
        let src = sensor.oriented(orientation)
        var crop = src.extent
        guard crop.width > 0, crop.height > 0, aspect > 0 else { return nil }
        if crop.width / crop.height > aspect {
            let w = crop.height * aspect
            crop.origin.x += (crop.width - w)/2; crop.size.width = w
        } else {
            let h = crop.width / aspect
            crop.origin.y += (crop.height - h)/2; crop.size.height = h
        }
        let scale = min(1, maximum / max(crop.width, crop.height))
        let small = src.cropped(to: crop).transformed(by: CGAffineTransform(translationX: -crop.minX, y: -crop.minY))
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        return context.createCGImage(small, from: small.extent)
    }

    // A coarse, spatially ordered appearance descriptor. Retains a 4x4 RGB grid
    // from inside the detected object, and never treats a match as exact identity.
    static func signature(_ image: CGImage, box: CGRect) -> [UInt8]? {
        let inner = box.insetBy(dx: box.width * 0.12, dy: box.height * 0.12)
        let crop = CGRect(x: inner.minX * CGFloat(image.width), y: inner.minY * CGFloat(image.height),
                          width: inner.width * CGFloat(image.width), height: inner.height * CGFloat(image.height))
        guard crop.width >= 6, crop.height >= 6, let patch = image.cropping(to: crop.integral) else { return nil }
        var rgbx = [UInt8](repeating: 0, count: 64)
        let ok = rgbx.withUnsafeMutableBytes { buffer -> Bool in
            guard let c = CGContext(data: buffer.baseAddress, width: 4, height: 4, bitsPerComponent: 8,
                                    bytesPerRow: 16, space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            c.interpolationQuality = .medium
            c.draw(patch, in: CGRect(x: 0, y: 0, width: 4, height: 4)); return true
        }
        return ok ? rgbx.enumerated().compactMap { $0.offset % 4 == 3 ? nil : $0.element } : nil
    }

    static func distance(_ lhs: [UInt8], _ rhs: [UInt8]) -> Double {
        guard lhs.count == rhs.count, !lhs.isEmpty else { return 1 }
        return Double(zip(lhs, rhs).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }) / (255 * Double(lhs.count))
    }
}

@MainActor final class VisualMemoryStore: ObservableObject {
    enum Display { case idle, recall, bench, replay }
    @Published private(set) var recording = false
    @Published private(set) var display = Display.idle
    @Published private(set) var preview: UIImage?
    @Published private(set) var caption = ""
    @Published private(set) var target: CGRect?
    @Published private(set) var rememberedPoint: CGPoint?
    @Published private(set) var frozen = false
    @Published private(set) var fraction: CGFloat = 0.5
    var onAnnouncement: ((String) -> Void)?

    private weak var view: ARSCNView?
    private var rows: [RealLifeDetection] = []
    private var observedTime = -Double.infinity
    private var query: VisualObjectQuery?
    private var searchName = ""
    private var reference: VisualBookmark?
    private var lastAnnouncement: UUID?
    private var lastFound = -Double.infinity
    private var ring = VisualFrameRing()
    private var clip: [VisualFrameRing.Sample] = []
    private var replayExpires = 0.0
    private var playStart = 0.0
    private var playIndex = 0
    private var pinchDown = false
    private var run = UUID()
    private var searchVersion = 0
    private var encodeBusy = false
    private var compareBusy = false
    private var lastCapture = -Double.infinity
    private var readyForBookmark = false
    private var inspectedAnchor: UUID?
    private var lastAnchorUpdate = -Double.infinity
    private let worker = DispatchQueue(label: "jarvis.visual-memory.frames", qos: .utility)
    private let renderer = VisualPhotoRenderer()
    private var archive = VisualArchive()
    private var archiveLoaded = false
    private let file: URL

    init(directory: URL? = nil) {
        let folder = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        file = folder.appendingPathComponent("JarvisVisualMemory.json")
    }

    private func loadArchive() {
        guard !archiveLoaded else { return }
        archiveLoaded = true
        if let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
           size <= 12_000_000, let bytes = try? Data(contentsOf: file),
           let saved = try? JSONDecoder().decode(VisualArchive.self, from: bytes) {
            archive = saved
        }
    }

    private func save(_ updated: VisualArchive) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(updated)
        try data.write(to: file, options: [.atomic, .completeFileProtection])
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        var destination = file; try? destination.setResourceValues(values)
        archive = updated
    }

    func perform(_ command: VisualMemoryCommand) -> String {
        switch command {
        case .enable:
            recording = true
            return "Memória curta ativa nesta sessão. Guardo até quinze segundos de imagem no iPhone."
        case .disable:
            recording = false; ring = VisualFrameRing()
            // Drop any old in-flight capture, including one completing after re-enabling.
            run = UUID(); encodeBusy = false; readyForBookmark = false; compareBusy = false
            if display == .replay { dismiss() }
            return "Memória curta desligada. Repetição apagada."
        case .erase:
            do {
                if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
                let ids = Set(archive.bookmarks.compactMap(\.anchor))
                if let session = view?.session, let frame = session.currentFrame {
                    for anchor in frame.anchors where ids.contains(anchor.identifier) || anchor.name == "JarvisVisualBookmark" { session.remove(anchor: anchor) }
                }
                archive = VisualArchive(); archiveLoaded = true; suspend()
                return "Memória visual apagada."
            } catch { return "Não consegui apagar as fotos guardadas no iPhone." }
        case .dismiss:
            dismiss(); return "Fechado."
        case .saveBench:
            return capture(named: nil, bench: true)
        case .remember(let name):
            return capture(named: name, bench: false)
        case .compareBench:
            loadArchive()
            guard let bytes = archive.bench, let photo = UIImage(data: bytes) else { return "Primeiro enquadre a bancada e diga salva a bancada." }
            dismiss(); display = .bench; preview = photo; fraction = 0.5; caption = "Antes  |  Agora"
            return "Enquadre a bancada do mesmo ângulo. Mova a mão para comparar."
        case .recall(let name):
            loadArchive()
            let query = VisualObjectQuery(name)
            guard let record = matching(query), let photo = UIImage(data: record.jpeg) else {
                return "Ainda não tenho uma foto desse objeto. Enquadre e diga lembra onde deixei."
            }
            dismiss(); display = .recall; inspectedAnchor = record.anchor; preview = photo
            caption = record.name + " · " + record.date.formatted(date: .abbreviated, time: .shortened)
            return "Aqui está a última foto que você guardou. " + caption
        case .search(let name):
            loadArchive(); dismiss()
            let input = VisualObjectQuery(name)
            guard input.supported else { return "Ainda não reconheço esse objeto na câmera." }
            query = input; searchName = name; reference = matching(input)
            caption = "Procurando " + name
            return "Procurando " + name + "."
        case .replay:
            guard recording else { return "Diga ativa a memória curta antes da cena que quer rever." }
            let now = view?.session.currentFrame?.timestamp ?? ProcessInfo.processInfo.systemUptime
            let live = ring.live(at: now)
            guard live.count >= 2 else { return "A memória curta ainda está começando." }
            dismiss(); clip = live; display = .replay; playStart = now; replayExpires = now + 45; playIndex = -1
            playback(at: now)
            return "Reproduzindo. Faça uma pinça para congelar."
        case .freeze:
            guard display == .replay else { return "Abra a repetição primeiro." }
            frozen = true; return "Quadro congelado."
        case .resume:
            guard display == .replay, !clip.isEmpty, frozen else { return "A repetição já está rodando ou foi fechada." }
            unfreeze(at: view?.session.currentFrame?.timestamp ?? ProcessInfo.processInfo.systemUptime)
            return "Continuando."
        }
    }

    private func matching(_ query: VisualObjectQuery) -> VisualBookmark? {
        archive.bookmarks.first { $0.label == query.label && (query.color == nil || query.color == $0.color) }
    }

    private func dismiss() {
        searchVersion += 1; query = nil; reference = nil; clip = []; lastAnnouncement = nil; lastFound = -.infinity
        display = .idle; preview = nil; caption = ""; target = nil; rememberedPoint = nil; inspectedAnchor = nil
        frozen = false; pinchDown = false
    }

    func suspend() {
        run = UUID(); encodeBusy = false; compareBusy = false; readyForBookmark = false; recording = false
        lastCapture = -.infinity; observedTime = -.infinity; lastAnchorUpdate = -.infinity
        rows = []; ring = VisualFrameRing(); view = nil; dismiss()
    }

    private static func orientation(for view: ARSCNView) -> CGImagePropertyOrientation {
        switch view.window?.windowScene?.interfaceOrientation {
        case .landscapeRight: return .up
        case .landscapeLeft: return .down
        case .portraitUpsideDown: return .left
        default: return .right
        }
    }

    func frame(_ frame: ARFrame, view: ARSCNView) {
        self.view = view
        let time = frame.timestamp
        if display == .replay {
            if time > replayExpires { dismiss() } else if !frozen { playback(at: time) }
        }
        if query != nil, target != nil, time - observedTime > 1.3 { target = nil; caption = "Procurando " + searchName }
        if display == .recall, time - lastAnchorUpdate > 0.18 {
            lastAnchorUpdate = time; updatePoint(frame: frame, view: view)
        }
        guard recording, !encodeBusy, time - lastCapture >= 1.0 / 6 else { return }
        lastCapture = time; encodeBusy = true
        let epoch = run, sensor = CIImage(cvPixelBuffer: frame.capturedImage), aspect = view.bounds.width / max(1, view.bounds.height)
        let orientation = Self.orientation(for: view), renderer = renderer
        worker.async { [weak self] in
            let data: Data? = autoreleasepool {
                renderer.image(sensor, orientation: orientation, aspect: aspect, maximum: 480).flatMap { UIImage(cgImage: $0).jpegData(compressionQuality: 0.64) }
            }
            Task { @MainActor [weak self] in
                guard let self, self.run == epoch else { return }
                self.encodeBusy = false
                if self.recording, let data { self.ring.append(data, time: time) }
            }
        }
    }

    private func updatePoint(frame: ARFrame, view: ARSCNView) {
        guard case .normal = frame.camera.trackingState, let inspectedAnchor,
              let anchor = frame.anchors.first(where: { $0.identifier == inspectedAnchor }),
              view.bounds.width > 0, view.bounds.height > 0 else { if rememberedPoint != nil { rememberedPoint = nil }; return }
        let pos = anchor.transform.columns.3
        let relative = simd_inverse(frame.camera.transform) * pos
        guard relative.z < -0.05 else { rememberedPoint = nil; return }
        let p = view.projectPoint(SCNVector3(pos.x, pos.y, pos.z))
        let unit = CGPoint(x: CGFloat(p.x)/view.bounds.width, y: CGFloat(p.y)/view.bounds.height)
        rememberedPoint = CGRect(x: 0, y: 0, width: 1, height: 1).contains(unit) ? unit : nil
    }

    func observe(_ detections: [RealLifeDetection], time: Double) {
        rows = detections; observedTime = time
        guard let query else { return }
        let candidates = detections.filter { query.accepts($0) }
        guard !candidates.isEmpty else {
            searchVersion += 1
            if target != nil { target = nil; caption = "Procurando " + searchName }
            if time - lastFound > 3 { lastAnnouncement = nil }
            return
        }
        guard let sig = reference?.signature, let view, let frame = view.session.currentFrame else {
            if let best = candidates.max(by: { $0.confidence < $1.confidence }) { show(best, time: time, compared: false) }
            return
        }
        guard !compareBusy else { return }
        compareBusy = true; searchVersion += 1
        let version = searchVersion, epoch = run, sensor = CIImage(cvPixelBuffer: frame.capturedImage)
        let orientation = Self.orientation(for: view), aspect = view.bounds.width/max(1,view.bounds.height)
        let renderer = renderer
        worker.async { [weak self] in
            let ranked: [(RealLifeDetection, Double)] = autoreleasepool {
                guard let image = renderer.image(sensor, orientation: orientation, aspect: aspect, maximum: 360) else { return [] }
                return candidates.prefix(8).compactMap { row in
                    VisualPhotoRenderer.signature(image, box: row.box).map { (row, VisualPhotoRenderer.distance($0, sig)) }
                }.sorted { $0.1 < $1.1 }
            }
            Task { @MainActor [weak self] in
                guard let self, self.run == epoch else { return }
                self.compareBusy = false
                guard self.searchVersion == version else { return }
                if let first = ranked.first, first.1 <= 0.23 {
                    self.show(first.0, time: time, compared: true)
                } else { self.target = nil; self.caption = "Procurando " + self.searchName }
            }
        }
    }

    private func show(_ row: RealLifeDetection, time: Double, compared: Bool) {
        target = row.box; lastFound = time
        let direction = row.box.midX < 0.38 ? "à esquerda" : row.box.midX > 0.62 ? "à direita" : "à frente"
        caption = (compared ? "Parecido com a referência" : row.title) + " · " + direction
        if lastAnnouncement != row.id { lastAnnouncement = row.id; onAnnouncement?(caption) }
    }

    private func playback(at time: Double) {
        guard let first = clip.first, let last = clip.last else { return }
        let t = first.time + max(0, time - playStart)
        if t > last.time + 0.20 { dismiss(); return }
        let index = clip.lastIndex(where: { $0.time <= t }) ?? 0
        guard index != playIndex else { return }
        playIndex = index; preview = UIImage(data: clip[index].jpeg)
        caption = "Repetição · " + String(format: "−%.1f s", last.time - clip[index].time)
    }

    private func unfreeze(at time: Double) {
        guard clip.indices.contains(playIndex), let first = clip.first else { return }
        playStart = time - (clip[playIndex].time - first.time); frozen = false
    }

    @discardableResult func hand(_ sample: SpatialHandSample?, size: CGSize) -> Bool {
        guard display == .bench || display == .replay else { return false }
        guard let sample, size.width > 0 else { pinchDown = false; return false }
        if display == .bench, sample.pointing || sample.ratio < 0.42 {
            fraction = min(1, max(0, sample.point.x / size.width)); return true
        }
        guard display == .replay, sample.ratio.isFinite else { return false }
        if sample.ratio < 0.27 {
            if !pinchDown {
                if frozen { unfreeze(at: sample.time) } else { frozen = true }
            }
            pinchDown = true; return true
        }
        if sample.ratio > 0.49 { pinchDown = false }
        return false
    }

    private func capture(named name: String?, bench: Bool) -> String {
        guard !readyForBookmark, let view, let frame = view.session.currentFrame, view.bounds.width > 0 else {
            return "Aguarde a câmera ficar pronta e repita o pedido."
        }
        let selection: RealLifeDetection?
        if bench { selection = nil } else {
            let request = name.map(VisualObjectQuery.init)
            let eligible = rows.filter { $0.label != "person" && $0.visibleEvidence && (request?.accepts($0) ?? true) }
            guard abs(frame.timestamp - observedTime) <= 1.2, let row = eligible.min(by: {
                hypot($0.box.midX-0.5,$0.box.midY-0.5) < hypot($1.box.midX-0.5,$1.box.midY-0.5)
            }), request != nil || row.box.insetBy(dx: -0.03, dy: -0.03).contains(CGPoint(x: 0.5, y: 0.5)) else {
                return "Enquadre o objeto no centro e repita o pedido quando ele aparecer identificado."
            }
            selection = row
        }
        loadArchive(); readyForBookmark = true
        let anchor = selection.flatMap { Self.depthTransform(for: $0.box, frame: frame, view: view).map { ARAnchor(name: "JarvisVisualBookmark", transform: $0) } }
        let epoch = run, renderer = renderer, sensor = CIImage(cvPixelBuffer: frame.capturedImage)
        let orientation = Self.orientation(for: view), aspect = view.bounds.width/max(1,view.bounds.height)
        worker.async { [weak self] in
            let result: (Data, [UInt8]?)? = autoreleasepool {
                guard let cg = renderer.image(sensor, orientation: orientation, aspect: aspect, maximum: 840),
                      let jpeg = UIImage(cgImage: cg).jpegData(compressionQuality: 0.74) else { return nil }
                return (jpeg, selection.flatMap { VisualPhotoRenderer.signature(cg, box: $0.box) })
            }
            Task { @MainActor [weak self] in
                guard let self, self.run == epoch else { return }
                self.readyForBookmark = false
                guard let (photo, sig) = result else { self.onAnnouncement?("Não consegui guardar a imagem. Tente novamente."); return }
                do {
                    var next = self.archive
                    if bench { next.bench = photo }
                    else if let row = selection {
                        let name = name ?? [row.title, row.color].compactMap { $0 }.joined(separator: " ")
                        let entry = VisualBookmark(name: name, label: row.label, color: row.color, jpeg: photo, signature: sig, anchor: anchor?.identifier, date: Date())
                        next.bookmarks.removeAll { $0.label == entry.label && $0.color == entry.color }
                        next.bookmarks.insert(entry, at: 0); next.bookmarks = Array(next.bookmarks.prefix(12))
                    }
                    let obsolete = Set(self.archive.bookmarks.compactMap(\.anchor)).subtracting(next.bookmarks.compactMap(\.anchor))
                    try self.save(next)
                    if let session = self.view?.session {
                        for old in session.currentFrame?.anchors ?? [] where obsolete.contains(old.identifier) { session.remove(anchor: old) }
                        if let anchor { session.add(anchor: anchor) }
                    }
                    self.onAnnouncement?(bench ? "Referência da bancada guardada." : "Foto e horário guardados.")
                } catch { self.onAnnouncement?("Não consegui salvar a foto no iPhone.") }
            }
        }
        return "Guardando a referência."
    }

    func measuredSearchPoint(frame: ARFrame, view: ARSCNView) -> SIMD3<Float>? {
        guard let target, let transform = Self.depthTransform(for: target, frame: frame, view: view) else { return nil }
        let point = transform.columns.3
        return SIMD3(point.x, point.y, point.z)
    }

    // Only anchor a remembered object when measured depth is available at its
    // actual detected pixel. A ray continuing to the wall would mark the wall.
    private static func depthTransform(for box: CGRect, frame: ARFrame, view: ARSCNView) -> simd_float4x4? {
        guard case .normal = frame.camera.trackingState, let depth = frame.smoothedSceneDepth ?? frame.sceneDepth else { return nil }
        let orientation = view.window?.windowScene?.interfaceOrientation ?? .portrait
        let display = frame.displayTransform(for: orientation, viewportSize: view.bounds.size)
        let uv = CGPoint(x: box.midX, y: box.midY).applying(display.inverted())
        guard (0..<1).contains(uv.x), (0..<1).contains(uv.y) else { return nil }
        let map = depth.depthMap, w = CVPixelBufferGetWidth(map), h = CVPixelBufferGetHeight(map)
        guard w > 0, h > 0, CVPixelBufferGetPixelFormatType(map) == kCVPixelFormatType_DepthFloat32 else { return nil }
        let x = Int(uv.x * CGFloat(w)), y = Int(uv.y * CGFloat(h))
        if let conf = depth.confidenceMap {
            guard CVPixelBufferGetWidth(conf) == w, CVPixelBufferGetHeight(conf) == h,
                  CVPixelBufferLockBaseAddress(conf,.readOnly) == kCVReturnSuccess else { return nil }
            defer { CVPixelBufferUnlockBaseAddress(conf,.readOnly) }
            guard let raw = CVPixelBufferGetBaseAddress(conf), raw.load(fromByteOffset: y * CVPixelBufferGetBytesPerRow(conf) + x, as: UInt8.self) >= 1 else { return nil }
        }
        guard CVPixelBufferLockBaseAddress(map,.readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(map,.readOnly) }
        guard let raw = CVPixelBufferGetBaseAddress(map) else { return nil }
        let meters = raw.load(fromByteOffset: y*CVPixelBufferGetBytesPerRow(map)+x*4, as: Float.self)
        guard meters.isFinite, (0.15...5.0).contains(meters) else { return nil }
        let k = frame.camera.intrinsics, size = frame.camera.imageResolution
        let camera = SIMD4((Float(uv.x*size.width)-k.columns.2.x)*meters/k.columns.0.x,
                           -(Float(uv.y*size.height)-k.columns.2.y)*meters/k.columns.1.y, -meters, 1)
        var pose = matrix_identity_float4x4; pose.columns.3 = frame.camera.transform * camera
        return pose
    }
}
