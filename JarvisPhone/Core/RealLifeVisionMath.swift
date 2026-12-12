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
    var device:RealLifeDeviceText?
    var registration:FipeVehicle?
    var type:String?
    var plant:PlantVisualMatch?
    var repeatedDetection=false
    var recalled68=false
    var visibleEvidence:Bool { confidence>=0.5 || (repeatedDetection && confidence>=0.32) }
    var isPlant:Bool { Self.canonical(label) == "potted plant" }
    var visualName:String { plant?.qualifiedName ?? carMatch?.name ?? device?.name ?? title }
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
        for row in detections.sorted(by:{$0.confidence>$1.confidence}) where row.visibleEvidence {
            if kind == "animal" && !row.isAnimal { continue }
            if kind == "veiculo" && !row.isVehicle { continue }
            if kind == "objeto" && (row.isAnimal || row.label == "person") { continue }
            let name=row.visualName
            if name != "Objeto não identificado",!names.contains(name) { names.append(name) }
            if names.count==6 { break }
        }
        return names.isEmpty ? "Ainda não consegui identificar com confiança. Aponte a câmera e tente novamente." : "Identifiquei: "+names.joined(separator:", ")+"."
    }
}

struct RealLifeTracks {
    private var last:[RealLifeDetection]=[]
    private var seen:[UUID:Double]=[:]
    var recentIDs:Set<UUID> { Set(seen.keys) }
    mutating func update(_ values:[RealLifeDetection],time:Double)->[RealLifeDetection] {
        let previous=last.filter{time-(seen[$0.id] ?? 0)<1.5}
        var used:Set<UUID>=[]
        let output=values.prefix(24).map { value -> RealLifeDetection in
            var result=value
            if let match=previous.filter({$0.label==value.label && !used.contains($0.id)})
                .max(by:{Self.iou($0.box,value.box)<Self.iou($1.box,value.box)}),Self.iou(match.box,value.box)>0.25 {
                result.id=match.id;result.repeatedDetection=true;result.plate=match.plate;result.color=match.color;result.model=match.model;result.type=match.type;result.carMatch=match.carMatch;result.device=match.device;result.registration=match.registration;result.plant=match.plant;result.recalled68=match.recalled68
            }
            used.insert(result.id);seen[result.id]=time;return result
        }
        last=output+previous.filter{!used.contains($0.id)};seen=seen.filter{time-$0.value<1.5};return output.filter(\.visibleEvidence)
    }
    static func iou(_ a:CGRect,_ b:CGRect)->CGFloat {
        let intersection=a.intersection(b)
        guard !intersection.isNull else { return 0 }
        let area=intersection.width*intersection.height
        return area/max(0.000001,a.width*a.height+b.width*b.height-area)
    }
    mutating func commit(_ values:[RealLifeDetection]) {
        let updated=Dictionary(uniqueKeysWithValues:values.map{($0.id,$0)})
        last=last.map { old in
            let next=updated[old.id] ?? values.first{$0.label==old.label && $0.box==old.box} ?? old
            if next.id != old.id {seen[next.id]=seen[old.id]}
            return next
        }
    }
}

/// The ranking belongs to a closed species catalog. Show agreement as a hypothesis.
struct PlantVisualMatch:Equatable {
    let taxon:String
    let score:Float
    let genusOnly:Bool
    static let commonNames=[
        "Helianthus annuus":"Girassol", "Ficus carica":"Figueira", "Jacaranda mimosifolia":"Jacarandá-mimoso",
        "Eucalyptus globulus":"Eucalipto-azul", "Tipuana tipu":"Tipuana", "Olea europaea":"Oliveira",
        "Morus alba":"Amoreira-branca", "Morus nigra":"Amoreira-preta", "Pinus pinea":"Pinheiro-manso",
        "Ricinus communis":"Mamona", "Nerium oleander":"Espirradeira", "Carica papaya":"Mamoeiro",
        "Psidium guajava":"Goiabeira", "Mangifera indica":"Mangueira", "Euterpe oleracea":"Açaizeiro",
        "Ceiba speciosa":"Paineira", "Ceiba pentandra":"Samaúma", "Paubrasilia echinata":"Pau-brasil"
    ]
    private var commonName:String? {
        Self.commonNames[taxon] ?? BrazilFlora61.shared.record(for: taxon)?.portugueseName
    }
    var name:String { genusOnly ? taxon : commonName ?? taxon }
    var qualifiedName:String {
        if genusOnly && taxon=="Helianthus" { return "Parece um girassol (Helianthus)" }
        return genusOnly ? "Possível gênero \(name)" : "Possível \(commonName?.lowercased() ?? taxon)"
    }
    static let guidance="Ainda não distingui a espécie. Mostre uma folha inteira com o ramo ou o botão. Para árvores, também ajuda enquadrar a casca ou o fruto."
    static func candidate(_ ranked:[(String,Float)])->Self? {
        guard let (label,score)=ranked.first,score.isFinite else { return nil }
        let words=label.split(separator:" ")
        guard words.count>=2 else { return nil }
        let genus=String(words[0])
        let taxon=words.prefix(words[1]=="×" ? 3:2).joined(separator:" ")
        let second=ranked.dropFirst().first?.1 ?? 0
        if score>=0.22 && score-second>=0.09 {
            let accepted = BrazilFlora61.shared.record(for: label)?.scientificName ?? taxon
            return Self(taxon:accepted,score:score,genusOnly:false)
        }
        let related=ranked.prefix(5).filter{$0.0.hasPrefix(genus+" ")}
        let support=related.reduce(Float(0)){$0+$1.1}
        let rival=ranked.prefix(5).first{!$0.0.hasPrefix(genus+" ")}?.1 ?? 0
        // On unopened flowers, two species of the same genus can lead a
        // diffuse distribution. Only allow the lower floor when both lead
        // and the genus is far ahead of any competing genus.
        let sameLeaders = ranked.count>=2 && ranked[1].0.hasPrefix(genus+" ")
        let concentratedGenus = sameLeaders && support>=0.115 && support>=6*rival
        guard related.count>=2, (support>=0.14 && support>=4*rival) || concentratedGenus else { return nil }
        return Self(taxon:genus,score:support,genusOnly:true)
    }

    static func vegetation(_ identifier:String,confidence:Float)->Bool {
        guard confidence>=0.26 else { return false }
        let key=identifier.lowercased().replacingOccurrences(of:"_",with:" ")
        let tokens=Set(key.split(whereSeparator:{!$0.isLetter}).map(String.init))
        return RealLifeSceneTag.plantNames[key] != nil || !tokens.isDisjoint(with:[
            "plant","plants","flower","flowers","tree","trees","leaf","leaves","foliage",
            "bark","branch","branches","shrub","forest","woodland","botany","bud","fern","herb","seedling"
        ])
    }
}

struct PlantVisualVote {
    private var last:PlantVisualMatch?
    private(set) var sampledAt = -Double.infinity
    private(set) var match:PlantVisualMatch?
    mutating func observe(_ value:PlantVisualMatch?,time:Double) {
        guard time>sampledAt else { return }
        match = value != nil && value?.taxon==last?.taxon && time-sampledAt<=4 ? value:nil
        sampledAt=time
        last=value
    }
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

/// A reading of visible product text, never a lookup of the device's hardware.
struct RealLifeDeviceText:Equatable {
    let brand:String
    let model:String?
    var name:String { model.map{brand+" "+$0} ?? "Celular "+brand }
    static func read(_ lines:[String])->Self? {
        let text=lines.joined(separator:" ").folding(options:[.caseInsensitive,.diacriticInsensitive],locale:Locale(identifier:"en_US_POSIX"))
        let patterns:[(String,String)]=[
            ("Apple",#"\biphone\s*(se(?:\s*[234])?|(?:[6-9]|1[0-9])(?:\s*(?:pro\s*max|pro|plus|mini))?)\b"#),
            ("Samsung",#"\b(?:samsung\s+)?galaxy\s+((?:s|a|m)\s*\d{2}(?:\s*(?:ultra|plus|fe))?|z\s*(?:fold|flip)\s*\d)\b"#),
            ("Google",#"\bpixel\s+([4-9](?:\s*(?:pro\s*xl|pro|a|xl))?)\b"#)]
        for (brand,pattern) in patterns {
            guard let regex=try? NSRegularExpression(pattern:pattern),let match=regex.firstMatch(in:text,range:NSRange(text.startIndex...,in:text)),let range=Range(match.range(at:1),in:text) else { continue }
            let prefix=brand == "Apple" ? "iPhone ":brand == "Samsung" ? "Galaxy ":"Pixel "
            let value=String(text[range]).uppercased().replacingOccurrences(of:"PRO",with:"Pro").replacingOccurrences(of:"MAX",with:"Max").replacingOccurrences(of:"PLUS",with:"Plus").replacingOccurrences(of:"MINI",with:"mini").replacingOccurrences(of:"ULTRA",with:"Ultra")
            return Self(brand:brand,model:prefix+value)
        }
        for (needle,brand) in [("iphone","Apple"),("samsung","Samsung"),("motorola","Motorola"),("xiaomi","Xiaomi"),("google pixel","Google")] {
            if text.range(of:"\\b"+needle+"\\b",options:.regularExpression) != nil { return Self(brand:brand,model:nil) }
        }
        return nil
    }
}

struct RealLifeDeviceVote {
    private var last:RealLifeDeviceText?
    private var time = -Double.infinity
    private(set) var confirmed:RealLifeDeviceText?
    mutating func observe(_ value:RealLifeDeviceText?,time:Double) {
        guard time.isFinite,time>self.time else { return }
        if let value,value==last,time-self.time<4 { confirmed=value }
        else { confirmed=nil }
        last=value;self.time=time
    }
}

struct RealLifeSceneTag:Identifiable,Equatable {
    var id:String { name }
    let name:String
    let confidence:Float
    let biological:Bool
    var plant:PlantVisualMatch?
    static let plantNames:[String:String]=[
        "rose":"Rosa","tulip":"Tulipa","sunflower":"Girassol","daisy":"Margarida",
        "orchid":"Orquídea","lily":"Lírio","lavender":"Lavanda","hibiscus":"Hibisco",
        "dandelion":"Dente-de-leão","lotus":"Lótus","water lily":"Ninféia",
        "cactus":"Cacto","succulent":"Suculenta","fern":"Samambaia","bamboo":"Bambu",
        "palm tree":"Palmeira","palm":"Palmeira","pine tree":"Pinheiro","pine":"Pinheiro",
        "oak":"Carvalho","maple":"Bordo","willow":"Salgueiro","moss":"Musgo",
        "ivy":"Hera","eucalyptus":"Eucalipto","aloe":"Aloe","aloe vera":"Aloe",
        "monstera":"Costela-de-adão","tomato plant":"Tomateiro","banana plant":"Bananeira"]
    static let animalNames:[String:String]=[
        "parrot":"Papagaio","parakeet":"Periquito","macaw":"Arara","toucan":"Tucano",
        "hummingbird":"Beija-flor","owl":"Coruja","pigeon":"Pombo","sparrow":"Pardal",
        "duck":"Pato","goose":"Ganso","chicken":"Galinha","rooster":"Galo",
        "ladybug":"Joaninha","dragonfly":"Libélula","mosquito":"Mosquito","beetle":"Besouro",
        "snail":"Caracol","snake":"Cobra","gecko":"Lagartixa","iguana":"Iguana",
        "goldfish":"Peixe-dourado","koi":"Carpa","guinea pig":"Porquinho-da-índia",
        "hamster":"Hamster","labrador retriever":"Labrador","golden retriever":"Golden retriever",
        "poodle":"Poodle","german shepherd":"Pastor-alemão","beagle":"Beagle"]
    static let names:[String:String]=[
        "guitar":"Guitarra ou violão","electric guitar":"Guitarra elétrica","acoustic guitar":"Violão",
        "piano":"Piano","violin":"Violino","drum":"Tambor","headphones":"Fones de ouvido","headphone":"Fones de ouvido",
        "watch":"Relógio de pulso","wristwatch":"Relógio de pulso","key":"Chave","keys":"Chaves","wallet":"Carteira",
        "sunglasses":"Óculos de sol","eyeglasses":"Óculos","helmet":"Capacete","shoe":"Calçado","shoes":"Calçados",
        "sneaker":"Tênis","boots":"Botas","shirt":"Camiseta","hat":"Chapéu","cap":"Boné",
        "printer":"Impressora","tablet":"Tablet","smartphone":"Celular","cellular telephone":"Celular",
        "computer":"Computador","desktop computer":"Computador","computer monitor":"Monitor",
        "coffee maker":"Cafeteira","coffeemaker":"Cafeteira","fan":"Ventilador","lamp":"Luminária",
        "door":"Porta","window":"Janela","stairs":"Escada","tree":"Árvore","flower":"Flor",
        "butterfly":"Borboleta","bee":"Abelha","ant":"Formiga","spider":"Aranha","lizard":"Lagarto",
        "fish":"Peixe","frog":"Sapo","turtle":"Tartaruga","rabbit":"Coelho","squirrel":"Esquilo"]
    static func read(_ identifier:String,confidence:Float)->Self? {
        let key=identifier.lowercased().replacingOccurrences(of:"_",with:" ")
        guard confidence.isFinite,confidence>=0.85,let name=plantNames[key] ?? animalNames[key] ?? names[key] else { return nil }
        return Self(name:name,confidence:confidence,biological:plantNames[key] != nil || animalNames[key] != nil || ["tree","flower","butterfly","bee","ant","spider","lizard","fish","frog","turtle","rabbit","squirrel"].contains(key))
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
