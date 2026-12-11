import ARKit
import AVFoundation
import Combine
import Foundation
import SceneKit
import Security
import UIKit

enum SpatialSoundCommand67: Equatable {
    case enable, mute, stop, repeatSound, localRain, search(String), play(Int)
    static func parse(_ text: String) -> Self? {
        let s = PhoneIntentPhrases.normalized(text)
        if ["som espacial", "ativar som espacial", "ativar sons do ambiente"].contains(s) { return .enable }
        if ["silenciar sons do ambiente", "desativar som espacial"].contains(s) { return .mute }
        if ["parar som", "parar o som"].contains(s) { return .stop }
        if ["repetir som", "repetir o som"].contains(s) { return .repeatSound }
        if ["tocar chuva", "tocar som de chuva local"].contains(s) { return .localRain }
        for prefix in ["buscar som de ", "buscar som ", "procurar som de "] where s.hasPrefix(prefix) {
            let query = String(s.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
            return query.isEmpty || ["de","do","da"].contains(query) ? nil : .search(String(query.prefix(100)))
        }
        if s.hasPrefix("tocar som ") {
            let n = String(s.dropFirst("tocar som ".count))
            let words = ["um": 1, "dois": 2, "tres": 3, "quatro": 4, "cinco": 5, "seis": 6]
            if let number = Int(n) ?? words[n], (1...6).contains(number) { return .play(number) }
        }
        return nil
    }
}

struct SpatialSoundChoice67: Identifiable, Codable, Equatable, Sendable {
    let id: String
    let title: String
    let author: String
    let license: String
    let sourceURL: URL?
    let previewURL: URL?
    var attribution: String { "\(title) — \(author) · \(license)" }
    var isLocal: Bool { id == "local-rain" || id == "local-portal" }
    static let local: [Self] = [
        .init(id: "local-rain", title: "Chuva suave (local)", author: "JARVIS / síntese procedural", license: "Gerado no dispositivo", sourceURL: nil, previewURL: nil),
        .init(id: "local-portal", title: "Portal (local)", author: "JARVIS / síntese procedural", license: "Gerado no dispositivo", sourceURL: nil, previewURL: nil)
    ]
}

enum SpatialSoundPolicy67 {
    static let maxPreviewBytes = 4 * 1024 * 1024
    static let maxSearchBytes = 512 * 1024
    static let maxCacheBytes = 24 * 1024 * 1024
    static let maxCacheItems = 8
    static let maxDuration = 30.0

    static func common(_ url: URL) -> Bool {
        url.scheme == "https" && url.user == nil && url.password == nil &&
        (url.port == nil || url.port == 443) && url.fragment == nil
    }
    static func preview(_ url: URL) -> Bool {
        guard common(url), url.query == nil, url.pathExtension.lowercased() == "mp3" else { return false }
        let pattern: String
        switch url.host?.lowercased() {
        case "cdn.freesound.org": pattern = #"^/previews/[0-9]+/[0-9]+_[0-9]+-(?:lq|hq)\.mp3$"#
        case "freesound.org": pattern = #"^/data/previews/[0-9]+/[0-9]+_[0-9]+-(?:lq|hq)\.mp3$"#
        default: return false
        }
        return url.path.range(of: pattern, options: .regularExpression) != nil
    }
    static func api(_ url: URL) -> Bool {
        common(url) && url.host == "freesound.org" && ["/apiv2/search","/apiv2/search/"].contains(url.path)
    }
    static func source(_ url: URL) -> Bool {
        common(url) && url.host == "freesound.org" && url.path.hasPrefix("/people/") &&
        url.path.contains("/sounds/") && url.query == nil
    }
    static func cc0(_ license: String) -> Bool {
        if license == "Creative Commons 0" { return true }
        guard let u = URL(string: license), ["http", "https"].contains(u.scheme ?? "") else { return false }
        return ["creativecommons.org", "www.creativecommons.org"].contains(u.host ?? "") &&
            ["/publicdomain/zero/1.0","/publicdomain/zero/1.0/"].contains(u.path) && u.user == nil && u.password == nil && u.query == nil
    }

    struct Entry: Equatable, Sendable { let id: String; let bytes: Int; let lastUsed: Date }
    /// Deterministic LRU with both a byte and item budget. Never trusts metadata to be nonnegative.
    static func retained(_ entries: [Entry], maxBytes: Int = maxCacheBytes, maxItems: Int = maxCacheItems) -> [Entry] {
        var bytes = 0
        var result: [Entry] = []
        for entry in entries.sorted(by: { $0.lastUsed == $1.lastUsed ? $0.id < $1.id : $0.lastUsed > $1.lastUsed }) {
            guard entry.bytes > 0, entry.bytes <= maxBytes - bytes, result.count < maxItems else { continue }
            result.append(entry); bytes += entry.bytes
        }
        return result
    }
}

enum SpatialSoundError67: LocalizedError {
    case missingKey, unsafeSource, tooLarge, response(Int), invalidAudio
    var errorDescription: String? {
        switch self {
        case .missingKey: return "Configure a chave Freesound no dispositivo para buscar. Chuva e portal locais continuam disponíveis."
        case .unsafeSource: return "A origem do som não passou pela validação."
        case .tooLarge: return "O som excede o limite de tamanho ou duração."
        case .response(let code): return code == 401 || code == 403 ? "A chave Freesound não foi aceita." : code == 429 ? "Limite Freesound atingido. Tente mais tarde." : "Freesound indisponível (HTTP \(code))."
        case .invalidAudio: return "O arquivo recebido não é um áudio compatível."
        }
    }
}

/// Optional device-local credential. No plist, UserDefaults, query-string token or logging.
enum SpatialSoundKey67 {
    private static let service = "io.jarvis.spatialSound67"
    private static let account = "freesound-api-key"
    static func read() -> String? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service, kSecAttrAccount as String: account,
            kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data, let value = String(data: data, encoding: .utf8), !value.isEmpty else { return nil }
        return value
    }
    @discardableResult static func save(_ value: String?) -> Bool {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service, kSecAttrAccount as String: account]
        let key = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if key.isEmpty { let status = SecItemDelete(query as CFDictionary); return status == errSecSuccess || status == errSecItemNotFound }
        guard key.count <= 256, key.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) }) else { return false }
        let data = Data(key.utf8)
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecSuccess { return true }
        guard status == errSecItemNotFound else { return false }
        var insert = query
        insert[kSecValueData as String] = data
        insert[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(insert as CFDictionary, nil) == errSecSuccess
    }
}

protocol SpatialSoundTransport67: Sendable {
    func fetch(_ request: URLRequest, maxBytes: Int) async throws -> Data
}

private final class SoundRedirect67: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    let api: Bool
    init(api: Bool) { self.api = api }
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        guard let url = request.url, api ? SpatialSoundPolicy67.api(url) : SpatialSoundPolicy67.preview(url) else { completionHandler(nil); return }
        // API credentials may only remain on the exact, allowlisted Freesound API host/path.
        completionHandler(request)
    }
}

struct SpatialSoundHTTP67: SpatialSoundTransport67 {
    func fetch(_ request: URLRequest, maxBytes: Int) async throws -> Data {
        guard let url = request.url, SpatialSoundPolicy67.api(url) || SpatialSoundPolicy67.preview(url) else { throw SpatialSoundError67.unsafeSource }
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil; config.httpCookieStorage = nil
        config.timeoutIntervalForRequest = 20; config.timeoutIntervalForResource = 35
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let redirect = SoundRedirect67(api: SpatialSoundPolicy67.api(url))
        let (stream, response) = try await session.bytes(for: request, delegate: redirect)
        guard let http = response as? HTTPURLResponse else { throw SpatialSoundError67.unsafeSource }
        guard (200...299).contains(http.statusCode) else { throw SpatialSoundError67.response(http.statusCode) }
        guard let final = response.url, redirect.api ? SpatialSoundPolicy67.api(final) : SpatialSoundPolicy67.preview(final) else { throw SpatialSoundError67.unsafeSource }
        guard response.expectedContentLength <= Int64(maxBytes) else { throw SpatialSoundError67.tooLarge }
        var data = Data(); data.reserveCapacity(min(maxBytes, 64 * 1024))
        for try await byte in stream {
            if data.count % 8192 == 0 { try Task.checkCancellation() }
            guard data.count < maxBytes else { throw SpatialSoundError67.tooLarge }
            data.append(byte)
        }
        return data
    }
}

actor SpatialSoundLibrary67 {
    private let transport: any SpatialSoundTransport67
    private let keyProvider: @Sendable () -> String?
    private let directory: URL
    private struct Record: Codable { let choice: SpatialSoundChoice67; var lastUsed: Date }
    init(transport: any SpatialSoundTransport67 = SpatialSoundHTTP67(),
         keyProvider: @escaping @Sendable () -> String? = { SpatialSoundKey67.read() }, directory: URL? = nil) {
        self.transport = transport; self.keyProvider = keyProvider
        self.directory = directory ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("SpatialSound67", isDirectory: true)
    }
    func search(_ query: String) async throws -> [SpatialSoundChoice67] {
        guard let key = keyProvider(), !key.isEmpty else { throw SpatialSoundError67.missingKey }
        var components = URLComponents(string: "https://freesound.org/apiv2/search/")!
        // A translation is a query aid, never a locally fabricated search result.
        let translated = ["chuva": "rain", "floresta": "forest", "passaros": "birds", "vento": "wind", "mar": "ocean", "fogo": "fire", "portal": "portal"]
        let bounded = String(query.prefix(100)).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !bounded.isEmpty else { return [] }
        components.queryItems = [URLQueryItem(name: "query", value: translated[bounded] ?? bounded),
            .init(name: "filter", value: "license:\"Creative Commons 0\" duration:[0.1 TO 30] is_explicit:false"),
            .init(name: "fields", value: "id,name,username,license,url,previews,duration"),
            .init(name: "page_size", value: "6"), .init(name: "group_by_pack", value: "1")]
        var request = URLRequest(url: components.url!); request.setValue("Token \(key)", forHTTPHeaderField: "Authorization")
        let data = try await transport.fetch(request, maxBytes: SpatialSoundPolicy67.maxSearchBytes)
        guard data.count <= SpatialSoundPolicy67.maxSearchBytes else { throw SpatialSoundError67.tooLarge }
        return try Self.decodeResults(data)
    }
    static func decodeResults(_ data: Data) throws -> [SpatialSoundChoice67] {
        struct Response: Decodable { let results: [Sound] }
        struct Sound: Decodable { let id: Int; let name: String; let username: String; let license: String; let url: URL; let previews: [String: URL]; let duration: Double }
        var seen = Set<Int>()
        return try JSONDecoder().decode(Response.self, from: data).results.prefix(6).compactMap { sound in
            guard sound.id > 0, seen.insert(sound.id).inserted, sound.duration.isFinite,
                  sound.duration > 0, sound.duration <= SpatialSoundPolicy67.maxDuration,
                  SpatialSoundPolicy67.cc0(sound.license), SpatialSoundPolicy67.source(sound.url),
                  let preview = sound.previews["preview-lq-mp3"] ?? sound.previews["preview-hq-mp3"], SpatialSoundPolicy67.preview(preview) else { return nil }
            return .init(id: "freesound-\(sound.id)", title: String(sound.name.prefix(100)), author: String(sound.username.prefix(80)), license: "CC0 1.0", sourceURL: sound.url, previewURL: preview)
        }
    }
    func file(for choice: SpatialSoundChoice67) async throws -> URL {
        guard choice.isLocal || (choice.id.hasPrefix("freesound-") && Int(choice.id.dropFirst(10)).map({ $0 > 0 }) == true &&
            choice.license == "CC0 1.0" && choice.previewURL.map(SpatialSoundPolicy67.preview) == true && choice.sourceURL.map(SpatialSoundPolicy67.source) == true) else { throw SpatialSoundError67.unsafeSource }
        try Task.checkCancellation()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let target = directory.appendingPathComponent(choice.id + ".caf")
        let metadata = directory.appendingPathComponent(choice.id + ".json")
        if FileManager.default.fileExists(atPath: target.path), FileManager.default.fileExists(atPath: metadata.path),
           let bytes = try? target.resourceValues(forKeys: [.fileSizeKey]).fileSize, bytes > 0, bytes <= SpatialSoundPolicy67.maxCacheBytes {
            try persist(choice, at: metadata); try prune(); return target
        }
        if choice.isLocal {
            try Self.procedural(choice.id, to: target)
        } else {
            let data = try await transport.fetch(URLRequest(url: choice.previewURL!), maxBytes: SpatialSoundPolicy67.maxPreviewBytes)
            try Task.checkCancellation()
            guard !data.isEmpty, data.count <= SpatialSoundPolicy67.maxPreviewBytes else { throw SpatialSoundError67.tooLarge }
            let temporary = directory.appendingPathComponent(UUID().uuidString + ".mp3")
            defer { try? FileManager.default.removeItem(at: temporary) }
            try data.write(to: temporary, options: .atomic)
            try Self.mono(temporary, to: target)
        }
        do { try Task.checkCancellation(); try persist(choice, at: metadata); try prune() }
        catch { try? FileManager.default.removeItem(at: target); try? FileManager.default.removeItem(at: metadata); throw error }
        return target
    }
    private func persist(_ choice: SpatialSoundChoice67, at url: URL) throws {
        try JSONEncoder().encode(Record(choice: choice, lastUsed: Date())).write(to: url, options: .atomic)
    }
    private func prune() throws {
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileSizeKey])
        var entries: [SpatialSoundPolicy67.Entry] = []
        for url in files where url.pathExtension == "caf" {
            let id = url.deletingPathExtension().lastPathComponent
            let meta = directory.appendingPathComponent(id + ".json")
            let record = (try? Data(contentsOf: meta)).flatMap { try? JSONDecoder().decode(Record.self, from: $0) }
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            entries.append(.init(id: id, bytes: size, lastUsed: record?.lastUsed ?? .distantPast))
        }
        let keep = Set(SpatialSoundPolicy67.retained(entries).map(\.id))
        for url in files where ["caf", "json"].contains(url.pathExtension) && !keep.contains(url.deletingPathExtension().lastPathComponent) { try FileManager.default.removeItem(at: url) }
    }
    private static func write(_ samples: [Float], to url: URL) throws {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 24000, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let channel = buffer.floatChannelData?[0] else { throw SpatialSoundError67.invalidAudio }
        buffer.frameLength = buffer.frameCapacity
        for i in samples.indices { channel[i] = samples[i] }
        let temporary = url.deletingLastPathComponent().appendingPathComponent(UUID().uuidString + ".caf")
        defer { try? FileManager.default.removeItem(at: temporary) }
        let file = try AVAudioFile(forWriting: temporary, settings: format.settings)
        try file.write(from: buffer)
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
        try FileManager.default.moveItem(at: temporary, to: url)
    }
    private static func mono(_ source: URL, to target: URL) throws {
        let file = try AVAudioFile(forReading: source, commonFormat: .pcmFormatFloat32, interleaved: false)
        let format = file.processingFormat, rate = format.sampleRate
        guard rate.isFinite, rate >= 8000, rate <= 96000, (1...2).contains(format.channelCount), file.length > 0,
              Double(file.length) / rate <= SpatialSoundPolicy67.maxDuration + 0.1 else { throw SpatialSoundError67.tooLarge }
        guard let input = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length)) else { throw SpatialSoundError67.invalidAudio }
        try file.read(into: input)
        guard let channels = input.floatChannelData, input.frameLength > 0 else { throw SpatialSoundError67.invalidAudio }
        let count = min(720000, Int(Double(input.frameLength) * 24000 / rate))
        guard count > 0 else { throw SpatialSoundError67.invalidAudio }
        var output = [Float](repeating: 0, count: count)
        for i in 0..<count {
            let position = Double(i) * rate / 24000, first = min(Int(input.frameLength) - 1, Int(position)), next = min(Int(input.frameLength) - 1, first + 1)
            var value: Float = 0
            for channel in 0..<Int(format.channelCount) { value += channels[channel][first] + Float(position - Double(first)) * (channels[channel][next] - channels[channel][first]) }
            value /= Float(format.channelCount)
            output[i] = value.isFinite ? max(-1, min(1, value)) : 0
        }
        try write(output, to: target)
    }
    private static func procedural(_ id: String, to target: URL) throws {
        let count = 72000
        var samples = [Float](repeating: 0, count: count), random: UInt32 = 0x6713ABCD
        var low: Float = 0
        for i in 0..<count {
            let t = Double(i) / 24000
            random = random &* 1664525 &+ 1013904223
            let noise = Float(Double(random) / Double(UInt32.max) * 2 - 1)
            low = low * 0.95 + noise * 0.05
            let fade = Float(min(1, Double(min(i, count - 1 - i)) / 600))
            if id == "local-rain" { samples[i] = fade * (noise * 0.13 + low * 0.12) }
            else { samples[i] = fade * (Float(sin(2 * .pi * 110 * t) * 0.11 + sin(2 * .pi * 165 * t) * 0.04) + low * 0.12) }
        }
        try write(samples, to: target)
    }
}

/// Uses the AR view's SceneKit audio graph and the owner's already-active audio session.
/// Never changes AVAudioSession, acquires a microphone, or creates another ARSession.
@MainActor final class SpatialSound67: ObservableObject {
    @Published private(set) var enabled = false
    @Published private(set) var isPresented = false
    @Published private(set) var choices = SpatialSoundChoice67.local
    @Published private(set) var status = "Sons locais disponíveis."
    @Published private(set) var isSearching = false
    @Published private(set) var isDownloading = false
    @Published private(set) var playingTitle: String?
    @Published private(set) var repeating = false
    private let library: SpatialSoundLibrary67
    private weak var view: ARSCNView?
    private weak var previousListener: SCNNode?
    private let listener = SCNNode()
    private var emitter: SCNNode?
    private var portalEmitter: SCNNode?
    private var searchTask: Task<Void, Never>?
    private var playbackTask: Task<Void, Never>?
    private var portalTask: Task<Void, Never>?
    private var currentChoice: SpatialSoundChoice67?
    private var portalID: UUID?
    private var portalSuppressed = false
    private var lastUpdate: TimeInterval = -.infinity
    private var playbackGeneration = UUID()
    private var searchGeneration = UUID()
    private var interruptionObserver: NSObjectProtocol?
    init(library: SpatialSoundLibrary67 = SpatialSoundLibrary67()) {
        self.library = library; listener.name = "sound67-listener"
        interruptionObserver = NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(), queue: .main) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  AVAudioSession.InterruptionType(rawValue: raw) == .began else { return }
            MainActor.assumeIsolated {
                guard let self else { return }
                self.suspend()
                self.status = "Sons pausados após interrupção de áudio."
            }
        }
    }
    deinit {
        if let interruptionObserver { NotificationCenter.default.removeObserver(interruptionObserver) }
        searchTask?.cancel(); playbackTask?.cancel(); portalTask?.cancel()
    }

    func handle(text: String, view: ARSCNView) -> String? {
        guard let command = SpatialSoundCommand67.parse(text) else { return nil }
        switch command {
        case .enable: enable(view: view)
        case .mute: suspend(); status = "Sons do ambiente silenciados."
        case .stop: stop()
        case .repeatSound: setRepeating(true, view: view)
        case .localRain: choices = SpatialSoundChoice67.local; play(number: 1, view: view)
        case .search(let query): search(query: query)
        case .play(let number): play(number: number, view: view)
        }
        return status
    }
    func enable(view: ARSCNView) {
        attach(view); enabled = true; isPresented = true; portalSuppressed = false
        if choices.isEmpty { choices = SpatialSoundChoice67.local }
        status = "Som espacial ativo. Escolha chuva ou portal; diga tocar som 1 ou buscar som de chuva."
    }
    private func attach(_ newView: ARSCNView) {
        guard view !== newView else { return }
        if let old = view, old.audioListener === listener { old.audioListener = previousListener }
        listener.removeFromParentNode(); previousListener = newView.audioListener
        view = newView; newView.scene.rootNode.addChildNode(listener); newView.audioListener = listener
        if let frame = newView.session.currentFrame {
            listener.simdTransform = simd_inverse(frame.camera.viewMatrix(for: newView.window?.windowScene?.interfaceOrientation ?? .portrait))
        }
    }
    func search(query: String) {
        searchTask?.cancel(); let generation = UUID(); searchGeneration = generation
        isPresented = true; isSearching = true; status = "Buscando sons CC0 no Freesound…"
        searchTask = Task { [weak self, library] in
            do {
                let results = try await library.search(query)
                try Task.checkCancellation()
                guard let self, self.searchGeneration == generation else { return }
                self.choices = results; self.isSearching = false; self.searchTask = nil
                self.status = results.isEmpty ? "Nenhum som CC0 compatível encontrado. Diga som espacial para os locais." : "\(results.count) sons CC0 encontrados. Diga tocar som 1."
            } catch {
                guard !Task.isCancelled, let self, self.searchGeneration == generation else { return }
                self.isSearching = false; self.searchTask = nil
                self.status = Self.message(error)
            }
        }
    }
    func play(number: Int, view: ARSCNView) {
        guard number > 0, number <= choices.count else { status = "Escolha um dos sons listados."; return }
        play(choices[number - 1], view: view)
    }
    func play(_ choice: SpatialSoundChoice67, view: ARSCNView) {
        attach(view); enabled = true; isPresented = true; playbackTask?.cancel(); emitter?.removeAllAudioPlayers(); emitter?.removeFromParentNode(); emitter = nil
        let generation = UUID(); playbackGeneration = generation
        currentChoice = choice; playingTitle = nil; isDownloading = true; status = "Preparando \(choice.title)…"
        // Fix the emitter to the world location at selection time, not to the user's head.
        let orientation = view.window?.windowScene?.interfaceOrientation ?? .portrait
        let transform = view.session.currentFrame.map { simd_inverse($0.camera.viewMatrix(for: orientation)) } ?? matrix_identity_float4x4
        let point = transform * SIMD4<Float>(0.65, 0, -1.6, 1)
        playbackTask = Task { [weak self, weak view, library] in
            do {
                let url = try await library.file(for: choice); try Task.checkCancellation()
                guard let self, let view, self.enabled, self.playbackGeneration == generation else { return }
                let node = SCNNode(); node.name = "sound67-selected"; node.simdPosition = SIMD3(point.x, point.y, point.z)
                self.emitter = node; view.scene.rootNode.addChildNode(node)
                try self.install(url, node: node, loop: self.repeating, generation: generation)
                self.isDownloading = false; self.playbackTask = nil; self.playingTitle = choice.title
                self.status = choice.attribution
            } catch {
                guard !Task.isCancelled, let self, self.playbackGeneration == generation else { return }
                self.emitter?.removeAllAudioPlayers(); self.emitter?.removeFromParentNode(); self.emitter = nil
                self.isDownloading = false; self.playbackTask = nil; self.playingTitle = nil; self.status = Self.message(error)
            }
        }
    }
    private func install(_ url: URL, node: SCNNode, loop: Bool, generation: UUID?, volume: Float = 0.45) throws {
        guard let source = SCNAudioSource(url: url) else { throw SpatialSoundError67.invalidAudio }
        source.isPositional = true; source.shouldStream = false; source.loops = loop; source.volume = volume; source.load()
        let player = SCNAudioPlayer(source: source)
        if let generation, !loop {
            player.didFinishPlayback = { [weak self, weak node] in
                Task { @MainActor in
                    guard let self, self.playbackGeneration == generation else { return }
                    node?.removeFromParentNode(); self.emitter = nil; self.playingTitle = nil
                }
            }
        }
        node.addAudioPlayer(player)
    }
    func setRepeating(_ value: Bool, view: ARSCNView) {
        repeating = value
        if let choice = currentChoice { play(choice, view: view) }
        else { status = value ? "Repetição ativada. Escolha um som." : "Repetição desativada." }
    }
    /// At most 10 Hz; called with the existing shared-camera frame, on MainActor.
    func update(frame: ARFrame, view: ARSCNView) {
        guard enabled, frame.timestamp - lastUpdate >= 0.1 || frame.timestamp < lastUpdate else { return }
        lastUpdate = frame.timestamp; attach(view)
        guard case .normal = frame.camera.trackingState else { emitter?.isPaused = true; portalEmitter?.isPaused = true; return }
        emitter?.isPaused = false; portalEmitter?.isPaused = false
        listener.simdTransform = simd_inverse(frame.camera.viewMatrix(for: view.window?.windowScene?.interfaceOrientation ?? .portrait))
        let anchor = frame.anchors.first { $0.name == "JarvisWallPortal" }
        guard !portalSuppressed, let anchor else { clearPortal(); return }
        if portalID == anchor.identifier { portalEmitter?.simdTransform = anchor.transform; return }
        clearPortal(); portalID = anchor.identifier
        let node = SCNNode(); node.name = "sound67-portal"; node.simdTransform = anchor.transform
        portalEmitter = node; view.scene.rootNode.addChildNode(node)
        let id = anchor.identifier
        portalTask = Task { [weak self, weak node, library] in
            do {
                let url = try await library.file(for: SpatialSoundChoice67.local[1]); try Task.checkCancellation()
                guard let self, let node, self.enabled, self.portalID == id else { return }
                try self.install(url, node: node, loop: true, generation: nil, volume: 0.22); self.portalTask = nil
            } catch {
                // Keep the library status useful; a subsequent frame may retry a failed local effect.
                if !Task.isCancelled, let self, self.portalID == id { self.clearPortal() }
            }
        }
    }
    private func clearPortal() {
        portalTask?.cancel(); portalTask = nil; portalEmitter?.removeAllAudioPlayers(); portalEmitter?.removeFromParentNode(); portalEmitter = nil; portalID = nil
    }
    func stop() {
        playbackGeneration = UUID(); searchGeneration = UUID(); playbackTask?.cancel(); playbackTask = nil
        searchTask?.cancel(); searchTask = nil; isSearching = false; isDownloading = false
        emitter?.removeAllAudioPlayers(); emitter?.removeFromParentNode(); emitter = nil
        clearPortal(); portalSuppressed = true; playingTitle = nil; currentChoice = nil; status = "Som parado."
    }
    func suspend() {
        stop(); enabled = false; isPresented = false; lastUpdate = -.infinity
        if let view, view.audioListener === listener { view.audioListener = previousListener }
        listener.removeFromParentNode(); previousListener = nil; view = nil
    }
    private static func message(_ error: Error) -> String {
        (error as? SpatialSoundError67)?.errorDescription ?? "Não foi possível carregar o som. Verifique a conexão e tente novamente."
    }
}
