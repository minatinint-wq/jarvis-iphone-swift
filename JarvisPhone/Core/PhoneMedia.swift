import Foundation

// These commands control this handset only. Match whole utterances, never a song,
// a quoted instruction, or a request to mute a different device.
enum PhoneVoiceControl {
    static func words(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier:"pt_BR"))
            .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator:" ")
    }
    static func isMute(_ text: String) -> Bool {
        let phrase = words(text)
        return phrase.range(of: #"^(oi )?(jarvis|jarves|jarvbis) (muta|mute|se muta|silencie|fique em silencio)( por favor)?$"#, options:.regularExpression) != nil
    }
    /// Only a leading address wakes the assistant. Mentioning Jarvis in a sentence
    /// or a song must not open a new conversation.
    static func wakeBody(_ text:String)->String? {
        let phrase=words(text)
        guard let prefix=phrase.range(of:#"^(?:(?:oi|ei) )?(?:jarvis|jarves|jarvbis)(?: |$)"#,options:.regularExpression) else { return nil }
        return String(phrase[prefix.upperBound...])
    }
}

enum WakeSpeechGate {
    static func continuousListeningRequested(studioActive:Bool,foreground:Bool,muted:Bool,enabled:Bool,authorized:Bool,interrupted:Bool)->Bool {
        studioActive && foreground && !muted && enabled && authorized && !interrupted
    }
    /// Open AR accepts recognized tool commands, not arbitrary conversations in
    /// the room. A conversation explicitly opened by the user accepts all assistant requests.
    static func accepts(spatial:Bool,muted:Bool,addressed:Bool,knownCommand:Bool,echo:Bool,conversationEngaged:Bool=false)->Bool {
        guard !echo else { return false }
        if muted { return addressed }
        return addressed || (spatial && (knownCommand || conversationEngaged))
    }
}

// Monotonic time. A turn owns the microphone window; rotating a Speech request does not.
struct WakeConversationWindow {
    enum Phase: Equatable { case standby, listening(until: TimeInterval), answering }
    private(set) var phase = Phase.standby
    private(set) var continuous=false
    static let silence: TimeInterval = 60
    // A late recognition update or background noise cannot hold a turn indefinitely.
    static func endpointDelay(at now: TimeInterval, partial: TimeInterval, voice: TimeInterval) -> TimeInterval {
        max(0, min(partial + 4, max(partial + 0.9, voice + 0.75)) - now)
    }
    mutating func listen(at now: TimeInterval) { phase = .listening(until: continuous ? .infinity : now + Self.silence) }
    mutating func setContinuous(_ value:Bool,at now:TimeInterval) {
        guard value != continuous else { return }
        continuous=value
        if value { if phase != .answering { listen(at:now) } }
        else { phase = .standby }
    }
    mutating func expire(at now: TimeInterval) {
        if case let .listening(until) = phase, now >= until { phase = .standby }
    }
    mutating func pause(at now: TimeInterval) {
        expire(at: now)
        if case .listening = phase { phase = .answering }
    }
    mutating func resume(at now: TimeInterval) { if phase == .answering { listen(at: now) } }
}

enum PhoneMedia {
    static func pairingCode(_ input:String)->String? {
        var value=input.trimmingCharacters(in:.whitespacesAndNewlines)
        if let c=URLComponents(string:value),let scheme=c.scheme {
            let app=scheme=="jarvisiphone" && c.host=="parear" && c.path.isEmpty
            let site=scheme=="https" && c.host=="jarvis-remoto.minatinint.workers.dev" && c.path=="/login"
            guard app || site,c.port==nil,c.user==nil,c.password==nil,c.query==nil,let fragment=c.fragment,fragment.hasPrefix("pair=") else{return nil}
            value=String(fragment.dropFirst(5))
        }
        return value.range(of:"^(jpc1[.][0-9a-f]{64}|[A-Za-z0-9_-]{32,128})$",options:.regularExpression) != nil ? value : nil
    }
    // Both the existing PC ASR and the Fish voice return little-endian mono PCM16.
    static func wave(_ pcm: Data, rate: UInt32) -> Data {
        var out = Data()
        func tag(_ s: String) { out.append(contentsOf: s.utf8) }
        func le<T: FixedWidthInteger>(_ v: T) { var n = v.littleEndian; withUnsafeBytes(of: &n) { out.append(contentsOf: $0) } }
        tag("RIFF"); le(UInt32(pcm.count + 36)); tag("WAVE"); tag("fmt "); le(UInt32(16))
        le(UInt16(1)); le(UInt16(1)); le(rate); le(rate * 2); le(UInt16(2)); le(UInt16(16))
        tag("data"); le(UInt32(pcm.count)); out.append(pcm); return out
    }
    static func samples(_ wave: Data) -> Data? {
        let b = [UInt8](wave)
        func str(_ i: Int) -> String { String(decoding: b[i..<i+4], as: UTF8.self) }
        func u16(_ i: Int) -> Int { Int(b[i]) | Int(b[i+1]) << 8 }
        func u32(_ i: Int) -> Int { u16(i) | u16(i+2) << 16 }
        guard b.count >= 44, str(0) == "RIFF", str(8) == "WAVE" else { return nil }
        var i = 12, formatOK = false
        while i+8 <= b.count {
            let kind = str(i), n = u32(i+4), start = i+8
            guard n <= b.count-start else { return nil }
            if kind == "fmt ", n >= 16 { formatOK = u16(start)==1 && u16(start+2)==1 && u32(start+4)==16000 && u16(start+14)==16 }
            if kind == "data" { return formatOK && n > 0 && n % 2 == 0 ? Data(b[start..<start+n]) : nil }
            i = start + n + n % 2
        }
        return nil
    }
    static let cameraPrefix = Data("JXLVCAM1".utf8)
    static func cameraPacket(_ jpeg: Data) -> Data? {
        guard (4...120_000).contains(jpeg.count), jpeg.starts(with:[0xff,0xd8,0xff]), jpeg.suffix(2)==Data([0xff,0xd9]) else { return nil }
        return cameraPrefix + jpeg
    }
}

struct JarvisQuickReplyBank: Decodable {
    let voice: String
    let sampleRate: Int
    let replies: [String: String]
}

// Session-only PCM cache. Never writes personal speech or keys to disk.
struct JarvisReplyCache {
    static let maxEntryBytes = 512 * 1024
    private var entries: [String: (audio: Data, date: Date)] = [:]
    mutating func audio(for text: String, now: Date = Date()) -> Data? {
        entries = entries.filter { now.timeIntervalSince($0.value.date) < 300 }
        return entries[text]?.audio
    }
    mutating func insert(_ audio: Data, for text: String, now: Date = Date()) {
        guard !audio.isEmpty, audio.count.isMultiple(of: 2), audio.count <= Self.maxEntryBytes else { return }
        entries = entries.filter { now.timeIntervalSince($0.value.date) < 300 }
        entries[text] = (audio, now)
        while entries.count > 16 || entries.values.reduce(0, { $0 + $1.audio.count }) > 2 * 1024 * 1024 {
            guard let oldest = entries.min(by: { $0.value.date < $1.value.date })?.key else { break }
            entries.removeValue(forKey: oldest)
        }
    }
}
