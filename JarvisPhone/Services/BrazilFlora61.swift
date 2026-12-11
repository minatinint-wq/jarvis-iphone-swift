import Foundation
import CoreGraphics
import CoreML
import Vision

/// A crosswalk from the two visual classifiers to the official Flora e Funga do Brasil.
struct BrazilFlora61 {
    struct Entry: Equatable {
        let scientificName: String
        let portugueseName: String?
        let floraID: String
    }

    static let shared = BrazilFlora61(url: Bundle.main.url(forResource: "BrazilFlora61", withExtension: "tsv"))
    private let entries: [String: Entry]
    private let streetSpecies: Set<String>

    init(url: URL?) {
        var records = [String: Entry]()
        var street = Set<String>()
        if let url, let contents = try? String(contentsOf: url, encoding: .utf8) {
            for line in contents.split(whereSeparator: \.isNewline) where !line.hasPrefix("#") {
                let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
                guard fields.count == 5 else { continue }
                let name = String(fields[1])
                let entry = Entry(scientificName: name, portugueseName: fields[2].isEmpty ? nil : String(fields[2]),
                                  floraID: String(fields[3]))
                records[String(fields[0])] = entry
                records[name] = entry
                if fields[4].contains("S") { street.insert(name) }
            }
        }
        entries = records
        streetSpecies = street
    }

    func record(for label: String) -> Entry? { entries[label] }
    func coveredByStreetFlora(_ scientificName: String) -> Bool { streetSpecies.contains(scientificName) }
}

/// Worker confined to the serial camera inference queue. Both classifiers use the same camera crop.
final class BrazilPlantRecognizer61 {
    private lazy var model: VNCoreMLModel? = {
        guard let url = Bundle.main.url(forResource: "GardenFlora61", withExtension: "mlmodelc") else { return nil }
        let config = MLModelConfiguration()
        config.computeUnits = .cpuAndNeuralEngine
        guard let ml = try? MLModel(contentsOf: url, configuration: config) else { return nil }
        return try? VNCoreMLModel(for: ml)
    }()

    func refine(_ primary: PlantVisualMatch?, image: CGImage) -> PlantVisualMatch? {
        guard let model, let crop = Self.input(image) else { return primary }
        let request = VNCoreMLRequest(model: model)
        request.imageCropAndScaleOption = .scaleFill
        do {
            try VNImageRequestHandler(cgImage: crop).perform([request])
        } catch { return primary }
        let results = request.results as? [VNClassificationObservation] ?? []
        return Self.resolve(primary, garden: results.prefix(2).map { ($0.identifier, $0.confidence) })
    }

    static func resolve(_ primary: PlantVisualMatch?, garden: [(String, Float)],
                        catalog: BrazilFlora61 = .shared) -> PlantVisualMatch? {
        // Use the full softmax. Selecting only Brazilian labels would inflate confidence,
        // particularly when the image contains a species unknown to the second classifier.
        guard garden.count >= 2, let (label, score) = garden.first,
              score.isFinite, (0.80...1).contains(score), (0...score).contains(garden[1].1),
              score - garden[1].1 >= 0.25, let entry = catalog.record(for: label) else { return primary }
        let second = PlantVisualMatch(taxon: entry.scientificName, score: score, genusOnly: false)
        guard let primary else { return second }
        if primary.taxon == second.taxon { return second }
        let genus = String(second.taxon.prefix(while: { $0 != " " }))
        if primary.taxon == genus && primary.genusOnly { return second }
        if primary.taxon.hasPrefix(genus + " ") {
            return PlantVisualMatch(taxon: genus, score: min(primary.score, score), genusOnly: true)
        }
        // The first classifier can have a weak rival even when it has no output
        // class for the species shown. Prefer strong supplementary evidence in that case.
        // Competing confident identifications from different genera warrant another view.
        if !primary.genusOnly, primary.score < 0.5, score >= 0.95, !catalog.coveredByStreetFlora(second.taxon) {
            return second
        }
        return nil
    }

    static func input(_ image: CGImage) -> CGImage? {
        let side = min(image.width, image.height)
        guard side >= 64, var square = image.cropping(to: CGRect(x: (image.width - side) / 2,
              y: (image.height - side) / 2, width: side, height: side)) else { return nil }
        // Iris 9's original field of view: center square, area reduction to 448,
        // bilinear resize to 366, then extract the middle 320 pixels.
        if side > 448 {
            guard let reduced = resized(square, side: 448, quality: .high) else { return nil }
            square = reduced
        }
        return resized(square, side: 366, quality: .low)?.cropping(to: CGRect(x: 23, y: 23, width: 320, height: 320))
    }

    private static func resized(_ image: CGImage, side: Int, quality: CGInterpolationQuality) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                  space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.interpolationQuality = quality
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        return ctx.makeImage()
    }
}

