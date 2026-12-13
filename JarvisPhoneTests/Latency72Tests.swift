import XCTest
import SwiftUI
import AVFoundation
import SceneKit
import Metal
import CoreVideo
import CoreImage
import ARKit
@testable import JarvisPhone

final class Latency72Tests:XCTestCase {
    func testLANOnlyAcceptsPrivateLiteralEndpointsAndMemoryOnlyCapabilities() {
        for raw in ["https://192.168.15.3:9898/desktop72","https://10.0.0.2:9898/desktop72","https://172.16.0.2:9898/desktop72"] {XCTAssertNotNil(DesktopNetwork72.endpoint(raw))}
        for raw in ["https://8.8.8.8:9898/desktop72","https://192.168.1.999:9898/desktop72","https://192.168.1.3.example:9898/desktop72","https://user:password@192.168.1.3:9898/desktop72","https://192.168.1.3:9898/api/command","https://192.168.1.3:9898/desktop72?token=secret","http://192.168.15.3:9898/desktop72","file:///desktop72"] {XCTAssertNil(DesktopNetwork72.endpoint(raw))}
        XCTAssertTrue(DesktopNetwork72.token(String(repeating:"a",count:43)))
        XCTAssertFalse(DesktopNetwork72.token("short"));XCTAssertFalse(DesktopNetwork72.token(String(repeating:"é",count:43)))
    }
    func testFramesUseMeasuredProcessingTimeInsteadOfA200msPollingFloor() {
        XCTAssertEqual(DesktopNetwork72.frameInterval(elapsed:0.01),1.0/30-0.01,accuracy:0.00001)
        XCTAssertEqual(DesktopNetwork72.frameInterval(elapsed:0.08),0.001)
        XCTAssertEqual(DesktopNetwork72.frameInterval(elapsed:.nan),0.1)
    }
    func testLatencyMeasurementsAreBoundedAndExcludeInvalidSamples() {
        var samples=LatencySamples72()
        for i in 0..<100 {samples.observe(Double(i))}
        samples.observe(.nan);samples.observe(-1);samples.observe(.infinity)
        XCTAssertEqual(samples.values.count,64)
        XCTAssertEqual(samples.percentile(0),36)
        XCTAssertEqual(samples.percentile(0.95),96)
        XCTAssertEqual(samples.percentile(1),99)
    }
    func testGPUBackpressureReducesOnlyRenderScaleWithinBounds() {
        var budget=HeadsetBudget72()
        XCTAssertEqual(budget.scale,0.85)
        for _ in 0..<120 {_=budget.observe(milliseconds:27,thermal:0)}
        XCTAssertEqual(budget.scale,0.65,accuracy:0.0001)
        for _ in 0..<1800 {_=budget.observe(milliseconds:8,thermal:0)}
        XCTAssertEqual(budget.scale,0.90,accuracy:0.0001)
        XCTAssertTrue(budget.observe(milliseconds:10,thermal:2))
        XCTAssertLessThanOrEqual(budget.scale,0.70)
        XCTAssertFalse(budget.observe(milliseconds:.nan,thermal:0))
    }
    func testCommonHeadsetCommandsEnterRealStereoInsteadOfOpeningAModuleMenu() {
        for words in ["modo óculos","abrir modo óculos","modo VR","abrir modo VR","ativar VR Box","colocar os óculos"] {
            XCTAssertEqual(WallARCommand.parse(words,inStudio:true),.headset(true),words)
        }
        XCTAssertEqual(WallARCommand.parse("sair VR",inStudio:true),.headset(false))
    }
    func testWorkspaceResetIsLocalExplicitAndNeverADeleteMapOrResetPCCommand() {
        for words in ["Jarvis, reset","reset","modo normal","voltar ao modo normal","modo multi UI"] {XCTAssertEqual(SpatialWorkspace72.parse(words),.normal,words)}
        for words in ["modo jutsu","abrir modo jutsu","Jarvis, ativar modo jutsu"] {XCTAssertEqual(SpatialWorkspace72.parse(words),.jutsu,words)}
        for words in ["resetar computador","apagar mapa","desligar PC","restaurar iPhone"] {XCTAssertNil(SpatialWorkspace72.parse(words))}
    }
    @MainActor func testExclusiveJutsuClearsOtherPerceptionAndNormalRestoresWithoutNewMenus() {
        let engine=RealLifeEngine();let kit=engine.mega70;var speeches:[String]=[]
        kit.speak={speeches.append($0)}
        kit.conjuration71={engine.setExclusiveJutsu72($0)}
        XCTAssertNil(engine.handleAction("modo jutsu"));XCTAssertTrue(engine.exclusiveJutsu72);XCTAssertTrue(kit.conjuring71)
        XCTAssertEqual(speeches.count,1)
        XCTAssertNil(engine.handleAction("modo jutsu"));XCTAssertEqual(speeches.count,1)
        XCTAssertNil(engine.handleAction("Jarvis, reset"))
        XCTAssertFalse(engine.exclusiveJutsu72);XCTAssertFalse(kit.conjuring71);XCTAssertEqual(engine.mode,.vision)
        XCTAssertEqual(speeches.last,"Modo normal. Interfaces e módulos disponíveis.")
        XCTAssertNil(engine.handleAction("modo jutsu"));engine.setMode(.libras)
        XCTAssertFalse(engine.exclusiveJutsu72);XCTAssertFalse(kit.conjuring71);XCTAssertEqual(engine.mode,.libras)
    }

    func testClassifiedLidarWallsSupplyCornersWithoutWaitingForPlaneAnchors() throws {
        let source=roomFixture(),walls=RoomForestRegistration.measuredWalls72(source.points)
        XCTAssertEqual(walls.count,4)
        let live=RoomForestRegistration.Capture(floor:source.floor,walls:walls,points:source.points)
        let fit=try XCTUnwrap(RoomForestRegistration.fit(source:source,live:live))
        XCTAssertLessThan(simd_length(fit.pose.columns.3-SIMD4<Float>(0,0,0,1)),0.02)
        XCTAssertGreaterThan(simd_dot(fit.pose.columns.0,SIMD4<Float>(1,0,0,0)),0.999)
    }
    func testMissingOrUnclassifiedDepthNeverInventsARegisteredCorner() {
        XCTAssertTrue(RoomForestRegistration.measuredWalls72([]).isEmpty)
        let source=roomFixture()
        let furniture=source.points.map{RoomForestRegistration.Point(p:$0.p,n:$0.n,kind:0)}
        XCTAssertTrue(RoomForestRegistration.measuredWalls72(furniture).isEmpty)
        let invalid=(0..<100).map{_ in RoomForestRegistration.Point(p:SIMD3(.nan,0,0),n:SIMD3(1,0,0),kind:1)}
        XCTAssertTrue(RoomForestRegistration.measuredWalls72(invalid).isEmpty)
    }
    func testRoomAcquisitionTriesUsefulDataEarlyAndDoesNotRefitIdenticalGeometry() {
        var gate=RoomAcquisition74();gate.nextWindow()
        XCTAssertFalse(gate.shouldProbe(elapsed:1.9,revision:10,stable:true))
        XCTAssertTrue(gate.shouldProbe(elapsed:2,revision:10,stable:true))
        XCTAssertFalse(gate.shouldProbe(elapsed:8,revision:10,stable:true))
        gate.nextWindow()
        XCTAssertFalse(gate.shouldProbe(elapsed:2,revision:10,stable:true))
        XCTAssertTrue(gate.shouldProbe(elapsed:8,revision:11,stable:true))
    }
    func testRoomAcquisitionWaitsForNormalCameraWithoutConsumingTheEarlyOpportunity() {
        var gate=RoomAcquisition74()
        XCTAssertFalse(gate.shouldProbe(elapsed:.nan,revision:1,stable:true))
        XCTAssertFalse(gate.shouldProbe(elapsed:-1,revision:1,stable:true))
        XCTAssertFalse(gate.shouldProbe(elapsed:2,revision:1,stable:false))
        XCTAssertTrue(gate.shouldProbe(elapsed:3,revision:1,stable:true))
        XCTAssertFalse(gate.shouldProbe(elapsed:9,revision:2,stable:false))
        XCTAssertTrue(gate.shouldProbe(elapsed:9.5,revision:2,stable:true))
    }
    func testRoomAcquisitionCannotTurnCameraFramesIntoAnUnboundedFitLoop() {
        var gate=RoomAcquisition74();var fits=0
        for i in 0..<10000 {if gate.shouldProbe(elapsed:Double(i)/1000,revision:i,stable:true) {fits+=1}}
        XCTAssertEqual(fits,2)
        gate.nextWindow()
        XCTAssertTrue(gate.shouldProbe(elapsed:2,revision:10001,stable:true))
        XCTAssertFalse(gate.shouldProbe(elapsed:2.5,revision:10002,stable:true))
    }
    func testRecoveredRoomCanBeReusedOnlyAfterActualLocalizationAndNeverForForcedCalibration() {
        for aligned in [false,true] {for localized in [false,true] {for stable in [false,true] {for forced in [false,true] {
            XCTAssertEqual(RoomAcquisition74.canReuse(aligned:aligned,localized:localized,stable:stable,forced:forced),aligned && localized && stable && !forced)
        }}}}
    }
    func testBoundedWallSelectionKeepsAPerpendicularCornerEvenAfterLargeParallelWalls() {
        let parallel=(0..<12).map{i in RoomForestRegistration.Wall(center:SIMD3(Float(i),1,0),normal:SIMD3(1,0,0),low:0,high:4,bottom:0,top:2)}
        let corner=RoomForestRegistration.Wall(center:SIMD3(0,1,1),normal:SIMD3(0,0,1),low:0,high:0.5,bottom:0,top:1)
        let selected=RoomForestRegistration.structuralWalls(parallel+[corner],limit:2)
        XCTAssertEqual(selected.count,2)
        XCTAssertLessThan(abs(simd_dot(selected[0].normal,selected[1].normal)),0.1)
    }
    @MainActor func testHeadsetTogglePropagatesThroughSwiftUIWithoutDirectConfigureCalls() async throws {
        struct Harness:View {
            @ObservedObject var controller:WallARController
            var body:some View {
                ZStack {
                    WallCameraView(controller:controller,headset:controller.headset).frame(maxWidth:.infinity,maxHeight:.infinity)
                    if controller.headset { Text("Sair VR").allowsHitTesting(false) }
                }
            }
        }
        let controller=WallARController(),window=UIWindow(frame:UIScreen.main.bounds)
        let hosting=UIHostingController(rootView:Harness(controller:controller))
        window.rootViewController=hosting;window.makeKeyAndVisible()
        defer { controller.stop();window.isHidden=true }
        func surface(_ view:UIView)->SpatialHeadsetSurface? {
            if let host=view as? SpatialHeadsetSurface { return host }
            return view.subviews.lazy.compactMap{surface($0)}.first
        }
        try await Task.sleep(for:.milliseconds(300));hosting.view.layoutIfNeeded()
        XCTAssertEqual(try XCTUnwrap(surface(hosting.view)).eyes.count,0)
        controller.headset=true
        try await Task.sleep(for:.milliseconds(500));hosting.view.layoutIfNeeded()
        XCTAssertEqual(try XCTUnwrap(surface(hosting.view)).eyes.count,2)
        controller.headset=false
        try await Task.sleep(for:.milliseconds(300));hosting.view.layoutIfNeeded()
        XCTAssertEqual(try XCTUnwrap(surface(hosting.view)).eyes.count,0)
    }
    @MainActor func testHoloVideoLayersDisplayBothEyesWithoutWaitingForWorldTracking() async throws {
        guard #available(iOS 17.4,*) else { throw XCTSkip("Video presentation readiness is exposed from iOS 17.4") }
        let controller=WallARController(),host=SpatialHeadsetSurface(controller:controller)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive })
        let previous = scene.windows.first(where: \.isKeyWindow)
        let window=UIWindow(windowScene:scene),root=UIViewController()
        window.frame=scene.coordinateSpace.bounds
        window.rootViewController=root;window.makeKeyAndVisible()
        root.view.backgroundColor = .black
        host.frame=CGRect(x:0,y:100,width:window.bounds.width,height:320)
        root.view.addSubview(host);host.configure(headset:true);host.layoutIfNeeded()
        defer { host.configure(headset:false);controller.stop();window.isHidden=true;previous?.makeKeyAndVisible() }
        XCTAssertEqual(host.eyes.count,2)
        var clock: CMTimebase?
        XCTAssertEqual(CMTimebaseCreateWithSourceClock(allocator:kCFAllocatorDefault,sourceClock:CMClockGetHostTimeClock(),timebaseOut:&clock),noErr)
        let timebase = try XCTUnwrap(clock)
        for eye in host.eyes { eye.video.controlTimebase = timebase }
        XCTAssertEqual(CMTimebaseSetTime(timebase,time:.zero),noErr)
        XCTAssertEqual(CMTimebaseSetRate(timebase,rate:1),noErr)
        var buffer:CVPixelBuffer?
        let attrs:[CFString:Any]=[kCVPixelBufferIOSurfacePropertiesKey:[:]]
        XCTAssertEqual(CVPixelBufferCreate(nil,240,320,kCVPixelFormatType_32BGRA,attrs as CFDictionary,&buffer),kCVReturnSuccess)
        let pixels=try XCTUnwrap(buffer)
        CVPixelBufferLockBaseAddress(pixels,[])
        let bytes=try XCTUnwrap(CVPixelBufferGetBaseAddress(pixels)).assumingMemoryBound(to:UInt8.self)
        let colors:[[UInt8]]=[[0,0,255,255],[0,255,0,255],[255,0,0,255],[0,255,255,255]]
        for y in 0..<320 { for x in 0..<240 { for c in 0..<4 { bytes[y*CVPixelBufferGetBytesPerRow(pixels)+x*4+c]=colors[x/60][c] } } }
        CVPixelBufferUnlockBaseAddress(pixels,[])
        for tick in 0..<30 {
            XCTAssertTrue(host.displayCamera(pixels,orientation:.landscapeRight,time:Double(tick)/30))
            try await Task.sleep(for:.milliseconds(33))
        }
        XCTAssertFalse(controller.videoRunning,"No world session was started for this camera-only proof")
        XCTAssertTrue(host.eyes.allSatisfy{$0.cameraFrames>0})
        let readyDeadline = ContinuousClock.now + .seconds(4)
        while host.eyes.contains(where: { !$0.video.isReadyForDisplay }) && ContinuousClock.now < readyDeadline {
            try await Task.sleep(for:.milliseconds(25))
        }
        XCTAssertTrue(host.eyes.allSatisfy{$0.video.isReadyForDisplay},"Both physical video layers must present, not only the shader test")
        // AVSampleBufferVideoRenderer exposes its displayed buffer only at rate zero.
        // Pause the shared clock after presentation and allow the render server to finish.
        XCTAssertEqual(CMTimebaseSetRate(timebase,rate:0),noErr)
        var displayed = [CVPixelBuffer]()
        let deadline = ContinuousClock.now + .seconds(4)
        repeat {
            displayed = host.eyes.compactMap { $0.video.sampleBufferRenderer.displayedPixelBuffer() }
            if displayed.count == 2 { break }
            try await Task.sleep(for:.milliseconds(25))
        } while ContinuousClock.now < deadline
        XCTAssertEqual(displayed.count,2,"Both real layer renderers must expose a presented frame")
        guard displayed.count == 2 else { return }
        let context = CIContext()
        let images = try displayed.map { buffer in
            let image = CIImage(cvPixelBuffer:buffer)
            for (stripe, bgra) in colors.enumerated() {
                let x = floor(image.extent.width * (CGFloat(stripe) + 0.5) / CGFloat(colors.count))
                let region = CGRect(x:x,y:floor(image.extent.midY),width:1,height:1)
                var rgba = [UInt8](repeating:0,count:4)
                rgba.withUnsafeMutableBytes { data in
                    context.render(image,toBitmap:data.baseAddress!,rowBytes:4,bounds:region,format:.RGBA8,colorSpace:CGColorSpaceCreateDeviceRGB())
                }
                for channel in 0..<3 {
                    XCTAssertLessThanOrEqual(abs(Int(rgba[channel])-Int(bgra[2-channel])),35,"Unexpected displayed stripe \(stripe)")
                }
            }
            return try XCTUnwrap(context.createCGImage(image,from:image.extent))
        }
        XCTAssertEqual(UIImage(cgImage:images[0]).pngData(),UIImage(cgImage:images[1]).pngData())
        for (i,image) in images.enumerated() { let attachment=XCTAttachment(image:UIImage(cgImage:image));attachment.name="Holo-displayed-eye-\(i)";attachment.lifetime = .keepAlways;add(attachment) }
        host.frame.size=CGSize(width:400,height:250);host.setNeedsLayout();host.layoutIfNeeded()
        XCTAssertEqual(host.eyes.map(\.frame),[CGRect(x:12,y:0,width:188,height:250), CGRect(x:200,y:0,width:188,height:250)])
    }
    @MainActor func testHeadsetKeepsEyeSizeWithoutACenterStripeAndMasksOnlyOuterCorners()throws {
        let eyes=SpatialEyeLayout.frames(size:CGSize(width:820,height:400),gap:20)
        XCTAssertEqual(eyes.map(\.width),[400,400]);XCTAssertEqual(eyes.map(\.height),[400,400])
        XCTAssertEqual(eyes[0].minX,10);XCTAssertEqual(eyes[0].maxX,410);XCTAssertEqual(eyes[1].minX,410);XCTAssertEqual(eyes[1].maxX,810)
        guard let device=MTLCreateSystemDefaultDevice() else { XCTFail("Metal required");return }
        let eye=SpatialHeadsetEye(device:device);eye.outerCorners=[.topLeft,.bottomLeft];eye.frame=CGRect(x:0,y:0,width:400,height:400);eye.layoutIfNeeded()
        let mask=try XCTUnwrap(eye.layer.mask as? CAShapeLayer),path=try XCTUnwrap(mask.path)
        XCTAssertEqual(mask.frame,eye.bounds,"The eye mask must cover the whole view instead of retaining zero-sized layer geometry")
        XCTAssertFalse(path.contains(CGPoint(x:1,y:1)))
        XCTAssertTrue(path.contains(CGPoint(x:399,y:1)),"The central seam must stay square, without an inner dark corner")
    }
}
