import CoreLocation
import Foundation

/// Consulted only by voice. Coordinates are rounded before leaving the device.
/// The cache stores names by area; no audio or camera images enter these requests.
@MainActor final class NearbyFieldGuide61 {
    enum Topic: String, Codable { case landmarks, birds }
    struct Site: Codable, Equatable {
        let latitude: Int, longitude: Int
        init(_ point: CLLocationCoordinate2D) {
            latitude = Int((point.latitude * 100).rounded())
            longitude = Int((point.longitude * 100).rounded())
        }
        var location: CLLocationCoordinate2D {
            CLLocationCoordinate2D(latitude: Double(latitude) / 100, longitude: Double(longitude) / 100)
        }
    }
    struct Entry: Codable {
        let site: Site, topic: Topic, names: [String], fetched: Date
    }
    private let location = LocationService()
    private var pendingFix: Task<CLLocationCoordinate2D, Error>?

    // Permission sheets briefly interrupt the UI. A repeated request can wait for the same fix.
    private func coordinateForLookup() async throws -> CLLocationCoordinate2D {
        if let pendingFix { return try await pendingFix.value }
        let task = Task { try await location.currentCoordinate() }
        pendingFix = task
        defer { pendingFix = nil }
        return try await task.value
    }
    private let defaults: UserDefaults
    private let session: URLSession
    private let key = "realLife.fieldGuide61.cache"
    init(defaults: UserDefaults = .standard, session: URLSession = .shared) {
        self.defaults = defaults
        self.session = session
    }
    func lookup(_ topic: Topic) async -> String {
        let coordinate: CLLocationCoordinate2D
        do { coordinate = try await coordinateForLookup() }
        catch { return "Preciso da sua localização para procurar na região." }
        guard !Task.isCancelled else { return "" }
        let site = Site(coordinate)
        let saved = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? []
        let cache = saved.last { $0.site == site && $0.topic == topic }
        if let cache, Date().timeIntervalSince(cache.fetched) < 7 * 86_400 {
            return Self.describe(cache, cached: true)
        }
        do {
            var request = URLRequest(url: Self.url(site, topic))
            request.setValue("JarvisXLV/61 (https://github.com/minatinint-wq) iOS", forHTTPHeaderField: "User-Agent")
            request.timeoutInterval = 8
            let (data, response) = try await session.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200, data.count < 2_000_000 else { throw URLError(.badServerResponse) }
            let names = try Self.names(data, topic)
            try Task.checkCancellation()
            let entry = Entry(site: site, topic: topic, names: names, fetched: Date())
            // Another voice request may have completed while the network was running.
            var entries = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? []
            entries.removeAll { $0.site == site && $0.topic == topic }
            entries.append(entry)
            if let encoded = try? JSONEncoder().encode(Array(entries.suffix(18))) { defaults.set(encoded, forKey: key) }
            return Self.describe(entry, cached: false)
        } catch {
            if let cache { return Self.describe(cache, cached: true) }
            return "A consulta à região está indisponível. Ainda não há uma cópia local desta área."
        }
    }
    static func url(_ site: Site, _ topic: Topic) -> URL {
        let point = site.location
        func decimal(_ value: Double) -> String { String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), value) }
        let lat = decimal(point.latitude), lon = decimal(point.longitude)
        var url: URLComponents
        let pairs: [(String, String)]
        switch topic {
        case .landmarks:
            url = URLComponents(string: "https://pt.wikipedia.org/w/api.php")!
            pairs = [("action", "query"), ("list", "geosearch"), ("gscoord", lat + "|" + lon),
                     ("gsradius", "1800"), ("gslimit", "4"), ("format", "json")]
        case .birds:
            url = URLComponents(string: "https://api.gbif.org/v1/occurrence/search")!
            pairs = [("classKey", "212"), ("occurrenceStatus", "PRESENT"), ("hasCoordinate", "true"),
                     ("basisOfRecord", "HUMAN_OBSERVATION"), ("limit", "16"),
                     ("decimalLatitude", decimal(max(-90, point.latitude - 0.03)) + "," + decimal(min(90, point.latitude + 0.03))),
                     ("decimalLongitude", decimal(max(-180, point.longitude - 0.03)) + "," + decimal(min(180, point.longitude + 0.03)))]
        }
        url.queryItems = pairs.map { URLQueryItem(name: $0.0, value: $0.1) }
        return url.url!
    }
    static func names(_ data: Data, _ topic: Topic) throws -> [String] {
        struct Wiki: Decodable {
            struct Query: Decodable { struct Place: Decodable { let title: String }; let geosearch: [Place] }
            let query: Query
        }
        struct GBIF: Decodable { struct Bird: Decodable { let species: String? }; let results: [Bird] }
        let raw: [String]
        switch topic {
        case .landmarks: raw = try JSONDecoder().decode(Wiki.self, from: data).query.geosearch.map(\.title)
        case .birds: raw = try JSONDecoder().decode(GBIF.self, from: data).results.compactMap(\.species)
        }
        var seen = Set<String>()
        return Array(raw.filter { !$0.isEmpty && seen.insert($0).inserted }.prefix(3))
    }
    static func describe(_ entry: Entry, cached: Bool) -> String {
        let source = entry.topic == .birds ? "GBIF" : "Wikipédia"
        let origin = cached ? " · consulta salva" : ""
        guard !entry.names.isEmpty else { return "Sem registros nesta busca da região (\(source)\(origin))." }
        let label = entry.topic == .birds ? "Aves já observadas na região" : "Lugares da região"
        return "\(label) · \(source)\(origin)\n" + entry.names.joined(separator: " · ")
    }
}
