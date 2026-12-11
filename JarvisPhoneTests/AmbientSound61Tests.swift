import AVFoundation
import XCTest
@testable import JarvisPhone

final class AmbientSound61Tests: XCTestCase {
    func testBrazilianFieldRecordingWithShippedModel() throws {
        // Eurico Zimbres, "Pitangus sulphuratus call", Petrópolis (2007).
        // First 3 s, resampled to mono 32 kHz, redistributed under CC BY-SA 2.5.
        // https://commons.wikimedia.org/wiki/File:Pitangus_sulphuratus_call.ogg
        // https://creativecommons.org/licenses/by-sa/2.5/
        let fixture = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "BemTeVi61", withExtension: "wav"))
        let file = try AVAudioFile(forReading: fixture)
        let pcm = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 96_000))
        try file.read(into: pcm)
        let model = try BirdClassifier61(bundle: .main)
        let result = try XCTUnwrap(model.candidate(pcm))
        XCTAssertEqual(result.scientific, "Pitangus sulphuratus")
        XCTAssertEqual(result.title, "bem-te-vi")
        var vote = BirdVote61()
        XCTAssertNotNil(vote.consider(result, at: Date()))
    }

    func testResamplesThreeSecondsAtCommonRouteRates() throws {
        for rate in [16_000, 32_000, 44_100, 48_000] {
            let samples = (0..<(rate * 3)).map { Float(sin(Double($0) * 2 * .pi * 440 / Double(rate))) }
            let result = try XCTUnwrap(AmbientAnalyzer61.resample(samples, from: Double(rate)))
            XCTAssertEqual(result.format.sampleRate, 32_000)
            XCTAssertEqual(result.frameLength, 96_000)
            let data = try XCTUnwrap(result.floatChannelData?[0])
            let risingEdges = (32_000..<64_000).filter { data[$0 - 1] <= 0 && data[$0] > 0 }
            XCTAssertTrue((439...441).contains(risingEdges.count))
        }
    }

    func testAmbiguousAndWeakPredictionsAbstainAndHistoryExpires() {
        var vote = BirdVote61()
        let date = Date()
        func candidate(_ score: Double, _ other: Double) -> BirdCandidate61 {
            BirdCandidate61(title: "bem-te-vi", scientific: "Pitangus sulphuratus", score: score, runnerUp: other)
        }
        XCTAssertNil(vote.consider(candidate(0.90, 0.85), at: date))
        XCTAssertNil(vote.consider(candidate(0.20, 0.01), at: date))
        XCTAssertNil(vote.consider(candidate(0.52, 0.10), at: date))
        XCTAssertNil(vote.consider(candidate(0.55, 0.10), at: date.addingTimeInterval(20)))
        let result = vote.consider(candidate(0.57, 0.09), at: date.addingTimeInterval(23))
        XCTAssertEqual(result?.title, "bem-te-vi")
        XCTAssertTrue(result?.isRecent(at: date.addingTimeInterval(30)) == true)
        XCTAssertFalse(result?.isRecent(at: date.addingTimeInterval(60)) == true)
    }
}
