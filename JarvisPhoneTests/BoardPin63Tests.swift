import XCTest
@testable import JarvisPhone

final class BoardPin63Tests: XCTestCase {
    private let base = ["3V3": CGPoint(x:0.22,y:0.28), "GND":CGPoint(x:0.68,y:0.3),
                        "TX":CGPoint(x:0.23,y:0.68), "RX":CGPoint(x:0.7,y:0.65), "5V":CGPoint(x:0.4,y:0.5)]
    private let target = CGPoint(x:0.2,y:0.28)
    func testPhysicalHeaderMovesWithVerifiedBoardAndKeepsOffsetFromLabel() throws {
        let transform = CGAffineTransform(a:0.75,b:0.2,c:-0.2,d:0.75,tx:0.16,ty:0.04)
        let found = try XCTUnwrap(BoardLayout63.project(target, reference:base, live:base.mapValues{$0.applying(transform)}))
        let expected = target.applying(transform)
        XCTAssertEqual(found.x,expected.x,accuracy:0.001);XCTAssertEqual(found.y,expected.y,accuracy:0.001)
        XCTAssertGreaterThan(hypot(found.x-base["3V3"]!.applying(transform).x,found.y-base["3V3"]!.applying(transform).y),0.01)
    }
    func testMirrorsDriftMissingEvidenceAndOtherLayoutsAreRejected() {
        XCTAssertNil(BoardLayout63.project(target,reference:base,live:base.mapValues{CGPoint(x:1-$0.x,y:$0.y)}))
        XCTAssertNil(BoardLayout63.project(target,reference:base,live:base.filter{$0.key=="GND" || $0.key=="3V3" || $0.key=="TX"}))
        var shifted=base;shifted["5V"]=CGPoint(x:0.49,y:0.45)
        XCTAssertNil(BoardLayout63.project(target,reference:base,live:shifted))
        XCTAssertNil(BoardLayout63.project(CGPoint(x:0.95,y:0.99),reference:base,live:base))
        let collinear=base.mapValues{CGPoint(x:$0.x,y:0.3)}
        XCTAssertNil(BoardLayout63.project(target,reference:collinear,live:collinear))
    }
    func testDuplicateAndFreeTextLabelsAreExcluded() {
        let box=CGRect(x:0.2,y:0.2,width:0.03,height:0.025)
        let lines=["GND","GND","3V3","texto comum","5V","RX","TX"].map{RealLifeText(text:$0,box:box,confidence:0.94)}
        XCTAssertNil(BoardLayout63.anchors(lines)["GND"])
        XCTAssertNil(BoardLayout63.anchors(lines)["TEXTO COMUM"])
        XCTAssertNotNil(BoardLayout63.anchors(lines)["3V3"])
    }
    func testRegisterUsesExplicitActions() {
        XCTAssertEqual(WorkbenchAction.parse("Jarvis, cadastrar pino 3V3"), .registerPin("3V3"))
        XCTAssertEqual(WorkbenchAction.parse("Jarvis, confirma o pino"), .confirmPin)
        XCTAssertNil(WorkbenchAction.parse("Não cadastrar pino 5V"))
    }
}
