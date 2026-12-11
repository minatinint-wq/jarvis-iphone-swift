import Combine
import CoreLocation
import Foundation

enum FieldCommand67: Equatable {
    case nearby(FieldCategory67), environment, autoEnvironment(Bool), route, close
    static func parse(_ text: String) -> Self? {
        let s = PhoneIntentPhrases.normalized(text)
        switch s {
        case "onde tem agua", "onde tem agua potavel", "agua perto", "bebedouro perto": return .nearby(.water)
        case "farmacia perto", "farmacia por perto", "onde tem farmacia", "farmacias proximas": return .nearby(.pharmacy)
        case "banheiro perto", "onde tem banheiro", "banheiros proximos": return .nearby(.toilets)
        case "cafe perto", "onde tem cafe", "cafeteria perto": return .nearby(.cafe)
        case "carregador perto", "onde tem carregador", "recarga eletrica perto": return .nearby(.charging)
        case "qualidade do ar", "como esta a qualidade do ar", "painel ambiental", "mostrar painel ambiental", "indice uv", "como esta o vento": return .environment
        case "ativar painel ambiental automatico", "atualizar ambiente automaticamente": return .autoEnvironment(true)
        case "desativar painel ambiental automatico", "parar atualizacao ambiental": return .autoEnvironment(false)
        case "ir para o primeiro lugar", "rota para o primeiro lugar": return .route
        case "fechar informacoes da rua", "fechar painel ambiental", "fechar lugares proximos": return .close
        default: return nil
        }
    }
}

enum FieldCategory67: String, Codable, CaseIterable {
    case pharmacy, toilets, water, cafe, charging
    var amenity: String {
        switch self {
        case .pharmacy: return "pharmacy"
        case .toilets: return "toilets"
        case .water: return "drinking_water"
        case .cafe: return "cafe"
        case .charging: return "charging_station"
        }
    }
    var title: String {
        switch self {
        case .pharmacy: return "Farmácias"
        case .toilets: return "Banheiros"
        case .water: return "Água potável mapeada"
        case .cafe: return "Cafés"
        case .charging: return "Recarga elétrica"
        }
    }
}

struct FieldPlace67: Codable, Identifiable, Equatable {
    let id: String, name: String, latitude: Double, longitude: Double
    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
}

struct FieldEnvironment67: Codable, Equatable {
    var wind: Double?, uv: Double?, aqi: Double?, pm25: Double?
    var weatherTime: Date?, airTime: Date?
    var hasValues: Bool { wind != nil || uv != nil || aqi != nil || pm25 != nil }
    var lines: [String] {
        var rows: [String] = []
        if let wind { rows.append(String(format: "Vento a 10 m: %.0f km/h", wind)) }
        if let uv { rows.append(String(format: "UV horário: %.1f", uv)) }
        if let aqi { rows.append(String(format: "AQI (EUA): %.0f", aqi)) }
        if let pm25 { rows.append(String(format: "PM2,5: %.1f µg/m³", pm25)) }
        if wind == nil || uv == nil { rows.append("Meteorologia parcial/indisponível") }
        if aqi == nil && pm25 == nil { rows.append("Qualidade do ar indisponível") }
        return rows
    }
    var sampleLabel: String {
        let weather = weatherTime.map { "tempo \($0.formatted(date: .omitted, time: .shortened))" }
        let air = airTime.map { "ar \($0.formatted(date: .omitted, time: .shortened))" }
        return [weather, air].compactMap { $0 }.joined(separator: " · ")
    }
}

/// Network-free parsers and request builders, also exercised by fixture tests.
enum FieldData67 {
    static func rounded(_ p: CLLocationCoordinate2D, places: Double = 1_000) -> CLLocationCoordinate2D {
        .init(latitude: (p.latitude * places).rounded() / places, longitude: (p.longitude * places).rounded() / places)
    }
    static func distance(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
        CLLocation(latitude: a.latitude, longitude: a.longitude).distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
    }
    static func relativeBearing(from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D, heading: Double) -> Double {
        let r = Double.pi / 180, d = (b.longitude - a.longitude) * r, x = a.latitude * r, y = b.latitude * r
        let bearing = atan2(sin(d) * cos(y), cos(x) * sin(y) - sin(x) * cos(y) * cos(d)) / r
        return (bearing - heading + 540).truncatingRemainder(dividingBy: 360) - 180
    }
    static func nearbyRequest(_ p: CLLocationCoordinate2D, category: FieldCategory67, endpoint: URL) -> URLRequest {
        let q = "[out:json][timeout:8][maxsize:16777216];nwr[\"amenity\"=\"\(category.amenity)\"](around:1500,\(p.latitude),\(p.longitude));out center tags 80;"
        var body = URLComponents(); body.queryItems = [URLQueryItem(name: "data", value: q)]
        var request = URLRequest(url: endpoint); request.httpMethod = "POST"
        request.httpBody = body.percentEncodedQuery?.data(using: .utf8)
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        return request
    }
    static func environmentURL(_ p: CLLocationCoordinate2D, air: Bool) -> URL {
        var c = URLComponents(string: air ? "https://air-quality-api.open-meteo.com/v1/air-quality" : "https://api.open-meteo.com/v1/forecast")!
        c.queryItems = [URLQueryItem(name: "latitude", value: String(p.latitude)), URLQueryItem(name: "longitude", value: String(p.longitude)), URLQueryItem(name: "timeformat", value: "unixtime"), URLQueryItem(name: "timezone", value: "GMT")]
        if air {
            c.queryItems! += [URLQueryItem(name: "current", value: "us_aqi,pm2_5"), URLQueryItem(name: "domains", value: "cams_global")]
        } else {
            c.queryItems! += [URLQueryItem(name: "current", value: "wind_speed_10m"), URLQueryItem(name: "hourly", value: "uv_index"), URLQueryItem(name: "forecast_hours", value: "2"), URLQueryItem(name: "wind_speed_unit", value: "kmh")]
        }
        return c.url!
    }
    static func places(_ data: Data, origin: CLLocationCoordinate2D, category: FieldCategory67) throws -> [FieldPlace67] {
        struct Payload: Decodable {
            struct Element: Decodable {
                struct Center: Decodable { let lat: Double, lon: Double }
                let id: Int64, type: String, lat: Double?, lon: Double?, center: Center?, tags: [String: String]?
            }
            let elements: [Element], remark: String?
        }
        let payload = try JSONDecoder().decode(Payload.self, from: data)
        guard payload.remark == nil, payload.elements.count <= 1000 else { throw URLError(.cannotParseResponse) }
        var seen = Set<String>()
        return payload.elements.compactMap { e -> FieldPlace67? in
            guard ["node", "way", "relation"].contains(e.type), e.id > 0,
                  e.tags?["amenity"] == category.amenity,
                  let lat = e.lat ?? e.center?.lat, let lon = e.lon ?? e.center?.lon,
                  lat.isFinite, lon.isFinite else { return nil }
            let p = CLLocationCoordinate2D(latitude: lat, longitude: lon)
            guard CLLocationCoordinate2DIsValid(p), distance(origin, p) <= 1650 else { return nil }
            let id = "\(e.type)/\(e.id)"
            guard seen.insert(id).inserted else { return nil }
            let raw = e.tags?["name"] ?? e.tags?["brand"] ?? category.title
            let name = String(raw.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }.map(String.init).joined().prefix(70))
            return FieldPlace67(id: id, name: name.isEmpty ? category.title : name, latitude: lat, longitude: lon)
        }.sorted { distance(origin, $0.coordinate) < distance(origin, $1.coordinate) }.prefix(3).map { $0 }
    }
    static func environment(_ data: Data, air: Bool, now: Date) throws -> FieldEnvironment67 {
        struct Payload: Decodable {
            struct Current: Decodable { let time: Double, wind_speed_10m: Double?, us_aqi: Double?, pm2_5: Double? }
            struct Hourly: Decodable { let time: [Double], uv_index: [Double?] }
            let current: Current?, hourly: Hourly?, current_units: [String: String]?, hourly_units: [String: String]?
        }
        let p = try JSONDecoder().decode(Payload.self, from: data)
        func bounded(_ x: Double?, _ range: ClosedRange<Double>) -> Double? {
            guard let x, x.isFinite, range.contains(x) else { return nil }; return x
        }
        func fresh(_ time: Double, tolerance: Double) -> Bool { time.isFinite && abs(now.timeIntervalSince1970 - time) <= tolerance }
        var result = FieldEnvironment67()
        if let c = p.current, fresh(c.time, tolerance: air ? 21_600 : 10_800) {
            if air {
                if p.current_units?["us_aqi"] == "USAQI" { result.aqi = bounded(c.us_aqi, 0...1500) }
                if p.current_units?["pm2_5"] == "μg/m³" || p.current_units?["pm2_5"] == "µg/m³" { result.pm25 = bounded(c.pm2_5, 0...5000) }
                result.airTime = Date(timeIntervalSince1970: c.time)
            } else {
                if p.current_units?["wind_speed_10m"] == "km/h" { result.wind = bounded(c.wind_speed_10m, 0...500) }
                result.weatherTime = Date(timeIntervalSince1970: c.time)
            }
        }
        if !air, let h = p.hourly, h.time.count == h.uv_index.count, h.time.count <= 48,
           p.hourly_units?["uv_index"] == "", let i = h.time.indices.min(by: { abs(h.time[$0] - now.timeIntervalSince1970) < abs(h.time[$1] - now.timeIntervalSince1970) }), fresh(h.time[i], tolerance: 3600) {
            result.uv = bounded(h.uv_index[i], 0...30)
            if result.weatherTime == nil { result.weatherTime = Date(timeIntervalSince1970: h.time[i]) }
        }
        guard result.hasValues else { throw URLError(.cannotParseResponse) }
        return result
    }
}

@MainActor final class FieldContext67: ObservableObject {
    typealias Fetch = (URLRequest) async throws -> (Data, URLResponse)
    struct Row: Identifiable {
        let id: String, name: String, detail: String, angle: Double?
    }
    @Published private(set) var title = ""
    @Published private(set) var message = ""
    @Published private(set) var source = ""
    @Published private(set) var rows: [Row] = []
    @Published private(set) var environment: FieldEnvironment67?
    @Published private(set) var busy = false
    @Published private(set) var automatic = false
    var speak: ((String) -> Void)?
    var selectDestination: ((String, CLLocationCoordinate2D) -> Void)?
    private struct Cache: Codable {
        let kind: String, lat: Double, lon: Double, fetched: Date
        let places: [FieldPlace67]?, environment: FieldEnvironment67?
        var coordinate: CLLocationCoordinate2D { .init(latitude: lat, longitude: lon) }
    }
    private let location = LocationService()
    private var fix: Task<CLLocationCoordinate2D, Error>?
    private let coordinateProvider: (() async throws -> CLLocationCoordinate2D)?
    private let fetch: Fetch
    private let defaults: UserDefaults
    private let endpoint: URL
    private let clock: () -> Date
    private let cacheKey = "field.context67.cache"
    private var cache: [Cache] = []
    private var task: Task<Void, Never>?, timer: Task<Void, Never>?, headingTimer: Task<Void, Never>?
    private var suspended = false
    private var origin: CLLocationCoordinate2D?, heading: Double?, headingAt: Date?
    private var places: [FieldPlace67] = []
    private var nextRequest = Date.distantPast

    init(defaults: UserDefaults = .standard, endpoint: URL = URL(string: "https://overpass-api.de/api/interpreter")!,
         fetch: @escaping Fetch = { try await URLSession.shared.data(for: $0) },
         coordinate: (() async throws -> CLLocationCoordinate2D)? = nil, now: @escaping () -> Date = Date.init) {
        self.defaults = defaults; self.endpoint = endpoint; self.fetch = fetch; coordinateProvider = coordinate; clock = now
        if let data = defaults.data(forKey: cacheKey), data.count < 250_000,
           let values = try? JSONDecoder().decode([Cache].self, from: data) {
            cache = Array(values.filter {
                CLLocationCoordinate2DIsValid($0.coordinate) && now().timeIntervalSince($0.fetched) >= 0 && now().timeIntervalSince($0.fetched) < 7 * 86_400 &&
                ($0.places?.count ?? 0) <= 3 && ($0.places ?? []).allSatisfy { CLLocationCoordinate2DIsValid($0.coordinate) && $0.name.count <= 70 }
            }.suffix(12))
        }
    }
    /// True-north heading only; passing nil removes directional arrows. Call periodically from the owning engine.
    func updateCoordinate(_ coordinate: CLLocationCoordinate2D, heading trueHeading: Double? = nil) {
        guard !suspended, CLLocationCoordinate2DIsValid(coordinate) else { return }
        origin = coordinate
        heading = trueHeading.flatMap { $0.isFinite && (0..<360).contains($0) ? $0 : nil }
        headingAt = heading == nil ? nil : clock()
        refreshRows()
        if heading == nil { headingTimer?.cancel(); headingTimer = nil }
        else if headingTimer == nil {
            headingTimer = Task { [weak self] in
                while !Task.isCancelled {
                    do { try await Task.sleep(nanoseconds: 1_000_000_000) } catch { return }
                    guard let self else { return }
                    if self.headingAt.map({ self.clock().timeIntervalSince($0) >= 5 }) != false {
                        self.heading = nil; self.headingTimer = nil; self.refreshRows(); return
                    }
                }
            }
        }
    }
    func suspend() { suspended = true; task?.cancel(); timer?.cancel(); timer = nil; headingTimer?.cancel(); headingTimer = nil; heading = nil; refreshRows() }
    func resume() { suspended = false; if automatic { startTimer() } }

    @discardableResult func handle(text: String) -> Bool {
        guard let command = FieldCommand67.parse(text) else { return false }
        switch command {
        case .close:
            automatic = false; timer?.cancel(); timer = nil; task?.cancel()
            headingTimer?.cancel(); headingTimer = nil; heading = nil; headingAt = nil
            title = ""; message = ""; source = ""; rows = []; places = []; environment = nil
        case .autoEnvironment(false):
            automatic = false; timer?.cancel(); timer = nil; speak?("Atualização ambiental automática desligada.")
        case .route:
            guard !suspended, let first = places.first, let selectDestination else { speak?("Peça um lugar próximo antes de iniciar a rota."); return true }
            selectDestination(first.name, first.coordinate)
        case .autoEnvironment(true):
            guard !suspended else { speak?("Retome a detecção para consultar a região."); return true }
            automatic = true; startTimer(); load(kind: "environment", category: nil)
        case .environment: load(kind: "environment", category: nil)
        case .nearby(let category): load(kind: category.rawValue, category: category)
        }
        return true
    }
    private func startTimer() {
        timer?.cancel()
        timer = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(nanoseconds: 900_000_000_000) } catch { return }
                guard let self, !self.suspended, self.automatic else { return }
                self.load(kind: "environment", category: nil)
            }
        }
    }
    private func coordinate() async throws -> CLLocationCoordinate2D {
        if let coordinateProvider { return try await coordinateProvider() }
        if let fix { return try await fix.value }
        let pending = Task { try await location.currentCoordinate() }; fix = pending
        defer { fix = nil }
        return try await pending.value
    }
    private func request(_ input: URLRequest) async throws -> Data {
        try Task.checkCancellation()
        var r = input; r.timeoutInterval = 12
        r.setValue("JarvisXLV/67 iOS (nearby voice lookup)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await fetch(r)
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode), data.count <= 1_500_000 else { throw URLError(.badServerResponse) }
        return data
    }
    private func load(kind: String, category: FieldCategory67?) {
        guard !suspended else { speak?("Retome a detecção para consultar a região."); return }
        guard task == nil else { speak?("Aguarde a consulta em andamento."); return }
        title = category?.title ?? "Ambiente estimado"; message = "Consultando a região…"
        source = ""; rows = []; places = []; environment = nil; busy = true
        task = Task { [weak self] in
            guard let self else { return }
            defer { self.task = nil; self.busy = false }
            do {
                let actual = try await self.coordinate()
                try Task.checkCancellation()
                guard CLLocationCoordinate2DIsValid(actual) else { throw URLError(.badURL) }
                self.origin = actual
                let center = FieldData67.rounded(actual, places: category == nil ? 100 : 1_000)
                let now = self.clock(), ttl: TimeInterval = category == nil ? 900 : 21_600
                let saved = self.cache.last { $0.kind == kind && FieldData67.distance($0.coordinate, center) <= (category == nil ? 10_000 : 250) && now.timeIntervalSince($0.fetched) >= 0 && now.timeIntervalSince($0.fetched) <= (category == nil ? 86_400 : 7 * 86_400) }
                if let saved, now.timeIntervalSince(saved.fetched) < ttl {
                    self.present(saved, saved: true, stale: false); return
                }
                guard now >= self.nextRequest else {
                    if let saved { self.present(saved, saved: true, stale: true) }
                    else { self.message = "Aguarde um pouco antes de consultar novamente." }
                    return
                }
                self.nextRequest = now.addingTimeInterval(20)
                do {
                    let entry: Cache
                    if let category {
                        let data = try await self.request(FieldData67.nearbyRequest(center, category: category, endpoint: self.endpoint))
                        entry = Cache(kind: kind, lat: center.latitude, lon: center.longitude, fetched: self.clock(), places: try FieldData67.places(data, origin: center, category: category), environment: nil)
                    } else {
                        var report = FieldEnvironment67()
                        // Sequential requests: at most one HTTP request from this service at a time.
                        do {
                            let data = try await self.request(URLRequest(url: FieldData67.environmentURL(center, air: false)))
                            report = try FieldData67.environment(data, air: false, now: self.clock())
                        } catch { try Task.checkCancellation() }
                        do {
                            let data = try await self.request(URLRequest(url: FieldData67.environmentURL(center, air: true)))
                            let air = try FieldData67.environment(data, air: true, now: self.clock())
                            report.aqi = air.aqi; report.pm25 = air.pm25; report.airTime = air.airTime
                        } catch { try Task.checkCancellation() }
                        guard report.hasValues else { throw URLError(.cannotParseResponse) }
                        entry = Cache(kind: kind, lat: center.latitude, lon: center.longitude, fetched: self.clock(), places: nil, environment: report)
                    }
                    try Task.checkCancellation()
                    self.cache.removeAll { $0.kind == kind && FieldData67.distance($0.coordinate, center) < 250 }
                    self.cache.append(entry); self.cache = Array(self.cache.suffix(12))
                    if let data = try? JSONEncoder().encode(self.cache) { self.defaults.set(data, forKey: self.cacheKey) }
                    self.present(entry, saved: false, stale: false)
                } catch {
                    try Task.checkCancellation()
                    self.nextRequest = self.clock().addingTimeInterval(120)
                    if let saved { self.present(saved, saved: true, stale: true) }
                    else { self.message = "Consulta indisponível; sem cópia salva desta região."; self.speak?(self.message) }
                }
            } catch {
                if !Task.isCancelled { self.message = "Preciso de localização autorizada e disponível para consultar a região."; self.speak?(self.message) }
            }
        }
    }
    private func present(_ entry: Cache, saved: Bool, stale: Bool) {
        places = entry.places ?? []; environment = entry.environment
        let date = entry.fetched.formatted(date: .abbreviated, time: .shortened)
        let age = stale ? " · cópia antiga" : saved ? " · salvo" : ""
        if entry.environment != nil {
            source = "Open-Meteo · CAMS · \(entry.environment?.sampleLabel ?? "") · consulta \(date)\(age)"
            message = "Estimativa regional · ar em grade global ~45 km; não é sensor local."
        } else {
            source = "© OpenStreetMap contributors · ODbL · \(date)\(age)"
            message = places.isEmpty ? "Sem registros nesta busca de 1,5 km; o mapa pode estar incompleto." : "Distância em linha reta e direção aproximadas; confirme acesso e funcionamento."
        }
        refreshRows()
        let announcement = environment.map { $0.lines.joined(separator: ". ") } ?? rows.map { "\($0.name), \($0.detail)" }.joined(separator: ". ")
        speak?([announcement, message, stale ? "Cópia antiga salva, atualize quando possível." : ""].filter { !$0.isEmpty }.joined(separator: ". "))
    }
    private func refreshRows() {
        guard let origin else { rows = []; return }
        let freshHeading = headingAt.map { clock().timeIntervalSince($0) < 5 } == true ? heading : nil
        rows = places.map { place in
            let distance = FieldData67.distance(origin, place.coordinate)
            let label = distance < 1000 ? "~\(max(10, Int((distance / 10).rounded()) * 10)) m" : String(format: "~%.1f km", distance / 1000)
            let angle = distance >= 30 ? freshHeading.map { FieldData67.relativeBearing(from: origin, to: place.coordinate, heading: $0) } : nil
            let direction = angle.map { abs($0) < 30 ? "à frente" : abs($0) > 150 ? "atrás" : $0 > 0 ? "à direita" : "à esquerda" }
            return Row(id: place.id, name: place.name, detail: label + (direction.map { " · \($0)" } ?? " · direção indisponível"), angle: angle)
        }
    }
}
