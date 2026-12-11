import Foundation
import SwiftUI

enum ARTranslationCommand67: Equatable {
    case enable, disable, read, prepare, language(String)
    static func parse(_ text:String)->Self? {
        let s=PhoneVoiceControl.wakeBody(text) ?? PhoneVoiceControl.words(text)
        if ["traducao continua","ativar traducao continua","traduzir ao vivo","legendas traduzidas","traduzir no ar"].contains(s) { return .enable }
        if ["parar traducao","desligar traducao","desativar traducao continua","fechar traducao"].contains(s) { return .disable }
        if ["ler traducao","leia a traducao","fale a traducao"].contains(s) { return .read }
        if ["preparar traducao offline","baixar idiomas da traducao","preparar idiomas"].contains(s) { return .prepare }
        for (name,code) in [("portugues","pt"),("ingles","en"),("espanhol","es"),("frances","fr"),("alemao","de"),("italiano","it"),("japones","ja")] {
            if ["traduzir para "+name,"traducao para "+name,"traduz para "+name].contains(s) { return .language(code) }
        }
        return nil
    }
}

/// Stabilizes OCR before scheduling a translation; no camera or network owner.
struct TranslationEvidence67 {
    private var votes:[String:Int]=[:]
    mutating func receive(_ lines:[RealLifeText])->[String] {
        let visible=Set(lines.filter{$0.confidence>=0.6 && !$0.text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && $0.text.count<=500}.prefix(12).map(\.text))
        votes=votes.filter{visible.contains($0.key)}
        for text in visible { votes[text]=min(3,(votes[text] ?? 0)+1) }
        return votes.filter{$0.value>=2}.map(\.key).sorted().prefix(8).map{$0}
    }
    mutating func reset() { votes.removeAll() }
}

@MainActor final class ARTranslation67:ObservableObject {
    @Published var enabled=false
    @Published private(set) var stable:[String]=[]
    @Published var status=""
    @Published private(set) var preparation=0
    @Published private(set) var readRequest=0
    private var evidence=TranslationEvidence67()
    func receive(_ lines:[RealLifeText]) {
        let next=evidence.receive(lines)
        if next != stable {stable=next}
    }
    func perform(_ command:ARTranslationCommand67)->String {
        switch command {
        case .enable: enabled=true;return "Tradução contínua no mesmo HUD. Mostre o texto por um instante."
        case .disable: enabled=false;stable=[];evidence.reset();return "Tradução contínua desativada."
        case .read: readRequest+=1;return ""
        case .prepare: preparation+=1;return "Preparando inglês e o idioma de destino. O iPhone pode pedir autorização para baixar os idiomas."
        case .language: enabled=true;stable=[];evidence.reset();return "Idioma alterado. A tradução continua no AR."
        }
    }
    func suspend() { stable=[];evidence.reset() }
}
