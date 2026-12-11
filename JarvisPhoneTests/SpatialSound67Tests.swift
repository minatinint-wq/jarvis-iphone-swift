import AVFoundation
import Foundation
import XCTest
@testable import JarvisPhone

private actor MockSoundTransport67: SpatialSoundTransport67 {
    let data: Data
    private(set) var requests: [URLRequest] = []
    init(_ data: Data = Data()) { self.data = data }
    func fetch(_ request: URLRequest, maxBytes: Int) async throws -> Data { requests.append(request); return data }
}

final class SpatialSound67Tests: XCTestCase {
    func testVoiceNormalizationAndPreciseRouting() {
        XCTAssertEqual(SpatialSoundCommand67.parse("Jarvis, som espacial, por favor"), .enable)
        XCTAssertEqual(SpatialSoundCommand67.parse("Silenciar sons do ambiente"), .mute)
        XCTAssertEqual(SpatialSoundCommand67.parse("buscar som de CHUVA"), .search("chuva"))
        XCTAssertEqual(SpatialSoundCommand67.parse("tocar som três"), .play(3))
        XCTAssertEqual(SpatialSoundCommand67.parse("tocar som 1"), .play(1))
        XCTAssertEqual(SpatialSoundCommand67.parse("parar som"), .stop)
        XCTAssertEqual(SpatialSoundCommand67.parse("repetir som"), .repeatSound)
        XCTAssertNil(SpatialSoundCommand67.parse("tocar som 0"))
        XCTAssertNil(SpatialSoundCommand67.parse("tocar som 7"))
        XCTAssertNil(SpatialSoundCommand67.parse("buscar som de"))
        XCTAssertNil(SpatialSoundCommand67.parse("tocar som 1 e apagar tudo"))
        XCTAssertNil(SpatialSoundCommand67.parse("parar musica"))
        XCTAssertNil(SpatialSoundCommand67.parse("silenciar criaturas"))
    }

    func testPreviewAllowlistRejectsCredentialsRedirectTargetsAndArbitraryResources() {
        XCTAssertTrue(SpatialSoundPolicy67.preview(URL(string: "https://cdn.freesound.org/previews/12/123_456-lq.mp3")!))
        XCTAssertTrue(SpatialSoundPolicy67.preview(URL(string: "https://freesound.org/data/previews/12/123_456-lq.mp3")!))
        for value in ["http://cdn.freesound.org/previews/1/1.mp3", "https://cdn.freesound.org.evil.test/previews/1/1.mp3",
                      "https://freesound.org@evil.test/previews/1/1.mp3", "https://user:secret@cdn.freesound.org/previews/1/1.mp3",
                      "https://cdn.freesound.org:444/previews/1/1.mp3", "https://cdn.freesound.org/anything/1.mp3",
                      "https://cdn.freesound.org/previews/1/1.mp3?redirect=https://evil.test", "file:///tmp/a.mp3",
                      "https://127.0.0.1/previews/1/1.mp3", "https://cdn.freesound.org/previews/1/1.mp3#x"] {
            XCTAssertFalse(SpatialSoundPolicy67.preview(URL(string: value)!), value)
        }
        XCTAssertFalse(SpatialSoundPolicy67.api(URL(string: "https://freesound.org/apiv2/sounds/1/download/")!))
        XCTAssertTrue(SpatialSoundPolicy67.cc0("http://creativecommons.org/publicdomain/zero/1.0/"))
        XCTAssertFalse(SpatialSoundPolicy67.cc0("https://creativecommons.org/licenses/by-nc/4.0/"))
        XCTAssertFalse(SpatialSoundPolicy67.cc0("https://creativecommons.org.evil.test/publicdomain/zero/1.0/"))
    }

    func testLRURetainsNewestWithinBothBudgetsAndRejectsInvalidSizes() {
        typealias Entry = SpatialSoundPolicy67.Entry
        let t = Date(timeIntervalSince1970: 100)
        let entries = [Entry(id: "old", bytes: 4, lastUsed: t), Entry(id: "new", bytes: 4, lastUsed: t.addingTimeInterval(1)),
                       Entry(id: "huge", bytes: 100, lastUsed: t.addingTimeInterval(10)), Entry(id: "negative", bytes: -10, lastUsed: t),
                       Entry(id: "tiny", bytes: 1, lastUsed: t.addingTimeInterval(2))]
        XCTAssertEqual(SpatialSoundPolicy67.retained(entries, maxBytes: 6, maxItems: 8).map(\.id), ["tiny", "new"])
        XCTAssertEqual(SpatialSoundPolicy67.retained(entries, maxBytes: 20, maxItems: 1).map(\.id), ["tiny"])
        XCTAssertTrue(SpatialSoundPolicy67.retained(entries, maxBytes: 0, maxItems: 0).isEmpty)
    }

    private func response(license: String = "http://creativecommons.org/publicdomain/zero/1.0/", preview: String = "https://cdn.freesound.org/previews/12/123_456-lq.mp3", duration: Double = 3) throws -> Data {
        try JSONSerialization.data(withJSONObject: ["results": [["id": 123, "name": "Rain", "username": "recordist", "license": license,
            "url": "https://freesound.org/people/recordist/sounds/123/", "previews": ["preview-lq-mp3": preview], "duration": duration]]])
    }

    func testSearchUsesRealHTTPSAPIWithHeaderAndCC0BoundedFilter() async throws {
        let transport = MockSoundTransport67(try response())
        let library = SpatialSoundLibrary67(transport: transport, keyProvider: { "fixture" })
        let result = try await library.search("chuva")
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].author, "recordist")
        XCTAssertEqual(result[0].license, "CC0 1.0")
        let requests = await transport.requests
        let request = try XCTUnwrap(requests.first)
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Token fixture")
        XCTAssertEqual(request.url?.scheme, "https")
        XCTAssertEqual(request.url?.path, "/apiv2/search/")
        let items = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertFalse(items.contains { $0.name == "token" })
        XCTAssertEqual(items.first { $0.name == "query" }?.value, "rain")
        XCTAssertEqual(items.first { $0.name == "page_size" }?.value, "6")
        XCTAssertTrue(items.first { $0.name == "filter" }?.value?.contains("Creative Commons 0") == true)
        XCTAssertTrue(items.first { $0.name == "filter" }?.value?.contains("duration:[0.1 TO 30]") == true)
    }

    func testMissingCredentialNeverInventsResultsOrSendsRequest() async throws {
        let transport = MockSoundTransport67(try response())
        let library = SpatialSoundLibrary67(transport: transport, keyProvider: { nil })
        do { _ = try await library.search("rain"); XCTFail("Missing key must be explicit") }
        catch SpatialSoundError67.missingKey { }
        let requests = await transport.requests
        XCTAssertTrue(requests.isEmpty)
    }

    func testResultsRejectUnsafePreviewNonCC0AndOverlongAudio() throws {
        XCTAssertEqual(try SpatialSoundLibrary67.decodeResults(response()).count, 1)
        XCTAssertTrue(try SpatialSoundLibrary67.decodeResults(response(license: "https://creativecommons.org/licenses/by/4.0/")).isEmpty)
        XCTAssertTrue(try SpatialSoundLibrary67.decodeResults(response(preview: "https://evil.test/a.mp3")).isEmpty)
        XCTAssertTrue(try SpatialSoundLibrary67.decodeResults(response(duration: 31)).isEmpty)
    }

    func testLocalEffectsAreMonoReusableAndPersistAttributionWithoutNetwork() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("sound67-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let transport = MockSoundTransport67()
        let library = SpatialSoundLibrary67(transport: transport, keyProvider: { nil }, directory: root)
        let choice = SpatialSoundChoice67.local[0]
        let url = try await library.file(for: choice)
        let audio = try AVAudioFile(forReading: url)
        XCTAssertEqual(audio.processingFormat.channelCount, 1)
        XCTAssertEqual(audio.processingFormat.sampleRate, 24000)
        XCTAssertEqual(audio.length, 72000)
        let again = try await library.file(for: choice)
        XCTAssertEqual(url, again)
        let metadata = try Data(contentsOf: root.appendingPathComponent(choice.id + ".json"))
        XCTAssertTrue(String(decoding: metadata, as: UTF8.self).contains("license"))
        XCTAssertTrue(String(decoding: metadata, as: UTF8.self).contains("author"))
        let requests = await transport.requests
        XCTAssertTrue(requests.isEmpty)
    }

    func testDownloadByteBudgetStillAppliesToMockAndUnsafeChoicesNeverFetch() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("sound67-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let transport = MockSoundTransport67(Data(repeating: 0, count: SpatialSoundPolicy67.maxPreviewBytes + 1))
        let library = SpatialSoundLibrary67(transport: transport, keyProvider: { nil }, directory: root)
        let choice = try XCTUnwrap(SpatialSoundLibrary67.decodeResults(response()).first)
        do { _ = try await library.file(for: choice); XCTFail("Oversized response must fail before decoding") }
        catch SpatialSoundError67.tooLarge { }
        let unsafe = SpatialSoundChoice67(id: "../../escape", title: "unsafe", author: "", license: "CC0 1.0", sourceURL: choice.sourceURL, previewURL: choice.previewURL)
        do { _ = try await library.file(for: unsafe); XCTFail("Unsafe cache path must fail") }
        catch SpatialSoundError67.unsafeSource { }
        let requests = await transport.requests
        XCTAssertEqual(requests.count, 1)
    }
}
