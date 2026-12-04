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
