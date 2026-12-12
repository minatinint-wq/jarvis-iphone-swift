import XCTest
@testable import JarvisPhone

final class LocalCommands68Tests:XCTestCase {
    func testPoliteAliasesAndNumericWords() {
        var router=LocalCommands68()
        XCTAssertEqual(router.canonical("Jarvis, por favor liga o flash",at:1),"ligue a lanterna")
        XCTAssertEqual(router.canonical("coloca o brilho em trinta e cinco por cento",at:2),"brilho em 35 por cento")
        XCTAssertEqual(router.canonical("diminui mais um pouco",at:3),"diminua o brilho")
        XCTAssertEqual(router.canonical("coloca o volume em oitenta",at:4),"volume em 80 por cento")
        XCTAssertEqual(router.canonical("aumenta um pouco",at:5),"aumente o volume")
        XCTAssertNil(router.canonical("diminui um pouco",at:80))
    }
    func testNoGuessForAmbiguousNegatedOrCompoundActions() {
        var router=LocalCommands68()
        for text in ["aumenta um pouco","não liga o flash","liga o flash e apaga a luz","liga o flash depois desliga","coloca o brilho em cento e dez","manda mensagem para minha mãe"] {
            XCTAssertNil(router.canonical(text,at:1),text)
        }
    }
    func testReferenceAndMemoryCommandsHaveClosedVocabulary() {
        XCTAssertEqual(LocalWorkspace68.parse("salvar referencia do quarto"),.remember)
        XCTAssertEqual(LocalWorkspace68.parse("recuperar referencia do quarto"),.recover)
        XCTAssertEqual(LocalWorkspace68.parse("memoria de objetos"),.memory)
        XCTAssertEqual(LocalWorkspace68.parse("priorizar minha voz"),.voice)
        XCTAssertNil(LocalWorkspace68.parse("apagar todos os mapas"))
    }
    func testVoiceProcessingWinsOverAmbientCaptureAndPlayback() {
        var policy=MicrophonePolicy68()
        XCTAssertFalse(policy.bypass(at:1,speaking:false))
        policy.ambient(at:10)
        XCTAssertTrue(policy.bypass(at:11,speaking:false))
        XCTAssertFalse(policy.bypass(at:11,speaking:true))
        XCTAssertFalse(policy.bypass(at:23,speaking:false))
        policy.voice();XCTAssertFalse(policy.bypass(at:11,speaking:false))
    }
}
