import Foundation
import SceneKit
import UIKit
import simd

/// All dimensions are in metres. The compact recipe can also reconstruct a saved object.
struct LiveCreation: Equatable {
    enum Shape: String { case robo, arvore, luminaria
        var title: String { switch self { case .robo: return "Robô"; case .arvore: return "Árvore"; case .luminaria: return "Luminária" } }
        var defaultCM: Int { switch self { case .robo: return 80; case .arvore: return 120; case .luminaria: return 60 } }
        var radiusRatio: Float { switch self { case .robo: return 0.38; case .arvore: return 0.37; case .luminaria: return 0.23 } }
    }
    enum Tint: String, CaseIterable { case azul, vermelho, verde, amarelo, branco, roxo
        var color: UIColor { switch self {
        case .azul:return .systemCyan;case .vermelho:return .systemRed;case .verde:return .systemGreen
        case .amarelo:return .systemYellow;case .branco:return .white;case .roxo:return .systemPurple
        } }
    }
    let shape: Shape
    let tint: Tint
    let cm: Int
    var searchSubject: String? = nil
    var onTable = false
    var meters: Float { Float(cm)/100 }
    static let allowedCM = 10...300

    static func command(_ input: String) -> WallARCommand? {
        let negative = input.range(of:#"[-−]\s*\d"#,options:.regularExpression) != nil
        let decimal = input.replacingOccurrences(of: #"(?<=\d)[.,](?=\d)"#, with:" virgula ", options:.regularExpression)
        let words = PhoneIntentPhrases.normalized(decimal)
        if let join = words.range(of: #"\s+(?:e|para) (?=(?:procura|procure|encontra|encontre|busca|busque) )"#, options: .regularExpression) {
            let creation = String(words[..<join.lowerBound]), search = String(words[join.upperBound...])
            guard let initial = command(creation), case .createHere(var robot) = initial, robot.shape == .robo,
                  !negative, case .search(let name)? = VisualMemoryCommand.parse(search) else { return nil }
            robot.searchSubject = name
            return .createHere(robot)
        }
        let pattern = #"^(?:cria|crie|criar|gera|gere|gerar|monta|monte) (?:um |uma |o |a )?(robo|arvore|luminaria)\b(.*)$"#
        guard let match = words.range(of:pattern,options:.regularExpression), match == words.startIndex..<words.endIndex,
              let name = words.split(separator:" ").dropFirst().first(where:{Shape(rawValue:String($0)) != nil}),
              let shape = Shape(rawValue:String(name)), let location = words.range(of:" "+name) else { return nil }
        guard !negative else { return .creationHelp }
        var tail = String(words[location.upperBound...])
        let colors = ["vermelha":"vermelho","amarela":"amarelo","branca":"branco","roxa":"roxo"]
        for (a,b) in colors { tail = tail.replacingOccurrences(of:"\\b"+a+"\\b",with:b,options:.regularExpression) }
        let tablePhrase = tail.range(of:#"\b(?:na|sobre a|em cima da) mesa\b"#,options:.regularExpression)
        let onTable = tablePhrase != nil
        if let tablePhrase { tail.removeSubrange(tablePhrase) }
        let tokens = tail.split(separator:" ").map(String.init)
        if onTable && (tokens.contains("chao") || tokens.contains("piso")) {return .creationHelp}
        let tints = Set(tokens.compactMap(Tint.init(rawValue:)))
        guard tints.count<=1 else { return .creationHelp }
        let units = Set(["cm","centimetro","centimetros","m","metro","metros"])
        let filler = Set(["aqui","ali","agora","nesse","neste","nesta","nessa","local","no","na","chao","piso","de","com","altura","alto","alta","cor"])
        let measure = tokens.filter { !filler.contains($0) && Tint(rawValue:$0) == nil }
        let height: Int
        if measure.isEmpty { height=shape.defaultCM }
        else {
            guard let unitIndex=measure.firstIndex(where:units.contains), unitIndex>0 else { return .creationHelp }
            let unit=measure[unitIndex], before=Array(measure[..<unitIndex]), after=Array(measure.dropFirst(unitIndex+1))
            let inMeters=["metro","metros","m"].contains(unit)
            guard let n=number(before), n.isFinite, n>=0, n<=300 else { return .creationHelp }
            var total = n * (inMeters ? 100 : 1)
            if !after.isEmpty {
                guard inMeters, after.first == "e" else { return .creationHelp }
                var extra = Array(after.dropFirst())
                if extra == ["meio"] { total += 50 }
                else {
                    if let last=extra.last, ["cm","centimetro","centimetros"].contains(last) { extra.removeLast() }
                    guard let rest=number(extra), rest>=0, rest<100 else { return .creationHelp }
                    total += rest
                }
            }
            guard total >= Double(allowedCM.lowerBound), total <= Double(allowedCM.upperBound) else { return .creationHelp }
            height=Int(total.rounded())
        }
        let tint=tints.first ?? (shape == .arvore ? .verde : .azul)
        return .createHere(.init(shape:shape,tint:tint,cm:height,onTable:onTable))
    }

    private static func number(_ tokens:[String]) -> Double? {
        if tokens.count==2,tokens.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }) {
            return Double(tokens.joined(separator:"."))
        }
        let text=tokens.joined(separator:" ")
        if let decimal=text.range(of:" virgula ") {
            let a=String(text[..<decimal.lowerBound]), b=String(text[decimal.upperBound...])
            guard let whole=integer(a), let fraction=integer(b), fraction>=0 else { return nil }
            let digits=b.allSatisfy(\.isNumber) ? b : String(fraction)
            return Double("\(whole).\(digits)")
        }
        return integer(text).map(Double.init)
    }
    private static func integer(_ s:String)->Int? {
        if !s.isEmpty,s.allSatisfy(\.isNumber) { return Int(s) }
        // Use an exact vocabulary: NumberFormatter may accept a partial phrase.
        return spoken[s]
    }
    private static let spoken:[String:Int] = {
        let fmt=NumberFormatter();fmt.locale=Locale(identifier:"pt_BR");fmt.numberStyle = .spellOut
        var result=["um":1,"uma":1,"dois":2,"duas":2]
        for i in 0...300 {
            if let word=fmt.string(from:NSNumber(value:i)) { result[PhoneIntentPhrases.normalized(word)]=i }
        }
        return result
    }()

    func identifier(variant:Int) -> String { "live62_\(shape.rawValue)_\(tint.rawValue)_\(cm)_\(variant)" }
    static func decode(_ id:String) -> (LiveCreation,Int)? {
        let p=id.split(separator:"_")
        guard p.count==5,p[0]=="live62", let shape=Shape(rawValue:String(p[1])),let tint=Tint(rawValue:String(p[2])),
              let cm=Int(p[3]),allowedCM.contains(cm),let variant=Int(p[4]),(0..<16).contains(variant) else { return nil }
        return (.init(shape:shape,tint:tint,cm:cm),variant)
    }

    @MainActor func node(variant:Int) -> SCNNode {
        let root=SCNNode()
        func material(_ color:UIColor, metal:CGFloat=0, glow:Bool=false)->SCNMaterial {
            let m=SCNMaterial();m.diffuse.contents=color;m.metalness.contents=metal;m.roughness.contents=0.46
            if glow { m.emission.contents=color;m.emission.intensity=0.65 }
            return m
        }
        let shell=material(tint.color,metal:0.32), joint=material(UIColor(white:0.19,alpha:1),metal:0.55)
        let light=material(.white,glow:true)
        func part(_ geometry:SCNGeometry,_ mat:SCNMaterial,_ x:Float,_ y:Float,_ z:Float) {
            geometry.materials=[mat];let n=SCNNode(geometry:geometry);n.simdPosition=SIMD3(x,y,z);root.addChildNode(n)
        }
        func box(_ w:CGFloat,_ h:CGFloat,_ d:CGFloat,_ mat:SCNMaterial,_ x:Float,_ y:Float,_ z:Float) {
            part(SCNBox(width:w,height:h,length:d,chamferRadius:min(w,h,d)*0.16),mat,x,y,z)
        }
        func cylinder(_ r:CGFloat,_ h:CGFloat,_ mat:SCNMaterial,_ x:Float,_ y:Float,_ z:Float) {
            let g=SCNCylinder(radius:r,height:h);g.radialSegmentCount=16;part(g,mat,x,y,z)
        }
        let detail=Float(variant%4)*0.009
        switch shape {
        case .robo:
            for side:Float in [-1,1] {
                box(0.14,0.10,0.21,joint,side*0.105,0.05,0.025)
                cylinder(0.054,0.22,joint,side*0.105,0.19,0)
                box(0.14,0.16,0.15,shell,side*0.105,0.25,0)
                let pivot=SCNNode()
                pivot.name = side > 0 ? "liveRobotRightShoulder" : "liveRobotLeftShoulder"
                pivot.simdPosition=SIMD3(side*(0.244+detail),0.71,0)
                root.addChildNode(pivot)
                func armPart(_ geometry:SCNGeometry,_ material:SCNMaterial,_ y:Float) {
                    let item=SCNNode(geometry:geometry);geometry.materials=[material]
                    item.simdPosition=SIMD3(0,y,0);pivot.addChildNode(item)
                }
                armPart(SCNBox(width:0.11,height:0.16,length:0.15,chamferRadius:0.018),shell,-0.08)
                let elbow=SCNCylinder(radius:0.041,height:0.19);elbow.radialSegmentCount=16
                armPart(elbow,joint,-0.23)
                armPart(SCNBox(width:0.09,height:0.09,length:0.11,chamferRadius:0.014),shell,-0.33)
            }
            box(0.31,0.14,0.20,joint,0,0.36,0)
            box(CGFloat(0.38+detail),0.29,0.22,shell,0,0.555,0)
            box(0.12,0.045,0.015,light,0,0.59,0.114)
            cylinder(0.065,0.09,joint,0,0.735,0)
            box(CGFloat(0.28+detail),0.17,0.20,shell,0,0.846,0)
            box(0.235,0.070,0.025,joint,0,0.85,0.105)
            for side:Float in [-1,1] { box(0.055,0.021,0.013,light,side*0.060,0.85,0.122) }
            cylinder(0.010,0.055,joint,variant%2==0 ? -0.08:0.08,0.955,0)
            part(SCNSphere(radius:0.018),light,variant%2==0 ? -0.08:0.08,0.982,0)
        case .arvore:
            cylinder(0.065,0.48,material(.brown),0,0.24,0)
            for (r,h,y) in [(0.33,0.46,0.49),(0.255,0.40,0.67),(0.17,0.32,0.84)] {
                let g=SCNCone(topRadius:0,bottomRadius:r,height:h);g.radialSegmentCount=7+variant%5
                part(g,shell,0,Float(y),0);root.childNodes.last?.eulerAngles.y=Float(variant)*Float(y)
            }
        case .luminaria:
            cylinder(0.19,0.045,joint,0,0.0225,0);cylinder(0.027,0.76,shell,0,0.42,0)
            cylinder(0.10,0.12,light,0,0.85,0)
            let shade=SCNCone(topRadius:0.065,bottomRadius:CGFloat(0.17+detail),height:0.12)
            shade.radialSegmentCount=12+variant;part(shade,shell,0,0.94,0)
        }
        root.simdScale=SIMD3(repeating:meters)
        return root
    }
}

struct LiveGroundLock {
    private var anchor:UUID?
    private var origin=SIMD3<Float>.zero
    private var since:TimeInterval=0
    mutating func accepts(_ id:UUID, _ point:SIMD3<Float>, at time:TimeInterval)->Bool {
        if anchor != id || simd_distance(point,origin)>0.08 || time<since {
            anchor=id;origin=point;since=time;return false
        }
        return time-since>=0.25
    }
}
