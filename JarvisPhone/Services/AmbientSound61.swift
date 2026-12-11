import AVFoundation
import Combine
import CoreML
import SoundAnalysis

struct AmbientSoundEvidence61: Equatable, Sendable {
    let title: String
    let detail: String
    let confidence: Double
    let date: Date
    let species: Bool

    func isRecent(at now: Date) -> Bool {
        (0...35).contains(now.timeIntervalSince(date))
    }
}

@MainActor final class AmbientSound61: ObservableObject {
    static let shared = AmbientSound61()
    @Published private(set) var latest: AmbientSoundEvidence61?
    private(set) var enabled = false
    var onCaptureModeChanged: (() -> Void)?
    private var expiry: Task<Void, Never>?

    func setEnabled(_ value: Bool) {
        guard value != enabled else { return }
        enabled = value
        AmbientCapture61.shared.setEnabled(value)
        onCaptureModeChanged?()
        expiry?.cancel()
        latest = nil
    }

    fileprivate func receive(_ item: AmbientSoundEvidence61, epoch: UInt64) {
        guard enabled, item.isRecent(at: Date()), AmbientCapture61.shared.accepts(epoch) else { return }
        if let latest {
            let elapsed = item.date.timeIntervalSince(latest.date)
            // The general classifier can report a chirp just after the species model.
            if elapsed < -0.01 || (elapsed < 3 && latest.species && !item.species) { return }
        }
        latest = item
        expiry?.cancel()
        expiry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, 35 + item.date.timeIntervalSinceNow)))
            guard !Task.isCancelled, self?.latest == item else { return }
            self?.latest = nil
        }
    }

    func answer() -> String {
        guard enabled else { return "A escuta de sons do Vida Real está desativada." }
        if let latest, latest.isRecent(at: Date()) {
            return latest.species ? "O canto parece ser de \(latest.title) (\(latest.detail))."
                : "O som recente se parece com \(latest.title.lowercased())."
        }
        guard AmbientCapture61.shared.hasMicrophone else {
            return "Não há uma identificação recente. A escuta precisa do microfone do Oi Jarvis ativo."
        }
        return "Ainda não identifiquei um som recente com confiança."
    }
}

/// Receives the *existing* wake tap. Stores one three-second mono window in RAM.
/// A busy classifier drops entire windows. The tap never waits for either model.
final class AmbientCapture61: @unchecked Sendable {
    static let shared = AmbientCapture61()
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "jarvis.ambient.local-models", qos: .utility)
    private let analysis = AmbientAnalyzer61()
    private var enabled = false
    private var microphone = false
    private var outputPaused = false
    private var epoch: UInt64 = 0
    private var rate = 0.0
    private var samples = [Float]()
    private var inFlight = false

    var hasMicrophone: Bool {
        lock.lock(); defer { lock.unlock() }
        return microphone
    }

    func setEnabled(_ value: Bool) { configure(enabled: value) }
    func setMicrophone(_ value: Bool) { configure(microphone: value, paused: false) }
    func setOutputPaused(_ value: Bool) { configure(paused: value) }

    private func configure(enabled newEnabled: Bool? = nil, microphone newMicrophone: Bool? = nil, paused: Bool? = nil) {
        lock.lock()
        let listening = newEnabled ?? enabled, live = newMicrophone ?? microphone
        let suppress = paused ?? outputPaused
        guard listening != enabled || live != microphone || suppress != outputPaused else { lock.unlock(); return }
        enabled = listening
        microphone = live
        outputPaused = suppress
        epoch &+= 1
        samples.removeAll()
        rate = 0
        // Enqueue under the same lock as append, so older reset jobs cannot wipe a new stream.
        queue.async { [analysis] in analysis.reset(unloadModel: !listening) }
        lock.unlock()
    }

    fileprivate func accepts(_ generation: UInt64) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return enabled && microphone && !outputPaused && generation == epoch
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock(); defer { lock.unlock() }
        let sampleRate = buffer.format.sampleRate
        guard enabled, microphone, !outputPaused, (8_000...192_000).contains(sampleRate),
              !buffer.format.isInterleaved, let mono = buffer.floatChannelData?[0] else { return }
        let required = Int((sampleRate * 3).rounded())
        if rate != sampleRate {
            rate = sampleRate
            samples.removeAll()
            samples.reserveCapacity(required)
        }
        var offset = 0
        while offset < Int(buffer.frameLength) {
            let count = min(required - samples.count, Int(buffer.frameLength) - offset)
            samples.append(contentsOf: UnsafeBufferPointer(start: mono + offset, count: count))
            offset += count
            guard samples.count == required else { continue }
            if !inFlight {
                let window = samples, session = epoch, end = Date()
                inFlight = true
                queue.async { [self] in
                    if accepts(session) {
                        autoreleasepool { analysis.process(window, rate: sampleRate, end: end, epoch: session) }
                    }
                    lock.lock(); inFlight = false; lock.unlock()
                }
            }
            samples.removeAll(keepingCapacity: true)
        }
    }
}

final class AmbientAnalyzer61: @unchecked Sendable {
    private var analyzer: SNAudioStreamAnalyzer?
    private var observer: AmbientObserver61?
    private var position: AVAudioFramePosition = 0
    private var streamStart = Date.distantPast
    private var bird: BirdClassifier61?
    private var loadFailed = false
    private var vote = BirdVote61()

    func reset(unloadModel: Bool) {
        analyzer?.removeAllRequests()
        analyzer = nil
        observer = nil
        position = 0
        vote = BirdVote61()
        if unloadModel { bird = nil; loadFailed = false }
    }

    func process(_ samples: [Float], rate: Double, end: Date, epoch: UInt64) {
        guard let pcm = Self.resample(samples, from: rate) else { return }
        let expectedEnd = streamStart.addingTimeInterval(Double(position) / 32_000 + 3)
        if analyzer == nil || abs(end.timeIntervalSince(expectedEnd)) > 0.5 {
            reset(unloadModel: false)
            streamStart = end.addingTimeInterval(-3)
            let stream = SNAudioStreamAnalyzer(format: pcm.format)
            let receiver = AmbientObserver61(start: streamStart, epoch: epoch)
            if let request = try? SNClassifySoundRequest(classifierIdentifier: .version1) {
                request.overlapFactor = 0.25
                do {
                    try stream.add(request, withObserver: receiver)
                    observer = receiver
                    analyzer = stream
                } catch { /* BirdNET can continue independently. */ }
            }
        }
        analyzer?.analyze(pcm, atAudioFramePosition: position)
        position += AVAudioFramePosition(pcm.frameLength)
        guard AmbientCapture61.shared.accepts(epoch),
              ProcessInfo.processInfo.thermalState.rawValue < ProcessInfo.ThermalState.serious.rawValue,
              !loadFailed, samples.contains(where: { abs($0) > 0.0001 }) else { return }
        if bird == nil {
            do { bird = try BirdClassifier61(bundle: .main) }
            catch { loadFailed = true; return }
        }
        guard let scores = try? bird?.candidate(pcm), let verified = vote.consider(scores, at: end) else { return }
        Task { @MainActor in AmbientSound61.shared.receive(verified, epoch: epoch) }
    }

    /// AVAudioConverter applies an anti-alias filter. Engine route rates are commonly 44.1 or 48 kHz.
    static func resample(_ samples: [Float], from rate: Double) -> AVAudioPCMBuffer? {
        guard let src = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
              let dst = AVAudioFormat(standardFormatWithSampleRate: 32_000, channels: 1),
              let input = AVAudioPCMBuffer(pcmFormat: src, frameCapacity: AVAudioFrameCount(samples.count)),
              let data = input.floatChannelData?[0] else { return nil }
        input.frameLength = input.frameCapacity
        samples.withUnsafeBufferPointer { if let base = $0.baseAddress { data.update(from: base, count: $0.count) } }
        if rate == 32_000 { return input }
        guard let converter = AVAudioConverter(from: src, to: dst),
              let output = AVAudioPCMBuffer(pcmFormat: dst, frameCapacity: 96_000) else { return nil }
        converter.primeMethod = .none
        var sent = false
        var error: NSError?
        let status = converter.convert(to: output, error: &error) { _, state in
            if sent { state.pointee = .endOfStream; return nil }
            sent = true; state.pointee = .haveData; return input
        }
        return status != .error && output.frameLength == 96_000 ? output : nil
    }
}

private final class AmbientObserver61: NSObject, SNResultsObserving {
    let start: Date
    let epoch: UInt64
    init(start: Date, epoch: UInt64) { self.start = start; self.epoch = epoch }

    func request(_ request: SNRequest, didProduce result: SNResult) {
        guard let result = result as? SNClassificationResult, let top = result.classifications.first,
              top.confidence >= 0.65, let name = Self.titles[top.identifier] else { return }
        let date = start.addingTimeInterval(CMTimeRangeGetEnd(result.timeRange).seconds)
        let item = AmbientSoundEvidence61(title: name, detail: "Sound Analysis · iPhone",
                                          confidence: top.confidence, date: date, species: false)
        let session = epoch
        Task { @MainActor in AmbientSound61.shared.receive(item, epoch: session) }
    }

    // Speech from the question itself must not replace the sound being asked about.
    private static let titles = [
        "bird": "Ave", "bird_vocalization": "Canto de ave", "bird_chirp_tweet": "Pio de ave",
        "bird_squawk": "Chamado de ave", "owl_hoot": "Canto de coruja", "rooster_crow": "Canto de galo",
        "pigeon_dove_coo": "Arrulho de pomba", "duck_quack": "Grasnar de pato",
        "dog": "Cachorro", "dog_bark": "Latido", "dog_bow_wow": "Latido", "dog_howl": "Uivo",
        "dog_growl": "Rosnado", "cat_meow": "Miado", "cat_purr": "Ronronar", "cow_moo": "Mugido",
        "insect": "Inseto", "cricket_chirp": "Canto de grilo", "frog_croak": "Coaxar",
        "wind": "Vento", "wind_rustling_leaves": "Vento nas folhas", "rain": "Chuva",
        "raindrop": "Pingos de chuva", "thunderstorm": "Trovoada", "thunder": "Trovão",
        "stream_burbling": "Água corrente", "sea_waves": "Ondas", "fire_crackle": "Fogo crepitando",
        "door_bell": "Campainha", "door_slam": "Porta batendo", "knock": "Batida na porta",
        "glass_breaking": "Vidro quebrando", "keys_jangling": "Chaves", "dishes_pots_pans": "Louça ou panelas",
        "typing_computer_keyboard": "Digitação", "blender": "Liquidificador", "vacuum_cleaner": "Aspirador",
        "telephone": "Telefone", "telephone_bell_ringing": "Telefone tocando", "ringtone": "Toque de telefone",
        "alarm_clock": "Despertador", "smoke_detector": "Alarme de fumaça", "siren": "Sirene",
        "police_siren": "Sirene", "ambulance_siren": "Sirene", "fire_engine_siren": "Sirene",
        "car_horn": "Buzina", "reverse_beeps": "Aviso de marcha a ré", "traffic_noise": "Trânsito",
        "car_passing_by": "Carro passando", "motorcycle": "Motocicleta", "engine": "Motor",
        "engine_accelerating_revving": "Motor acelerando", "train": "Trem", "airplane": "Avião",
        "helicopter": "Helicóptero", "chainsaw": "Motosserra", "drill": "Furadeira",
        "fireworks": "Fogos de artifício", "clapping": "Palmas", "applause": "Aplausos",
        "music": "Música", "guitar": "Guitarra ou violão", "acoustic_guitar": "Violão",
        "piano": "Piano", "drum": "Tambor", "bell": "Sino", "beep": "Bipe", "person_walking": "Passos",
        "laughter": "Risada", "baby_laughter": "Risada de bebê", "baby_crying": "Choro de bebê",
        "cough": "Tosse", "sneeze": "Espirro", "snoring": "Ronco", "whistling": "Assobio",
        "person_running": "Passos de corrida", "crowd": "Multidão", "cheering": "Torcida",
        "dog_whimper": "Ganido", "goose_honk": "Grasnar de ganso", "chicken_cluck": "Cacarejo",
        "horse_neigh": "Relincho", "pig_oink": "Grunhido de porco", "sheep_bleat": "Balido",
        "bee_buzz": "Zumbido de abelha", "mosquito_buzz": "Zumbido de mosquito", "fly_buzz": "Zumbido de mosca",
        "waterfall": "Cachoeira", "water": "Água", "liquid_dripping": "Goteira", "boiling": "Água fervendo",
        "church_bell": "Sino de igreja", "bicycle_bell": "Campainha de bicicleta", "wind_chime": "Sino de vento",
        "electric_guitar": "Guitarra elétrica", "violin_fiddle": "Violino", "flute": "Flauta",
        "firecracker": "Estalo de rojão", "emergency_vehicle": "Veículo de emergência", "truck": "Caminhão",
        "bus": "Ônibus", "engine_starting": "Motor ligando", "engine_idling": "Motor em marcha lenta",
        "train_whistle": "Apito de trem", "train_horn": "Buzina de trem", "vehicle_skidding": "Derrapagem",
        "lawn_mower": "Cortador de grama", "power_tool": "Ferramenta elétrica", "hammer": "Martelada",
        "door_sliding": "Porta de correr", "microwave_oven": "Micro-ondas", "water_tap_faucet": "Torneira",
        "toilet_flush": "Descarga", "hair_dryer": "Secador de cabelo", "mechanical_fan": "Ventilador",
        "liquid_pouring": "Líquido sendo servido", "glass_clink": "Tilintar de vidro",
        "coin_dropping": "Moeda caindo", "cutlery_silverware": "Talheres", "frying_food": "Fritura"
    ]
}

struct BirdCandidate61 {
    let title: String
    let scientific: String
    let score: Double
    let runnerUp: Double
}

struct BirdVote61 {
    private var previous: (String, Date)?
    mutating func consider(_ candidate: BirdCandidate61, at date: Date) -> AmbientSoundEvidence61? {
        let margin = candidate.score - candidate.runnerUp
        guard candidate.score.isFinite, candidate.score >= 0.45, margin >= 0.09 else { previous = nil; return nil }
        let repeated = previous.map { $0.0 == candidate.scientific && (2...7).contains(date.timeIntervalSince($0.1)) } ?? false
        previous = (candidate.scientific, date)
        guard repeated || (candidate.score >= 0.75 && margin >= 0.15) else { return nil }
        return AmbientSoundEvidence61(title: candidate.title, detail: candidate.scientific,
                                      confidence: candidate.score, date: date, species: true)
    }
}

/// Official BirdNET+ 3.0.1 Core ML export (32 kHz mono, three seconds, independent class scores).
final class BirdClassifier61 {
    private let model: MLModel
    private let inputName: String
    private let outputName: String
    private let labels: [(title: String, scientific: String)?]
    private let input: MLMultiArray

    init(bundle: Bundle) throws {
        let compiled = bundle.url(forResource: "BirdSound61", withExtension: "mlmodelc")
        let source = bundle.url(forResource: "BirdSound61", withExtension: "mlpackage")
        guard let url = compiled ?? source,
              let table = bundle.url(forResource: "BirdSound61Labels", withExtension: "tsv") else {
            throw CocoaError(.fileNoSuchFile)
        }
        let location = compiled != nil ? url : try MLModel.compileModel(at: url)
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .cpuAndNeuralEngine
        model = try MLModel(contentsOf: location, configuration: configuration)
        let rows = try String(contentsOf: table, encoding: .utf8).split(separator: "\n")
        labels = rows.map { row in
            let parts = row.split(separator: "\t", omittingEmptySubsequences: false)
            guard parts.count == 2, !parts[0].isEmpty else { return nil }
            return (String(parts[0]), String(parts[1]))
        }
        guard labels.count == 11_725, let entry = model.modelDescription.inputDescriptionsByName.first,
              let spec = entry.value.multiArrayConstraint, spec.shape.map(\.intValue).reduce(1, *) == 96_000,
              let output = model.modelDescription.outputDescriptionsByName.first(where: {
                  $0.value.multiArrayConstraint?.shape.last?.intValue == 11_725
              }) else { throw CocoaError(.fileReadCorruptFile) }
        inputName = entry.key
        outputName = output.key
        input = try MLMultiArray(shape: spec.shape, dataType: spec.dataType)
    }

    func candidate(_ pcm: AVAudioPCMBuffer) throws -> BirdCandidate61? {
        guard pcm.frameLength == 96_000, let data = pcm.floatChannelData?[0] else { return nil }
        if input.dataType == .float32 {
            input.dataPointer.assumingMemoryBound(to: Float.self).update(from: data, count: 96_000)
        } else {
            for i in 0..<96_000 { input[i] = NSNumber(value: data[i]) }
        }
        let provider = try MLDictionaryFeatureProvider(dictionary: [inputName: MLFeatureValue(multiArray: input)])
        guard let scores = try model.prediction(from: provider).featureValue(for: outputName)?.multiArrayValue,
              scores.count == labels.count else { return nil }
        var best = 0.0, runnerUp = 0.0, winner = -1
        for i in labels.indices where labels[i] != nil {
            let score = scores[i].doubleValue
            if score > best { runnerUp = best; best = score; winner = i }
            else if score > runnerUp { runnerUp = score }
        }
        guard winner >= 0, let label = labels[winner] else { return nil }
        return BirdCandidate61(title: label.title, scientific: label.scientific, score: best, runnerUp: runnerUp)
    }
}
