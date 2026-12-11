import Foundation
import Combine
import SceneKit
import UIKit
import CryptoKit
import ImageIO
import simd

enum SurfaceMaterialTarget67: String, CaseIterable, Identifiable {
    case wall, floor
    var id: String { rawValue }
    var title: String { self == .wall ? "Parede" : "Piso" }
}

enum SurfaceMaterialCommand67: Equatable {
    case search(String, SurfaceMaterialTarget67?), apply(Int), remove(SurfaceMaterialTarget67?), show, close

    static func normalized(_ value: String) -> String {
        value.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR"))
            .replacingOccurrences(of: #"[^a-z0-9 ]"#, with: " ", options: .regularExpression)
            .split(separator: " ").joined(separator: " ")
    }

    static func parse(_ text: String) -> Self? {
        var value = normalized(text)
        if value.hasPrefix("jarvis ") { value.removeFirst(7) }
        if ["materiais", "abrir materiais", "biblioteca de materiais"].contains(value) { return .show }
        if ["fechar materiais", "fechar biblioteca de materiais", "ocultar materiais"].contains(value) {return .close}
        for prefix in ["remover material", "tirar material", "limpar material"] {
            if value == prefix { return .remove(nil) }
            if [prefix + " da parede", prefix + " parede"].contains(value) { return .remove(.wall) }
            if [prefix + " do piso", prefix + " piso"].contains(value) { return .remove(.floor) }
        }
        if value.hasPrefix("aplicar material ") {
            let token = String(value.dropFirst("aplicar material ".count))
            let spoken = ["um":1, "uma":1, "dois":2, "duas":2, "tres":3, "quatro":4, "cinco":5, "seis":6]
            if let index = Int(token) ?? spoken[token], (1...6).contains(index) { return .apply(index) }
            return nil
        }
        for (prefix, target) in [("parede de ", SurfaceMaterialTarget67.wall), ("piso de ", .floor)] {
            if value.hasPrefix(prefix) {
                let query = String(value.dropFirst(prefix.count))
                return query.isEmpty ? nil : .search(query, target)
            }
        }
        for prefix in ["buscar material ", "buscar materiais ", "material "] where value.hasPrefix(prefix) {
            let query = String(value.dropFirst(prefix.count))
            return query.isEmpty ? nil : .search(query, nil)
        }
        return nil
    }
}

struct SurfaceMaterialAsset67: Identifiable, Equatable {
    let id, name: String
    let tags: [String]
    let dimensions: [Double]
    let downloads: Int
    var sourceURL: URL { URL(string: "https://polyhaven.com/a/\(id)")! }
    var tileSizeMetres: SIMD2<Double> {
        guard dimensions.count >= 2, dimensions[0].isFinite, dimensions[1].isFinite,
              (50...100_000).contains(dimensions[0]), (50...100_000).contains(dimensions[1]) else {
            return SIMD2(repeating: 1)
        }
        return SIMD2(dimensions[0] / 1000, dimensions[1] / 1000)
    }

    private struct Metadata: Decodable {
        let name: String
        let type: Int
        let tags: [String]?
        let categories: [String]?
        let category: String?
        let dimensions: [Double]?
        let download_count: Int?
    }

    static func decodeCatalog(_ data: Data) throws -> [Self] {
        try JSONDecoder().decode([String: Metadata].self, from: data).compactMap { id, item in
            guard item.type == 1, id.range(of: #"^[a-z0-9_\-]{1,100}$"#, options: .regularExpression) != nil else { return nil }
            return Self(id: id, name: item.name, tags: (item.tags ?? []) + (item.categories ?? []) + [item.category ?? ""],
                        dimensions: item.dimensions ?? [], downloads: item.download_count ?? 0)
        }
    }

    static func search(_ catalog: [Self], query: String) -> [Self] {
        let translations = ["madeira":"wood", "pedra":"stone", "pedras":"stone", "metal":"metal", "metalico":"metal",
                            "tijolo":"brick", "tijolos":"brick", "concreto":"concrete", "cimento":"concrete", "marmore":"marble",
                            "azulejo":"tiles", "azulejos":"tiles", "ceramica":"tiles", "piso":"floor", "parede":"wall",
                            "areia":"sand", "grama":"grass", "couro":"leather", "ferrugem":"rust", "enferrujado":"rust" ]
        let tokens = SurfaceMaterialCommand67.normalized(query).split(separator: " ").map(String.init)
            .filter { !["de", "do", "da", "um", "uma"].contains($0) }.map { translations[$0] ?? $0 }
        guard !tokens.isEmpty else { return [] }
        return Array(catalog.filter { item in
            let haystack = SurfaceMaterialCommand67.normalized(item.id + " " + item.name + " " + item.tags.joined(separator: " "))
            return tokens.allSatisfy { haystack.contains($0) }
        }.sorted { $0.downloads == $1.downloads ? $0.id < $1.id : $0.downloads > $1.downloads }.prefix(6))
    }
}

struct SurfaceMaterialFiles67 {
    struct File: Decodable {
        let url: URL
        let size: Int
        let md5: String?
    }
    let diffuse: File
    let normal: File?
    let roughness: File?
    let metalness: File?

    static func allowed(_ url: URL, api: Bool = false) -> Bool {
        guard url.scheme == "https", url.user == nil, url.password == nil, url.port == nil || url.port == 443 else { return false }
        return api ? url.host == "api.polyhaven.com" : ["dl.polyhaven.org", "cdn.polyhaven.com"].contains(url.host ?? "")
    }

    static func decode(_ data: Data) throws -> Self {
        let maps = try JSONDecoder().decode([String: [String: [String: File]]].self, from: data)
        func channel(_ names: [String]) -> File? {
            for name in names {
                for resolution in ["1k", "512"] {
                    for format in ["jpg", "png"] {
                        if let file = maps[name]?[resolution]?[format], allowed(file.url),
                           file.size > 0, file.size <= SurfaceMaterialCache67.maximumFileBytes {
                            return file
                        }
                    }
                }
            }
            return nil
        }
        guard let diffuse = channel(["Diffuse", "diff", "Color", "albedo"]) else { throw SurfaceMaterialError67.noDiffuse }
        // SceneKit consumes tangent-space XYZ normals. Never silently substitute DirectX (-Y).
        return Self(diffuse: diffuse, normal: channel(["nor_gl", "NormalGL"]),
                    roughness: channel(["Rough", "rough", "Roughness"]), metalness: channel(["Metal", "metal", "Metalness"]))
    }
}

enum SurfaceMaterialError67: LocalizedError {
    case noDiffuse, invalidFile, unavailable
    var errorDescription: String? {
        switch self {
        case .noDiffuse: return "Esse material não oferece cor em até 1K compatível com o iPhone."
        case .invalidFile: return "O arquivo de material não passou na verificação."
        case .unavailable: return "Não consegui acessar a Poly Haven. Materiais já baixados continuam no cache."
        }
    }
}

/// Only public asset URLs are requested. No camera, map, mesh, GPS or spoken query leaves the phone.
actor SurfaceMaterialCache67 {
    static let maximumFileBytes = 8 * 1024 * 1024
    static let maximumCacheBytes = 96 * 1024 * 1024
    private let directory: URL
    private let session: URLSession

    init(directory: URL? = nil) {
        self.directory = directory ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PolyHaven67", isDirectory: true)
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 25
        config.timeoutIntervalForResource = 80
        config.httpAdditionalHeaders = ["User-Agent": "JarvisPhone-AR67/1.0 (PolyHaven-Materials)"]
        config.urlCache = nil
        self.session = URLSession(configuration: config)
    }

    func get(_ url: URL, metadata: Bool, checksum: String? = nil) async throws -> Data {
        guard SurfaceMaterialFiles67.allowed(url, api: metadata) else { throw SurfaceMaterialError67.invalidFile }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let filename = SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
        let destination = directory.appendingPathComponent(filename)
        let cached = try? Data(contentsOf: destination, options: .mappedIfSafe)
        let attributes = try? FileManager.default.attributesOfItem(atPath: destination.path)
        let fresh = (attributes?[.modificationDate] as? Date).map { Date().timeIntervalSince($0) < 86_400 } ?? false
        if let cached, !metadata || fresh {
            guard valid(cached, checksum: checksum) else { try? FileManager.default.removeItem(at: destination); throw SurfaceMaterialError67.invalidFile }
            if !metadata { try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: destination.path) }
            return cached
        }
        do {
            try Task.checkCancellation()
            let (temporary, response) = try await session.download(for: URLRequest(url: url))
            defer { try? FileManager.default.removeItem(at: temporary) }
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  let final = response.url, SurfaceMaterialFiles67.allowed(final, api: metadata),
                  let bytes = (try FileManager.default.attributesOfItem(atPath: temporary.path)[.size]) as? NSNumber,
                  bytes.intValue <= Self.maximumFileBytes else { throw SurfaceMaterialError67.unavailable }
            let data = try Data(contentsOf: temporary)
            guard valid(data, checksum: checksum) else { throw SurfaceMaterialError67.invalidFile }
            try Task.checkCancellation()
            try data.write(to: destination, options: .atomic)
            prune()
            return data
        } catch {
            if error is CancellationError { throw error }
            if metadata, let cached, valid(cached, checksum: checksum) { return cached }
            throw error
        }
    }

    private func valid(_ data: Data, checksum: String?) -> Bool {
        guard !data.isEmpty, data.count <= Self.maximumFileBytes else { return false }
        guard let checksum else { return true }
        return Insecure.MD5.hash(data: data).map { String(format: "%02x", $0) }.joined() == checksum.lowercased()
    }

    private func prune() {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
        let entries = ((try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys))) ?? [])
            .compactMap { url -> (URL, Int, Date)? in
                guard let values = try? url.resourceValues(forKeys: keys) else { return nil }
                return (url, values.fileSize ?? 0, values.contentModificationDate ?? .distantPast)
            }.sorted { $0.2 < $1.2 }
        var total = entries.reduce(0) { $0 + $1.1 }
        for entry in entries where total > Self.maximumCacheBytes {
            if (try? FileManager.default.removeItem(at: entry.0)) != nil { total -= entry.1 }
        }
    }

    func image(_ file: SurfaceMaterialFiles67.File) async throws -> Data {
        let data = try await get(file.url, metadata: false, checksum: file.md5)
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) == 1,
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int, let height = info[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0, width <= 1024, height <= 1024 else { throw SurfaceMaterialError67.invalidFile }
        return data
    }
}

/// Ready image maps, shared by the visible surface only; no displacement/tessellation is used.
@MainActor struct SurfaceMaterialReady67 {
    enum Mapping { case wallXY, floorXZ, existingMetreUV }
    let asset: SurfaceMaterialAsset67
    let diffuse: UIImage
    let normal, roughness, metalness: UIImage?

    func makeMaterial(tileMetres: Double? = nil) -> SCNMaterial {
        let material = SCNMaterial()
        material.name = "Poly Haven · \(asset.name) · CC0"
        material.lightingModel = .physicallyBased
        material.isDoubleSided = true
        material.diffuse.contents = diffuse
        material.normal.contents = normal
        material.normal.intensity = 0.65
        material.roughness.contents = roughness.map { $0 as Any } ?? NSNumber(value: 0.8)
        material.metalness.contents = metalness.map { $0 as Any } ?? NSNumber(value: 0)
        let tile = Self.tileSize(asset.tileSizeMetres, override: tileMetres)
        for property in [material.diffuse, material.normal, material.roughness, material.metalness] {
            property.wrapS = .repeat; property.wrapT = .repeat
            property.minificationFilter = .linear; property.magnificationFilter = .linear; property.mipFilter = .linear
            property.contentsTransform = SCNMatrix4MakeScale(Float(1 / tile.x), Float(1 / tile.y), 1)
        }
        return material
    }

    static func tileSize(_ original: SIMD2<Double>, override: Double?) -> SIMD2<Double> {
        guard let override, override.isFinite else { return original }
        return SIMD2(repeating: min(10, max(0.05, override)))
    }

    /// Apply only to an explicitly chosen visible patch. Elements (and therefore openings) stay intact.
    /// Existing metre UV preserves arbitrary wall directions from the scan's own tangent basis.
    @discardableResult func apply(to node: SCNNode, mapping: Mapping = .existingMetreUV, tileMetres: Double? = nil) -> Bool {
        guard let geometry = node.geometry else { return false }
        var sources = geometry.sources
        if mapping != .existingMetreUV {
            guard let positions = geometry.sources(for: .vertex).first,
                  positions.usesFloatComponents, positions.bytesPerComponent == 4, positions.componentsPerVector >= 3,
                  positions.vectorCount > 0, positions.dataStride >= 12 else { return false }
            let matrix = node.simdWorldTransform
            let scaleX = simd_length(SIMD3(matrix.columns.0.x, matrix.columns.0.y, matrix.columns.0.z))
            let scaleY = simd_length(SIMD3(matrix.columns.1.x, matrix.columns.1.y, matrix.columns.1.z))
            let scaleZ = simd_length(SIMD3(matrix.columns.2.x, matrix.columns.2.y, matrix.columns.2.z))
            var uv: [CGPoint] = []
            for i in 0..<positions.vectorCount {
                let offset = positions.dataOffset + i * positions.dataStride
                guard offset >= 0, offset + 12 <= positions.data.count else { return false }
                let point = positions.data.withUnsafeBytes { raw in
                    SIMD3(raw.loadUnaligned(fromByteOffset: offset, as: Float.self),
                          raw.loadUnaligned(fromByteOffset: offset + 4, as: Float.self),
                          raw.loadUnaligned(fromByteOffset: offset + 8, as: Float.self))
                }
                guard point.x.isFinite, point.y.isFinite, point.z.isFinite else { return false }
                uv.append(CGPoint(x: CGFloat(point.x * scaleX), y: CGFloat(mapping == .wallXY ? point.y * scaleY : point.z * scaleZ)))
            }
            sources = sources.filter { $0.semantic != .texcoord } + [SCNGeometrySource(textureCoordinates: uv)]
        } else if geometry.sources(for: .texcoord).isEmpty { return false }
        let copy = SCNGeometry(sources: sources, elements: geometry.elements)
        copy.materials = [makeMaterial(tileMetres: tileMetres)]
        node.geometry = copy
        return true
    }
}

@MainActor final class SurfaceMaterials67: ObservableObject {
    @Published var isPresented = false
    @Published var query = ""
    @Published var target: SurfaceMaterialTarget67 = .wall
    @Published private(set) var results: [SurfaceMaterialAsset67] = []
    @Published private(set) var selected: SurfaceMaterialAsset67?
    @Published private(set) var status = "Busque madeira, metal, pedra ou outro material."
    @Published private(set) var isBusy = false
    private(set) var ready: SurfaceMaterialReady67?
    var onApply: ((SurfaceMaterialReady67, SurfaceMaterialTarget67) -> Bool)?
    var onDeferred: ((SurfaceMaterialReady67, SurfaceMaterialTarget67) -> Void)?
    var onRemove: ((SurfaceMaterialTarget67) -> Void)?
    private let cache = SurfaceMaterialCache67()
    private var task: Task<Void, Never>?
    private var generation = UUID()
    private var catalog: [SurfaceMaterialAsset67] = []

    @discardableResult func handle(_ text: String) -> Bool {
        guard let command = SurfaceMaterialCommand67.parse(text) else { return false }
        switch command {
        case .close: close()
        case .show: isPresented = true
        case let .search(query, target): if let target { self.target = target }; search(query)
        case .apply(let number): apply(number: number)
        case .remove(let target): remove(target ?? self.target)
        }
        return true
    }

    func search(_ value: String? = nil) {
        query = String((value ?? query).prefix(100))
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        task?.cancel(); generation = UUID()
        let ticket = generation, term = query
        isPresented = true; isBusy = true; results = []; status = "Buscando materiais Poly Haven…"
        task = Task { [weak self] in
            guard let self else { return }
            do {
                if self.catalog.isEmpty {
                    let bytes = try await self.cache.get(URL(string: "https://api.polyhaven.com/assets?type=textures")!, metadata: true)
                    try Task.checkCancellation()
                    self.catalog = try SurfaceMaterialAsset67.decodeCatalog(bytes)
                }
                guard self.generation == ticket else { return }
                self.results = SurfaceMaterialAsset67.search(self.catalog, query: term)
                self.isBusy = false
                self.status = self.results.isEmpty ? "Nenhum resultado. Tente madeira, pedra, metal ou o nome em inglês." : "Escolha 1 a \(self.results.count) e aplique na \(self.target.title.lowercased())."
            } catch {
                guard self.generation == ticket else { return }
                self.isBusy = false
                self.status = error is CancellationError ? "Busca cancelada." : "Biblioteca indisponível. Verifique a conexão e tente novamente."
            }
        }
    }

    func apply(number: Int) {
        guard results.indices.contains(number - 1) else { isPresented = true; status = "Busque um material e escolha um número da lista."; return }
        let asset = results[number - 1], chosenTarget = target
        selected = asset; task?.cancel(); generation = UUID()
        let ticket = generation
        isBusy = true; status = "Baixando \(asset.name) em até 1K…"
        task = Task { [weak self] in
            guard let self else { return }
            do {
                let bytes = try await self.cache.get(URL(string: "https://api.polyhaven.com/files/\(asset.id)")!, metadata: true)
                let files = try SurfaceMaterialFiles67.decode(bytes)
                let color = try await self.cache.image(files.diffuse)
                // Sequential requests bound memory and network pressure on mobile connections.
                var normal: UIImage?, roughness: UIImage?, metalness: UIImage?
                if let file = files.normal { normal = UIImage(data: try await self.cache.image(file)) }
                if let file = files.roughness { roughness = UIImage(data: try await self.cache.image(file)) }
                if let file = files.metalness { metalness = UIImage(data: try await self.cache.image(file)) }
                try Task.checkCancellation()
                guard self.generation == ticket, let diffuse = UIImage(data: color) else { return }
                let ready = SurfaceMaterialReady67(asset: asset, diffuse: diffuse, normal: normal, roughness: roughness, metalness: metalness)
                self.ready = ready; self.isBusy = false
                if self.onApply?(ready, chosenTarget) == true {
                    self.status = "\(asset.name) aplicado. Poly Haven · CC0."
                } else {
                    self.status = "Material pronto. Aponte o indicador por dois segundos para um trecho de \(chosenTarget.title.lowercased()) reconhecido."
                    self.onDeferred?(ready, chosenTarget)
                }
            } catch {
                guard self.generation == ticket else { return }
                self.isBusy = false; self.status = error is CancellationError ? "Aplicação cancelada." : "Não foi possível baixar o material. Tente novamente com conexão."
            }
        }
    }

    func remove(_ target: SurfaceMaterialTarget67? = nil) {
        task?.cancel(); generation = UUID(); isBusy = false
        onRemove?(target ?? self.target)
        ready = nil; selected = nil
        status = "Material removido do \((target ?? self.target).title.lowercased())."
    }

    func close() { isPresented = false }

    /// Leaving AR cancels work and deferred readiness; downloaded public files stay in the cache.
    func suspend() {
        task?.cancel(); task = nil; generation = UUID(); isBusy = false
        ready = nil; selected = nil
        status = "Aplicação pausada. Escolha um material para continuar."
    }

    /// The scene owner calls this after a deferred point/dwell placement really completes.
    func confirmApplication(_ succeeded: Bool) {
        status = succeeded ? "\(ready?.asset.name ?? "Material") aplicado. Poly Haven · CC0." : "Superfície ainda não confirmada. Aponte para outro trecho ou calibre o ambiente."
    }
}
