import CoreLocation
import XCTest
@testable import JarvisPhone

@MainActor final class FieldGuide61Tests: XCTestCase {
    func testVoiceCommandsShareTheLifeHUD() {
        let cases = ["Jarvis, que som foi esse?":"reconhecer som", "Jarvis, que ave está cantando?":"reconhecer som",
                     "Jarvis, quanto custa?":"comparar precos", "Compara os preços":"comparar precos",
                     "Qual é o produto?":"consultar produto", "Que aves tem por aqui?":"aves na regiao",
                     "Pontos de interesse":"lugares na regiao", "Jarvis, que árvore é essa?":"identificar planta"]
        for (question, command) in cases { XCTAssertEqual(RemoteAssistant.realLifeLocalAction(question), command, question) }
    }

    func testExactGTINRequiredBeforeStartingPriceLookup() {
        let engine = RealLifeEngine()
        XCTAssertEqual(engine.handleAction("comparar precos"), "Mostre o código de barras da embalagem e repita o pedido.")
    }

    func testPausedScanDoesNotStartLookup() {
        let engine = RealLifeEngine()
        engine.setPaused(true)
        XCTAssertEqual(engine.handleAction("aves na regiao"), "Retome a detecção para consultar pelo HUD.")
        XCTAssertEqual(engine.handleAction("comparar precos"), "Retome a detecção para consultar pelo HUD.")
    }

    func testNearbyUsesRoundedPositionAndNamesOnly() throws {
        let site = NearbyFieldGuide61.Site(CLLocationCoordinate2D(latitude: -23.55052, longitude: -46.63331))
        let url = NearbyFieldGuide61.url(site, .landmarks)
        let query = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        XCTAssertEqual(query.first { $0.name == "gscoord" }?.value, "-23.55|-46.63")
        let data = Data(#"{"query":{"geosearch":[{"title":"Estação Sé","dist":67}]}}"#.utf8)
        XCTAssertEqual(try NearbyFieldGuide61.names(data, .landmarks), ["Estação Sé"])
    }

    func testNearbyBirdRecordsAreNotAcousticDetections() throws {
        let data = Data(#"{"results":[{"species":"Turdus rufiventris"},{},{"species":"Turdus rufiventris"}]}"#.utf8)
        let names = try NearbyFieldGuide61.names(data, .birds)
        XCTAssertEqual(names, ["Turdus rufiventris"])
        let site = NearbyFieldGuide61.Site(CLLocationCoordinate2D(latitude: -23.55, longitude: -46.63))
        let entry = NearbyFieldGuide61.Entry(site: site, topic: .birds, names: names, fetched: Date())
        let text = NearbyFieldGuide61.describe(entry, cached: true)
        XCTAssertTrue(text.contains("já observadas"))
        XCTAssertTrue(text.contains("consulta salva"))
    }
}
