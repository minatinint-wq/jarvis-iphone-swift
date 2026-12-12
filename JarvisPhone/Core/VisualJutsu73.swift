import Foundation
import CoreGraphics

/// Class IDs are from the reviewed YOLOX model, NOT rows in its UI CSV.
enum JutsuSeal73:String,CaseIterable,Codable,Sendable {
    case rat,ox,tiger,hare,dragon,snake,horse,ram,monkey,bird,dog,boar,clasp,mizunoe
    static func modelClass(_ id:Int)->Self? {
        let values:[Self?]=[.rat,.ox,.tiger,.hare,.dragon,.snake,.horse,.ram,.monkey,.bird,.dog,.boar,.clasp,nil,.mizunoe,nil]
        return values.indices.contains(id) ? values[id]:nil
    }
    var title:String {switch self {
    case .rat:return "Rato";case .ox:return "Boi";case .tiger:return "Tigre";case .hare:return "Lebre"
    case .dragon:return "Dragão";case .snake:return "Serpente";case .horse:return "Cavalo";case .ram:return "Carneiro"
    case .monkey:return "Macaco";case .bird:return "Pássaro";case .dog:return "Cão";case .boar:return "Javali"
    case .clasp:return "Palmas juntas";case .mizunoe:return "Mizunoe"
    }}
    var instructions:String {switch self {
    case .rat:return "Una as mãos: indicador e médio erguidos, envolvidos pela outra mão. Confira a referência do Rato."
    case .ox:return "Encaixe as mãos cruzadas e deixe os dedos previstos no selo do Boi estendidos."
    case .tiger:return "Encaixe as mãos e erga os dois indicadores e médios juntos."
    case .hare:return "Monte o selo da Lebre com as mãos encaixadas; confira a posição dos dedos na referência."
    case .dragon:return "Entrelace as mãos e mantenha os mínimos estendidos, conforme a referência."
    case .snake:return "Entrelace os dedos e feche as mãos juntas."
    case .horse:return "Una as pontas dos indicadores e encaixe os outros dedos no selo do Cavalo."
    case .ram:return "Encaixe as mãos e erga os dedos do selo Carneiro; não faça dois indicadores separados."
    case .monkey:return "Sobreponha as mãos de lado no selo do Macaco, sem afastá-las."
    case .bird:return "Encaixe as mãos no selo Pássaro da referência; não abra duas palmas separadas."
    case .dog:return "Cubra um punho fechado com a palma aberta da outra mão."
    case .boar:return "Encaixe os dedos dobrados e aponte o conjunto para baixo no selo do Javali."
    case .clasp:return "Junte as palmas na vertical, dedos para cima."
    case .mizunoe:return "Monte a forma Mizunoe conforme a referência; é diferente de apenas abrir a palma."
    }}
}

struct JutsuRecipe73 {
    let power:Power70
    let seals:[JutsuSeal73]
    var sequence:String {seals.map(\.title).joined(separator:" → ")}
    static let all:[Self]=[
        .init(power:.repulsor,seals:[.tiger,.ram,.dragon]),
        .init(power:.lightning,seals:[.snake,.ram,.dragon]),
        .init(power:.energy,seals:[.ram,.tiger,.monkey]),
        .init(power:.shield,seals:[.clasp,.dog,.ram]),
        .init(power:.telekinesis,seals:[.dragon,.rat,.snake]),
        .init(power:.whip,seals:[.snake,.dragon,.tiger]),
        .init(power:.ice,seals:[.hare,.ram,.tiger]),
        .init(power:.shockwave,seals:[.horse,.ox,.ram]),
        .init(power:.fire,seals:[.horse,.snake,.tiger]),
        .init(power:.rift,seals:[.dragon,.snake,.bird]),
        .init(power:.swarm,seals:[.bird,.tiger,.boar]),
        .init(power:.bow,seals:[.ram,.dragon,.tiger]),
        .init(power:.build,seals:[.ox,.ram,.snake]),
        .init(power:.transform,seals:[.snake,.mizunoe,.dragon])]
    static func recipe(_ power:Power70)->Self {all.first{$0.power==power}!}
}

struct JutsuDetection73:Equatable,Sendable {
    let seal:JutsuSeal73
    let score:Double
    let margin:Double
    /// Normalized top-left coordinates of the full oriented camera image.
    let rect:CGRect
    var credible:Bool {
        score.isFinite && margin.isFinite && score>=0.72 && score<=1.0001 && margin>=0.18 &&
        rect.minX.isFinite && rect.minY.isFinite && rect.width.isFinite && rect.height.isFinite &&
        rect.width>=0.04 && rect.height>=0.04 && rect.width<=1 && rect.height<=1 &&
        rect.minX>=0 && rect.minY>=0 && rect.maxX<=1.0001 && rect.maxY<=1.0001
    }
}

/// A confirmed image seal feeds the sequence; raw landmark loss never becomes a cast.
struct JutsuState73 {
    enum Event:Equatable {case none,progress([JutsuSeal73]),prepared(Power70),cast(Power70),reset,mismatch,exit}
    private(set) var prefix:[JutsuSeal73]=[]
    private(set) var prepared:Power70?
    private(set) var active:Power70?
    var expected:Power70?
    private var last:Double?,candidate:JutsuSeal73?,since=0.0,samples=0,lastSeal=0.0
    private var consumed:JutsuSeal73?,missing:Double?,palmSince:Double?,exitSince:Double?,releaseSince:Double?
    private var candidateRect:CGRect?
    private var cooldown = -Double.infinity
    mutating func reset() {let guide=expected;self=Self();expected=guide}
    mutating func update(_ detection:JutsuDetection73?,palm:Bool,farFists:Bool=false,time:Double,blocked:Bool)->Event {
        guard !blocked,time.isFinite else{reset();return .reset}
        if let last,time<=last || time-last>0.55 {reset();self.last=time;return .reset}
        last=time
        if farFists {
            if exitSince==nil {exitSince=time}
            if time-(exitSince ?? time)>=1.4 {reset();return .exit}
        } else {exitSince=nil}
        if let power=prepared {
            guard time-lastSeal<5 else{reset();last=time;return .reset}
            if palm {
                if palmSince==nil {palmSince=time}
                if time-(palmSince ?? time)>=0.4 {
                    prepared=nil;active=power;prefix=[];candidate=nil;candidateRect=nil;samples=0;palmSince=nil;consumed=nil;cooldown=time+1
                    return .cast(power)
                }
            } else {palmSince=nil}
            // Neither uncertain image detections nor lost hands can launch.
            return .none
        }
        guard time>=cooldown else{return .none}
        if !prefix.isEmpty,time-lastSeal>4 {reset();last=time;return .reset}
        guard let d=detection,d.credible else {
            candidate=nil;candidateRect=nil;samples=0
            if missing==nil {missing=time}
            if releaseSince==nil {releaseSince=time}
            if time-(releaseSince ?? time)>=0.18 {consumed=nil}
            if !prefix.isEmpty,time-(missing ?? time)>0.55 {reset();last=time;return .reset}
            return .none
        }
        missing=nil;releaseSince=nil
        let jumped=candidateRect.map{hypot($0.midX-d.rect.midX,$0.midY-d.rect.midY)>0.12 || max($0.width/d.rect.width,d.rect.width/$0.width)>1.7} ?? false
        if candidate != d.seal || jumped {candidate=d.seal;candidateRect=d.rect;since=time;samples=1;return .none}
        samples+=1;candidateRect=d.rect
        guard samples>=3,time-since>=0.24,consumed != d.seal else{return .none}
        consumed=d.seal;lastSeal=time
        let recipes=expected.map{[JutsuRecipe73.recipe($0)]} ?? JutsuRecipe73.all
        let next=prefix+[d.seal]
        guard recipes.contains(where:{Array($0.seals.prefix(next.count))==next}) else {
            prefix=[];prepared=nil;active=nil;return .mismatch
        }
        prefix=next
        if let recipe=recipes.first(where:{$0.seals==next}) {prepared=recipe.power;active=nil;palmSince=nil;return .prepared(recipe.power)}
        return .progress(prefix)
    }
}

struct JutsuHUD73:Equatable {
    enum Phase:Equatable {case idle,collecting,prepared,cast,interrupted,mismatch,unavailable}
    var seals:[JutsuSeal73]=[]
    var power:Power70?
    var phase:Phase = .idle
    var observed:String?
    var observedScore:Double?
    var message:String?
    var sealText:String {observed.map{"Selo: "+$0} ?? seals.last.map{"Selo: "+$0.title} ?? "Jutsu · selos encaixados"}
    var progressText:String {"\(seals.count)/3"}
    var sequenceText:String {seals.map(\.title).joined(separator:" → ")}
    var powerText:String? {power.map{(phase == .cast ? "Conjurado: ":"Poder reconhecido: ")+$0.title}}
    var guidance:String {
        if let message {return message}
        switch phase {
        case .idle:return "Faça um selo com as mãos encaixadas."
        case .collecting:return "Continue a sequência."
        case .prepared:return "Abra uma palma para conjurar."
        case .cast:return "Faça outra sequência para trocar."
        case .interrupted:return "Sequência interrompida. Recomece."
        case .mismatch:return "Selo fora da sequência. Recomece."
        case .unavailable:return "O detector dos selos não está disponível."
        }
    }
    mutating func update(_ event:JutsuState73.Event) {
        message=nil
        switch event {
        case .none:break
        case .progress(let confirmed):seals=confirmed;power=nil;phase = .collecting;observed=nil;observedScore=nil
        case .prepared(let recognized):seals=JutsuRecipe73.recipe(recognized).seals;power=recognized;phase = .prepared;observed=nil;observedScore=nil
        case .cast(let recognized):power=recognized;phase = .cast;observed=nil;observedScore=nil
        case .reset:self=Self(phase:.interrupted)
        case .mismatch:self=Self(phase:.mismatch)
        case .exit:self=Self()
        }
    }
}

enum JutsuOutput73 {
    static let width=416,positions=3549,channels=21
    /// Bounded raw YOLOX decoder. Unknown/unmapped winner is rejected, never replaced by the next class.
    static func decode(_ data:[Float],imageSize:CGSize)->JutsuDetection73? {
        guard data.count==positions*channels,imageSize.width.isFinite,imageSize.height.isFinite,imageSize.width>0,imageSize.height>0 else{return nil}
        let ratio=min(416/imageSize.width,416/imageSize.height)
        var best:JutsuDetection73?,bestScore=0.0,index=0
        for stride in [8,16,32] {
            let side=416/stride
            for y in 0..<side {for x in 0..<side {
                defer{index+=1}
                let start=index*channels,obj=Double(data[start+4]);guard obj.isFinite,obj>=0,obj<=1.0001 else{continue}
                var first = -Double.infinity,second = -Double.infinity,winner = -1
                for c in 0..<16 {
                    let value=Double(data[start+5+c])*obj
                    if value>first {second=first;first=value;winner=c} else if value>second {second=value}
                }
                guard first.isFinite,first>bestScore,first>=0.72 else{continue}
                bestScore=first;best=nil
                guard let seal=JutsuSeal73.modelClass(winner) else{continue}
                let dx=Double(data[start]),dy=Double(data[start+1]),dw=Double(data[start+2]),dh=Double(data[start+3])
                guard [dx,dy,dw,dh].allSatisfy(\.isFinite),abs(dw)<12,abs(dh)<12 else{continue}
                let cx=(dx+Double(x))*Double(stride)/Double(ratio),cy=(dy+Double(y))*Double(stride)/Double(ratio)
                let w=exp(dw)*Double(stride)/Double(ratio),h=exp(dh)*Double(stride)/Double(ratio)
                let raw=CGRect(x:cx-w/2,y:cy-h/2,width:w,height:h)
                let clipped=raw.intersection(CGRect(origin:.zero,size:imageSize));guard !clipped.isNull,clipped.width>0,clipped.height>0 else{continue}
                let rect=CGRect(x:clipped.minX/imageSize.width,y:clipped.minY/imageSize.height,width:clipped.width/imageSize.width,height:clipped.height/imageSize.height)
                let detection=JutsuDetection73(seal:seal,score:first,margin:first-second,rect:rect)
                if detection.credible {best=detection;bestScore=first}
            }}
        }
        return best
    }
}
