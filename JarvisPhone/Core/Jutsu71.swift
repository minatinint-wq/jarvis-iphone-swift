import Foundation

struct HandPoint71:Equatable {
    var x:Double;var y:Double
    init(_ x:Double,_ y:Double){self.x=x;self.y=y}
    var finite:Bool{x.isFinite && y.isFinite}
    func distance(_ p:Self)->Double{hypot(x-p.x,y-p.y)}
}

/// Inspired by hand seals; these six camera-friendly adaptations do not require
/// interlaced/occluded fingers. Both complete observed hands must agree.
enum JutsuSeal71:String,CaseIterable,Codable {
    case tiger,ram,dragon,horse,bird,snake
    var title:String{switch self {
    case .tiger:return "Tigre"
    case .ram:return "Carneiro"
    case .dragon:return "Dragão"
    case .horse:return "Cavalo"
    case .bird:return "Pássaro"
    case .snake:return "Serpente"
    }}
    var instructions:String{switch self {
    case .tiger:return "Nas duas mãos, estenda indicador e médio; dobre anelar e mínimo."
    case .ram:return "Nas duas mãos, estenda só o indicador."
    case .dragon:return "Faça uma pinça/OK em cada mão; deixe os outros três dedos estendidos."
    case .horse:return "Feche os dois punhos e aproxime-os, sem esconder um atrás do outro."
    case .bird:return "Mostre as duas palmas abertas, afastadas."
    case .snake:return "Mostre as duas palmas abertas, próximas, com um pequeno espaço entre elas."
    }}
}

struct JutsuRecipe71 {
    let power:Power70;let seals:[JutsuSeal71]
    var title:String{power.title}
    var sequence:String{seals.map(\.title).joined(separator:" → ")}
    static let all:[Self]=[
        .init(power:.repulsor,seals:[.tiger,.ram,.dragon]),
        .init(power:.lightning,seals:[.snake,.ram,.dragon]),
        .init(power:.energy,seals:[.ram,.tiger,.bird]),
        .init(power:.shield,seals:[.bird,.snake,.ram]),
        .init(power:.telekinesis,seals:[.dragon,.ram,.snake]),
        .init(power:.whip,seals:[.snake,.dragon,.tiger]),
        .init(power:.ice,seals:[.bird,.ram,.tiger]),
        .init(power:.shockwave,seals:[.horse,.tiger,.ram]),
        .init(power:.fire,seals:[.horse,.snake,.tiger]),
        .init(power:.rift,seals:[.dragon,.snake,.bird]),
        .init(power:.swarm,seals:[.bird,.tiger,.dragon]),
        .init(power:.bow,seals:[.ram,.dragon,.tiger]),
        .init(power:.build,seals:[.horse,.ram,.snake]),
        .init(power:.transform,seals:[.snake,.horse,.dragon])]
    static func recipe(_ power:Power70)->Self{all.first{$0.power==power}!}
}

/// Compact UI state driven only by confirmed recognizer events, never raw frames.
struct JutsuHUD71:Equatable {
    enum Phase:Equatable {case idle,collecting,prepared,cast,interrupted,mismatch}
    private(set) var seals:[JutsuSeal71]=[]
    private(set) var power:Power70?
    private(set) var phase:Phase = .idle
    var sealText:String? {seals.last.map{"Selo: "+$0.title}}
    var progressText:String {"\(seals.count)/3"}
    var sequenceText:String {seals.map(\.title).joined(separator:" → ")}
    var powerText:String? {
        guard let power else{return nil}
        return (phase == .cast ? "Conjurado: ":"Poder reconhecido: ")+power.title
    }
    var guidance:String {switch phase {
    case .idle:return "Mostre as duas mãos."
    case .collecting:return "Continue a sequência."
    case .prepared:return "Abra as duas palmas para conjurar."
    case .cast:return "Faça outra sequência para trocar."
    case .interrupted:return "Sequência interrompida. Recomece."
    case .mismatch:return "Selo fora da sequência. Recomece."
    }}
    mutating func update(_ event:JutsuState71.Event) {
        switch event {
        case .none:break
        case .progress(let confirmed):seals=confirmed;power=nil;phase = .collecting
        case .prepared(let recognized):seals=JutsuRecipe71.recipe(recognized).seals;power=recognized;phase = .prepared
        case .cast(let recognized):seals=JutsuRecipe71.recipe(recognized).seals;power=recognized;phase = .cast
        case .reset:
            let engaged=phase != .idle
            self=Self();if engaged {phase = .interrupted}
        case .mismatch:self=Self();phase = .mismatch
        case .exit:self=Self()
        }
    }
}

enum JutsuPose71 {
    enum Finger:Equatable {case extended,folded,uncertain}
    enum Shape:Equatable {case open,two,one,pinch,fist,unknown}
    struct Hand {let shape:Shape;let center:HandPoint71;let span:Double}
    struct Observation {
        var seal:JutsuSeal71?
        var bothPalms=false
        var farFists=false
        var paired=false
    }
    private static func finger(_ joints:[HandPoint71?],_ base:Int)->Finger {
        guard let wrist=joints[0],let mcp=joints[base],let pip=joints[base+1],let tip=joints[base+3] ?? joints[base+2] else{return .uncertain}
        let ax=mcp.x-pip.x,ay=mcp.y-pip.y,bx=tip.x-pip.x,by=tip.y-pip.y
        let denominator=hypot(ax,ay)*hypot(bx,by)
        guard denominator>0.000001 else{return .uncertain}
        let angle=(ax*bx+ay*by)/denominator
        let tipDistance=tip.distance(wrist),pipDistance=pip.distance(wrist)
        if joints[base+3] != nil,angle < -0.45 && tipDistance>pipDistance*1.08 {return .extended}
        if angle > -0.1 || tipDistance<pipDistance*1.02 {return .folded}
        return .uncertain
    }
    static func hand(_ joints:[HandPoint71?])->Hand? {
        guard joints.count==21,joints.compactMap({$0}).count>=11,joints.compactMap({$0}).allSatisfy(\.finite),
              let wrist=joints[0],let left=joints[5],let right=joints[17],let middle=joints[9] else{return nil}
        let span=left.distance(right);guard span>0.0001 else{return nil}
        let center=HandPoint71((wrist.x+left.x+right.x+middle.x)/4,(wrist.y+left.y+right.y+middle.y)/4)
        let states=[5,9,13,17].map{finger(joints,$0)}
        let pinch=joints[4].flatMap{thumb in joints[8].map{thumb.distance($0)/span<0.4}} ?? false
        let shape:Shape
        if pinch && states[1] == .extended && states[2] == .extended && states[3] == .extended {shape = .pinch}
        else if states.allSatisfy({$0 == .extended}) {shape = .open}
        else if states == [.extended,.extended,.folded,.folded] {shape = .two}
        else if states == [.extended,.folded,.folded,.folded] {shape = .one}
        else if states.allSatisfy({$0 == .folded}) {shape = .fist}
        else {shape = .unknown}
        return .init(shape:shape,center:center,span:span)
    }
    static func observe(_ joints:[[HandPoint71?]])->Observation {
        guard joints.count==2,let a=hand(joints[0]),let b=hand(joints[1]),max(a.span,b.span)/min(a.span,b.span)<2 else{return .init()}
        let distance=a.center.distance(b.center)/((a.span+b.span)/2)
        guard distance>0.8,distance<9 else{return .init()}
        var result=Observation(paired:true)
        if a.shape == .open && b.shape == .open {
            result.bothPalms=true
            if distance<2.25 {result.seal = .snake}
            else if distance>2.65 {result.seal = .bird}
        } else if a.shape == .fist && b.shape == .fist {
            if distance<2.7 {result.seal = .horse}
            else if distance>3.5 {result.farFists=true}
        } else if distance<6 {
            if a.shape == .two && b.shape == .two {result.seal = .tiger}
            if a.shape == .one && b.shape == .one {result.seal = .ram}
            if a.shape == .pinch && b.shape == .pinch {result.seal = .dragon}
        }
        return result
    }
}

/// Debounce real two-hand observations. No synthetic joints or prediction may
/// complete a seal; hand loss and UI entry can never count as a release/cast.
struct JutsuState71 {
    enum Event:Equatable {case none,progress([JutsuSeal71]),prepared(Power70),cast(Power70),reset,exit,mismatch}
    private(set) var prefix:[JutsuSeal71]=[]
    private(set) var prepared:Power70?
    private(set) var active:Power70?
    private var candidate:JutsuSeal71?,candidateSince=0.0,samples=0
    private var consumed:JutsuSeal71?
    private var last:Double?,lastSealTime=0.0,missingSince:Double?,palmSince:Double?,exitSince:Double?,releaseSince:Double?
    private var cooldownUntil=0.0
    var expected:Power70?
    mutating func reset() {let guide=expected;self=Self();expected=guide}
    mutating func update(_ observation:JutsuPose71.Observation,time:Double,blocked:Bool)->Event {
        guard time.isFinite,!blocked else{reset();return .reset}
        if let previous=last,time<=previous || time-previous>0.45 {reset();last=time;return .reset}
        last=time
        guard observation.paired else {
            candidate=nil;samples=0;palmSince=nil;releaseSince=nil
            if prepared != nil {reset();last=time;return .reset}
            if missingSince==nil {missingSince=time}
            if time-(missingSince ?? time)>0.45 && !prefix.isEmpty {reset();last=time;return .reset}
            return .none
        }
        missingSince=nil
        if observation.farFists {
            if exitSince==nil {exitSince=time}
            if time-(exitSince ?? time)>=1.4 {reset();return .exit}
            return .none
        }
        exitSince=nil
        if let power=prepared {
            guard time-lastSealTime<5 else{reset();last=time;return .reset}
            if observation.bothPalms {
                if palmSince==nil {palmSince=time}
                if time-(palmSince ?? time)>=0.4 {
                    prepared=nil;active=power;prefix=[];palmSince=nil;candidate=nil;samples=0;consumed=observation.seal;cooldownUntil=time+1;expected=nil
                    return .cast(power)
                }
            } else {palmSince=nil}
            return .none
        }
        if !prefix.isEmpty,time-lastSealTime>4 {prefix=[];consumed=nil;candidate=nil;samples=0;return .reset}
        guard time>=cooldownUntil else{return .none}
        guard let seal=observation.seal else {
            candidate=nil;samples=0
            if releaseSince==nil {releaseSince=time}
            if time-(releaseSince ?? time)>=0.15 {consumed=nil}
            return .none
        }
        releaseSince=nil
        if candidate != seal {candidate=seal;candidateSince=time;samples=1;return .none}
        samples+=1
        guard samples>=3,time-candidateSince>=0.22,consumed != seal else{return .none}
        consumed=seal;lastSealTime=time
        let recipes=expected.map{[JutsuRecipe71.recipe($0)]} ?? JutsuRecipe71.all
        var next=prefix+[seal]
        if !recipes.contains(where:{Array($0.seals.prefix(next.count))==next}) {
            next=[seal]
            if !recipes.contains(where:{$0.seals.first==seal}) {prefix=[];return .mismatch}
        }
        prefix=next
        if let completed=recipes.first(where:{$0.seals==prefix}) {prepared=completed.power;active=nil;palmSince=nil;return .prepared(completed.power)}
        return .progress(prefix)
    }
}

/// Adaptive joint smoothing: measured coordinates only. Missing points remain
/// nil and timestamps stop filtering after a gap, so stale joints cannot cast.
struct JointSmoother71 {
    private struct Sample {var point:HandPoint71;var time:Double}
    private var samples:[Sample?]=Array(repeating:nil,count:21)
    mutating func reset(){samples=Array(repeating:nil,count:21)}
    mutating func update(_ joints:[HandPoint71?],time:Double)->[HandPoint71?] {
        guard joints.count==21,time.isFinite else{reset();return Array(repeating:nil,count:21)}
        var result=[HandPoint71?](repeating:nil,count:21)
        let span=(joints[5].flatMap{a in joints[17].map{a.distance($0)}}) ?? 0
        for i in 0..<21 {
            guard let p=joints[i],p.finite else{samples[i]=nil;continue}
            var value=p
            if let old=samples[i] {
                let dt=time-old.time
                if dt>0 && dt<0.3,span>0.0001 {
                    let speed=p.distance(old.point)/span/dt
                    let cutoff=min(25,2.8+speed*3.5)
                    let alpha=1-exp(-2 * .pi*cutoff*dt)
                    value = .init(old.point.x+(p.x-old.point.x)*alpha,old.point.y+(p.y-old.point.y)*alpha)
                }
            }
            samples[i]=Sample(point:value,time:time);result[i]=value
        }
        return result
    }
}

struct HandSkeleton71 {
    private var filters=[JointSmoother71(),JointSmoother71()]
    private var centers:[HandPoint71?]=[nil,nil]
    private var last=Double.nan
    mutating func reset(){filters=[JointSmoother71(),JointSmoother71()];centers=[nil,nil];last = .nan}
    private func center(_ points:[HandPoint71?])->HandPoint71? {
        var x=0.0,y=0.0,count=0
        for index in [0,5,9,13,17] {
            if points.indices.contains(index),let point=points[index] {x+=point.x;y+=point.y;count+=1}
        }
        guard count>=3 else{return nil}
        return HandPoint71(x/Double(count),y/Double(count))
    }
    mutating func update(_ hands:[[HandPoint71?]],time:Double)->[[HandPoint71?]] {
        guard time.isFinite else{reset();return []}
        if last.isFinite && (time<=last || time-last>0.3) {reset()};last=time
        let hands=Array(hands.filter{$0.count==21}.prefix(2)),now=hands.map{center($0)}
        var slots=[0,1]
        if hands.count==2,let a=now[0],let b=now[1],let oldA=centers[0],let oldB=centers[1] {
            if a.distance(oldB)+b.distance(oldA)<a.distance(oldA)+b.distance(oldB) {slots=[1,0]}
        }
        var result:[[HandPoint71?]]=[]
        for i in hands.indices {
            let slot=slots[i]
            if let old=centers[slot],let new=now[i],let a=hands[i][5],let b=hands[i][17],old.distance(new)>a.distance(b)*1.4 {filters[slot].reset()}
            result.append(filters[slot].update(hands[i],time:time));centers[slot]=now[i]
        }
        if hands.isEmpty {reset()}
        return result
    }
}
