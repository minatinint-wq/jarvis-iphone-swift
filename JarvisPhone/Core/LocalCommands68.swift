import Foundation

/// Small, bounded grammar. Unmatched/compound speech keeps the existing route.
/// Parsing is local; a lamp, Spotify or a new voice reply may still need network.
struct LocalCommands68 {
    enum Axis: String { case brightness, volume }
    private var previous: (Axis, Double)?
    static func clean(_ input: String) -> String {
        var s = PhoneVoiceControl.wakeBody(input) ?? PhoneVoiceControl.words(input)
        for prefix in ["por favor ", "voce pode ", "pode "] where s.hasPrefix(prefix) { s.removeFirst(prefix.count); break }
        for suffix in [" por favor", " pra mim", " para mim"] where s.hasSuffix(suffix) { s.removeLast(suffix.count); break }
        return s
    }
    mutating func canonical(_ input: String, at time: Double) -> String? {
        let s = Self.clean(input)
        guard s.count <= 160, !s.hasPrefix("nao "),
              !s.contains(" depois ") else { return nil }
        let aliases: [String: String] = [
            "acende o flash":"ligue a lanterna", "acende a lanterna":"ligue a lanterna",
            "liga o flash":"ligue a lanterna", "liga a lanterna":"ligue a lanterna",
            "apaga o flash":"apague a lanterna", "desliga o flash":"apague a lanterna",
            "escurece a tela":"diminua o brilho", "clareia a tela":"aumente o brilho",
            "mostra o menu":"abrir painel", "abre o menu":"abrir painel", "traz o menu":"abrir painel",
            "tira o menu":"fechar painel", "esconde o menu":"fechar painel",
            "salva referencia do quarto":"salvar referencia do quarto",
            "salva a referencia do quarto":"salvar referencia do quarto",
            "recupera o quarto pela referencia":"recuperar referencia do quarto",
            "alinha pela referencia":"recuperar referencia do quarto",
            "o que voce ja viu":"memoria de objetos", "o que voce lembra":"memoria de objetos",
            "esqueca os objetos":"limpar memoria de objetos",
            "melhora o microfone":"ativar filtro de voz", "filtra o ruido":"ativar filtro de voz"
        ]
        if let value = aliases[s] { return value }
        for axis in [Axis.brightness, .volume] {
            let noun = axis == .brightness ? "brilho" : "volume"
            for verb in ["coloca", "coloque", "bota", "deixa", "ajusta", "ajuste", "defina"] {
                for prefix in ["\(verb) o \(noun) em ", "\(verb) o \(noun) para ", "\(verb) \(noun) em "] where s.hasPrefix(prefix) {
                    var digits = String(s.dropFirst(prefix.count))
                    if digits.hasSuffix(" por cento") { digits.removeLast(10) }
                    if let n = Self.number(digits) { previous = (axis,time); return "\(noun) em \(n) por cento" }
                }
            }
            if s == "aumenta o \(noun)" || s == "diminui o \(noun)" || s == "abaixa o \(noun)" {
                previous = (axis,time); return (s.hasPrefix("aumenta") ? "aumente o " : "diminua o ") + noun
            }
        }
        if let (axis,last) = previous, time >= last, time-last <= 45,
           ["aumenta mais um pouco","aumenta um pouco","diminui um pouco","abaixa mais um pouco","diminui mais um pouco"].contains(s) {
            previous = (axis,time)
            return (s.hasPrefix("aumenta") ? "aumente o " : "diminua o ") + (axis == .brightness ? "brilho" : "volume")
        }
        return nil
    }
    func recognizes(_ input:String,at time:Double)->Bool {
        var copy=self
        return copy.canonical(input,at:time) != nil || LocalWorkspace68.parse(input) != nil
    }
    static func number(_ value: String) -> Int? {
        let s = value.trimmingCharacters(in: .whitespaces)
        if let n = Int(s.replacingOccurrences(of:"%",with:"")), (0...100).contains(n) { return n }
        let names = ["zero":0,"um":1,"uma":1,"dois":2,"duas":2,"tres":3,"quatro":4,"cinco":5,"seis":6,"sete":7,"oito":8,"nove":9,"dez":10,"onze":11,"doze":12,"treze":13,"quatorze":14,"catorze":14,"quinze":15,"dezesseis":16,"dezessete":17,"dezoito":18,"dezenove":19,"vinte":20,"trinta":30,"quarenta":40,"cinquenta":50,"sessenta":60,"setenta":70,"oitenta":80,"noventa":90,"cem":100]
        if let n = names[s] { return n }
        let p = s.components(separatedBy:" e ")
        if p.count == 2, let a=names[p[0]], let b=names[p[1]], (20...90).contains(a), a%10 == 0, (1...9).contains(b) { return a+b }
        return nil
    }
}

enum LocalWorkspace68: Equatable {
    case remember, recover, forgetReference, memory, forgetObjects, voice, ambient
    static func parse(_ input: String) -> Self? {
        switch LocalCommands68.clean(input) {
        case "salvar referencia do quarto", "cadastrar referencia do quarto": return .remember
        case "recuperar referencia do quarto", "alinhar pela referencia": return .recover
        case "apagar referencia do quarto": return .forgetReference
        case "memoria de objetos", "objetos lembrados", "o que voce ja viu": return .memory
        case "limpar memoria de objetos": return .forgetObjects
        case "ativar filtro de voz", "priorizar minha voz", "modo voz limpa": return .voice
        case "modo sons ambiente", "priorizar sons ambiente": return .ambient
        default: return nil
        }
    }
}

/// Voice processing stays on while speaking. Ambient bypass is explicit, brief,
/// and never triggered just because the background classifier is enabled.
struct MicrophonePolicy68 {
    private var ambientUntil = -Double.infinity
    mutating func ambient(at time: Double) { ambientUntil = time + 12 }
    mutating func voice() { ambientUntil = -.infinity }
    func bypass(at time: Double, speaking: Bool) -> Bool { !speaking && time < ambientUntil }
}

struct PerceptionBudget68 {
    private(set) var cost = 0.0
    mutating func observe(milliseconds: Double) {
        guard milliseconds.isFinite, milliseconds >= 0 else { return }
        cost = cost == 0 ? milliseconds : cost * 0.8 + milliseconds * 0.2
    }
    func interval(hands: Bool, requested: Bool, thermal: Int) -> Double {
        if thermal >= 3 { return 2.0 }
        let floor = thermal >= 2 ? 1.2 : hands ? 0.85 : requested ? 0.4 : 0.5
        return min(2.5,max(floor,cost/1000 * (hands ? 5 : 3)))
    }
}
