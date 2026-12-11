import XCTest
@testable import JarvisPhone

@MainActor final class AdvancedLife67Tests:XCTestCase {
    func testNewToolsRouteLocallyThroughSameARWorkspace() {
        for command in ["som espacial","buscar som de chuva","tocar som 1","onde tem agua","qualidade do ar","parede de metal","aplicar material 1","compatibilidade ar","traducao continua","preparar traducao offline"] {
            XCTAssertNotNil(RemoteAssistant.extraLifeAction63("Jarvis, "+command),command)
        }
    }
    func testQuestionsAndNegatedCommandsAreNotExecutedByLocalRouter() {
        for command in ["não buscar som de chuva","não aplicar material 1","como funciona o som espacial","ele disse parede de metal","não ativar tradução contínua"] {
            XCTAssertNil(RemoteAssistant.extraLifeAction63(command),command)
        }
    }
}
