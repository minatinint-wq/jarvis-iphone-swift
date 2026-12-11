import XCTest
import CoreVideo
@testable import JarvisPhone

final class SolarVisorTests: XCTestCase {
    let middle = CGPoint(x:0.5,y:0.5)

    func testVoiceControlsShareNormalVoiceEntry() {
        XCTAssertEqual(WallARCommand.parse("Jarvis, pega o Sol de verdade",inStudio:false), .solarVisor(.arm))
        XCTAssertEqual(WallARCommand.parse("Modo noite",inStudio:true), .solarVisor(.arm))
        XCTAssertEqual(WallARCommand.parse("Jarvis, modo luz",inStudio:true), .solarVisor(.daylight))
        for phrase in ["liga a luz","como está o tempo?", "bate sol aqui às quatro?", "não pega o sol"] {
            XCTAssertNil(SolarVisorCommand.parse(phrase))
        }
    }

    func testLumaUsesCameraPixelsAndRowStride() throws {
        var result:CVPixelBuffer?
        let attrs=[kCVPixelBufferIOSurfacePropertiesKey as String:[:]] as [String:Any]
        XCTAssertEqual(CVPixelBufferCreate(nil,640,480,kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,attrs as CFDictionary,&result),kCVReturnSuccess)
        let buffer=try XCTUnwrap(result)
        CVPixelBufferLockBaseAddress(buffer,[])
        let row=CVPixelBufferGetBytesPerRowOfPlane(buffer,0)
        let bytes=try XCTUnwrap(CVPixelBufferGetBaseAddressOfPlane(buffer,0)).assumingMemoryBound(to:UInt8.self)
        for y in 0..<480 {
            for x in 0..<640 { bytes[y*row+x]=(x-328)*(x-328)+(y-244)*(y-244)<=16 ? 233 : 130 }
        }
        CVPixelBufferUnlockBaseAddress(buffer,[])
        let point=try XCTUnwrap(SunDisc.locate(in:buffer,near:middle))
        XCTAssertEqual(point.x*640,328,accuracy:4)
        XCTAssertEqual(point.y*480,244,accuracy:4)
    }

    func testLargerDimmerDiscAtSunset() throws {
        let near=CGPoint(x:0.49,y:0.31)
        let p=try XCTUnwrap(SunDisc.locate(width:1000,height:1400,near:near) { x,y in
            (x-505)*(x-505)+(y-420)*(y-420) <= 27*27 ? 220:146
        })
        XCTAssertEqual(p.x*1000,505,accuracy:5)
        XCTAssertEqual(p.y*1400,420,accuracy:5)
    }

    func testRejectsBlankCloudBandsDistantAndCompetingHighlights() {
        func sample(_ luma:(Int,Int)->Int)->CGPoint? {
            SunDisc.locate(width:600,height:600,near:middle,luma:luma)
        }
        XCTAssertNil(sample { _,_ in 240 })
        XCTAssertNil(sample { _,y in abs(y-300)<4 ? 241:140 })
        XCTAssertNil(sample { x,y in abs(x-150)<4 && abs(y-150)<4 ? 241:140 })
        XCTAssertNil(sample { x,y in (abs(x-285)<4 || abs(x-315)<4) && abs(y-300)<4 ? 241:140 })
    }

    @MainActor func testSunKeepsCelestialDirectionWhenHandCoversDisc() throws {
        let visor=SolarVisor()
        visor.arm()
        visor.observe(predicted:middle,seen:CGPoint(x:0.51,y:0.49),time:1)
        visor.observe(predicted:CGPoint(x:0.29,y:0.23),seen:nil,time:1.3)
        let point=try XCTUnwrap(visor.target)
        XCTAssertEqual(point.x,0.30,accuracy:0.001)
        XCTAssertEqual(point.y,0.22,accuracy:0.001)
        visor.observe(predicted:middle,seen:nil,time:1.56)
        XCTAssertNil(visor.target)
        visor.observe(predicted:middle,seen:nil,time:2)
        XCTAssertNil(visor.target)
    }

    @MainActor func testPinchTogglesOnceAndDaylightWorksOffscreen() {
        let visor=SolarVisor(),size=CGSize(width:400,height:300),p=CGPoint(x:200,y:150)
        func input(_ x:Double,_ t:Double) {
            visor.observe(predicted:middle,seen:middle,time:t)
            _=visor.hand(point:p,size:size,ratio:x,time:t)
        }
        input(0.7,1);input(0.2,1.05);input(0.2,1.2)
        XCTAssertTrue(visor.night)
        input(0.18,1.27);input(0.16,1.35)
        XCTAssertTrue(visor.night)
        input(0.7,1.4);input(0.2,1.48);input(0.2,1.65)
        XCTAssertFalse(visor.night)
        input(0.7,1.7);input(0.2,1.76);input(0.2,1.92)
        visor.unavailable("Fora do quadro")
        XCTAssertTrue(visor.night)
        visor.daylight()
        XCTAssertFalse(visor.night)
        XCTAssertFalse(visor.guide)
    }

    @MainActor func testVRGrabIsInEyeCoordinatesAndStaleProjectionCannotFire() {
        let size=CGSize(width:844,height:390)
        let eyes=SpatialEyeLayout.frames(size:size)
        let visor=SolarVisor()
        let target=CGPoint(x:0.72,y:0.25)
        let p=CGPoint(x:target.x*eyes[0].width,y:target.y*eyes[0].height)
        XCTAssertEqual(eyes.count,2)
        XCTAssertEqual(eyes[0].size,eyes[1].size)
        visor.observe(predicted:target,seen:target,time:1)
        _=visor.hand(point:p,size:eyes[0].size,ratio:0.8,time:1)
        _=visor.hand(point:p,size:eyes[0].size,ratio:0.1,time:1.1)
        _=visor.hand(point:p,size:eyes[0].size,ratio:0.1,time:1.25)
        XCTAssertTrue(visor.night)
        _=visor.hand(point:p,size:eyes[0].size,ratio:0.8,time:1.3)
        _=visor.hand(point:p,size:eyes[0].size,ratio:0.1,time:1.5)
        _=visor.hand(point:p,size:eyes[0].size,ratio:0.1,time:1.7)
        XCTAssertTrue(visor.night)
    }

    func testHandLossOrEnteringWithPinchAlreadyClosedDoesNotToggle() {
        var g=SolarGrab()
        func feed(_ near:Bool,_ ratio:Double,_ t:Double)->Bool { g.update(near:near,ratio:ratio,time:t) }
        XCTAssertFalse(feed(false,0.8,1));XCTAssertFalse(feed(false,0.2,1.05))
        XCTAssertFalse(feed(true,0.2,1.15));XCTAssertFalse(feed(true,0.2,1.35))
        XCTAssertFalse(feed(true,0.8,2));XCTAssertFalse(feed(true,0.2,2.05))
        XCTAssertFalse(feed(false,.nan,2.12));XCTAssertFalse(feed(true,0.2,2.35))
        XCTAssertFalse(feed(true,0.2,2.55))
    }
}
