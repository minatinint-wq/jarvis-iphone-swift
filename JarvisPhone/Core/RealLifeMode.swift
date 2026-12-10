import Foundation

enum RealLifeMode:String,CaseIterable,Identifiable,Codable {
    case vision,cars,strings,sketch,translate,libras,camera
    var id:String { rawValue }
    // A tool is a focus inside one camera workspace, not an exclusive camera mode.
    var identifiesObjects:Bool { true }
    var capturesHands:Bool { self == .strings || self == .sketch || self == .libras }
    var frameInterval:Double { capturesHands ? 1.0 : self == .translate ? 0.8 : 0.35 }
    var title:String {
        switch self {
        case .vision:return "AR"
        case .cars:return "Carros"
        case .strings:return "Cordas"
        case .sketch:return "Desenho"
        case .translate:return "Traduzir"
        case .libras:return "Libras"
        case .camera:return "Câmera"
        }
    }
    var symbol:String {
        switch self {
        case .vision:return "viewfinder"
        case .cars:return "car.side"
        case .strings:return "guitars"
        case .sketch:return "pencil.tip"
        case .translate:return "character.bubble"
        case .libras:return "hands.sparkles"
        case .camera:return "camera"
        }
    }
    static func command(_ text:String)->Self? {
        let words=PhoneVoiceControl.words(text)
        guard words.range(of:#"\b(nao|nunca|nem)\b"#,options:.regularExpression)==nil else { return nil }
        let aliases:[Self:[String]]=[
            .vision:["vida real","modo vida real","abrir vida real","abrir modo vida real","abrir modo visao","modo visao","visao ao vivo","modo ar","abrir modo ar","cenario 3d","abrir cenario 3d","voltar para ar","voltar ao ar","encerrar ferramenta","parar de desenhar","sair das cordas","parar as cordas"],
            .cars:["modo carros","scanner de carros","modo scanner de carros","escaneia esse carro pra mim","escaneie esse carro","escanear carro"],
            .strings:["modo cordas","modo cordas no ar","cordas no ar","abrir cordas no ar","modo instrumentos","abrir instrumentos","modo harpa"],
            .sketch:["modo desenho","desenho no ar","abrir desenho no ar","modo desenhar","quero desenhar","desenhar com a mao","desenhar no ar","vamos desenhar"],
            .translate:["modo traduzir","modo tradutor","traduzir pela camera","tradutor pela camera","modo traducao","traduz esse texto","traduza esse texto","traduzir esse texto","o que esta escrito"],
            .libras:["modo libras","abrir libras","abrir modo libras","libras","modo gestos","reconhecer gestos","modo palavras","sinais rapidos","modo letras","reconhecer letras","somente letras","letras e gestos","reconhecimento automatico"],
            .camera:["modo camera","camera normal","modo foto"]]
        return allCases.first { aliases[$0]?.contains(words)==true }
    }
}
