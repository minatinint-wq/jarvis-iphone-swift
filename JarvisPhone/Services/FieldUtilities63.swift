import ARKit
import CoreImage
import CoreLocation
import CoreMotion
import JavaScriptCore
import Security
import SwiftUI

enum FieldUtilityCommand: Equatable {
    case mark, guide, clearGuide, compare, nextTag, sun(Int?), bus(String?), close

    static func parse(_ input: String) -> Self? {
        let s = PhoneIntentPhrases.normalized(input)
        switch s {
        case "marca a entrada da trilha", "marcar a entrada da trilha", "guarda a entrada da trilha", "marca o ponto de retorno", "salva meu ponto de retorno": return .mark
        case "voltar para a entrada da trilha", "voltar pra entrada da trilha", "me guia de volta para a entrada", "onde marquei a entrada", "onde esta a entrada da trilha", "voltar ao ponto marcado": return .guide
        case "apaga a entrada da trilha", "apaga o ponto de retorno": return .clearGuide
        case "qual desses dois compensa", "qual dos dois compensa", "qual compensa", "compara as etiquetas", "comparar etiquetas", "qual sai mais barato por litro", "qual sai mais barato por quilo": return .compare
        case "ler segunda etiqueta", "segunda etiqueta", "outra etiqueta": return .nextTag
        case "fechar comparacao de precos", "fecha o guia da trilha", "fechar arco solar", "fechar previsao de onibus", "fecha a previsao de onibus": return .close
        default: break
        }
        if s.range(of: #"^(?:quando (?:passa|chega) (?:o |meu |o meu )?onibus|horario do onibus|previsao de onibus)(?: (?:no |do )?(?:ponto|parada) [0-9]{5,9})?$"#, options: .regularExpression) != nil {
            return .bus(s.split(separator:" ").last.flatMap { Int($0) != nil ? String($0) : nil })
        }
        if ["mostra o arco do sol", "onde bate sol", "bate sol", "como passa o sol", "mostra a trajetoria do sol"].contains(s) { return .sun(nil) }
        let match = #"^(?:bate sol(?: aqui)?|onde (?:fica|estara) o sol|mostra o sol)(?: as?| ao)? (meio dia|meia noite|\d{1,2}|uma|duas|tres|quatro|cinco|seis|sete|oito|nove|dez|onze|doze)(?:h| horas?)?(?: da (manha|tarde|noite))?$"#
        guard let groups = captures(match,s).first else { return nil }
        let words = ["meia noite":0,"meio dia":12,"uma":1,"duas":2,"tres":3,"quatro":4,"cinco":5,"seis":6,"sete":7,"oito":8,"nove":9,"dez":10,"onze":11,"doze":12]
        guard var hour = Int(groups[1]) ?? words[groups[1]], (0..<24).contains(hour) else { return nil }
        if !groups[2].isEmpty {
            guard (1...12).contains(hour) else { return nil }
            hour = hour % 12 + (groups[2] == "manha" ? 0 : 12)
        }
        return .sun(hour)
    }

    static func captures(_ pattern:String,_ text:String)->[[String]] {
        guard let regex = try? NSRegularExpression(pattern:pattern) else { return [] }
        let ns = text as NSString
        return regex.matches(in:text,range:NSRange(location:0,length:ns.length)).map { m in
            (0..<m.numberOfRanges).map { i in m.range(at:i).location == NSNotFound ? "" : ns.substring(with:m.range(at:i)) }
        }
    }
}

struct FieldShelfTag: Equatable {
    let price:Double, quantity:Double, unit:String, label:String
    var pricePerUnit:Double { price/quantity }
    static func read(_ raw:String)->Self? {
        let s=raw.lowercased().replacingOccurrences(of:#"\s+"#,with:" ",options:.regularExpression)
        guard s.range(of:#"(?:\d\s*[x×]\s*\d|/\s*(?:l|ml|kg|g)\b|(?:litro|quilo)\s*[:=])"#,options:.regularExpression)==nil else { return nil }
        let prices=FieldUtilityCommand.captures(#"(?<![\d.,])(?:r\s*\$\s*)?((?:\d{1,3}(?:\.\d{3})+|\d{1,6}),\d{2})(?!\d)(?!\s*(?:mililitros?|ml|litros?|l|quilogramas?|kg|gramas?|g)\b)"#,s)
        let quantities=FieldUtilityCommand.captures(#"(?<![\d.,])(\d+(?:[.,]\d+)?)\s*(mililitros?|ml|litros?|l|quilogramas?|kg|gramas?|g)\b"#,s)
        guard prices.count==1,quantities.count==1 else { return nil }
        let q=quantities[0],u=q[2]
        let isThousands = q[1].range(of:#"^\d{1,3}\.\d{3}$"#,options:.regularExpression) != nil
        let number = isThousands ? q[1].replacingOccurrences(of:".",with:"") : q[1].replacingOccurrences(of:",",with:".")
        guard let value=Double(number),value>0,
              let price=Double(prices[0][1].replacingOccurrences(of:".",with:"").replacingOccurrences(of:",",with:".")),price>0 else { return nil }
        let mass = u=="kg" || u.hasPrefix("quilograma") || u.hasPrefix("g")
        let small = u.hasPrefix("g") || u=="ml" || u.hasPrefix("mililitro")
        return .init(price:price,quantity:value/(small ? 1000:1),unit:mass ? "kg":"L",label:q[1]+" "+u)
    }

    static func comparison(_ a:Self,_ b:Self)->String? {
        guard a.unit==b.unit else { return nil }
        func value(_ x:Double)->String { String(format:"%.2f",locale:Locale(identifier:"pt_BR"),x) }
        let lead=abs(a.pricePerUnit-b.pricePerUnit)<0.005 ? "Mesmo preço por \(a.unit)." : "A \(a.pricePerUnit < b.pricePerUnit ? "primeira" : "segunda") compensa."
        return "\(lead) \(a.label): R$ \(value(a.pricePerUnit))/\(a.unit) · \(b.label): R$ \(value(b.pricePerUnit))/\(b.unit)."
    }
}

struct FieldTrailPoint: Codable {
    let lat:Double,lon:Double,accuracy:Double
    let stamp:Date,thumbnail:Data?
    var coordinate:CLLocationCoordinate2D { .init(latitude:lat,longitude:lon) }
    static func acceptable(_ loc:CLLocation,now:Date = Date())->Bool {
        CLLocationCoordinate2DIsValid(loc.coordinate) && (0...30).contains(loc.horizontalAccuracy) && abs(loc.timestamp.timeIntervalSince(now))<20
    }
    static func bearing(from a:CLLocationCoordinate2D,to b:CLLocationCoordinate2D)->Double {
        let r=Double.pi/180,d=(b.longitude-a.longitude)*r,x=a.latitude*r,y=b.latitude*r
        return atan2(sin(d)*cos(y),cos(x)*sin(y)-sin(x)*cos(y)*cos(d))/r
    }
}

// SPTrans Olho Vivo v2.1, /Login/Autenticar and /Previsao/Parada.
// https://www.sptrans.com.br/desenvolvedores/api-do-olho-vivo-guia-de-referencia/documentacao-api/
private final class FieldTransitOrigin: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session:URLSession,task:URLSessionTask,
                    willPerformHTTPRedirection response:HTTPURLResponse,newRequest request:URLRequest,
                    completionHandler:@escaping (URLRequest?)->Void) {
        // Authentication tokens and session cookies may only reach the official HTTPS origin.
        completionHandler(nil)
    }
}

enum FieldTransit63 {
    private static let item: [String:Any] = [kSecClass as String:kSecClassGenericPassword,
        kSecAttrService as String:"com.jarvisxlv.field.olhovivo",kSecAttrAccount as String:"sptrans"]
    static func token()->String? {
        var query=item;query[kSecReturnData as String]=true
        var result:CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary,&result)==errSecSuccess,let data=result as? Data else { return nil }
        return String(data:data,encoding:.utf8)
    }
    static func saveToken(_ text:String)throws {
        let value=text.trimmingCharacters(in:.whitespacesAndNewlines)
        if value.isEmpty {
            let status=SecItemDelete(item as CFDictionary)
            guard status==errSecSuccess || status==errSecItemNotFound else { throw URLError(.cannotWriteToFile) }
            return
        }
        guard value.utf8.count<=256 else { throw URLError(.dataLengthExceedsMaximum) }
        let attrs=[kSecValueData as String:Data(value.utf8), kSecAttrAccessible as String:kSecAttrAccessibleWhenUnlockedThisDeviceOnly] as [String:Any]
        let status=SecItemUpdate(item as CFDictionary,attrs as CFDictionary)
        if status==errSecItemNotFound {
            guard SecItemAdd(item.merging(attrs){ _,new in new } as CFDictionary,nil)==errSecSuccess else { throw URLError(.cannotWriteToFile) }
        } else if status != errSecSuccess { throw URLError(.cannotWriteToFile) }
    }
    static func forecast(_ data:Data,code:String,at now:Date? = nil)throws->String {
        struct Forecast:Decodable {
            struct Stop:Decodable {
                struct Line:Decodable {
                    struct Bus:Decodable { let t:String }
                    let c:String,lt0:String,vs:[Bus]
                }
                let cp:Int,np:String,l:[Line]
            }
            let hr:String,p:Stop?
        }
        let report=try JSONDecoder().decode(Forecast.self,from:data)
        guard let stop=report.p else { return "A SPTrans não retornou previsão para a parada \(code)." }
        guard String(stop.cp)==code else { throw URLError(.cannotParseResponse) }
        func minutes(_ clock:String)->Int? {
            let parts=clock.split(separator:":")
            guard parts.count==2,let h=Int(parts[0]),let m=Int(parts[1]),(0..<24).contains(h),(0..<60).contains(m) else { return nil }
            return h*60+m
        }
        guard let reference=minutes(report.hr) else { throw URLError(.cannotParseResponse) }
        if let now,let zone=TimeZone(identifier:"America/Sao_Paulo") {
            var calendar=Calendar(identifier:.gregorian);calendar.timeZone=zone
            let local=calendar.component(.hour,from:now)*60+calendar.component(.minute,from:now)
            let difference=(local-reference+1440)%1440
            if difference>10 && difference<1438 { return "A SPTrans só retornou dados das \(report.hr). Peça a previsão novamente em instantes." }
        }
        var rows:[(Int,String)]=[]
        for line in stop.l {
            for bus in line.vs {
                guard let when=minutes(bus.t) else { continue }
                let delay=(when-reference+1440)%1440
                guard delay<12*60 else { continue }
                rows.append((delay,"\(line.c) para \(line.lt0), \(bus.t)"))
            }
        }
        guard !rows.isEmpty else { return "\(stop.np) · sem previsão da SPTrans às \(report.hr)." }
        return "\(stop.np) · "+rows.sorted{$0.0<$1.0}.prefix(3).map{$0.1}.joined(separator:" · ")+" · SPTrans \(report.hr)"
    }
    static func arrivals(code:String,token:String)async throws->String {
        let config=URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest=10
        let session=URLSession(configuration:config,delegate:FieldTransitOrigin(),delegateQueue:nil)
        defer { session.invalidateAndCancel() }
        func request(_ path:String,param:String,value:String,method:String)async throws->Data {
            var c=URLComponents();c.scheme="https";c.host="api.olhovivo.sptrans.com.br";c.path="/v2.1/"+path
            c.queryItems=[URLQueryItem(name:param,value:value)]
            guard let url=c.url else { throw URLError(.badURL) }
            var req=URLRequest(url:url);req.httpMethod=method
            let (data,response)=try await session.data(for:req)
            guard let http=response as? HTTPURLResponse,http.statusCode==200,data.count<1_500_000 else { throw URLError(.badServerResponse) }
            return data
        }
        let auth=try await request("Login/Autenticar",param:"token",value:token,method:"POST")
        guard (try? JSONDecoder().decode(Bool.self,from:auth))==true else { throw URLError(.userAuthenticationRequired) }
        return try forecast(try await request("Previsao/Parada",param:"codigoParada",value:code,method:"GET"),code:code,at:Date())
    }
}

@MainActor final class FieldUtilities63: NSObject, ObservableObject, CLLocationManagerDelegate {
    struct SunDot:Identifiable {
        let id:Int,point:CGPoint
    }
    private enum Mode { case idle, marking, guiding, price, solar, stopCode, loading }
    @Published private(set) var message=""
    @Published private(set) var arrow:Double?
    @Published private(set) var picture:UIImage?
    @Published private(set) var sunDots:[SunDot]=[]
    @Published private(set) var hour=12
    @Published private(set) var boxes:[CGRect]=[]
    var onSpeech:((String)->Void)?
    private let gps=CLLocationManager(),motion=CMMotionManager()
    private let defaults:UserDefaults
    private let placeKey="jarvis.field.trailOrigin.63"
    private var fix:CLLocation?,mark:FieldTrailPoint?
    private var mode=Mode.idle
    private var pending:Task<Void,Never>?
    private var requestDeadline=Date.distantFuture
    private var nextFrame = -Double.infinity
    private var lastNotice="",statusExpires=Date.distantFuture
    private var firstTag:FieldShelfTag?,forceSecond=false
    private var vote:[FieldShelfTag]=[],voteCount=0
    private var lastCode="",codeVotes=0
    private var seenHour:Int?,scrubOrigin:(CGFloat,Int)?
    private var script:JSContext?
    private var solar:[Int:SkyDirection]=[:]
    private var solarDay:Date?
    private var solarSite:CLLocation?
    private var sunOcclusion=""

    var solarActive:Bool { mode == .solar }
    var needsOCR:Bool { mode == .price || mode == .stopCode }

    init(defaults:UserDefaults = .standard) {
        self.defaults=defaults
        super.init()
        gps.delegate=self;gps.desiredAccuracy=kCLLocationAccuracyBest;gps.distanceFilter=2
        if let data=defaults.data(forKey:placeKey) { mark=try? JSONDecoder().decode(FieldTrailPoint.self,from:data) }
    }

    private func show(_ text:String) {
        if message != text { message=text }
    }

    private func report(_ text:String) {
        show(text)
        if lastNotice != text { lastNotice=text;onSpeech?(text) }
    }

    private func finish(_ text:String) {
        stop()
        report(text)
        statusExpires=Date().addingTimeInterval(20)
    }

    func stop() {
        gps.stopUpdatingLocation()
        if motion.isDeviceMotionActive { motion.stopDeviceMotionUpdates() }
        pending?.cancel();pending=nil;mode = .idle;nextFrame = -.infinity
        requestDeadline = .distantFuture;statusExpires = .distantFuture
        fix=nil;arrow=nil;picture=nil;message="";boxes=[];sunDots=[];lastNotice="";sunOcclusion=""
        firstTag=nil;forceSecond=false;vote=[];voteCount=0;lastCode="";codeVotes=0;scrubOrigin=nil
    }

    @discardableResult func perform(_ command:FieldUtilityCommand)->String {
        if command == .nextTag {
            guard mode == .price,firstTag != nil else { return "Mostre primeiro uma etiqueta com o preço e a quantidade." }
            forceSecond=true;vote=[];voteCount=0
            show("Leia a segunda etiqueta.");return message
        }
        stop()
        switch command {
        case .close: return "Guia fechado."
        case .clearGuide:
            mark=nil;defaults.removeObject(forKey:placeKey);return "Ponto de retorno apagado."
        case .compare:
            mode = .price;requestDeadline=Date().addingTimeInterval(90)
            show("Mostre as duas etiquetas lado a lado ou uma por vez. Inclua preço e peso ou volume.")
        case .nextTag: break
        case .mark:
            mode = .marking;requestDeadline=Date().addingTimeInterval(35);show("Aguardando GPS para guardar a entrada.");startGPS()
        case .guide:
            guard mark != nil else { return "Você ainda não marcou a entrada da trilha." }
            mode = .guiding;show("Buscando o ponto marcado.");startGPS()
        case .sun(let when):
            mode = .solar;hour=when ?? Calendar.current.component(.hour,from:Date())
            show("Localizando o arco solar das \(hour) horas.");seenHour=nil;startGPS()
        case .bus(let code):
            guard let token=FieldTransit63.token() else { return "Em Ajustes do Vida Real, salve sua chave gratuita SPTrans para consultar os ônibus de São Paulo." }
            if let code { lookup(code:code,token:token) }
            else { mode = .stopCode;requestDeadline=Date().addingTimeInterval(60);show("Mostre o código numérico do ponto da SPTrans ou diga quando passa meu ônibus no ponto seguido do número.") }
        }
        return message
    }

    private func startGPS() {
        switch gps.authorizationStatus {
        case .notDetermined: gps.requestWhenInUseAuthorization()
        case .authorizedWhenInUse,.authorizedAlways: gps.startUpdatingLocation()
        default: stop();show("Permita localização durante o uso para usar este guia.")
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager:CLLocationManager) {
        Task { @MainActor [weak self] in
            guard let self,[.guiding,.marking,.solar].contains(self.mode) else { return }
            self.startGPS()
        }
    }

    nonisolated func locationManager(_ manager:CLLocationManager,didUpdateLocations locations:[CLLocation]) {
        guard let last=locations.last else { return }
        Task { @MainActor [weak self] in self?.fix=last }
    }

    nonisolated func locationManager(_ manager:CLLocationManager,didFailWithError error:Error) {
        Task { @MainActor [weak self] in
            guard let self,[.guiding,.marking,.solar].contains(self.mode) else { return }
            self.fix=nil;self.arrow=nil;self.sunDots=[];self.show("Aguardando sinal de GPS.")
        }
    }

    func scrubSun(x:CGFloat,pinching:Bool) {
        guard mode == .solar,pinching,x.isFinite else { scrubOrigin=nil;return }
        guard let start=scrubOrigin else { scrubOrigin=(x,hour);return }
        hour=min(23,max(0,start.1+Int(((x-start.0)*18).rounded())))
    }

    func frame(_ frame:ARFrame,orientation:UIInterfaceOrientation,size:CGSize) {
        if mode == .idle {
            if !message.isEmpty,Date()>statusExpires { stop() }
            return
        }
        guard frame.timestamp>=nextFrame else { return }
        nextFrame=frame.timestamp+0.18
        if Date()>requestDeadline { finish(mode == .marking ? "O GPS não teve precisão suficiente para marcar a entrada." : "Leitura encerrada. Aproxime a etiqueta ou o código e peça novamente.");return }
        guard [.marking,.guiding,.solar].contains(mode) else { return }
        guard let fix,FieldTrailPoint.acceptable(fix) else {
            arrow=nil;picture=nil;sunDots=[];show("Aguardando GPS com precisão de até 30 m.");return
        }
        if mode == .marking {
            let image=CIImage(cvPixelBuffer:frame.capturedImage).oriented(orientation == .landscapeLeft ? .down : orientation == .landscapeRight ? .up : orientation == .portraitUpsideDown ? .left:.right)
            let scale=min(1,384/max(image.extent.width,image.extent.height))
            let small=image.transformed(by:CGAffineTransform(scaleX:scale,y:scale))
            let ctx=CIContext()
            let jpeg=ctx.createCGImage(small,from:small.extent).flatMap{UIImage(cgImage:$0).jpegData(compressionQuality:0.60)}
            let site=FieldTrailPoint(lat:fix.coordinate.latitude,lon:fix.coordinate.longitude,accuracy:fix.horizontalAccuracy,stamp:Date(),thumbnail:jpeg)
            guard let data=try? JSONEncoder().encode(site) else { finish("Não consegui salvar o ponto.");return }
            defaults.set(data,forKey:placeKey);mark=site
            finish("Entrada salva no iPhone. Precisão aproximada de \(Int(fix.horizontalAccuracy.rounded())) metros.");return
        }
        if !motion.isDeviceMotionActive,CMMotionManager.availableAttitudeReferenceFrames().contains(.xTrueNorthZVertical) {
            motion.deviceMotionUpdateInterval=1.0/20;motion.startDeviceMotionUpdates(using:.xTrueNorthZVertical)
        }
        let sample=motion.deviceMotion
        let valid=sample.map{ abs($0.timestamp-frame.timestamp)<0.45 && $0.magneticField.accuracy != .uncalibrated } ?? false
        let rot=valid ? sample?.attitude.rotationMatrix:nil
        if mode == .guiding,let mark {
            let distance=fix.distance(from:CLLocation(latitude:mark.lat,longitude:mark.lon))
            let uncertainty=max(5,fix.horizontalAccuracy+mark.accuracy)
            if distance<=uncertainty {
                arrow=nil
                if picture==nil,let photo=mark.thumbnail { picture=UIImage(data:photo) }
                show("Área da entrada · margem GPS de \(Int(ceil(uncertainty))) m");return
            }
            picture=nil
            let azimuth=FieldTrailPoint.bearing(from:fix.coordinate,to:mark.coordinate)
            if let rot,hypot(rot.m31,rot.m32)>0.15 {
                let heading=atan2(rot.m32,-rot.m31)*180 / .pi
                arrow=(azimuth-heading).truncatingRemainder(dividingBy:360)
            } else { arrow=nil }
            show("Entrada a \(Int(distance.rounded())) m em linha reta · "+(arrow==nil ? "aguardando bússola" : "GPS ±\(Int(ceil(uncertainty))) m"))
        } else if mode == .solar {
            projectSun(frame,orientation:orientation,size:size,fix:fix,rotation:rot)
        }
    }

    private func projectSun(_ frame:ARFrame,orientation:UIInterfaceOrientation,size:CGSize,fix:CLLocation,rotation:CMRotationMatrix?) {
        guard size.width>0,size.height>0 else { return }
        let day=Calendar.current.startOfDay(for:Date())
        if day != solarDay || (solarSite?.distance(from:fix) ?? .infinity)>1000 {
            solarDay=day;solarSite=fix;solar=positions(day:day,location:fix)
        }
        guard let selected=solar[hour] else { show("Efemérides solares indisponíveis.");return }
        if seenHour != hour { seenHour=hour;sunOcclusion="" }
        let info="Sol às \(hour)h · "+(selected.altitude<0 ? "abaixo do horizonte" : "azimute \(Int(selected.azimuth.rounded()))°, altura \(Int(selected.altitude.rounded()))°")
        guard let rot=rotation else { sunDots=[];show(info+" · aguardando bússola");return }
        let toWorld=simd_inverse(frame.camera.viewMatrix(for:.portrait))
        let inverse=frame.displayTransform(for:orientation,viewportSize:size).inverted()
        var dots:[SunDot]=[]
        for h in 0..<24 {
            guard let d=solar[h],d.altitude>=0 else { continue }
            let v=d.vector,x=rot.m11*v.x+rot.m12*v.y+rot.m13*v.z,y=rot.m21*v.x+rot.m22*v.y+rot.m23*v.z,z=rot.m31*v.x+rot.m32*v.y+rot.m33*v.z
            guard z < -0.05 else { continue }
            let w=toWorld*SIMD4(Float(x)*20,Float(y)*20,Float(z)*20,1)
            let screen=frame.camera.projectPoint(SIMD3(w.x,w.y,w.z),orientation:orientation,viewportSize:size)
            let point=CGPoint(x:screen.x/size.width,y:screen.y/size.height)
            guard (0.01...0.99).contains(point.x),(0.02...0.98).contains(point.y) else { continue }
            dots.append(.init(id:h,point:point))
            if h==hour {
                let obstructed=SkyObservation.occluded(frame.sceneDepth ?? frame.smoothedSceneDepth,pixel:point.applying(inverse))
                sunOcclusion=obstructed ? "obstáculo próximo nessa direção" : ""
            }
        }
        sunDots=dots
        if !dots.contains(where:{$0.id==hour}) { sunOcclusion="" }
        show(info+(sunOcclusion.isEmpty ? " · posição prevista" : " · "+sunOcclusion))
    }

    private func positions(day:Date,location:CLLocation)->[Int:SkyDirection] {
        if script==nil {
            guard let url=Bundle.main.url(forResource:"astronomy.browser.min",withExtension:"js"),
                  let code=try? String(contentsOf:url,encoding:.utf8),let js=JSContext() else { return [:] }
            js.evaluateScript(code)
            js.evaluateScript("function sun63(ms,lat,lon,el){var o=new Astronomy.Observer(lat,lon,el), d=new Date(ms); var e=Astronomy.Equator('Sun',d,o,true,true),h=Astronomy.Horizon(d,o,e.ra,e.dec,'normal');return [h.azimuth,h.altitude]}")
            guard js.exception==nil else { return [:] };script=js
        }
        var rows:[Int:SkyDirection]=[:]
        for h in 0..<24 {
            guard let at=Calendar.current.date(bySettingHour:h,minute:0,second:0,of:day),
                  Calendar.current.component(.hour,from:at)==h,
                  let a=script?.objectForKeyedSubscript("sun63")?.call(withArguments:[at.timeIntervalSince1970*1000,location.coordinate.latitude,location.coordinate.longitude,location.altitude])?.toArray() as? [Double],a.count==2,a.allSatisfy(\.isFinite) else { continue }
            rows[h]=SkyDirection(name:"Sol",kind:"astro",azimuth:a[0],altitude:a[1])
        }
        return rows
    }

    func receive(text lines:[RealLifeText]) {
        guard needsOCR else { return }
        let clear=lines.filter{$0.confidence>=0.80}
        if mode == .stopCode {
            let codes=Set(clear.compactMap { line -> String? in
                let text=line.text.lowercased().trimmingCharacters(in:.whitespacesAndNewlines)
                return FieldUtilityCommand.captures(#"^(?:(?:sptrans|parada|ponto|código|codigo)\s*[:#-]?\s*)?(\d{5,9})$"#,text).first?[1]
            })
            guard codes.count==1,let code=codes.first else { lastCode="";codeVotes=0;return }
            codeVotes=(code==lastCode ? codeVotes+1:1);lastCode=code
            if codeVotes>=2,let token=FieldTransit63.token() { lookup(code:code,token:token) }
            return
        }
        // Spatially isolate two side-by-side labels. An ambiguous or overlapping shelf
        // is intentionally retried with a single centered tag.
        func asTag(_ subset:[RealLifeText])->(FieldShelfTag,CGRect)? {
            guard !subset.isEmpty,let tag=FieldShelfTag.read(subset.map(\.text).joined(separator:" ")) else { return nil }
            return (tag,subset.reduce(CGRect.null){$0.union($1.box)})
        }
        let both=[asTag(clear.filter{$0.box.maxX<0.5}),asTag(clear.filter{$0.box.minX>0.5})].compactMap{$0}
        let values = both.count==2 ? both : [asTag(clear)].compactMap{$0}
        let tags=values.map{$0.0};boxes=values.map{$0.1}
        guard !tags.isEmpty else { vote=[];voteCount=0;return }
        voteCount=(tags==vote ? voteCount+1:1);vote=tags
        guard voteCount>=2 else { return }
        if tags.count==2 {
            finish(FieldShelfTag.comparison(tags[0],tags[1]) ?? "Unidades diferentes. Compare dois pesos ou dois volumes.")
        } else if let firstTag {
            if firstTag != tags[0] || forceSecond {
                finish(FieldShelfTag.comparison(firstTag,tags[0]) ?? "Unidades diferentes. Compare dois pesos ou dois volumes.")
            }
        } else {
            firstTag=tags[0];report("Primeira etiqueta lida. Mostre a segunda. Se for idêntica, diga segunda etiqueta.")
        }
    }

    private func lookup(code:String,token:String) {
        mode = .loading;requestDeadline = .distantFuture;show("Consultando a parada \(code) na SPTrans…")
        pending=Task { [weak self] in
            do {
                let line=try await FieldTransit63.arrivals(code:code,token:token)
                guard !Task.isCancelled else { return };self?.finish(line)
            } catch {
                guard !Task.isCancelled else { return }
                let auth=(error as? URLError)?.code == .userAuthenticationRequired
                self?.finish(auth ? "A SPTrans recusou a chave. Confira-a nos ajustes." : "A consulta à SPTrans falhou. Confira a conexão e o código da parada.")
            }
        }
    }
}
