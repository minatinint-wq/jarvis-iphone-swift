import Foundation

struct CarVisualMatch:Equatable {
    let key:String
    let brand:String
    let model:String
    let confidence:Double
    let years:String?
    var name:String { brand+" "+model }
    var spoken:String { "Parece ser um "+name+"." }
}

struct CarVisualCatalog {
    struct Label:Decodable {
        let index:Int,className:String,make:String,model:String,rarity:String
        let yearStart:Int?,yearEnd:Int?
    }
    struct Manifest:Decodable {
        let numClasses:Int
        let confidenceThresholds:[String:Double]
    }
    struct Pair:Decodable { let classA:String,classB:String;let marginThreshold:Double? }
    let labels:[Label]
    let thresholds:[String:Double]
    let pairs:[Pair]
    let temperature:Double
    let minimumProbability:Double
    init(bundle:Bundle = .main,directory:URL? = nil,temperatureOverride:Double? = nil)throws {
        func read<T:Decodable>(_ name:String,_ type:T.Type)throws->T {
            guard let file=directory?.appendingPathComponent(name+".json") ?? bundle.url(forResource:name,withExtension:"json") else { throw CocoaError(.fileNoSuchFile) }
            let decoder=JSONDecoder();decoder.keyDecodingStrategy = .convertFromSnakeCase
            return try decoder.decode(type,from:Data(contentsOf:file))
        }
        labels=try read("CarVisualClasses",[Label].self)
        let manifest=try read("CarVisualManifest",Manifest.self)
        thresholds=manifest.confidenceThresholds;pairs=try read("CarVisualConfusions",[Pair].self)
        struct Calibration:Decodable { let temperature:Double,minimumProbability:Double }
        let calibration=try? read("CarVisualCalibration",Calibration.self)
        temperature=temperatureOverride ?? calibration?.temperature ?? 1
        minimumProbability=calibration?.minimumProbability ?? 0.65
        guard temperature.isFinite,(1...3).contains(temperature),minimumProbability.isFinite,(0.65...0.99).contains(minimumProbability) else { throw CocoaError(.fileReadCorruptFile) }
        guard labels.count==897,manifest.numClasses==labels.count,labels.enumerated().allSatisfy({$0.offset==$0.element.index}) else { throw CocoaError(.fileReadCorruptFile) }
    }
    func accepted(logits:[Double])->CarVisualMatch? {
        guard logits.count==labels.count,logits.allSatisfy(\.isFinite),let maximum=logits.max() else { return nil }
        let weights=logits.map{exp(($0-maximum)/temperature)},sum=weights.reduce(0,+)
        guard sum.isFinite,sum>0 else { return nil }
        let order=weights.indices.sorted{weights[$0]>weights[$1]},best=order[0],label=labels[best],probability=weights[best]/sum
        guard label.rarity != "BACKGROUND",probability>=max(minimumProbability,thresholds[label.rarity] ?? 0.70) else { return nil }
        let others=order.dropFirst().filter{labels[$0].rarity != "BACKGROUND"}
        if let second=others.first {
            let name=labels[second].className
            let pair=pairs.first{($0.classA==label.className && $0.classB==name) || ($0.classB==label.className && $0.classA==name)}
            guard probability-weights[second]/sum >= max(0.12,pair?.marginThreshold ?? 0.12) else { return nil }
        }
        let years=label.yearStart.map { start in label.yearEnd.map{"\(start)–\($0)"} ?? "a partir de \(start)" }
        return CarVisualMatch(key:label.className,brand:label.make,model:label.model,confidence:probability,years:years)
    }
}

struct CarVisualConsensus {
    private var last:CarVisualMatch?
    private var lastTime = -Double.infinity
    private var count=0
    private(set) var confirmed:CarVisualMatch?
    mutating func observe(_ value:CarVisualMatch?,time:Double) {
        guard confirmed==nil else { return }
        guard let value,time.isFinite,time>lastTime else { count=0;last=nil;return }
        if last?.key==value.key,time-lastTime<4 { count+=1 } else { count=1 }
        last=value;lastTime=time
        if count>=2 { confirmed=value }
    }
}

struct CarVisualAnnouncement:Identifiable,Equatable {
    let id=UUID()
    let text:String
    var requested=false
}
