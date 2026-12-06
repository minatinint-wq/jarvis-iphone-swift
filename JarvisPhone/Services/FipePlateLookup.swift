import Foundation
import CryptoKit

struct FipeVehicle:Codable,Equatable,Sendable {
    var brand:String?
    var model:String?
    var year:String?
    var hudText:String {
        [brand ?? "Marca não informada",model ?? "Modelo não informado",year ?? "Ano não informado"].joined(separator:" · ")
    }
    var spokenText:String {
        let name=[brand,model].compactMap{$0}.joined(separator:" ")
        return "Consulta pela placa: "+(name.isEmpty ? "veículo":name)+", "+(year.map{"ano "+$0} ?? "ano não informado")+"."
    }
}

struct FipePlateResult:Codable,Equatable,Sendable {
    enum State:String,Codable,Sendable { case found,notFound,quota,unavailable,cancelled }
    var state:State
    var vehicle:FipeVehicle?
    var expires:Date
    var quotaRemaining:Int? = nil
    var message:String {
        switch state {
        case .found:return vehicle?.hudText ?? "Dados indisponíveis"
        case .notFound:return "Placa sem dados na FipeAPI"
        case .quota:return "Cota gratuita de placas atingida · dados em cache continuam disponíveis"
        case .unavailable:return "Consulta indisponível · câmera continua ativa"
        case .cancelled:return "Consulta interrompida"
        }
    }
}

protocol FipePlateLookingUp:Sendable {
    func lookup(_ plate:String) async ->FipePlateResult
    func cancelPending() async
}

/// Free, anonymous endpoint. Only the confirmed plate leaves the phone, never
/// a frame. SHA-keyed cache persists across sessions; no plate is written to disk.
actor FipePlateLookup:FipePlateLookingUp {
    typealias Transport = @Sendable(URLRequest) async throws -> (Data,HTTPURLResponse)
    private struct Store:Codable {
        var entries:[String:FipePlateResult]=[:]
        var month=""
        var attempts=0
        var blockedUntil:Date?
    }
    private struct Flight { let id:UUID;let task:Task<FipePlateResult,Never> }
    private var store:Store
    private var flights:[String:Flight]=[:]
    private let file:URL?
    private let transport:Transport
    private let clock:@Sendable()->Date
    init(cacheURL:URL? = FipePlateLookup.cacheLocation(),clock:@escaping @Sendable()->Date = { Date() },transport:@escaping Transport = FipePlateLookup.fetch) {
        file=cacheURL;self.clock=clock;self.transport=transport
        if let cacheURL,let data=try? Data(contentsOf:cacheURL),data.count<262144,
           let saved=try? JSONDecoder().decode(Store.self,from:data),saved.entries.count<=128 {
            store=saved
        } else { store=Store() }
    }
    nonisolated static func cacheLocation()->URL? {
        FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask).first?.appendingPathComponent("JarvisPlateCache.json")
    }
    nonisolated static func request(_ input:String)->URLRequest? {
        guard let plate=RealLifePlate.normalized(input),let url=URL(string:"https://fipe.parallelum.com.br/api/v2/plates/"+plate) else { return nil }
        var request=URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:8)
        request.httpMethod="GET";request.setValue("application/json",forHTTPHeaderField:"Accept")
        return request
    }
    private nonisolated static func fetch(_ request:URLRequest) async throws ->(Data,HTTPURLResponse) {
        let config=URLSessionConfiguration.ephemeral
        config.timeoutIntervalForResource=10;config.httpShouldSetCookies=false;config.httpCookieStorage=nil;config.urlCredentialStorage=nil
        let session=URLSession(configuration:config);defer { session.finishTasksAndInvalidate() }
        let (data,response)=try await session.data(for:request)
        guard let http=response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return(data,http)
    }
    private nonisolated static func month(_ date:Date)->String {
        var calendar=Calendar(identifier:.gregorian);calendar.timeZone=TimeZone(secondsFromGMT:0)!
        let c=calendar.dateComponents([.year,.month],from:date)
        return "\(c.year ?? 0)-\(c.month ?? 0)"
    }
    private nonisolated static func nextMonth(_ date:Date)->Date {
        var calendar=Calendar(identifier:.gregorian);calendar.timeZone=TimeZone(secondsFromGMT:0)!
        let start=calendar.date(from:calendar.dateComponents([.year,.month],from:date)) ?? date
        return calendar.date(byAdding:.month,value:1,to:start) ?? date.addingTimeInterval(31*86400)
    }
    private nonisolated static func key(_ plate:String)->String { SHA256.hash(data:Data(plate.utf8)).map{String(format:"%02x",$0)}.joined() }
    func lookup(_ input:String) async ->FipePlateResult {
        let now=clock()
        guard let plate=RealLifePlate.normalized(input),let request=Self.request(plate) else {
            return FipePlateResult(state:.notFound,expires:now.addingTimeInterval(86400))
        }
        let key=Self.key(plate)
        if let cached=store.entries[key],cached.expires>now { return cached }
        if let flight=flights[key] { return await flight.task.value }
        let month=Self.month(now)
        if store.month != month { store.month=month;store.attempts=0 }
        if (store.blockedUntil ?? .distantPast)>now || store.attempts>=5 {
            return FipePlateResult(state:.quota,expires:max(store.blockedUntil ?? .distantPast,Self.nextMonth(now)))
        }
        // Reserve before suspending: concurrent vehicles share the free budget.
        store.attempts+=1;save()
        let transport=self.transport,id=UUID()
        let task=Task<FipePlateResult,Never> {
            do {
                let (data,response)=try await transport(request)
                try Task.checkCancellation()
                var result=Self.decode(data,response:response,plate:plate,now:now)
                result.quotaRemaining=response.value(forHTTPHeaderField:"X-Plate-Quota-Remaining").flatMap(Int.init)
                return result
            } catch {
                return FipePlateResult(state:Task.isCancelled ? .cancelled:.unavailable,expires:now.addingTimeInterval(900))
            }
        }
        flights[key]=Flight(id:id,task:task)
        let result=await task.value
        guard flights[key]?.id==id else { return FipePlateResult(state:.cancelled,expires:now) }
        flights[key]=nil
        if result.state == .quota { store.blockedUntil=result.expires }
        if let left=result.quotaRemaining,left<=0 { store.blockedUntil=Self.nextMonth(now) }
        if result.state != .cancelled {
            store.entries[key]=result
            store.entries=store.entries.filter{$0.value.expires>clock()}
            if store.entries.count>128 {
                store.entries=Dictionary(uniqueKeysWithValues:store.entries.sorted{$0.value.expires>$1.value.expires}.prefix(128).map{($0.key,$0.value)})
            }
            save()
        }
        return result
    }
    func cancelPending() {
        flights.values.forEach{$0.task.cancel()};flights=[:]
    }
    private func save() {
        guard let file,let data=try? JSONEncoder().encode(store) else { return }
        try? FileManager.default.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
        try? data.write(to:file,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
        var url=file,values=URLResourceValues();values.isExcludedFromBackup=true;try? url.setResourceValues(values)
    }
    private struct Response:Decodable {
        var plate:String?
        var brand:String?
        var model:String?
        var year:String?
        enum CodingKeys:String,CodingKey { case plate,brand,model,year }
        init(from decoder:Decoder)throws {
            let c=try decoder.container(keyedBy:CodingKeys.self)
            plate=try c.decodeIfPresent(String.self,forKey:.plate)
            brand=try c.decodeIfPresent(String.self,forKey:.brand);model=try c.decodeIfPresent(String.self,forKey:.model)
            if let text=try? c.decode(String.self,forKey:.year) { year=text }
            else if let number=try? c.decode(Int.self,forKey:.year) { year=String(number) }
            else { year=nil }
        }
    }
    private nonisolated static func clean(_ value:String?)->String? {
        guard let value else { return nil }
        let s=value.components(separatedBy:.controlCharacters).joined(separator:" ").trimmingCharacters(in:.whitespacesAndNewlines)
        guard !s.isEmpty,!["-","?","null","n/a","desconhecido"].contains(s.lowercased()) else { return nil }
        return String(s.prefix(90))
    }
    private nonisolated static func decode(_ data:Data,response:HTTPURLResponse,plate:String,now:Date)->FipePlateResult {
        if response.statusCode==429 { return FipePlateResult(state:.quota,expires:nextMonth(now)) }
        if response.statusCode==404 || response.statusCode==400 { return FipePlateResult(state:.notFound,expires:now.addingTimeInterval(86400)) }
        guard response.statusCode==200,data.count<=131072,let dto=try? JSONDecoder().decode(Response.self,from:data),
              let returned=dto.plate.flatMap(RealLifePlate.normalized),returned==plate else {
            return FipePlateResult(state:.unavailable,expires:now.addingTimeInterval(900))
        }
        let year=clean(dto.year).flatMap { $0.range(of:#"^\d{4}([/\-]\d{4})?$"#,options:.regularExpression) != nil ? $0:nil }
        let vehicle=FipeVehicle(brand:clean(dto.brand),model:clean(dto.model),year:year)
        guard vehicle.brand != nil || vehicle.model != nil else { return FipePlateResult(state:.notFound,expires:now.addingTimeInterval(86400)) }
        return FipePlateResult(state:.found,vehicle:vehicle,expires:now.addingTimeInterval(30*86400))
    }
}
