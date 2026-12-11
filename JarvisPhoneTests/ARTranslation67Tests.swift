import XCTest
@testable import JarvisPhone

final class ARTranslation67Tests:XCTestCase {
    func testCommandsAreExplicitAndIndependentOfTool() {
        XCTAssertEqual(ARTranslationCommand67.parse("Jarvis, tradução contínua"),.enable)
        XCTAssertEqual(ARTranslationCommand67.parse("traduz para inglês"),.language("en"))
        XCTAssertEqual(ARTranslationCommand67.parse("preparar tradução offline"),.prepare)
        XCTAssertEqual(ARTranslationCommand67.parse("desligar tradução"),.disable)
        XCTAssertNil(ARTranslationCommand67.parse("não ativar tradução contínua"))
        XCTAssertNil(ARTranslationCommand67.parse("como funciona tradução contínua"))
    }
    func testMovingOCRDoesNotTranslateTransientOrLowConfidenceText() {
        var evidence=TranslationEvidence67()
        func line(_ text:String,_ confidence:Float=0.9)->RealLifeText { .init(text:text,box:.init(x:0,y:0,width:0.5,height:0.1),confidence:confidence) }
        XCTAssertTrue(evidence.receive([line("EXIT")]).isEmpty)
        XCTAssertEqual(evidence.receive([line("EXIT"),line("noise",0.2)]),["EXIT"])
        XCTAssertTrue(evidence.receive([line("OTHER")]).isEmpty)
        XCTAssertEqual(evidence.receive([line("OTHER")]),["OTHER"])
        evidence.reset();XCTAssertTrue(evidence.receive([line("OTHER")]).isEmpty)
    }
    @MainActor func testStopTranslationExitsLegacyFocusButKeepsWorkspace() {
        let engine=RealLifeEngine();engine.setMode(.translate)
        XCTAssertTrue(engine.translationActive67)
        _=engine.handleAction("parar traducao")
        XCTAssertFalse(engine.translationActive67)
        XCTAssertEqual(engine.mode,.vision)
        engine.stop()
    }
}
