import XCTest
@testable import JarvisPhone

final class Video69Tests:XCTestCase {
    private let id="7dcc1569-1111-4333-8999-abcdef012345"
    func testVideoPromptPrecedesARSceneAndRobotCommands() {
        for text in ["cria um vídeo do quarto cyberpunk","Jarvis, cria um vídeo de um robô","gere um vídeo da floresta","quanto falta do vídeo","status do vídeo"] {
            XCTAssertTrue(VideoIntent69.matches(text),text)
        }
        for text in ["cria um robô aqui","ativar quarto cyberpunk","abre o YouTube","não crie um vídeo"] {
            XCTAssertFalse(VideoIntent69.matches(text),text)
        }
    }
    func testARCanAcceptVideoWithoutTouchingOrChangingScene() {
        XCTAssertTrue(WakeSpeechGate.accepts(spatial:true,muted:false,addressed:false,
            knownCommand:VideoIntent69.matches("cria um vídeo de um robô"),echo:false))
        XCTAssertFalse(WakeSpeechGate.accepts(spatial:true,muted:true,addressed:false,
            knownCommand:VideoIntent69.matches("cria um vídeo de um robô"),echo:false))
    }
    func testNoFictionalETABeforeRealSteps() {
        let job=VideoJob69(["id":id,"stage":"loading_video","label":"Carregando"])
        XCTAssertNotNil(job);XCTAssertNil(job?.progress)
        XCTAssertTrue(job!.etaLabel.contains("aquecimento"))
    }
    func testMeasuredETARemainsExplicitlyAboutRendering() {
        let job=VideoJob69(["id":id,"stage":"rendering","label":"Renderizando","steps":50,"step":10,"eta_seconds":1200,"eta_measured":true])!
        XCTAssertEqual(job.progress,0.2);XCTAssertTrue(job.etaLabel.contains("20 min"))
        XCTAssertTrue(job.etaLabel.contains("finalização"))
    }
    func testRejectUntrustedJobsAndBoundMemory() {
        XCTAssertNil(VideoJob69(["id":"../../private","stage":"complete","label":"Pronto"]))
        XCTAssertNil(VideoJob69(["id":id,"stage":"unknown","label":"Pronto"]))
        let job=VideoJob69(["id":id,"stage":"complete","label":"Pronto","bytes":200*1024*1024,"sha256":"bogus"])!
        XCTAssertNil(job.bytes);XCTAssertNil(job.sha256)
    }
    func testOrderedChunksAndFinalChunk() {
        XCTAssertTrue(VideoTransfer69.valid(offset:0,total:200000,count:192000,expected:0))
        XCTAssertTrue(VideoTransfer69.valid(offset:192000,total:200000,count:8000,expected:192000))
        XCTAssertFalse(VideoTransfer69.valid(offset:192000,total:200000,count:8000,expected:0))
        XCTAssertFalse(VideoTransfer69.valid(offset:0,total:200000,count:200000,expected:0))
        XCTAssertFalse(VideoTransfer69.valid(offset:1,total:200000,count:192000,expected:1))
    }
}
