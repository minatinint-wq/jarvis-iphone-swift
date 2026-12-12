import XCTest
import ARKit
@testable import JarvisPhone

final class MegaKit70Tests:XCTestCase {
    func testAllThirtyFiveEntriesHaveStableUniqueIDs() {
        let entries=MegaCommand70.entries
        XCTAssertEqual(entries.count,35);XCTAssertEqual(Set(entries.map(\.id)).count,35)
        XCTAssertEqual(entries.compactMap(\.power).count,14);XCTAssertEqual(entries.compactMap(\.integration).count,21)
        XCTAssertEqual(entries.map(\.number),Array(1...35))
        XCTAssertTrue(entries.allSatisfy{!$0.title.isEmpty})
    }
    func testAllPowerNamesRouteWithVoiceAndAccents() {
        for power in Power70.allCases {
            XCTAssertEqual(MegaCommand70.parse("Jarvis, ativar "+power.title),.power(power),power.rawValue)
            for alias in power.aliases {XCTAssertEqual(MegaCommand70.parse("poder "+alias),.power(power))}
        }
    }
    func testNumberedIntegrationsAndCatalogueActions() {
        for n in 1...21 {XCTAssertEqual(MegaCommand70.parse("integração \(n) teste"),.item(n+14,"teste"))}
        for n in 1...35 {XCTAssertEqual(MegaCommand70.parse("megakit item \(n)"),.item(n,""))}
        XCTAssertNil(MegaCommand70.parse("megakit item 36"));XCTAssertNil(MegaCommand70.parse("integração 22"))
        XCTAssertEqual(MegaCommand70.parse("confirmar ação do kit"),.confirm)
    }
    func testNegatedOrUnrelatedRequestsDoNotActivatePowers() {
        for value in ["não ativar repulsor","nunca abrir poderes","qual é esse carro","ligar a cafeteira","desligar sincronização","me fale sobre poderes","mostre uma série sobre fogo"] {XCTAssertNil(MegaCommand70.parse(value),value)}
    }
    func testOpaqueChoiceSurvivesExistingSpeechNormalization() {
        let id="ab012345678901234567890123456789"
        XCTAssertEqual(MegaCommand70.parse("megakit escolher "+id),.choose(id))
        XCTAssertNil(MegaCommand70.parse("megakit escolher https://example.com"))
    }
    func testClosedPinchAtActivationCannotShoot() {
        var g=PowerGesture70()
        XCTAssertFalse(g.update(ratio:0.1,time:1,blocked:false));XCTAssertFalse(g.update(ratio:0.7,time:1.3,blocked:false))
    }
    func testDeliberateChargeAndReleaseFiresOnce() {
        var g=PowerGesture70()
        XCTAssertFalse(g.update(ratio:0.7,time:1,blocked:false))
        XCTAssertFalse(g.update(ratio:0.1,time:1.1,blocked:false))
        XCTAssertFalse(g.update(ratio:0.1,time:1.3,blocked:false))
        XCTAssertTrue(g.update(ratio:0.7,time:1.4,blocked:false))
        XCTAssertFalse(g.update(ratio:0.7,time:1.5,blocked:false))
    }
    func testHandLossAndInterfaceEntryCancelWithoutReleaseFire() {
        for blocked in [true,false] {
            var g=PowerGesture70();_=g.update(ratio:0.7,time:1,blocked:false);_=g.update(ratio:0.1,time:1.1,blocked:false)
            XCTAssertFalse(g.update(ratio:blocked ? 0.1:nil,time:1.2,blocked:blocked))
            XCTAssertFalse(g.update(ratio:0.7,time:1.3,blocked:false))
        }
    }
    func testStaleOrNonfiniteHandCannotShoot() {
        var g=PowerGesture70();_=g.update(ratio:0.7,time:1,blocked:false);_=g.update(ratio:0.1,time:1.1,blocked:false)
        XCTAssertFalse(g.update(ratio:0.7,time:2,blocked:false))
        XCTAssertFalse(g.update(ratio:.nan,time:2.1,blocked:false));XCTAssertFalse(g.update(ratio:0.1,time:.infinity,blocked:false))
    }
    func testLocalEndpointsCannotLeakTokensToPublicOrCredentialURLs() {
        for u in ["http://192.168.15.20","http://homeassistant.local:8123","https://10.0.0.2"] {XCTAssertNotNil(MegaNetwork70.localBase(u))}
        for u in ["https://example.com","http://192.168.999.1","http://user:password@192.168.1.2","file:///etc/hosts","http://192.168.1.2?token=secret"] {XCTAssertNil(MegaNetwork70.localBase(u))}
    }
    @MainActor func testKitDoesNotFireWhilePointingAtAnExistingInterface() {
        let view=ARSCNView(frame:CGRect(x:0,y:0,width:390,height:844));view.scene=SCNScene()
        let power=PowerScene70(view:view);power.select(.repulsor)
        let count=view.scene.rootNode.childNodes.count
        let sample=SpatialHandSample(point:CGPoint(x:100,y:100),ratio:0.1,menuPose:false,pointing:false,time:1)
        XCTAssertFalse(power.hand(sample,blocked:true,stable:true));XCTAssertEqual(view.scene.rootNode.childNodes.count,count)
        power.clear()
    }
    @MainActor func testMissingMolecularCoordinatesFailExplicitly() {
        XCTAssertThrowsError(try MegaGeometry70.molecule([:]))
        XCTAssertThrowsError(try MegaGeometry70.molecule(["atoms":["aid":[1],"element":[6]],"coords":[]]))
    }
    @MainActor func testTerrainIsAn81VertexGridWithoutInventedBuildings() {
        let node=MegaGeometry70.terrain(Array(repeating:10,count:81),latitude:-23.5)
        XCTAssertEqual(node.geometry?.sources(for:.vertex).first?.vectorCount,81)
        XCTAssertEqual(node.geometry?.elements.first?.primitiveCount,128)
        XCTAssertTrue(node.childNodes.isEmpty)
    }
    @MainActor func testPhysicalActionNeedsExplicitConfirmation() {
        let kit=MegaKitService70();var called=false
        kit.confirm("Ligar luz"){called=true}
        XCTAssertFalse(called)
        _=kit.handle("cancelar ação do kit");XCTAssertFalse(called)
        _=kit.handle("confirmar ação do kit");XCTAssertFalse(called)
        kit.confirm("Ligar luz"){called=true};_=kit.handle("confirmar ação do kit");XCTAssertTrue(called)
    }
}
