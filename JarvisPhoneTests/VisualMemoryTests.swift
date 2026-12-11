import XCTest
@testable import JarvisPhone

@MainActor final class VisualMemoryTests: XCTestCase {
    func testSpokenCommandsStayWithinCameraFeatures() {
        XCTAssertEqual(VisualMemoryCommand.parse("Jarvis, cadê minha mochila preta?"), .search("mochila preta"))
        XCTAssertEqual(VisualMemoryCommand.parse("Jarvis, lembra onde deixei isso"), .remember(nil))
        XCTAssertEqual(VisualMemoryCommand.parse("Onde deixei o controle remoto?"), .recall("controle remoto"))
        XCTAssertEqual(VisualMemoryCommand.parse("Jarvis, me mostra o que mudou"), .compareBench)
        XCTAssertEqual(VisualMemoryCommand.parse("Jarvis, repete o que eu vi"), .replay)
        XCTAssertNil(VisualMemoryCommand.parse("Não procura minha mochila"))
        XCTAssertNil(VisualMemoryCommand.parse("Procura uma música no Spotify"))
        XCTAssertNil(VisualMemoryCommand.parse("Procura o que está acontecendo em São Paulo"))
    }

    func testSearchMatchesColorAsWellAsLocalizedObjectName() {
        let box = CGRect(x: 0.05, y: 0.15, width: 0.25, height: 0.4)
        let black = RealLifeDetection(label: "backpack", box: box, confidence: 0.87, color: "preto")
        let blue = RealLifeDetection(label: "backpack", box: box, confidence: 0.94, color: "azul")
        let query = VisualObjectQuery("mochila preta")
        XCTAssertTrue(query.accepts(black))
        XCTAssertFalse(query.accepts(blue))
        XCTAssertFalse(query.accepts(RealLifeDetection(label: "backpack", box: box, confidence: 0.9)))
        XCTAssertTrue(VisualObjectQuery("controle").accepts(RealLifeDetection(label: "remote", box: box, confidence: 0.8)))
    }

    func testReplayExpiresByAgeAndCountAndClearsOnClockReset() {
        var ring = VisualFrameRing()
        for i in 0...150 { ring.append(Data([UInt8(i)]), time: Double(i) / 5) }
        XCTAssertEqual(ring.frames.last?.time, 30)
        XCTAssertEqual(ring.frames.first?.time, 15)
        XCTAssertLessThanOrEqual(ring.frames.count, VisualFrameRing.capacity)
        XCTAssertTrue(ring.live(at: 46).isEmpty)
        ring.append(Data([2]), time: 1)
        XCTAssertEqual(ring.frames.count, 1)
    }

    func testRobotCanCarryASeparateColorAndPhysicalHeightToSearch() throws {
        guard case .createHere(let recipe)? = LiveCreation.command("Jarvis, cria um robô verde de 60 cm aqui e procura minha garrafa azul") else { return XCTFail("Expected scout") }
        XCTAssertEqual(recipe.cm, 60)
        XCTAssertEqual(recipe.tint, .verde)
        XCTAssertEqual(recipe.searchSubject, "garrafa azul")
        XCTAssertNotNil(recipe.node(variant: 0).childNode(withName: "liveRobotRightShoulder", recursively: true))
        XCTAssertNil(LiveCreation.command("Cria uma árvore e procura minha garrafa azul"))
        XCTAssertNil(LiveCreation.command("Cria um robô e procura uma música no Spotify"))
    }

    func testSearchAnnouncesOneDetectionThenRemovesLostOutline() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = VisualMemoryStore(directory: dir)
        let box = CGRect(x: 0.05, y: 0.2, width: 0.20, height: 0.3)
        let bottle = RealLifeDetection(label: "bottle", box: box, confidence: 0.8, color: "azul")
        let other = RealLifeDetection(label: "bottle", box: box, confidence: 0.95, color: "verde")
        var alerts: [String] = []
        store.onAnnouncement = { alerts.append($0) }
        _ = store.perform(.search("garrafa azul"))
        store.observe([other, bottle], time: 1)
        store.observe([bottle], time: 1.5)
        XCTAssertEqual(store.target, box)
        XCTAssertEqual(alerts.count, 1)
        XCTAssertTrue(alerts.first?.contains("à esquerda") == true)
        store.observe([other], time: 2)
        XCTAssertNil(store.target)
        store.suspend()
        XCTAssertTrue(store.caption.isEmpty)
    }

    func testCaptureIsOptInAndSuspendClearsReplay() {
        let store = VisualMemoryStore()
        _ = store.perform(.replay)
        XCTAssertFalse(store.recording)
        _ = store.perform(.enable)
        XCTAssertTrue(store.recording)
        store.suspend()
        XCTAssertFalse(store.recording)
        XCTAssertNil(store.preview)
    }
}
