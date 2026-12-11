import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(Vision)
import Vision
#endif
@testable import JarvisPhone

final class ProductScanner61Tests: XCTestCase {
    private let gtin = "7898024395232"
    // Independently encoded with ReportLab's Ean13BarcodeWidget.
    private let referenceBars = Array("10100011010100111010111101111010001001011001101010100001010000101000010111010010000101100110101".utf8)
    private let damagedBars = Array("10100011010100111010111101111010001001011001101010100001010000101000010111010010000101101100101".utf8)

    func testOfflineEAN13ReadsRotatedReversedAndNoisyLuminance() {
        for vertical in [false, true] {
            for reversed in [false, true] {
                let width = vertical ? 160 : 480, height = vertical ? 480 : 160
                let found = ProductEAN13Scan61.read(width: width, height: height) { x, y in
                    let position = vertical ? y : x, across = vertical ? x : y
                    let index = (reversed ? 479 - position : position) - 50
                    let dark = (24...130).contains(across) && (0..<380).contains(index) && self.referenceBars[index / 4] == 49
                    if (x * 23 + y * 7).isMultiple(of: 197) { return dark ? 232 : 18 }
                    let jitter = UInt8((x * 13 + y * 5) % 24)
                    return (dark ? 25 : 201) + jitter
                }
                XCTAssertEqual(found, "4006381333931")
            }
        }
    }

    func testOfflineEAN13RejectsBlankDamageMissingQuietZoneAndSingleRow() {
        XCTAssertNil(ProductEAN13Scan61.read(width: 480, height: 160) { _, _ in 110 })
        for (bars, start, rows) in [(damagedBars, 50, 24...130), (referenceBars, 1, 24...130), (referenceBars, 50, 79...79)] {
            let result = ProductEAN13Scan61.read(width: 480, height: 160) { x, y in
                let index = x - start
                return rows.contains(y) && (0..<380).contains(index) && bars[index / 4] == 49 ? 0 : 255
            }
            XCTAssertNil(result)
        }
    }

    func testGTINValidatesChecksumExpandsUPCAndRejectsNoise() {
        XCTAssertEqual(ProductGTIN61.valid(gtin), gtin)
        XCTAssertEqual(ProductGTIN61.valid("78933873"), "78933873")
        XCTAssertEqual(ProductGTIN61.valid("04252614", upce: true), "0042100005264")
        XCTAssertTrue(ProductGTIN61.same("042100005264", "0042100005264"))
        XCTAssertFalse(ProductGTIN61.same("7898024397892", gtin))
        for invalid in ["7898024395231", "00000000", "7898 024395232", "O4283957", "https://example.org"] {
            XCTAssertNil(ProductGTIN61.valid(invalid))
        }
        XCTAssertTrue(ProductGTIN61.isStoreCode("0201234567899"))
        XCTAssertFalse(ProductGTIN61.isStoreCode(gtin))
    }

    #if canImport(Vision)
    func testFallbackReadsCameraLumaPlaneWithRotatedBars() throws {
        let w = 160, h = 480
        var pixel: CVPixelBuffer?
        XCTAssertEqual(CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange, nil, &pixel), kCVReturnSuccess)
        let frame = try XCTUnwrap(pixel)
        XCTAssertEqual(CVPixelBufferLockBaseAddress(frame, []), kCVReturnSuccess)
        let ptr = try XCTUnwrap(CVPixelBufferGetBaseAddressOfPlane(frame, 0)).assumingMemoryBound(to: UInt8.self)
        let stride = CVPixelBufferGetBytesPerRowOfPlane(frame, 0)
        memset(ptr, 232, stride * h)
        for (i, bit) in referenceBars.enumerated() where bit == 49 {
            for y in (50 + i * 4)..<(54 + i * 4) { memset(ptr + y * stride + 24, 20, 106) }
        }
        CVPixelBufferUnlockBaseAddress(frame, [])
        XCTAssertEqual(ProductBarcodeReader61.fallback(frame), "4006381333931")
    }

    func testVisionReadsEAN13FromTheExistingPixelBuffer() throws {
        // GS1 EAN-13 bars for the sample, including a white quiet zone on both sides.
        let l = ["0001101","0011001","0010011","0111101","0100011","0110001","0101111","0111011","0110111","0001011"]
        let g = ["0100111","0110011","0011011","0100001","0011101","0111001","0000101","0010001","0001001","0010111"]
        let digits = gtin.compactMap(\.wholeNumberValue)
        var bars = "101"
        for (offset, parity) in "LGLGLG".enumerated() { // Leading 7.
            let digit = digits[offset + 1]
            bars += parity == "L" ? l[digit] : g[digit]
        }
        bars += "01010"
        for digit in digits[7...] { bars += String(l[digit].map { $0 == "0" ? Character("1") : Character("0") }) }
        bars += "101"
        let w = 640, h = 320
        var pixel: CVPixelBuffer?
        XCTAssertEqual(CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_32BGRA, nil, &pixel), kCVReturnSuccess)
        let frame = try XCTUnwrap(pixel)
        CVPixelBufferLockBaseAddress(frame, [])
        let ptr = try XCTUnwrap(CVPixelBufferGetBaseAddress(frame)).assumingMemoryBound(to: UInt8.self)
        let stride = CVPixelBufferGetBytesPerRow(frame)
        memset(ptr, 255, stride * h)
        for (index, bit) in bars.enumerated() where bit == "1" {
            for y in 70..<250 {
                for x in (130 + index * 4)..<(134 + index * 4) {
                    let i = y * stride + x * 4
                    ptr[i] = 0; ptr[i + 1] = 0; ptr[i + 2] = 0
                }
            }
        }
        CVPixelBufferUnlockBaseAddress(frame, [])
        let reader = ProductBarcodeReader61()
        XCTAssertEqual(reader.scan(frame, orientation: .up, time: 3), gtin)
        XCTAssertNil(reader.scan(frame, orientation: .up, time: 3.05))
    }
    #endif

    private func storage() -> UserDefaults {
        let suite = "test.products.61." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        return defaults
    }

    private func response(_ request: URLRequest, _ json: String, _ status: Int = 200) -> (Data, URLResponse) {
        let http = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)!
        return (Data(json.utf8), http)
    }

    private func catalog(_ amount: String, code: String? = nil, available: Bool = true, seller: String = "1") -> String {
        """
        [{"items":[{"ean":"\(code ?? gtin)","name":"Produto de teste","measurementUnit":"un","unitMultiplier":1,
        "sellers":[{"sellerId":"\(seller)","commertialOffer":{"Price":\(amount),"IsAvailable":\(available)}}]}]}]
        """
    }

    @MainActor func testRetailQuotesRequireExactAvailableSKUAndPersistOffline() async {
        let defaults = storage()
        var calls = 0
        let instant = Date(timeIntervalSince1970: 1_798_416_000)
        let first = ProductLookup61(defaults: defaults, now: { instant }) { request in
            calls += 1
            XCTAssertTrue(request.url!.query!.contains(self.gtin))
            let host = request.url!.host!
            XCTAssertNotEqual(host, "prices.openfoodfacts.org")
            return self.response(request, self.catalog(host == "www.savegnago.com.br" ? "4.59" : "3.99"), 206)
        }
        XCTAssertTrue(first.label(for: gtin).contains(gtin))
        XCTAssertEqual(calls, 0)
        let result = await first.compare(gtin: gtin)
        XCTAssertEqual(calls, 2)
        XCTAssertTrue(result.contains("Savegnago") && result.contains("4,59"))
        XCTAssertTrue(result.contains("Pague Menos") && result.contains("3,99"))
        XCTAssertTrue(result.contains("online") && result.contains("CEP"))
        let offline = ProductLookup61(defaults: defaults, now: { instant.addingTimeInterval(90) }) { _ in
            XCTFail("A fresh cache should not contact stores")
            throw URLError(.notConnectedToInternet)
        }
        let again = await offline.compare(gtin: gtin)
        XCTAssertTrue(again.contains("Consulta salva"))
        XCTAssertTrue(offline.label(for: gtin).contains("Produto de teste"))
        let stale = ProductLookup61(defaults: defaults, now: { instant.addingTimeInterval(86400) }) { _ in
            throw URLError(.notConnectedToInternet)
        }
        let fallback = await stale.compare(gtin: gtin)
        XCTAssertTrue(fallback.contains("Consulta indisponível. Consulta salva."))
        XCTAssertTrue(fallback.contains("Pague Menos"))
    }

    @MainActor func testCancellingComparisonStopsBothStoresAndSkipsHistoryAndCache() async {
        let defaults = storage()
        let started = expectation(description: "Both retail requests started")
        started.expectedFulfillmentCount = 2
        var cancelled = Set<String>()
        var historyCalls = 0
        let service = ProductLookup61(defaults: defaults, load: { request in
            let host = try XCTUnwrap(request.url?.host)
            if host == "prices.openfoodfacts.org" {
                historyCalls += 1
                return self.response(request, #"{"items":[]}"#)
            }
            started.fulfill()
            do { try await Task.sleep(for: .seconds(2)) }
            catch { cancelled.insert(host); throw error }
            return self.response(request, "[]")
        })
        let comparison = Task { await service.compare(gtin: gtin) }
        await fulfillment(of: [started], timeout: 2)
        comparison.cancel()
        let result = await comparison.value
        XCTAssertEqual(result, "")
        XCTAssertEqual(cancelled, ["www.supermercadospaguemenos.com.br", "www.savegnago.com.br"])
        XCTAssertEqual(historyCalls, 0)
        XCTAssertNil(defaults.data(forKey: "jarvis.products.61.v1"))
    }

    @MainActor func testHistoricalFallbackRejectsOtherGTINCurrencyUnitsAndFakeStore() async {
        let defaults = storage()
        func row(_ id: Int, _ name: String, _ amount: Double, date: String = "2024-02-01", currency: String = "BRL",
                 code: String = "7898024395232", tag: String = "supermarket", per: String = "UNIT") -> String {
            """
            {"product_code":"\(code)","type":"PRODUCT","currency":"\(currency)","price_per":"\(per)","price":\(amount),"date":"\(date)",
             "location":{"id":\(id),"osm_name":"\(name)","osm_address_country_code":"BR","osm_tag_key":"shop","osm_tag_value":"\(tag)"}}
            """
        }
        let records = [
            row(1,"Mercado A",4.2), row(1,"Mercado A",1.19,date:"2024-01-01"), row(2,"Mercado B",4.3),
            row(3,"Moeda errada",3.0,currency:"EUR"), row(4,"Embalagem errada",2.2,code:"7898024397892"),
            row(5,"Rua sem loja",3.1,tag:"residential"), row(6,"Por quilo",2.0,per:"KILOGRAM"),
            row(7,"Futuro",1.0,date:"2099-01-01")
        ]
        let service = ProductLookup61(defaults: defaults, now: { Date(timeIntervalSince1970: 1_798_416_000) }) { request in
            if request.url!.host == "prices.openfoodfacts.org" {
                XCTAssertTrue(request.url!.query!.contains("currency=BRL"))
                return self.response(request, "{\"items\":[\(records.joined(separator: ","))]}")
            }
            let data = request.url!.host == "www.savegnago.com.br" ? self.catalog("0.99", code: "7898024397892") : self.catalog("0.99", available: false)
            return self.response(request, data)
        }
        let summary = await service.compare(gtin: gtin)
        for expected in ["Mercado A", "Mercado B", "4,20", "4,30", "01/02/2024", "Open Prices", "histórico antigo"] {
            XCTAssertTrue(summary.contains(expected), summary)
        }
        for absent in ["0,99","1,19","Moeda errada","Embalagem errada","Rua sem loja","Por quilo","Futuro","online"] {
            XCTAssertFalse(summary.contains(absent), summary)
        }
    }

    @MainActor func testProductIdentityCacheUsesMatchingBarcodeAndNameInPortuguese() async {
        let defaults = storage()
        var calls = 0
        let service = ProductLookup61(defaults: defaults, load: { request in
            calls += 1
            XCTAssertEqual(request.url!.path, "/api/v3/product/" + self.gtin)
            return self.response(request, """
            {"result":{"id":"product_found"},"product":{"code":"\(self.gtin)","product_name":"Test","product_name_pt":"Teste","quantity":"140 g"}}
            """)
        })
        let name = await service.identify(gtin: gtin)
        XCTAssertTrue(name.contains("Teste") && name.contains("140 g") && name.contains("Open Food Facts"))
        let restored = ProductLookup61(defaults: defaults, load: { _ in XCTFail(); throw URLError(.notConnectedToInternet) })
        XCTAssertTrue(restored.label(for: gtin).contains("Teste"))
        let repeated = await restored.identify(gtin: gtin)
        XCTAssertTrue(repeated.contains("salva"))
        XCTAssertEqual(calls, 1)
        let mismatch = ProductLookup61(defaults: storage(), load: { request in
            self.response(request, """
            {"result":{"id":"product_found"},"product":{"code":"7898024397892","product_name":"Outro produto"}}
            """)
        })
        let wrong = await mismatch.identify(gtin: gtin)
        XCTAssertFalse(wrong.contains("Outro produto"))
    }
}
