import XCTest
import ARKit
@testable import JarvisPhone

final class ColorTransferTests: XCTestCase {
    func testCommandsLeaveOtherPinchesAndLightCommandsAvailable() {
        XCTAssertEqual(ColorTransferCommand.parse("Jarvis, pega a cor da minha blusa"), .pick)
        XCTAssertEqual(ColorTransferCommand.parse("Joga essa cor na parede"), .paint)
        XCTAssertEqual(ColorTransferCommand.parse("Aplica essa cor na lâmpada"), .light)
        XCTAssertNil(ColorTransferCommand.parse("Não pegue a cor da blusa"))
        XCTAssertNil(ColorTransferCommand.parse("Liga a luz"))
        XCTAssertNil(ColorTransferCommand.parse("Pinta a parede azul"))
        XCTAssertNil(ColorTransferCommand.parse("Troca a cor da blusa"))
        XCTAssertEqual(ColorTransferCommand.parse("Pinta a parede com a cor da blusa"), .pick)
    }
    func testCameraSpaceAccountsForViewportRotationAndCrop() throws {
        let size = CGSize(width: 200, height: 400)
        let transform = CGAffineTransform(a: 0, b: 1.2, c: -1, d: 0, tx: 1, ty: -0.1)
        let p = try XCTUnwrap(ColorSampler.imagePoint(CGPoint(x: 100, y: 80), size: size, display: transform))
        XCTAssertEqual(p.x, 0.25, accuracy: 0.001)
        XCTAssertEqual(p.y, 0.5, accuracy: 0.001)
        XCTAssertNil(ColorSampler.imagePoint(CGPoint(x: -4, y: 80), size: size, display: transform))
    }
    func testRealPixelBufferKeepsTopAndBottomColors() throws {
        var optional: CVPixelBuffer?
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String:Any]] as CFDictionary
        XCTAssertEqual(CVPixelBufferCreate(nil, 64, 64, kCVPixelFormatType_32BGRA, attributes, &optional), kCVReturnSuccess)
        let buffer = try XCTUnwrap(optional)
        CVPixelBufferLockBaseAddress(buffer, [])
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(buffer)).assumingMemoryBound(to:UInt8.self)
        for y in 0..<64 {
            for x in 0..<64 {
                let offset = y*stride+x*4
                base[offset] = y < 32 ? 0 : 255
                base[offset+1] = 0
                base[offset+2] = y < 32 ? 255 : 0
                base[offset+3] = 255
            }
        }
        CVPixelBufferUnlockBaseAddress(buffer, [])
        let top = try XCTUnwrap(ColorSampler.read(buffer,at:CGPoint(x:0.5,y:0.25)))
        let bottom = try XCTUnwrap(ColorSampler.read(buffer,at:CGPoint(x:0.5,y:0.75)))
        XCTAssertGreaterThan(top.red-top.blue, 180)
        XCTAssertGreaterThan(bottom.blue-bottom.red, 180)
    }
    func testDominantShirtColorSurvivesHighlightAndSkinAtEdge() {
        let blue = CameraSwatch(18, 38, 170)
        let pixels = Array(repeating: blue, count: 10) + [CameraSwatch(251, 251, 251), CameraSwatch(165, 120, 82)]
        XCTAssertEqual(CameraSwatch.representative(pixels), blue)
        XCTAssertEqual(CameraSwatch(style: blue.style), blue)
        XCTAssertNil(CameraSwatch(style: "#12345x"))
    }
    func testMeshTrianglesBeyondDoorwayDoNotConfirmDrop() {
        XCTAssertTrue(ColorPlanePatch.containsDrop([.init(-1,-1),.init(1,-1),.init(0,1)]))
        XCTAssertFalse(ColorPlanePatch.containsDrop([.init(1,-1),.init(2,-1),.init(1,1)]))
    }
    func testTrackingLossNeverDropsAndFreshPinchRetriesAfterMiss() {
        var g = ColorCarryGesture()
        XCTAssertNil(g.update(ratio: 0.1, time: 0))
        XCTAssertNil(g.update(ratio: 0.7, time: 0.1))
        XCTAssertNil(g.update(ratio: 0.1, time: 0.2))
        XCTAssertEqual(g.update(ratio: 0.1, time: 0.34), .pick)
        XCTAssertNil(g.update(ratio: .nan, time: 1.1))
        XCTAssertNil(g.update(ratio: 0.8, time: 1.2))
        XCTAssertNil(g.update(ratio: 0.1, time: 1.3))
        XCTAssertNil(g.update(ratio: 0.1, time: 1.5))
        XCTAssertEqual(g.update(ratio: 0.9, time: 1.6), .drop)
    }
}
