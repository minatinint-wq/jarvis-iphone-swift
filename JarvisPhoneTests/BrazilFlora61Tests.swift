import CoreGraphics
import ImageIO
import XCTest
@testable import JarvisPhone

final class BrazilFlora61Tests: XCTestCase {
    func testSuppliedCatalogResolvesOfficialNamesAndModelCoverage() throws {
        let catalog = BrazilFlora61.shared
        let paineira = try XCTUnwrap(catalog.record(for: "Ceiba speciosa"))
        XCTAssertEqual(paineira.portugueseName, "paineira")
        XCTAssertEqual(paineira.floraID, "9037")
        XCTAssertEqual(catalog.record(for: "Caesalpinia echinata")?.scientificName, "Paubrasilia echinata")
        XCTAssertTrue(catalog.coveredByStreetFlora("Helianthus annuus"))
        XCTAssertFalse(catalog.coveredByStreetFlora("Psidium guajava"))
        XCTAssertNil(catalog.record(for: "Ceiba sp."))
    }

    func testIndependentRankingsCanAbstainOrKeepOnlyTheGenus() {
        let first = PlantVisualMatch(taxon: "Chaenomeles speciosa", score: 0.38, genusOnly: false)
        let guava: [(String, Float)] = [("Psidium guajava", 0.99), ("Juglans regia", 0.006)]
        XCTAssertEqual(BrazilPlantRecognizer61.resolve(first, garden: guava)?.name, "Goiabeira")
        let confidentRival = PlantVisualMatch(taxon: "Chaenomeles speciosa", score: 0.78, genusOnly: false)
        XCTAssertNil(BrazilPlantRecognizer61.resolve(confidentRival, garden: guava))
        let congener = PlantVisualMatch(taxon: "Psidium cattleianum", score: 0.57, genusOnly: false)
        let result = BrazilPlantRecognizer61.resolve(congener, garden: guava)
        XCTAssertEqual(result?.taxon, "Psidium")
        XCTAssertEqual(result?.genusOnly, true)
        XCTAssertEqual(BrazilPlantRecognizer61.resolve(first, garden: [("Pyrus pyrifolia", 0.43), ("Persea americana", 0.16)]), first)
        XCTAssertNil(BrazilPlantRecognizer61.resolve(nil, garden: [("Unknown taxon", 0.96), ("Psidium guajava", 0.03)]))
    }

    func testBundledCoreMLRecognizesBrazilianTreeFixturesAndAbstainsOnAmbiguousFruit() throws {
        let folder = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "Plants", withExtension: nil))
        let recognizer = BrazilPlantRecognizer61()
        let cases: [(String, String?)] = [("guava-fruit", "Psidium guajava"), ("paineira-sp", "Ceiba speciosa"),
                                         ("guava-ambiguous", nil), ("bud2", "Helianthus annuus")]
        for (file, scientificName) in cases {
            let url = folder.appendingPathComponent(file + ".jpg")
            let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
            let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
            XCTAssertEqual(recognizer.refine(nil, image: image)?.taxon, scientificName, file)
        }
    }
}

