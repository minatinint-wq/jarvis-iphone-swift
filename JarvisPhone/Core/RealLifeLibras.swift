import Foundation
import CoreGraphics

/// Local, limited datilologia. It is not a translator for the Libras language.
struct RealLifeLibrasResult: Sendable {
    var label: String?
    var confidence: Double
    var status: String
    var supported: [String]
    var progress: Double = 0
    var isNew = false
    var processingMS: Double = 0
    var category: RealLifeSignCategory = .letter
}

enum RealLifeSignCategory: String, Sendable { case letter, gesture }

enum RealLifeSignProfile: String, CaseIterable, Identifiable, Sendable {
    case combined, letters, gestures
    var id: String { rawValue }
    var title: String {
        switch self { case .combined:return "Automático";case .letters:return "Letras";case .gestures:return "Gestos" }
    }
    static func command(_ text:String)->Self? {
        switch PhoneVoiceControl.words(text) {
        case "modo gestos","reconhecer gestos","modo palavras","sinais rapidos":return .gestures
        case "modo letras","reconhecer letras","somente letras":return .letters
        case "letras e gestos","reconhecimento automatico":return .combined
        default:return nil
        }
    }
}

/// A finite catalog of conventional gestures, separate from the learned bzs alphabet.
/// These Portuguese meanings are UI labels, not a claim of lexical Libras translation.
enum RealLifeSimpleGesture: String, CaseIterable, Identifiable, Sendable {
    case love, rock, positive, negative, peace, okay, stop, shaka
    var id:String { rawValue }
    var title:String {
        switch self {
        case .love:return "Eu te amo";case .rock:return "Rock";case .positive:return "Positivo"
        case .negative:return "Negativo";case .peace:return "Paz";case .okay:return "OK"
        case .stop:return "Pare";case .shaka:return "Hang loose"
        }
    }
    var emoji:String {
        switch self {
        case .love:return "🤟";case .rock:return "🤘";case .positive:return "👍";case .negative:return "👎"
        case .peace:return "✌️";case .okay:return "👌";case .stop:return "✋";case .shaka:return "🤙"
        }
    }
    var instruction:String {
        switch self {
        case .love:return "Indicador, mínimo e polegar abertos; médio e anelar dobrados."
        case .rock:return "Indicador e mínimo abertos; polegar recolhido."
        case .positive:return "Quatro dedos dobrados e polegar para cima."
        case .negative:return "Quatro dedos dobrados e polegar para baixo."
        case .peace:return "Indicador e médio abertos e separados."
        case .okay:return "Una indicador e polegar; mantenha os outros três dedos abertos."
        case .stop:return "Mostre a palma com os cinco dedos abertos."
        case .shaka:return "Polegar e mínimo abertos; os outros três dedos dobrados."
        }
    }
    /// Automatic mode reserves ambiguous alphabet shapes for the trained alphabet.
    var takesPriorityOverLetters:Bool { [.love,.rock,.positive,.negative,.shaka].contains(self) }

    /// Oriented pixel points, MediaPipe21 ordering, y-down (the shared Vision sampler).
    /// Require measured joints; neither cropped hands nor a side-on line invent a sign.
    static func match(_ input:[CGPoint?])->Self? {
        guard input.count==21,input.allSatisfy({$0.map{$0.x.isFinite && $0.y.isFinite} ?? false}) else { return nil }
        let p=input.compactMap{$0}
        func d(_ a:Int,_ b:Int)->CGFloat { hypot(p[a].x-p[b].x,p[a].y-p[b].y) }
        let span=d(5,17),length=d(0,9),scale=(span+length)/2
        guard scale>0.00001,span>scale*0.35,length>scale*0.35 else { return nil }
        let a=CGPoint(x:p[5].x-p[0].x,y:p[5].y-p[0].y),b=CGPoint(x:p[17].x-p[0].x,y:p[17].y-p[0].y)
        guard abs(a.x*b.y-a.y*b.x)>scale*scale*0.07 else { return nil }
        func straight(_ m:Int,_ j:Int,_ t:Int)->CGFloat {
            let ax=p[j].x-p[m].x,ay=p[j].y-p[m].y,bx=p[t].x-p[j].x,by=p[t].y-p[j].y
            let den=hypot(ax,ay)*hypot(bx,by)
            return den>0.000001 ? (ax*bx+ay*by)/den : -1
        }
        // The dead band between folded and extended is deliberately unclassified.
        func state(_ m:Int)->Int {
            if straight(m,m+1,m+3)>0.65,d(m+3,0)>d(m+1,0)+scale*0.17,d(m+3,m)>scale*0.48 { return 1 }
            if d(m+3,0)<d(m+1,0)+scale*0.02,d(m+3,m)<scale*0.65 { return 0 }
            return -1
        }
        let fingers=[5,9,13,17].map(state)
        let thumbStraight=straight(2,3,4)>0.55 && d(2,4)>scale*0.38
        let thumbOpen=thumbStraight && d(4,5)>span*0.80
        let thumbClosed=d(4,5)<span*0.62
        if fingers == [1,0,0,1] {
            if thumbOpen { return .love };if thumbClosed { return .rock };return nil
        }
        if fingers == [0,0,0,1],thumbOpen { return .shaka }
        if fingers == [0,0,0,0],thumbOpen {
            let dx=p[4].x-p[2].x,dy=p[4].y-p[2].y
            guard abs(dy)>scale*0.38,abs(dy)>abs(dx)*1.15 else { return nil }
            return dy<0 ? .positive : .negative
        }
        if fingers[1...3].allSatisfy({$0==1}),d(4,8)<scale*0.28, fingers[0] != 1 { return .okay }
        if fingers == [1,1,0,0],thumbClosed,d(8,12)>scale*0.30 { return .peace }
        if fingers == [1,1,1,1],thumbOpen { return .stop }
        return nil
    }
}

struct RealLifeGestureRecognizer: Sendable {
    private var candidate:RealLifeSimpleGesture?
    private var since:Double=0
    private var last:Double?
    private var count=0
    private var emitted:RealLifeSimpleGesture?
    mutating func reset() { self=Self() }
    mutating func consume(hands:[[CGPoint?]],timestamp:Double)->RealLifeLibrasResult {
        let supported=RealLifeSimpleGesture.allCases.map(\.title)
        guard timestamp.isFinite else { reset();return RealLifeLibrasResult(label:nil,confidence:0,status:"Mostre uma mão inteira.",supported:supported,category:.gesture) }
        if let last,timestamp<=last || timestamp-last>0.30 { reset() }
        last=timestamp
        guard hands.count==1,let gesture=RealLifeSimpleGesture.match(hands[0]) else {
            candidate=nil;count=0;emitted=nil
            return RealLifeLibrasResult(label:nil,confidence:0,status:"Mostre um gesto do catálogo com uma mão inteira.",supported:supported,category:.gesture)
        }
        if candidate != gesture { candidate=gesture;since=timestamp;count=0;emitted=nil }
        count+=1
        let progress=min(1,max(0,(timestamp-since)/0.20))
        guard count>=3,progress>=1 else {
            return RealLifeLibrasResult(label:nil,confidence:0,status:"Confirmando gesto…",supported:supported,progress:progress,category:.gesture)
        }
        let isNew=emitted != gesture;emitted=gesture
        // A geometric rule has no calibrated probability: do not invent a percentage.
        return RealLifeLibrasResult(label:gesture.title,confidence:0,status:gesture.emoji+" "+gesture.title+" · gesto convencional",supported:supported,progress:1,isNew:isNew,category:.gesture)
    }
}

struct RealLifeSignReader: Sendable {
    private var letters:RealLifeLibrasRecognizer
    private var gestures=RealLifeGestureRecognizer()
    private var profile:RealLifeSignProfile?
    init(model:RealLifeLibrasModel? = RealLifeLibrasModel.bundled) { letters=RealLifeLibrasRecognizer(model:model) }
    mutating func reset() { letters.reset();gestures.reset();profile=nil }
    mutating func consume(hands:[[CGPoint?]],timestamp:Double,profile value:RealLifeSignProfile)->RealLifeLibrasResult {
        if profile != value { reset();profile=value }
        if value == .letters { return letters.consume(hands:hands,timestamp:timestamp) }
        let gesture=gestures.consume(hands:hands,timestamp:timestamp)
        if value == .gestures { return gesture }
        if hands.count==1,let match=RealLifeSimpleGesture.match(hands[0]),match.takesPriorityOverLetters {
            letters.reset();return gesture
        }
        let letter=letters.consume(hands:hands,timestamp:timestamp)
        if letter.label != nil || letter.progress>0 { return letter }
        return gesture.label != nil || gesture.progress>0 ? gesture : letter
    }
}

struct RealLifeLibrasModel: Decodable, Sendable {
    struct Layer: Decodable, Sendable {
        let inputCount: Int
        let outputCount: Int
        let weights: [Double]
        let bias: [Double]
        let activation: String
    }
    struct Centroid: Decodable, Sendable {
        let label: String
        let center: [Double]
        let radius: Double
    }
    struct Pose: Decodable, Sendable {
        let letter: String
        let points: [[Double]]
        let sample: String
        let sampleFeature: [Double]
    }
    struct Thresholds: Decodable, Sendable {
        let probability: Double
        let margin: Double
        let holdSeconds: Double
        let minimumSamples: Int
        let maximumGapSeconds: Double
        let maximumMotion: Double
    }
    struct Source: Decodable, Sendable {
        let url: String
        let commit: String
        let doi: String
        let license: String
        let licenseText: String
        let authors: String
        let note: String
    }
    let schemaVersion: Int
    let language: String
    let scope: String
    let labels: [String]
    let feature: String
    let mean: [Double]
    let scale: [Double]
    let layers: [Layer]
    let centroids: [Centroid]
    let poses: [Pose]
    let thresholds: Thresholds
    let source: Source

    static let bundled: Self? = try? load()

    static func load(bundle: Bundle = .main) throws -> Self {
        guard let url=bundle.url(forResource:"RealLifeLibrasModel",withExtension:"json") else {
            throw ModelError.missing
        }
        return try decode(Data(contentsOf:url))
    }
    static func decode(_ data: Data) throws -> Self {
        guard data.count<=2_000_000 else { throw ModelError.invalid }
        let model=try JSONDecoder().decode(Self.self,from:data)
        try model.validate();return model
    }
    enum ModelError: LocalizedError {
        case missing,invalid
        var errorDescription:String? {
            switch self {
            case .missing:return "Modelo local de datilologia não incluído. Reinstale a versão completa do Jarvis."
            case .invalid:return "O modelo local de datilologia não passou na verificação. Reinstale o Jarvis."
            }
        }
    }
    func validate() throws {
        let expected=Array("ABCDEILMNORSUVW").map(String.init)
        guard schemaVersion==1,language=="bzs",scope=="static-fingerspelling-15",labels==expected,
              feature=="wrist-palm-rotation-reflection-2d-v1",mean.count==42,scale.count==42,
              mean.allSatisfy(\.isFinite),scale.allSatisfy({$0.isFinite && $0>0}),layers.count==3,
              source.license=="MIT",source.commit.count==40,!source.licenseText.isEmpty,
              thresholds.probability>=0.85,thresholds.probability<1,thresholds.margin>=0.15,thresholds.margin<1,
              (0.15...0.5).contains(thresholds.holdSeconds),(2...8).contains(thresholds.minimumSamples),
              (0.1...0.5).contains(thresholds.maximumGapSeconds),(0.01...0.5).contains(thresholds.maximumMotion) else { throw ModelError.invalid }
        var width=42
        for (index,layer) in layers.enumerated() {
            guard layer.inputCount==width,(1...128).contains(layer.outputCount),
                  layer.weights.count==layer.inputCount*layer.outputCount,layer.bias.count==layer.outputCount,
                  layer.weights.allSatisfy(\.isFinite),layer.bias.allSatisfy(\.isFinite),
                  layer.activation==(index==layers.count-1 ? "softmax" : "relu") else { throw ModelError.invalid }
            width=layer.outputCount
        }
        guard width==labels.count,centroids.map(\.label)==labels,poses.map(\.letter)==labels else { throw ModelError.invalid }
        for row in centroids {
            guard row.center.count==42,row.center.allSatisfy(\.isFinite),row.radius.isFinite,(0.01...3).contains(row.radius) else { throw ModelError.invalid }
        }
        for pose in poses {
            guard pose.points.count==21,pose.points.allSatisfy({$0.count==3 && $0.allSatisfy(\.isFinite)}),
                  pose.sampleFeature.count==42,pose.sampleFeature.allSatisfy(\.isFinite) else { throw ModelError.invalid }
        }
    }

    /// Pixel x/y in MediaPipe21 order, y-down. Match the training image aspect ratio.
    static func features(_ points:[CGPoint?])->[Double]? {
        guard points.count==21,points.allSatisfy({$0.map{$0.x.isFinite && $0.y.isFinite} ?? false}),
              let wrist=points[0],let middle=points[9],let index=points[5],let little=points[17] else { return nil }
        let dx=Double(middle.x-wrist.x),dy=Double(middle.y-wrist.y),length=hypot(dx,dy)
        let span=hypot(Double(index.x-little.x),Double(index.y-little.y))
        guard length>0.00001,span>0.00001 else { return nil }
        let ux=dx/length,uy=dy/length,sx=uy,sy = -ux
        let side=Double(index.x-little.x)*sx+Double(index.y-little.y)*sy
        let mirror:Double=side>=0 ? 1 : -1,scale=(length+span)/2
        let ax=Double(index.x-wrist.x),ay=Double(index.y-wrist.y)
        let bx=Double(little.x-wrist.x),by=Double(little.y-wrist.y)
        guard abs(ax*by-ay*bx)/(scale*scale)>0.03 else { return nil }
        var result:[Double]=[];result.reserveCapacity(42)
        for point in points {
            guard let point else { return nil }
            let x=Double(point.x-wrist.x),y=Double(point.y-wrist.y)
            let a=(x*sx+y*sy)*mirror/scale,b=(x*ux+y*uy)/scale
            guard a.isFinite,b.isFinite,abs(a)<4,abs(b)<4 else { return nil }
            result.append(a);result.append(b)
        }
        return result
    }

    struct Prediction: Sendable {
        let label:String
        let probability:Double
        let margin:Double
        let distance:Double
        let eligible:Bool
    }
    func predict(features:[Double])->Prediction? {
        guard features.count==42,features.allSatisfy(\.isFinite) else { return nil }
        var values=zip(features,zip(mean,scale)).map { min(12,max(-12,($0.0-$0.1.0)/$0.1.1)) }
        for layer in layers {
            var output=[Double](repeating:0,count:layer.outputCount)
            for j in 0..<layer.outputCount {
                var sum=layer.bias[j]
                for i in 0..<layer.inputCount { sum+=values[i]*layer.weights[j*layer.inputCount+i] }
                output[j]=layer.activation=="relu" ? max(0,sum) : sum
            }
            if layer.activation=="softmax" {
                guard let maximum=output.max(),maximum.isFinite else { return nil }
                output=output.map{exp($0-maximum)};let total=output.reduce(0,+)
                guard total.isFinite,total>0 else { return nil };output=output.map{$0/total}
            }
            values=output
        }
        let ranked=values.indices.sorted{values[$0]>values[$1]}
        guard ranked.count>=2,let index=ranked.first else { return nil }
        let probability=values[index],margin=probability-values[ranked[1]]
        let centroid=centroids[index]
        let distance=sqrt(zip(features,centroid.center).reduce(0){$0+pow($1.0-$1.1,2)}/42)
        return Prediction(label:labels[index],probability:probability,margin:margin,distance:distance,
                          eligible:probability>=thresholds.probability && margin>=thresholds.margin && distance<=centroid.radius)
    }
}

/// Serial-queue value type. No camera ownership, networking, disk writes or TTS.
struct RealLifeLibrasRecognizer: Sendable {
    private let model:RealLifeLibrasModel?
    private var previous:[Double]?
    private var candidate:String?
    private var candidateSince:Double=0
    private var samples=0
    private var lastTimestamp:Double?
    private var emitted:String?

    init(model:RealLifeLibrasModel? = RealLifeLibrasModel.bundled) { self.model=model }
    var supported:[String] { model?.labels ?? [] }
    mutating func reset() {
        previous=nil;candidate=nil;samples=0;lastTimestamp=nil;emitted=nil;candidateSince=0
    }
    mutating func consume(hands:[[CGPoint?]],timestamp:Double)->RealLifeLibrasResult {
        let start=ProcessInfo.processInfo.systemUptime
        func result(_ text:String,label:String?=nil,confidence:Double=0,progress:Double=0,isNew:Bool=false)->RealLifeLibrasResult {
            RealLifeLibrasResult(label:label,confidence:confidence,status:text,supported:supported,progress:progress,isNew:isNew,
                                processingMS:(ProcessInfo.processInfo.systemUptime-start)*1000)
        }
        guard let model else { reset();return result(RealLifeLibrasModel.ModelError.missing.localizedDescription) }
        guard timestamp.isFinite else { reset();return result("Não consegui acompanhar a mão. Mostre uma letra estática.") }
        if let last=lastTimestamp,timestamp<=last || timestamp-last>model.thresholds.maximumGapSeconds { reset() }
        lastTimestamp=timestamp
        guard hands.count==1 else {
            previous=nil;candidate=nil;samples=0;emitted=nil
            return result(hands.isEmpty ? "Mostre uma mão inteira para soletrar." : "Este alfabeto lê uma mão por vez; palavras com duas mãos ainda não são reconhecidas.")
        }
        guard let feature=RealLifeLibrasModel.features(hands[0]),let prediction=model.predict(features:feature) else {
            previous=nil;candidate=nil;samples=0;emitted=nil
            return result("Não consegui ler os 21 pontos. Afaste um pouco a mão e melhore a luz.")
        }
        let motion=previous.map{sqrt(zip($0,feature).reduce(0){$0+pow($1.0-$1.1,2)}/42)} ?? 0
        previous=feature
        guard prediction.eligible,motion<=model.thresholds.maximumMotion else {
            candidate=nil;samples=0;emitted=nil
            return result(motion>model.thresholds.maximumMotion ? "Estabilize a letra por um instante." : "Não entendi esse sinal. Este modo reconhece somente as 15 letras indicadas.",confidence:prediction.probability)
        }
        if candidate != prediction.label { candidate=prediction.label;candidateSince=timestamp;samples=0;emitted=nil }
        samples+=1
        let progress=min(1,max(0,(timestamp-candidateSince)/model.thresholds.holdSeconds))
        guard samples>=model.thresholds.minimumSamples,progress>=1 else {
            return result("Confirmando a letra…",confidence:prediction.probability,progress:progress)
        }
        let isNew=emitted != prediction.label;emitted=prediction.label
        return result("Letra "+prediction.label+" · datilologia local",label:prediction.label,confidence:prediction.probability,progress:1,isNew:isNew)
    }
}

struct RealLifeSigningPlan: Sendable {
    struct Token: Identifiable, Sendable {
        let id:Int
        let text:String
        let pose:RealLifeLibrasModel.Pose?
    }
    let tokens:[Token]
    let unsupported:[String]
    init(text:String,model:RealLifeLibrasModel? = RealLifeLibrasModel.bundled) {
        let poses=Dictionary(uniqueKeysWithValues:(model?.poses ?? []).map{($0.letter,$0)})
        var missing:Set<String>=[];var result:[Token]=[]
        for character in text.prefix(120).uppercased() {
            let raw=String(character)
            if character.isWhitespace { result.append(Token(id:result.count,text:" ",pose:nil));continue }
            guard character.isLetter else { continue }
            // Ç is dynamic; folding it to C would silently change the sign.
            let letter=raw=="Ç" ? raw : raw.folding(options:.diacriticInsensitive,locale:Locale(identifier:"pt_BR"))
            let pose=poses[letter]
            if pose==nil { missing.insert(letter) }
            result.append(Token(id:result.count,text:letter,pose:pose))
        }
        tokens=result;unsupported=missing.sorted()
    }
}
