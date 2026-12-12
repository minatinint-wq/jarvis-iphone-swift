import Foundation

enum Power70: String, CaseIterable, Codable {
    case repulsor, lightning, energy, shield, telekinesis, whip, ice, shockwave, fire, rift, swarm, bow, build, transform
    var title: String { switch self {
    case .repulsor: return "Repulsor"
    case .lightning: return "Raios"
    case .energy: return "Bola de energia"
    case .shield: return "Escudo mágico"
    case .telekinesis: return "Telecinese"
    case .whip: return "Chicote de energia"
    case .ice: return "Congelar superfície"
    case .shockwave: return "Onda de choque"
    case .fire: return "Fogo na mão"
    case .rift: return "Fenda dimensional"
    case .swarm: return "Enxame de drones"
    case .bow: return "Arco de energia"
    case .build: return "Construção instantânea"
    case .transform: return "Transformar superfície"
    } }
    var aliases: [String] { switch self {
    case .repulsor:return ["repulsor","homem de ferro"]
    case .lightning:return ["raios","raio","eletricidade"]
    case .energy:return ["bola de energia","esfera de energia","kamehameha"]
    case .shield:return ["escudo","escudo magico"]
    case .telekinesis:return ["telecinese","telecinesia"]
    case .whip:return ["chicote","chicote de energia"]
    case .ice:return ["gelo","congelar superficie"]
    case .shockwave:return ["onda de choque"]
    case .fire:return ["fogo","fogo na mao","bola de fogo"]
    case .rift:return ["fenda","fenda dimensional"]
    case .swarm:return ["enxame","enxame de drones","drones"]
    case .bow:return ["arco","arco de energia"]
    case .build:return ["construcao","construcao instantanea"]
    case .transform:return ["transformar superficie","transmutacao"]
    } }
    var instructions: String { switch self {
    case .energy,.bow:return "Duas pinças carregam. Afaste as mãos e solte uma pinça para lançar. Com uma mão, feche a pinça e solte."
    case .telekinesis:return "Faça pinça sobre um objeto do kit para segurar; mova e solte."
    case .shield:return "Abra a palma para sustentar o escudo. Retire a mão para recolher."
    case .whip,.fire,.swarm:return "Abra a palma para manifestar; mova a mão. Faça pinça e solte para lançar."
    default:return "Feche a pinça para carregar e solte para lançar. Mire numa superfície reconhecida."
    } }
}

enum Integration70: String, CaseIterable, Codable {
    case music, audioCues, museum, panoramas, games, molecules, terrain, streets, nature, body, nearby, headphones, books, chargers, marine, radar, radio, wled, home, series, solar
    var title: String { switch self {
    case .music:return "Identificar música"
    case .audioCues:return "Sons cadastrados"
    case .museum:return "Museu holográfico"
    case .panoramas:return "Paisagens panorâmicas"
    case .games:return "Minijogos físicos"
    case .molecules:return "Moléculas interativas"
    case .terrain:return "Relevo holográfico"
    case .streets:return "Janela para uma rua"
    case .nature:return "Natureza da região"
    case .body:return "Avatar por movimento"
    case .nearby:return "Localizador UWB"
    case .headphones:return "Gestos da cabeça"
    case .books:return "Biblioteca de livros"
    case .chargers:return "Carregadores elétricos"
    case .marine:return "Painel do mar"
    case .radar:return "Radar de chuva"
    case .radio:return "Rádio espacial"
    case .wled:return "Iluminação WLED"
    case .home:return "Casa conectada"
    case .series:return "Painel de séries"
    case .solar:return "Atividade solar"
    } }
    var source: String { switch self {
    case .music,.audioCues:return "ShazamKit"
    case .museum:return "Smithsonian Open Access · CC0"
    case .panoramas:return "Poly Haven · CC0"
    case .games:return "Simulação local original"
    case .molecules:return "PubChem"
    case .terrain:return "Open Topo Data"
    case .streets:return "Panoramax · licença por imagem"
    case .nature:return "iNaturalist · observações históricas"
    case .body:return "Apple Vision · local"
    case .nearby:return "Apple Nearby Interaction"
    case .headphones:return "Apple Core Motion"
    case .books:return "Open Library"
    case .chargers:return "Open Charge Map"
    case .marine:return "Open-Meteo · uso não comercial"
    case .radar:return "RainViewer · uso pessoal/educacional"
    case .radio:return "Radio Browser"
    case .wled:return "WLED · rede local"
    case .home:return "Home Assistant · rede local"
    case .series:return "TVmaze · CC BY-SA"
    case .solar:return "NASA DONKI"
    } }
    var requirement: String? { switch self {
    case .music:return "Catálogo Apple: habilitar ShazamKit na assinatura do app."
    case .audioCues:return "Cadastre um trecho pelo microfone já usado pelo Jarvis."
    case .nearby:return "Outro iPhone/acessório UWB participante; ambos com o Jarvis aberto."
    case .headphones:return "Fone compatível com movimento, como AirPods compatíveis."
    case .chargers:return "Chave gratuita Open Charge Map."
    case .wled:return "Controlador WLED configurado na rede local."
    case .home:return "Home Assistant configurado e token pessoal."
    case .solar:return "DONKI/CCMC público; chave NASA opcional para a rota de compatibilidade."
    default:return nil
    } }
}

struct MegaEntry70: Identifiable {
    let number: Int
    let power: Power70?
    let integration: Integration70?
    var id: String { power.map { "power."+$0.rawValue } ?? "api."+integration!.rawValue }
    var title: String { power?.title ?? integration!.title }
    var symbol: String { power != nil ? "sparkles" : "square.stack.3d.up" }
}

enum MegaCommand70: Equatable {
    case catalog, configuration, stop, clear, item(Int,String), power(Power70), cast, group(String), choose(String), confirm, cancel, stopRadio, conjurations, jutsuGuide(Power70), sealGuide(JutsuSeal71)
    static var entries: [MegaEntry70] {
        Power70.allCases.enumerated().map { .init(number:$0.offset+1,power:$0.element,integration:nil) }
        + Integration70.allCases.enumerated().map { .init(number:$0.offset+15,power:nil,integration:$0.element) }
    }
    static func parse(_ text:String)->Self? {
        let s=PhoneVoiceControl.wakeBody(text) ?? PhoneVoiceControl.words(text)
        guard !s.isEmpty,s.count<600,!s.hasPrefix("nao "),!s.hasPrefix("nunca ") else {return nil}
        if ["abrir conjuracoes","ativar conjuracoes","conjuracoes","modo jutsu","abrir modo jutsu","ativar modo jutsu"].contains(s) {return .conjurations}
        if ["catalogo de jutsus","jutsus"].contains(s) {return .group("jutsus")}
        if s=="selos do jutsu" {return .group("seals")}
        if s.hasPrefix("jutsu guia "),let power=Power70(rawValue:String(s.dropFirst(11))) {return .jutsuGuide(power)}
        if s.hasPrefix("jutsu selo "),let seal=JutsuSeal71(rawValue:String(s.dropFirst(11))) {return .sealGuide(seal)}
        if ["mega kit","megakit","abrir mega kit","abrir megakit","abrir poderes","catalogo de poderes","catalogo do megakit"].contains(s) {return .catalog}
        if ["configurar megakit","configurar mega kit","configuracao do megakit"].contains(s) {return .configuration}
        if ["megakit poderes","megakit integracoes"].contains(s) {return .group(s.hasSuffix("poderes") ? "powers":"apis")}
        if s.hasPrefix("megakit escolher ") {
            let id=String(s.dropFirst(17))
            if id.count==32,id.allSatisfy({$0.isHexDigit}) {return .choose(id)}
        }
        if s=="confirmar acao do kit" {return .confirm}
        if s=="cancelar acao do kit" {return .cancel}
        if ["parar radio","desligar radio","pausar radio"].contains(s) {return .stopRadio}
        if ["minha biblioteca","meus livros","biblioteca de livros"].contains(s) {return .item(15+Integration70.allCases.firstIndex(of:.books)!,"biblioteca local")}
        if ["parar poderes","desativar poderes","desarmar poder","mao livre","cancelar poder"].contains(s) {return .stop}
        if ["limpar poderes","limpar efeitos do kit","limpar mega kit"].contains(s) {return .clear}
        if ["lancar poder","disparar poder","dispara o poder"].contains(s) {return .cast}
        if let match=s.range(of:#"^megakit item ([1-9]|[12][0-9]|3[0-5])(?: |$)"#,options:.regularExpression) {
            let head=String(s[match]),number=head.split(separator:" ").last.flatMap{Int($0)}
            if let number {return .item(number,String(s[match.upperBound...]))}
        }
        if let match=s.range(of:#"^integracao ([1-9]|1[0-9]|2[01])(?: |$)"#,options:.regularExpression),let n=String(s[match]).split(separator:" ").last.flatMap({Int($0)}) {return .item(n+14,String(s[match.upperBound...]))}
        for prefix in ["ativar poder ","usar poder ","poder ","ativar ","abrir "] where s.hasPrefix(prefix) {
            let name=String(s.dropFirst(prefix.count))
            if let power=Power70.allCases.first(where:{$0.aliases.contains(name)}) {return .power(power)}
        }
        let aliases:[(String,Integration70)]=[("identificar musica",.music),("que musica e essa",.music),("cadastrar som",.audioCues),("ouvir som cadastrado",.audioCues),("abrir museu",.museum),("abrir panorama",.panoramas),("abrir minijogos",.games),("mostrar molecula",.molecules),("mostrar relevo",.terrain),("janela de rua",.streets),("natureza por perto",.nature),("ativar avatar corporal",.body),("localizar outro iphone",.nearby),("ativar gestos da cabeca",.headphones),("buscar livro",.books),("buscar carregadores",.chargers),("mostrar mar",.marine),("radar de chuva",.radar),("tocar radio",.radio),("controlar wled",.wled),("abrir casa conectada",.home),("buscar serie",.series),("atividade solar",.solar)]
        let extended=aliases+[("abrir museu holografico",Integration70.museum),("abrir mini jogos",.games),("abrir janela de rua",.streets),("ativar avatar",.body),("reconhecer trechos",.audioCues)]
        for (phrase,item) in extended.sorted(by:{$0.0.count>$1.0.count}) where s==phrase || s.hasPrefix(phrase+" ") {
            var argument=String(s.dropFirst(phrase.count)).trimmingCharacters(in:.whitespaces)
            if item == .audioCues {
                if phrase=="cadastrar som" {argument="gravar "+argument}
                else if phrase=="ouvir som cadastrado" || phrase=="reconhecer trechos" {argument="ouvir "+argument}
            }
            return .item(15+Integration70.allCases.firstIndex(of:item)!,argument)
        }
        return nil
    }
}

/// A gesture needs an observed release before it can fire. Missing hands,
/// a UI hit, stale samples or suspension cancel charge without launching.
struct PowerGesture70 {
    private(set) var charging=false
    private var since:Double?
    private var last:Double = -.infinity
    private var lastFire:Double = -.infinity
    private var ready=false
    mutating func reset() { charging=false;since=nil;ready=false;last = -.infinity }
    mutating func update(ratio:Double?,time:Double,blocked:Bool)->Bool {
        guard !blocked,let ratio,ratio.isFinite,time.isFinite,ratio>=0 else {reset();return false}
        if time<=last || time-last>0.4 {charging=false;since=nil;ready=false}
        last=time
        if ratio>0.52 {
            let fire=charging && time-(since ?? time)>=0.18 && time-lastFire>=0.65
            charging=false;since=nil;ready=true
            if fire {lastFire=time}
            return fire
        }
        if ready && ratio<0.28 && !charging {charging=true;since=time;ready=false}
        if charging && time-(since ?? time)>4 {charging=false;since=nil;ready=false}
        return false
    }
}
