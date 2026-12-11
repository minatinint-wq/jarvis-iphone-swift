import XCTest
import CoreLocation
@testable import JarvisPhone

final class FieldUtilities63Tests: XCTestCase {
    func testIntentAndNegation() {
        XCTAssertEqual(FieldUtilityCommand.parse("Jarvis, bate sol aqui às quatro da tarde?"), .sun(16))
        XCTAssertEqual(FieldUtilityCommand.parse("Marca a entrada da trilha"), .mark)
        XCTAssertEqual(FieldUtilityCommand.parse("Jarvis, qual desses dois compensa?"), .compare)
        XCTAssertEqual(FieldUtilityCommand.parse("Quando passa meu ônibus no ponto 4200953?"), .bus("4200953"))
        XCTAssertNil(FieldUtilityCommand.parse("não marca a entrada da trilha"))
        XCTAssertNil(FieldUtilityCommand.parse("quatro da tarde"))
    }

    func testPriceRequiresComparableUnitsAndOneOffer() throws {
        let a = try XCTUnwrap(FieldShelfTag.read("Suco 750 mL R$ 6,00"))
        let b = try XCTUnwrap(FieldShelfTag.read("Suco 1,5 L R$ 10,50"))
        XCTAssertEqual(a.pricePerUnit, 8, accuracy: 0.001)
        XCTAssertEqual(b.pricePerUnit, 7, accuracy: 0.001)
        XCTAssertNil(FieldShelfTag.read("750 ml R$ 6,00 clube R$ 5,00"))
        XCTAssertNil(FieldShelfTag.read("R$ 6,00/l 750 ml"))
        XCTAssertNil(FieldShelfTag.read("6 x 200 ml R$ 8,00"))
        XCTAssertNil(FieldShelfTag.read("Produto sem preço 200 g"))
        XCTAssertEqual(try XCTUnwrap(FieldShelfTag.read("1.000 g R$ 1.299,90")).pricePerUnit,1299.90,accuracy:0.001)
        XCTAssertEqual(try XCTUnwrap(FieldShelfTag.read("250 gramas R$ 3,00")).pricePerUnit,12,accuracy:0.001)
        XCTAssertNil(FieldShelfTag.comparison(a, try XCTUnwrap(FieldShelfTag.read("500 g R$ 3,00"))))
        XCTAssertTrue(FieldShelfTag.comparison(a,b)?.contains("segunda") == true)
    }

    func testGPSAgeAndCompass() {
        let now = Date()
        func location(_ error:Double, _ age:TimeInterval)->CLLocation {
            CLLocation(coordinate: CLLocationCoordinate2D(latitude: -23.5, longitude: -46.6),
                       altitude: 0,horizontalAccuracy:error,verticalAccuracy:8,timestamp:now.addingTimeInterval(-age))
        }
        XCTAssertTrue(FieldTrailPoint.acceptable(location(8, 1), now:now))
        XCTAssertFalse(FieldTrailPoint.acceptable(location(120, 1), now:now))
        XCTAssertFalse(FieldTrailPoint.acceptable(location(8, 120), now:now))
        XCTAssertFalse(FieldTrailPoint.acceptable(location(-1, 1), now:now))
        let east = CLLocationCoordinate2D(latitude: 0, longitude: 1)
        XCTAssertEqual(FieldTrailPoint.bearing(from:.init(latitude:0,longitude:0),to:east),90,accuracy:0.001)
    }

    func testForecastSortsAcrossMidnight() throws {
        let data=Data(#"{"hr":"23:58","p":{"cp":4200953,"np":"PARADA A","l":[{"c":"701U-10","sl":1,"lt0":"CENTRO","lt1":"BAIRRO","vs":[{"t":"00:04"},{"t":"23:59"}]}]}}"#.utf8)
        let result = try FieldTransit63.forecast(data,code:"4200953")
        XCTAssertTrue(result.contains("23:59"))
        XCTAssertLessThan(try XCTUnwrap(result.range(of:"23:59")?.lowerBound), try XCTUnwrap(result.range(of:"00:04")?.lowerBound))
        XCTAssertThrowsError(try FieldTransit63.forecast(data,code:"1234567"))
    }
}
