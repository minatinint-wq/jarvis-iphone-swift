import XCTest
@testable import JarvisPhone

final class WorkbenchTests: XCTestCase {
    func testDimensionsAndRoomRotation() {
        XCTAssertEqual(WorkbenchAction.parse("simular móvel 80 por 30 por 180 cm"), .furniture(80,30,180))
        XCTAssertNil(WorkbenchAction.parse("simular móvel 80 por menos 30 por 180 cm"))
        XCTAssertNil(WorkbenchAction.parse("simular móvel 0 por 20 por 40 cm"))
        XCTAssertNil(WorkbenchAction.parse("não liga a cafeteira"))
        XCTAssertNil(WorkbenchAction.parse("ligue a luz"))
        XCTAssertEqual(WorkbenchAction.parse("onde liga esse fio"), .pinHelp)
    }
    func testScoutCanUseExplicitTable() {
        guard case .createHere(let recipe)? = LiveCreation.command("Cria um robô na mesa e procura uma garrafa azul") else {return XCTFail("Missing scout")}
        XCTAssertTrue(recipe.onTable)
        XCTAssertNotNil(recipe.searchSubject)
    }
    func testSilkscreenMustBeUniqueAndConfident() {
        let a = RealLifeText(text:"3V3", box:CGRect(x:0.2,y:0.3,width:0.05,height:0.03), confidence:0.95)
        XCTAssertEqual(Workbench63.pinLabel("3V3", lines:[a]),a.box)
        XCTAssertNil(Workbench63.pinLabel("3V3", lines:[a,a]))
        XCTAssertNil(Workbench63.pinLabel("GND", lines:[a]))
    }
}
