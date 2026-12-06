import Foundation
import CoreGraphics

enum RealLifePlate {
    static func normalized(_ input:String)->String? {
        let s=input.uppercased().filter{$0.isASCII && ($0.isLetter || $0.isNumber)}
        guard s.count==7 else { return nil }
        let raw=Array(s)
        let letters:[Character:Character]=["0":"O","1":"I","2":"Z","5":"S","6":"G","8":"B"]
        let digits:[Character:Character]=["O":"0","Q":"0","I":"1","L":"1","Z":"2","S":"5","G":"6","B":"8"]
        var candidates:Set<String>=[]
        for mercosul in [false,true] {
            // The fifth character distinguishes both formats; preserve an already legible one.
            if raw[4].isLetter && !mercosul { continue }
            if raw[4].isNumber && mercosul { continue }
            var value="",valid=true
            for (i,c) in raw.enumerated() {
                let letter=i<3 || (mercosul && i==4)
                let converted=letter ? (letters[c] ?? c) : (digits[c] ?? c)
                guard converted.isASCII && (letter ? converted.isLetter : converted.isNumber) else { valid=false;break }
                value.append(converted)
            }
            if valid { candidates.insert(value) }
        }
        return candidates.count==1 ? candidates.first : nil
    }
}

struct RealLifePlateVote {
    private var samples:[(Double,String)]=[]
    private(set) var confirmed:String?
    mutating func observe(_ text:String,confidence:Float,time:Double) {
        guard time.isFinite,confidence>=0.65,let plate=RealLifePlate.normalized(text),
              !samples.contains(where:{abs($0.0-time)<0.03}) else { return }
        samples=samples.filter{time-$0.0<5 && time>=$0.0};samples.append((time,plate))
        if samples.count>15 { samples.removeFirst(samples.count-15) }
        let counts=Dictionary(grouping:samples,by:{$0.1}).mapValues(\.count)
        if let best=counts.max(by:{$0.value<$1.value}),best.value>=3,best.value>samples.count/2 { confirmed=best.key }
    }
}

struct RealLifeDetection:Identifiable {
    var id:UUID=UUID()
    var label:String
    var box:CGRect // normalized, displayed viewport, top-left origin
    var confidence:Float
    var plate:String?
    var color:String?
    var model:String?
    var carMatch:CarVisualMatch?
    var type:String?
    static func canonical(_ label:String)->String {
        ["motorbike":"motorcycle","sofa":"couch","diningtable":"dining table","tvmonitor":"tv","aeroplane":"airplane","pottedplant":"potted plant"][label] ?? label
    }
    var isVehicle:Bool { ["car","truck","bus","motorcycle"].contains(Self.canonical(label)) }
    var isAnimal:Bool { ["bird","cat","dog","horse","sheep","cow","elephant","bear","zebra","giraffe"].contains(Self.canonical(label)) }
    var title:String {
        let names=["person":"Pessoa","bicycle":"Bicicleta","car":"Carro","motorcycle":"Moto","airplane":"Avião","bus":"Ônibus","train":"Trem","truck":"Caminhão","boat":"Barco","traffic light":"Semáforo","fire hydrant":"Hidrante","stop sign":"Placa de pare","parking meter":"Parquímetro","bench":"Banco","bird":"Pássaro","cat":"Gato","dog":"Cachorro","horse":"Cavalo","sheep":"Ovelha","cow":"Vaca","elephant":"Elefante","bear":"Urso","zebra":"Zebra","giraffe":"Girafa","backpack":"Mochila","umbrella":"Guarda-chuva","handbag":"Bolsa","tie":"Gravata","suitcase":"Mala","frisbee":"Frisbee","skis":"Esquis","snowboard":"Snowboard","sports ball":"Bola","kite":"Pipa","baseball bat":"Taco de beisebol","baseball glove":"Luva de beisebol","skateboard":"Skate","surfboard":"Prancha de surfe","tennis racket":"Raquete","bottle":"Garrafa","wine glass":"Taça","cup":"Copo","fork":"Garfo","knife":"Faca","spoon":"Colher","bowl":"Tigela","banana":"Banana","apple":"Maçã","sandwich":"Sanduíche","orange":"Laranja","broccoli":"Brócolis","carrot":"Cenoura","hot dog":"Cachorro-quente","pizza":"Pizza","donut":"Rosquinha","cake":"Bolo","chair":"Cadeira","couch":"Sofá","potted plant":"Planta em vaso","bed":"Cama","dining table":"Mesa","toilet":"Vaso sanitário","tv":"Monitor ou televisão","laptop":"Notebook","mouse":"Mouse","remote":"Controle remoto","keyboard":"Teclado","cell phone":"Celular","microwave":"Micro-ondas","oven":"Forno","toaster":"Torradeira","sink":"Pia","refrigerator":"Geladeira","book":"Livro","clock":"Relógio","vase":"Vaso","scissors":"Tesoura","teddy bear":"Urso de pelúcia","hair drier":"Secador","toothbrush":"Escova de dentes"]
        return names[Self.canonical(label)] ?? "Objeto não identificado"
    }
    static func spokenSummary(_ detections:[Self],kind:String="cena")->String {
        var names:[String]=[]
        for row in detections.sorted(by:{$0.confidence>$1.confidence}) where row.confidence>=0.5 {
            if kind == "animal" && !row.isAnimal { continue }
            if kind == "veiculo" && !row.isVehicle { continue }
            if kind == "objeto" && (row.isAnimal || row.label == "person") { continue }
            let name=kind == "veiculo" ? (row.carMatch?.name ?? row.title):row.title
            if name != "Objeto não identificado",!names.contains(name) { names.append(name) }
            if names.count==6 { break }
        }
        return names.isEmpty ? "Ainda não consegui identificar com confiança. Aponte a câmera e tente novamente." : "Identifiquei: "+names.joined(separator:", ")+"."
    }
}

struct RealLifeTracks {
    private var last:[RealLifeDetection]=[]
    private var seen:[UUID:Double]=[:]
    mutating func update(_ values:[RealLifeDetection],time:Double)->[RealLifeDetection] {
        let previous=last.filter{time-(seen[$0.id] ?? 0)<1.5}
        var used:Set<UUID>=[]
        let output=values.prefix(24).map { value -> RealLifeDetection in
            var result=value
            if let match=previous.filter({$0.label==value.label && !used.contains($0.id)})
                .max(by:{Self.iou($0.box,value.box)<Self.iou($1.box,value.box)}),Self.iou(match.box,value.box)>0.25 {
                result.id=match.id;result.plate=match.plate;result.color=match.color;result.model=match.model;result.type=match.type;result.carMatch=match.carMatch
            }
            used.insert(result.id);seen[result.id]=time;return result
        }
        last=output;seen=seen.filter{time-$0.value<1.5};return output
    }
    static func iou(_ a:CGRect,_ b:CGRect)->CGFloat {
        let intersection=a.intersection(b)
        guard !intersection.isNull else { return 0 }
        let area=intersection.width*intersection.height
        return area/max(0.000001,a.width*a.height+b.width*b.height-area)
    }
    mutating func commit(_ values:[RealLifeDetection]) { last=values }
}

enum RealLifeColor {
    static func dominant(_ pixels:[SIMD3<UInt8>])->(name:String,confidence:Double)? {
        guard pixels.count>=50 else { return nil }
        var counts:[String:Int]=[:]
        for p in pixels {
            let r=Double(p.x)/255,g=Double(p.y)/255,b=Double(p.z)/255
            let high=max(r,max(g,b)),low=min(r,min(g,b)),d=high-low,s=high>0 ? d/high : 0
            let name:String
            if high<0.18 { name="preto" }
            else if s<0.16 { name=high>0.86 ? "branco" : high>0.57 ? "prata" : "cinza" }
            else {
                var hue=high==r ? (g-b)/d : high==g ? (b-r)/d+2 : (r-g)/d+4
                hue*=60;if hue<0 { hue+=360 }
                switch hue {
                case 0..<18,340...360:name="vermelho"
                case 18..<43:name=high<0.55 ? "marrom" : s<0.40 ? "bege" : "laranja"
                case 43..<72:name="amarelo"
                case 72..<170:name="verde"
                case 170..<265:name="azul"
                default:name="roxo"
                }
            }
            counts[name,default:0]+=1
        }
        guard let top=counts.max(by:{$0.value<$1.value}) else { return nil }
        let confidence=Double(top.value)/Double(pixels.count)
        return confidence>=0.55 ? (top.key,confidence) : nil
    }
}

struct RealLifeMusicMap:Codable {
    var notes:[UInt8]
    var pinchOn:Double
    var pinchOff:Double
    static let standard=Self(notes:[74,70,67,62,58,55,50],pinchOn:0.26,pinchOff:0.42)
    func validate()throws {
        guard (2...24).contains(notes.count),notes.allSatisfy({$0<=127}),pinchOn.isFinite,pinchOff.isFinite,
              pinchOn>=0.05,pinchOn<pinchOff,pinchOff<=0.8 else { throw CocoaError(.fileReadCorruptFile) }
    }
}

struct RealLifeMusicGesture {
    private(set) var held:UInt8?
    var map=RealLifeMusicMap.standard
    mutating func update(point:CGPoint?,ratio:Double)->(start:UInt8?,stop:UInt8?) {
        guard let point,point.y.isFinite,ratio.isFinite else { let stop=held;held=nil;return(nil,stop) }
        if held != nil,ratio>map.pinchOff { let stop=held;held=nil;return(nil,stop) }
        if held==nil,ratio<map.pinchOn {
            let index=min(map.notes.count-1,max(0,Int(min(0.999,max(0,point.y))*Double(map.notes.count))))
            let note=map.notes[index];held=note;return(note,nil)
        }
        return(nil,nil)
    }
    static func name(_ note:UInt8)->String {
        ["C","C♯","D","E♭","E","F","F♯","G","A♭","A","B♭","B"][Int(note)%12]+String(Int(note)/12-1)
    }
}

struct RealLifeStroke:Identifiable {
    var id=UUID()
    var points:[CGPoint]
    var color:String
    var width:CGFloat
}

struct RealLifeDrawing {
    private(set) var strokes:[RealLifeStroke]=[]
    private var active=false
    var color="#4DE2FF"
    var width:CGFloat=4
    mutating func hand(_ point:CGPoint?,drawing:Bool) {
        guard drawing,let point,point.x.isFinite,point.y.isFinite,(0...1).contains(point.x),(0...1).contains(point.y) else { active=false;return }
        if !active {
            guard strokes.count<500 else { return }
            strokes.append(RealLifeStroke(points:[point],color:color,width:width));active=true
        } else if let index=strokes.indices.last,strokes[index].points.count<2000 {
            if let last=strokes[index].points.last,hypot(last.x-point.x,last.y-point.y)<0.002 { return }
            strokes[index].points.append(point)
        }
    }
    mutating func undo() { if !strokes.isEmpty { strokes.removeLast() };active=false }
    mutating func clear() { strokes=[];active=false }
}
