import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(Vision)
import Vision

/// Owned by the existing serial AR frame processor. No camera session or network client.
final class ProductBarcodeReader61 {
    private let request: VNDetectBarcodesRequest = {
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.ean8, .ean13, .itf14, .upce]
        return request
    }()
    private var lastScan = -Double.infinity

    func scan(_ pixels: CVPixelBuffer, orientation: CGImagePropertyOrientation, time: Double) -> String? {
        guard time.isFinite, time < lastScan || time - lastScan >= 1.2 else { return nil }
        lastScan = time
        let handler = VNImageRequestHandler(cvPixelBuffer: pixels, orientation: orientation)
        if (try? handler.perform([request])) != nil {
            let centered = (request.results ?? []).sorted {
                hypot($0.boundingBox.midX - 0.5, $0.boundingBox.midY - 0.5)
                    < hypot($1.boundingBox.midX - 0.5, $1.boundingBox.midY - 0.5)
            }
            for observation in centered {
                guard let payload = observation.payloadStringValue else { continue }
                if let code = ProductGTIN61.valid(payload, upce: observation.symbology == .upce) { return code }
            }
        }
        return Self.fallback(pixels)
    }

    static func fallback(_ pixels: CVPixelBuffer) -> String? {
        guard CVPixelBufferLockBaseAddress(pixels, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) }
        let format = CVPixelBufferGetPixelFormatType(pixels)
        let width = CVPixelBufferGetWidth(pixels), height = CVPixelBufferGetHeight(pixels)
        switch format {
        case kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange:
            guard CVPixelBufferGetPlaneCount(pixels) >= 1, let base = CVPixelBufferGetBaseAddressOfPlane(pixels, 0) else { return nil }
            let bytes = base.assumingMemoryBound(to: UInt8.self), stride = CVPixelBufferGetBytesPerRowOfPlane(pixels, 0)
            return ProductEAN13Scan61.read(width: width, height: height) { x, y in bytes[y * stride + x] }
        case kCVPixelFormatType_32BGRA:
            guard let base = CVPixelBufferGetBaseAddress(pixels) else { return nil }
            let bytes = base.assumingMemoryBound(to: UInt8.self), stride = CVPixelBufferGetBytesPerRow(pixels)
            return ProductEAN13Scan61.read(width: width, height: height) { x, y in
                let p = y * stride + x * 4
                let blue: Int = Int(bytes[p]) * 29
                let green: Int = Int(bytes[p + 1]) * 150
                let red: Int = Int(bytes[p + 2]) * 77
                let luminance: Int = (red + green + blue) / 256
                return UInt8(luminance)
            }
        default:
            return nil
        }
    }
}
#endif

/// EAN-13 has 59 alternating runs across 95 modules. Demand the same complete
/// symbol on independent scanlines before returning a code from the fallback.
enum ProductEAN13Scan61 {
    private static let leftWidths = [3211, 2221, 2122, 1411, 1132, 1231, 1114, 1312, 1213, 3112]
    private static let reverseWidths = [1123, 1222, 2212, 1141, 2311, 1321, 4111, 2131, 3121, 2113]
    private static let parityMasks = [0, 11, 13, 14, 19, 25, 28, 21, 22, 26]

    static func read(width: Int, height: Int, luma: (Int, Int) -> UInt8) -> String? {
        guard width >= 3, height >= 3 else { return nil }
        for vertical in [false, true] {
            let length = vertical ? height : width, across = vertical ? width : height
            guard length >= 109 else { continue }
            // At most 19 lines of 2,048 samples per axis, ordered from the reticle out.
            let step = max(1, (length + 2047) / 2048)
            var votes: [String: Int] = [:], visited = Set<Int>()
            for offset in [0,-1,1,-2,2,-3,3,-4,4,-5,5,-6,6,-7,7,-8,8,-9,9] {
                let line = (across - 1) * (10 + offset) / 20
                guard visited.insert(line).inserted else { continue }
                let samples = stride(from: 0, to: length, by: step).map { vertical ? luma(line, $0) : luma($0, line) }
                if let code = decode(samples) {
                    votes[code, default: 0] += 1
                    if votes[code] == 3 { return code }
                }
            }
        }
        return nil
    }

    private static func decode(_ samples: [UInt8]) -> String? {
        guard let low = samples.min(), let high = samples.max(), Int(high) - Int(low) >= 35 else { return nil }
        let threshold = (Int(high) + Int(low)) / 2
        var runs = [0], black = false
        var previous = false, current = Int(samples[0]) <= threshold
        // A three-sample majority removes isolated dark/light specks without moving clean edges.
        for i in samples.indices {
            let next = i + 1 < samples.count && Int(samples[i + 1]) <= threshold
            let dark = (current && (previous || next)) || (previous && next)
            if dark != black { runs.append(0); black = dark }
            runs[runs.count - 1] += 1
            previous = current
            current = next
        }
        if black { runs.append(0) }
        guard runs.count >= 61 else { return nil }
        if let code = forward(runs) { return code }
        runs.reverse()
        return forward(runs)
    }

    private static func forward(_ runs: [Int]) -> String? {
        for start in stride(from: 1, to: runs.count - 59, by: 2) {
            // Most edges are not next to a quiet zone. Reject them before examining any digit.
            guard runs[start - 1] >= 5 * runs[start], runs[start + 59] >= 4 * runs[start + 58] else { continue }
            let unit = Double(runs[start..<(start + 59)].reduce(0, +)) / 95
            guard unit >= 1.5, Double(runs[start - 1]) >= 9 * unit, Double(runs[start + 59]) >= 6 * unit else { continue }
            let guards = [0,1,2,27,28,29,30,31,56,57,58]
            guard guards.allSatisfy({ (0.50...1.60).contains(Double(runs[start + $0]) / unit) }) else { continue }
            var digits: [Int] = [], parity = 0
            for position in 0..<12 {
                let first = start + (position < 6 ? 3 + 4 * position : 32 + 4 * (position - 6))
                let group = runs[first..<(first + 4)]
                let digitUnit = Double(group.reduce(0, +)) / 7
                guard (0.6...1.55).contains(digitUnit / unit) else { break }
                let pattern = group.reduce(0) { $0 * 10 + Int((Double($1) / digitUnit).rounded()) }
                if let digit = leftWidths.firstIndex(of: pattern) {
                    digits.append(digit)
                    if position < 6 { parity *= 2 }
                } else if position < 6, let digit = reverseWidths.firstIndex(of: pattern) {
                    digits.append(digit)
                    parity = parity * 2 + 1
                } else { break }
            }
            guard digits.count == 12, let leading = parityMasks.firstIndex(of: parity) else { continue }
            if let code = ProductGTIN61.valid(String(leading) + digits.map(String.init).joined()) { return code }
        }
        return nil
    }
}

enum ProductGTIN61 {
    static func valid(_ raw: String, upce: Bool = false) -> String? {
        var digits = Array(raw.utf8)
        guard [8, 12, 13, 14].contains(digits.count), digits.allSatisfy({ (48...57).contains($0) }),
              digits.contains(where: { $0 != 48 }) else { return nil }
        if upce {
            guard digits.count == 8, digits[0] == 48 || digits[0] == 49 else { return nil }
            let compressed = digits
            // Restore the manufacturer and item fields before applying the UPC-A checksum.
            switch compressed[6] {
            case 48...50:
                digits = Array(compressed[0...2])
                digits.append(compressed[6])
                digits.append(contentsOf: [48, 48, 48, 48])
                digits.append(contentsOf: compressed[3...5])
            case 51, 52:
                let boundary = Int(compressed[6] - 48)
                digits = Array(compressed[0...boundary])
                digits.append(contentsOf: [48, 48, 48, 48, 48])
                digits.append(contentsOf: compressed[(boundary + 1)...5])
            default:
                digits = Array(compressed[0...5])
                digits.append(contentsOf: [48, 48, 48, 48])
                digits.append(compressed[6])
            }
            digits.append(compressed[7])
        }
        let sum = digits.reversed().enumerated().reduce(0) {
            $0 + Int($1.element - 48) * ($1.offset.isMultiple(of: 2) ? 1 : 3)
        }
        guard sum.isMultiple(of: 10) else { return nil }
        let code = String(decoding: digits, as: UTF8.self)
        return code.count == 12 ? "0" + code : code
    }

    static func same(_ candidate: String?, _ expected: String) -> Bool {
        guard let candidate, let first = valid(candidate), let second = valid(expected) else { return false }
        return first.drop(while: { $0 == "0" }) == second.drop(while: { $0 == "0" })
    }

    // Restricted circulation numbers can mean different things in different stores.
    static func isStoreCode(_ code: String) -> Bool {
        let retail = code.count == 14 && code.first == "0" ? String(code.dropFirst()) : code
        if retail.count == 8 { return retail.first == "2" }
        return retail.count == 13 && (retail.first == "2" || retail.hasPrefix("02") || retail.hasPrefix("04"))
    }
}

private struct ProductOffer61: Codable {
    let store: String
    let key: String
    let name: String?
    let amount: Decimal
    let day: String
    let online: Bool
    let discounted: Bool
}

private struct ProductRecord61: Codable {
    var name: String?
    var nameChecked: Date?
    var offers: [ProductOffer61] = []
    var pricesChecked: Date?
    var partial = false
}

/// Only identify and compare can send a GTIN. The automatic HUD path reads the local cache.
@MainActor final class ProductLookup61 {
    typealias Load = (URLRequest) async throws -> (Data, URLResponse)
    private let load: Load
    private let defaults: UserDefaults
    private let now: () -> Date
    private static let cacheKey = "jarvis.products.61.v1"
    private var cache: [String: ProductRecord61]
    private struct Pending {
        let task: Task<String, Never>
        var waiters: Set<UUID>
    }
    private var tasks: [String: Pending] = [:]
    private var lastStart: [String: Date] = [:]
    private let localCodeMessage = "Código de circulação interna. Confirme o produto e o preço nesta loja."
    private static let network: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.timeoutIntervalForRequest = 5
        config.timeoutIntervalForResource = 7
        return URLSession(configuration: config)
    }()

    init(defaults: UserDefaults = .standard, now: @escaping () -> Date = Date.init, load: Load? = nil) {
        self.defaults = defaults
        self.now = now
        self.load = load ?? { try await ProductLookup61.network.data(for: $0) }
        cache = defaults.data(forKey: Self.cacheKey).flatMap {
            try? JSONDecoder().decode([String: ProductRecord61].self, from: $0)
        } ?? [:]
    }

    func label(for gtin: String) -> String {
        guard let code = ProductGTIN61.valid(gtin) else { return "Código inválido" }
        let name = cache[code]?.name ?? cache[code]?.offers.compactMap(\.name).first
        return name.map { "\($0) · \(code)" } ?? "Código de barras · \(code)"
    }

    func identify(gtin: String) async -> String {
        guard !Task.isCancelled else { return "" }
        guard let code = ProductGTIN61.valid(gtin) else { return "Código de barras inválido." }
        guard !ProductGTIN61.isStoreCode(code) else { return localCodeMessage }
        let old = cache[code]
        if recent(old?.nameChecked, within: old?.name == nil ? 86_400 : 30 * 86_400) {
            return identity(old?.name, code: code, cached: true)
        }
        return await once("name", code: code) {
            do {
                let url = Self.url("world.openfoodfacts.org", path: "/api/v3/product/" + code, items: [
                    .init(name: "fields", value: "code,product_name_pt,product_name,brands,quantity"),
                    .init(name: "lc", value: "pt")
                ])
                let (data, status) = try await self.get(url)
                let info = try JSONDecoder().decode(OFFResponse61.self, from: data)
                let name: String?
                if status == 404, info.result?.id == "product_not_found" {
                    name = nil
                } else {
                    guard status == 200, info.result?.id == "product_found",
                          let product = info.product, ProductGTIN61.same(product.code, code) else { throw URLError(.cannotParseResponse) }
                    name = product.displayName
                }
                self.cache[code, default: ProductRecord61()].name = name
                self.cache[code]?.nameChecked = self.now()
                self.persist()
                return self.identity(name, code: code, cached: false)
            } catch {
                guard !Task.isCancelled else { return "" }
                if let name = old?.name { return "Consulta indisponível. " + self.identity(name, code: code, cached: true) }
                return "Open Food Facts indisponível. Código \(code)."
            }
        }
    }

    func compare(gtin: String) async -> String {
        guard !Task.isCancelled else { return "" }
        guard let code = ProductGTIN61.valid(gtin) else { return "Código de barras inválido." }
        guard !ProductGTIN61.isStoreCode(code) else { return localCodeMessage }
        let old = cache[code]
        if let old, recent(old.pricesChecked, within: old.partial ? 60 : 1800) {
            return priceSummary(old, cached: true)
        }
        return await once("prices", code: code) {
            async let pague = self.catalog("www.supermercadospaguemenos.com.br", store: "Pague Menos", code: code)
            async let savegnago = self.catalog("www.savegnago.com.br", store: "Savegnago", code: code)
            let sources = await [pague, savegnago]
            guard !Task.isCancelled else { return "" }
            var offers = sources.compactMap { $0 }.flatMap { $0 }.sorted { $0.amount < $1.amount }
            var partial = sources.contains(where: { $0 == nil })
            var anySuccess = sources.contains(where: { $0 != nil })
            if offers.count < 2 {
                do {
                    let history = try await self.history(code: code)
                    offers += history
                    anySuccess = true
                } catch { partial = true }
            }
            guard !Task.isCancelled else { return "" }
            if !anySuccess || (partial && offers.isEmpty && old?.offers.isEmpty == false) {
                if let old, !old.offers.isEmpty {
                    return "Consulta indisponível. " + self.priceSummary(old, cached: true)
                }
                return "Fontes de preços indisponíveis. Tente novamente em instantes."
            }
            var entry = self.cache[code] ?? ProductRecord61()
            entry.offers = Array(offers.prefix(3))
            entry.pricesChecked = self.now()
            entry.partial = partial
            self.cache[code] = entry
            self.persist()
            return self.priceSummary(entry, cached: false)
        }
    }

    private func identity(_ name: String?, code: String, cached: Bool) -> String {
        let source = cached ? "Open Food Facts, consulta salva" : "Open Food Facts"
        if let name { return "\(name). \(source)." }
        if let offer = cache[code]?.offers.first(where: { $0.name != nil }), let name = offer.name {
            return "\(name). Cadastro salvo de \(offer.online ? offer.store : "Open Prices")."
        }
        return "Sem nome cadastrado para \(code) no \(source)."
    }

    private func recent(_ date: Date?, within seconds: TimeInterval) -> Bool {
        guard let date else { return false }
        let age = now().timeIntervalSince(date)
        return age >= 0 && age < seconds
    }

    private func once(_ operation: String, code: String, action: @escaping @MainActor () async -> String) async -> String {
        guard !Task.isCancelled else { return "" }
        let key = operation + code
        let waiter = UUID()
        let task: Task<String, Never>
        if let existing = tasks[key] {
            tasks[key]?.waiters.insert(waiter)
            task = existing.task
        } else {
            if recent(lastStart[operation], within: 4) { return "Aguarde alguns segundos para a próxima consulta." }
            lastStart[operation] = now()
            task = Task { await action() }
            tasks[key] = Pending(task: task, waiters: [waiter])
        }
        return await withTaskCancellationHandler {
            let value = await task.value
            release(key, waiter: waiter)
            return Task.isCancelled ? "" : value
        } onCancel: {
            Task { @MainActor in self.release(key, waiter: waiter) }
        }
    }

    private func release(_ key: String, waiter: UUID) {
        guard var pending = tasks[key], pending.waiters.remove(waiter) != nil else { return }
        if pending.waiters.isEmpty {
            tasks[key] = nil
            pending.task.cancel()
        } else {
            tasks[key] = pending
        }
    }

    private func persist() {
        if cache.count > 64 {
            let recent = cache.sorted {
                max($0.value.nameChecked ?? .distantPast, $0.value.pricesChecked ?? .distantPast)
                    > max($1.value.nameChecked ?? .distantPast, $1.value.pricesChecked ?? .distantPast)
            }
            cache = Dictionary(uniqueKeysWithValues: recent.prefix(64).map { ($0.key, $0.value) })
        }
        if let data = try? JSONEncoder().encode(cache) { defaults.set(data, forKey: Self.cacheKey) }
    }

    private static func url(_ host: String, path: String, items: [URLQueryItem]) -> URL {
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = host
        parts.path = path
        parts.queryItems = items
        return parts.url!
    }

    private func get(_ url: URL) async throws -> (Data, Int) {
        try Task.checkCancellation()
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 5)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("JarvisPhone/61 (https://github.com/minatinint-wq/jarvis-iphone-swift)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await load(request)
        try Task.checkCancellation()
        guard data.count <= 512 * 1024, let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (data, http.statusCode)
    }

    // The two Brazilian storefronts publish their first-party, per-unit list in BRL.
    private func catalog(_ host: String, store: String, code: String) async -> [ProductOffer61]? {
        let url = Self.url(host, path: "/api/catalog_system/pub/products/search", items: [
            .init(name: "fq", value: "alternateIds_Ean:" + code), .init(name: "_from", value: "0"), .init(name: "_to", value: "0")
        ])
        do {
            let (data, status) = try await get(url)
            guard (200..<300).contains(status) else { return nil }
            let products = try JSONDecoder().decode([CatalogProduct61].self, from: data)
            for sku in products.flatMap(\.items) where ProductGTIN61.same(sku.ean, code) && sku.measurementUnit == "un" && sku.unitMultiplier == 1 {
                guard let price = sku.sellers.first(where: { $0.sellerId == "1" })?.commertialOffer,
                      price.IsAvailable == true, let amount = price.Price, amount > 0 else { continue }
                return [ProductOffer61(store: store, key: host, name: Self.clean(sku.name), amount: amount,
                                       day: Self.day.string(from: now()), online: true, discounted: false)]
            }
            return []
        } catch { return nil }
    }

    private func history(code: String) async throws -> [ProductOffer61] {
        let url = Self.url("prices.openfoodfacts.org", path: "/api/v1/prices", items: [
            .init(name: "product_code", value: code), .init(name: "currency", value: "BRL"), .init(name: "type", value: "PRODUCT"),
            .init(name: "location__osm_address_country_code", value: "BR"), .init(name: "duplicate_of__isnull", value: "true"),
            .init(name: "size", value: "20"), .init(name: "order_by", value: "-date")
        ])
        let (data, status) = try await get(url)
        guard status == 200 else { throw URLError(.badServerResponse) }
        let page = try JSONDecoder().decode(OpenPricePage61.self, from: data)
        let today = Self.day.string(from: now())
        var byStore: [String: ProductOffer61] = [:]
        for row in page.items {
            guard ProductGTIN61.same(row.product_code, code), row.type == "PRODUCT", row.currency == "BRL",
                  row.duplicate_of == nil, row.price_per == nil || row.price_per == "UNIT",
                  let amount = row.price, amount > 0, let location = row.location,
                  location.osm_address_country_code == "BR", location.osm_tag_key == "shop",
                  ["supermarket", "wholesale", "convenience", "grocery"].contains(location.osm_tag_value ?? ""),
                  let store = Self.clean(location.osm_name), let day = row.date, day.count == 10, day <= today,
                  let parsed = Self.day.date(from: day), Self.day.string(from: parsed) == day else { continue }
            let id = String(location.id)
            if let previous = byStore[id], previous.day >= day { continue }
            let city = Self.clean(location.osm_address_city).map { ", " + $0 } ?? ""
            byStore[id] = ProductOffer61(store: store + city, key: id, name: Self.clean(row.product?.product_name),
                                         amount: amount, day: day, online: false, discounted: row.price_is_discounted == true)
        }
        return byStore.values.sorted { $0.day == $1.day ? $0.amount < $1.amount : $0.day > $1.day }
    }

    private static let day: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = TimeZone(identifier: "America/Sao_Paulo")
        f.dateFormat = "yyyy-MM-dd"
        f.isLenient = false
        return f
    }()
    private static let currency: NumberFormatter = {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "pt_BR")
        f.numberStyle = .currency
        f.currencyCode = "BRL"
        return f
    }()
    fileprivate static func clean(_ text: String?) -> String? {
        guard let text else { return nil }
        let result = text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return result.isEmpty ? nil : String(result.prefix(90))
    }

    private func priceSummary(_ entry: ProductRecord61, cached: Bool) -> String {
        let prefix = cached ? "Consulta salva. " : ""
        guard !entry.offers.isEmpty else {
            return prefix + (entry.partial ? "Consulta parcial. " : "") + "Sem preço para este código nas fontes consultadas. A cobertura varia por região."
        }
        let rows = entry.offers.map { offer -> String in
            let date = offer.day.split(separator: "-").reversed().joined(separator: "/")
            let value = Self.currency.string(from: offer.amount as NSDecimalNumber) ?? "R$ \(offer.amount)"
            let source = offer.online ? "online" : "Open Prices"
            let old = !offer.online && Self.day.date(from: offer.day).map { now().timeIntervalSince($0) > 30 * 86_400 } == true
            let flag = offer.discounted ? ", com desconto" : ""
            return "\(offer.store) · \(value)\(flag) · \(source), \(date)\(old ? ", histórico antigo" : "")."
        }
        let title = entry.name ?? entry.offers.compactMap(\.name).first
        return prefix + (title.map { $0 + ". " } ?? "") + rows.joined(separator: "\n") + (entry.partial ? " Consulta parcial." : "") + " Confirme o preço e a disponibilidade no seu CEP."
    }
}

private struct OFFResponse61: Decodable {
    struct Result: Decodable { let id: String }
    let result: Result?
    let product: Product?
    struct Product: Decodable {
        let code, product_name_pt, product_name, brands, quantity: String?
        @MainActor var displayName: String? {
            guard let name = ProductLookup61.clean(product_name_pt) ?? ProductLookup61.clean(product_name) else { return nil }
            return [name, ProductLookup61.clean(brands), ProductLookup61.clean(quantity)].compactMap { $0 }.joined(separator: " · ")
        }
    }
}

private struct CatalogProduct61: Decodable {
    let items: [SKU]
    struct SKU: Decodable {
        let ean, name, measurementUnit: String?
        let unitMultiplier: Decimal?
        let sellers: [Seller]
    }
    struct Seller: Decodable {
        let sellerId: String?
        let commertialOffer: Price?
    }
    struct Price: Decodable { let Price: Decimal?; let IsAvailable: Bool? }
}

private struct OpenPricePage61: Decodable {
    let items: [Row]
    struct Row: Decodable {
        let product_code, type, currency, price_per, date: String?
        let price: Decimal?
        let duplicate_of: Int?
        let price_is_discounted: Bool?
        let product: Product?
        let location: Location?
    }
    struct Product: Decodable { let product_name: String? }
    struct Location: Decodable {
        let id: Int
        let osm_name, osm_address_city, osm_tag_key, osm_tag_value, osm_address_country_code: String?
    }
}
