import CoreLocation
import XCTest
@testable import JarvisPhone

@MainActor final class FieldContext67Tests: XCTestCase {
    private let point = CLLocationCoordinate2D(latitude: -23.55, longitude: -46.63)
    private let now = Date(timeIntervalSince1970: 1_797_024_600)
    // Shape/units verified with Open-Meteo endpoints on 2026-12-11; synthetic coordinates/names for OSM.
    private let weather = Data(#"{"timezone":"GMT","utc_offset_seconds":0,"current_units":{"time":"unixtime","wind_speed_10m":"km/h"},"current":{"time":1797024600,"wind_speed_10m":4.4},"hourly_units":{"time":"unixtime","uv_index":""},"hourly":{"time":[1797022800,1797026400],"uv_index":[1.25,0.15]}}"#.utf8)
    private let air = Data(#"{"timezone":"GMT","current_units":{"time":"unixtime","us_aqi":"USAQI","pm2_5":"μg/m³"},"current":{"time":1797022800,"us_aqi":62,"pm2_5":23.5}}"#.utf8)
    private let osm = Data(#"{"elements":[{"type":"node","id":1,"lat":-23.5505,"lon":-46.63,"tags":{"amenity":"pharmacy","name":"Farmácia exemplo"}},{"type":"way","id":2,"center":{"lat":-23.552,"lon":-46.63},"tags":{"amenity":"pharmacy"}}]}"#.utf8)

    func testVoiceCommandsAreSpecificAndAccentInsensitive() {
        XCTAssertEqual(FieldCommand67.parse("Onde tem água?"), .nearby(.water))
        XCTAssertEqual(FieldCommand67.parse("Farmácia perto"), .nearby(.pharmacy))
        XCTAssertEqual(FieldCommand67.parse("Qualidade do ar"), .environment)
        XCTAssertEqual(FieldCommand67.parse("Ativar painel ambiental automático"), .autoEnvironment(true))
        XCTAssertEqual(FieldCommand67.parse("Fechar informações da rua"), .close)
        XCTAssertNil(FieldCommand67.parse("a farmacia perto de casa esta fechada"))
        XCTAssertNil(FieldCommand67.parse("recarregar projeto"))
    }
    func testRequestsUseAllowlistedCategorySmallRadiusAndRoundedLocation() throws {
        let p = FieldData67.rounded(.init(latitude: -23.550521, longitude: -46.633311))
        let request = FieldData67.nearbyRequest(p, category: .water, endpoint: URL(string: "https://example.invalid/api")!)
        XCTAssertEqual(request.httpMethod, "POST")
        let body = try XCTUnwrap(String(data: try XCTUnwrap(request.httpBody), encoding: .utf8))
        let query = try XCTUnwrap(URLComponents(string: "https://example.invalid/?" + body)?.queryItems?.first?.value)
        XCTAssertTrue(query.contains("drinking_water"))
        XCTAssertTrue(query.contains("around:1500,-23.551,-46.633"))
        XCTAssertTrue(query.contains("out center tags 80"))
        XCTAssertFalse(query.contains("-23.550521"))
        let airURL = FieldData67.environmentURL(p, air: true)
        XCTAssertTrue(airURL.absoluteString.contains("cams_global"))
    }
    func testPlacesHaveBoundedValidCoordinatesAndNearestOrder() throws {
        let values = try FieldData67.places(osm, origin: point, category: .pharmacy)
        XCTAssertEqual(values.map(\.id), ["node/1", "way/2"])
        let invalid = Data(#"{"elements":[{"type":"node","id":1,"lat":999,"lon":0,"tags":{"amenity":"pharmacy"}},{"type":"node","id":2,"lat":0,"lon":0,"tags":{"amenity":"pharmacy"}},{"type":"node","id":3,"lat":-23.55,"lon":-46.63,"tags":{"amenity":"cafe"}}]}"#.utf8)
        XCTAssertTrue(try FieldData67.places(invalid, origin: point, category: .pharmacy).isEmpty)
        let error = Data(#"{"remark":"runtime error: Query timed out","elements":[]}"#.utf8)
        XCTAssertThrowsError(try FieldData67.places(error, origin: point, category: .pharmacy))
    }
    func testRelativeDirectionsAcrossNorthAndSouth() {
        let zero = CLLocationCoordinate2D(latitude: 0, longitude: 0)
        let north = CLLocationCoordinate2D(latitude: 0.01, longitude: 0)
        XCTAssertEqual(FieldData67.relativeBearing(from: zero, to: north, heading: 350), 10, accuracy: 0.01)
        XCTAssertEqual(FieldData67.relativeBearing(from: zero, to: north, heading: 90), -90, accuracy: 0.01)
    }
    func testEnvironmentValidatesUnitsTimeAndNulls() throws {
        let w = try FieldData67.environment(weather, air: false, now: now)
        XCTAssertEqual(w.wind, 4.4)
        XCTAssertNotNil(w.uv)
        XCTAssertNil(w.aqi)
        let a = try FieldData67.environment(air, air: true, now: now)
        XCTAssertEqual(a.aqi, 62)
        XCTAssertEqual(a.pm25, 23.5)
        XCTAssertThrowsError(try FieldData67.environment(weather, air: false, now: now.addingTimeInterval(86_400)))
        let bad = Data(#"{"current_units":{"wind_speed_10m":"m/s"},"current":{"time":1797024600,"wind_speed_10m":12},"hourly_units":{"uv_index":""},"hourly":{"time":[1797024600],"uv_index":[null]}}"#.utf8)
        XCTAssertThrowsError(try FieldData67.environment(bad, air: false, now: now))
        let bounds = Data(#"{"current_units":{"us_aqi":"USAQI","pm2_5":"μg/m³"},"current":{"time":1797024600,"us_aqi":-1,"pm2_5":99999}}"#.utf8)
        XCTAssertThrowsError(try FieldData67.environment(bounds, air: true, now: now))
    }
    private func settle(_ service: FieldContext67) async {
        for _ in 0..<2000 {
            if !service.busy { return }
            await Task.yield()
        }
        XCTFail("Injected request did not settle")
    }
    private func defaults() -> (UserDefaults, String) {
        let suite = "FieldContext67Tests.\(UUID().uuidString)"
        return (UserDefaults(suiteName: suite)!, suite)
    }
    private func response(_ request: URLRequest) -> URLResponse {
        HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
    }
    func testNearbyPersistsThenUsesClearlyLabeledOldOfflineCache() async {
        let (store, suite) = defaults(); defer { store.removePersistentDomain(forName: suite) }
        var calls = 0
        let service = FieldContext67(defaults: store, fetch: { request in
            calls += 1; return (self.osm, self.response(request))
        }, coordinate: { self.point }, now: { self.now })
        service.handle(text: "farmacia perto"); await settle(service)
        XCTAssertEqual(calls, 1); XCTAssertEqual(service.rows.count, 2)
        XCTAssertNil(service.rows.first?.angle)
        service.updateCoordinate(point, heading: 180)
        XCTAssertNotNil(service.rows.first?.angle)
        var destination: String?
        service.selectDestination = { name, _ in destination = name }
        service.handle(text: "ir para o primeiro lugar")
        XCTAssertEqual(destination, "Farmácia exemplo")
        let offline = FieldContext67(defaults: store, fetch: { _ in throw URLError(.notConnectedToInternet) }, coordinate: { self.point }, now: { self.now.addingTimeInterval(7 * 3600) })
        offline.handle(text: "farmacia perto"); await settle(offline)
        XCTAssertEqual(offline.rows.count, 2)
        XCTAssertTrue(offline.source.contains("cópia antiga"))
        let elsewhere = FieldContext67(defaults: store, fetch: { _ in throw URLError(.notConnectedToInternet) }, coordinate: { .init(latitude: -24, longitude: -47) }, now: { self.now })
        elsewhere.handle(text: "farmacia perto"); await settle(elsewhere)
        XCTAssertTrue(elsewhere.rows.isEmpty)
    }
    func testEnvironmentRequestsAreSequentialAndPartialDataIsExplicit() async {
        let (store, suite) = defaults(); defer { store.removePersistentDomain(forName: suite) }
        var hosts: [String] = []
        let service = FieldContext67(defaults: store, fetch: { request in
            hosts.append(request.url!.host!)
            if hosts.count == 2 { throw URLError(.badServerResponse) }
            return (self.weather, self.response(request))
        }, coordinate: { self.point }, now: { self.now })
        service.handle(text: "painel ambiental"); await settle(service)
        XCTAssertEqual(hosts, ["api.open-meteo.com", "air-quality-api.open-meteo.com"])
        XCTAssertEqual(service.environment?.wind, 4.4)
        XCTAssertTrue(service.environment?.lines.contains("Qualidade do ar indisponível") == true)
        XCTAssertTrue(service.message.contains("~45 km"))
    }
    func testSuspendCancelsInFlightAndCloseDoesNotReopenCard() async {
        let (store, suite) = defaults(); defer { store.removePersistentDomain(forName: suite) }
        var started = false
        var requests = 0
        var cancellationObserved = false
        let service = FieldContext67(defaults: store, fetch: { _ in
            started = true
            requests += 1
            do { try await Task.sleep(nanoseconds: 60_000_000_000) }
            catch { cancellationObserved = true; throw error }
            throw URLError(.timedOut)
        }, coordinate: { self.point }, now: { self.now })
        service.handle(text: "farmacia perto")
        for _ in 0..<1000 { if started { break }; await Task.yield() }
        XCTAssertTrue(started)
        service.handle(text: "onde tem agua")
        XCTAssertEqual(requests, 1)
        service.suspend()
        service.handle(text: "fechar informacoes da rua")
        await settle(service)
        XCTAssertTrue(cancellationObserved)
        XCTAssertTrue(service.title.isEmpty)
        XCTAssertTrue(service.rows.isEmpty)
        service.handle(text: "ativar painel ambiental automatico")
        XCTAssertFalse(service.automatic)
    }
}
