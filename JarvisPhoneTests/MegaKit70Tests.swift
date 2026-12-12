import XCTest
import ARKit
import Metal
import UIKit
import AVFoundation
import ShazamKit
@testable import JarvisPhone

final class MegaKit70Tests:XCTestCase {
    private func visiblePixels(_ image:UIImage)->Int {
        var bytes=[UInt8](repeating:0,count:48*48*4)
        guard let source=image.cgImage else{return 0}
        bytes.withUnsafeMutableBytes { raw in
            guard let ctx=CGContext(data:raw.baseAddress,width:48,height:48,bitsPerComponent:8,bytesPerRow:48*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else{return}
            ctx.draw(source,in:CGRect(x:0,y:0,width:48,height:48))
        }
        var count=0
        for index in stride(from:0,to:bytes.count,by:4) {
            let red=Int(bytes[index]),green=Int(bytes[index+1]),blue=Int(bytes[index+2])
            if red>40 || green>40 || blue>40 {count+=1}
        }
        return count
    }
    func testBluetoothPCMIsConvertedForFingerprintingWithoutAnotherMicrophone() throws {
        let file=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".shazamcatalog")
        let processor=try MegaAudioProcessor70(recording:true,custom:true,file:file)
        let format=try XCTUnwrap(AVAudioFormat(commonFormat:.pcmFormatInt16,sampleRate:16000,channels:2,interleaved:false))
        let input=try XCTUnwrap(AVAudioPCMBuffer(pcmFormat:format,frameCapacity:800));input.frameLength=800
        if let channels=input.int16ChannelData {for c in 0..<2 {for i in 0..<800 {channels[c][i]=Int16(sin(Double(i)*0.1)*4000)}}}
        let output=try processor.normalized48(input)
        XCTAssertEqual(output.format.sampleRate,48000);XCTAssertEqual(output.format.channelCount,1)
        XCTAssertGreaterThan(output.frameLength,2000);XCTAssertLessThanOrEqual(output.frameLength,2464)
    }
    func testRecordedCustomFingerprintPersistsAsAnAppleCatalogue() throws {
        let file=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".shazamcatalog")
        defer{try? FileManager.default.removeItem(at:file)}
        let processor=try MegaAudioProcessor70(recording:true,custom:true,file:file)
        let format=try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate:48000,channels:1))
        let input=try XCTUnwrap(AVAudioPCMBuffer(pcmFormat:format,frameCapacity:485000));input.frameLength=485000
        let samples=try XCTUnwrap(input.floatChannelData?[0])
        for i in 0..<485000 {let t=Double(i)/48000;samples[i]=Float(sin(2 * .pi*(220*t+110*t*t))*0.2+sin(2 * .pi*(701*t+31*t*t))*0.15)}
        var reply="";processor.result={text,_ in reply=text};processor.append(input)
        XCTAssertTrue(reply.hasPrefix("Trecho cadastrado"),reply)
        XCTAssertGreaterThan(try Data(contentsOf:file).count,100)
        let catalog=SHCustomCatalog();XCTAssertNoThrow(try catalog.add(from:file))
    }
    @MainActor func testRealBundledMuseumModelLoadsAndRenders() async throws {
        let file=try XCTUnwrap(Bundle.main.url(forResource:"Mega70_triceratops",withExtension:"usdz"))
        let specimen=try await MegaGeometry70.model(file)
        let scene=SCNScene();scene.background.contents=UIColor(red:0.015,green:0.025,blue:0.04,alpha:1)
        scene.rootNode.addChildNode(specimen)
        let camera=SCNNode();camera.camera=SCNCamera();camera.camera?.zNear=0.01;camera.camera?.zFar=30;camera.position=SCNVector3(0.45,0.28,0.62);camera.look(at:SCNVector3(0,0.12,0));scene.rootNode.addChildNode(camera)
        let light=SCNNode();light.light=SCNLight();light.light?.type = .omni;light.light?.intensity=1300;light.position=SCNVector3(0.5,1,1);scene.rootNode.addChildNode(light)
        let ambient=SCNNode();ambient.light=SCNLight();ambient.light?.type = .ambient;ambient.light?.intensity=450;scene.rootNode.addChildNode(ambient)
        let renderer=SCNRenderer(device:try XCTUnwrap(MTLCreateSystemDefaultDevice()),options:nil);renderer.scene=scene;renderer.pointOfView=camera
        renderer.prepare(scene,shouldAbortBlock:nil)
        let image=renderer.snapshot(atTime:0,with:CGSize(width:960,height:720),antialiasingMode:.multisampling4X)
        let attachment=XCTAttachment(image:image);attachment.name="MEGAKIT70-REAL-SMITHSONIAN-TRICERATOPS";attachment.lifetime = .keepAlways;add(attachment)
        XCTAssertEqual(image.size.width,960)
        XCTAssertGreaterThan(visiblePixels(image),20,"The actual specimen must be visible, not just an empty scene.")
        XCTAssertFalse(specimen.childNodes.isEmpty)
    }
    func testAllThirtyFiveEntriesHaveStableUniqueIDs() {
        let entries=MegaCommand70.entries
        XCTAssertEqual(entries.count,35);XCTAssertEqual(Set(entries.map(\.id)).count,35)
        XCTAssertEqual(entries.compactMap(\.power).count,14);XCTAssertEqual(entries.compactMap(\.integration).count,21)
        XCTAssertEqual(entries.map(\.number),Array(1...35))
        XCTAssertTrue(entries.allSatisfy{!$0.title.isEmpty})
    }
    func testAllPowerNamesRouteWithVoiceAndAccents() {
        for power in Power70.allCases {
            XCTAssertEqual(MegaCommand70.parse("Jarvis, ativar "+power.title),.power(power),power.rawValue)
            for alias in power.aliases {XCTAssertEqual(MegaCommand70.parse("poder "+alias),.power(power))}
        }
    }
    func testNumberedIntegrationsAndCatalogueActions() {
        for n in 1...21 {XCTAssertEqual(MegaCommand70.parse("integração \(n) teste"),.item(n+14,"teste"))}
        for n in 1...35 {XCTAssertEqual(MegaCommand70.parse("megakit item \(n)"),.item(n,""))}
        XCTAssertNil(MegaCommand70.parse("megakit item 36"));XCTAssertNil(MegaCommand70.parse("integração 22"))
        XCTAssertEqual(MegaCommand70.parse("confirmar ação do kit"),.confirm)
    }
    func testNegatedOrUnrelatedRequestsDoNotActivatePowers() {
        for value in ["não ativar repulsor","nunca abrir poderes","qual é esse carro","ligar a cafeteira","desligar sincronização","me fale sobre poderes","mostre uma série sobre fogo"] {XCTAssertNil(MegaCommand70.parse(value),value)}
    }
    func testOpaqueChoiceSurvivesExistingSpeechNormalization() {
        let id="ab012345678901234567890123456789"
        XCTAssertEqual(MegaCommand70.parse("megakit escolher "+id),.choose(id))
        XCTAssertNil(MegaCommand70.parse("megakit escolher https://example.com"))
    }
    func testClosedPinchAtActivationCannotShoot() {
        var g=PowerGesture70()
        XCTAssertFalse(g.update(ratio:0.1,time:1,blocked:false));XCTAssertFalse(g.update(ratio:0.7,time:1.3,blocked:false))
    }
    func testDeliberateChargeAndReleaseFiresOnce() {
        var g=PowerGesture70()
        XCTAssertFalse(g.update(ratio:0.7,time:1,blocked:false))
        XCTAssertFalse(g.update(ratio:0.1,time:1.1,blocked:false))
        XCTAssertFalse(g.update(ratio:0.1,time:1.3,blocked:false))
        XCTAssertTrue(g.update(ratio:0.7,time:1.4,blocked:false))
        XCTAssertFalse(g.update(ratio:0.7,time:1.5,blocked:false))
    }
    func testHandLossAndInterfaceEntryCancelWithoutReleaseFire() {
        for blocked in [true,false] {
            var g=PowerGesture70();_=g.update(ratio:0.7,time:1,blocked:false);_=g.update(ratio:0.1,time:1.1,blocked:false)
            XCTAssertFalse(g.update(ratio:blocked ? 0.1:nil,time:1.2,blocked:blocked))
            XCTAssertFalse(g.update(ratio:0.7,time:1.3,blocked:false))
        }
    }
    func testStaleOrNonfiniteHandCannotShoot() {
        var g=PowerGesture70();_=g.update(ratio:0.7,time:1,blocked:false);_=g.update(ratio:0.1,time:1.1,blocked:false)
        XCTAssertFalse(g.update(ratio:0.7,time:2,blocked:false))
        XCTAssertFalse(g.update(ratio:.nan,time:2.1,blocked:false));XCTAssertFalse(g.update(ratio:0.1,time:.infinity,blocked:false))
    }
    func testLocalEndpointsCannotLeakTokensToPublicOrCredentialURLs() {
        for u in ["http://192.168.15.20","http://homeassistant.local:8123","https://10.0.0.2"] {XCTAssertNotNil(MegaNetwork70.localBase(u))}
        for u in ["https://example.com","http://192.168.999.1","http://user:password@192.168.1.2","file:///etc/hosts","http://192.168.1.2?token=secret"] {XCTAssertNil(MegaNetwork70.localBase(u))}
    }
    @MainActor func testMappedFootprintRejectsOutsideCorners() {
        let polygon:[SIMD2<Float>]=[SIMD2(-1,-1),SIMD2(1,-1),SIMD2(1,1),SIMD2(-1,1)]
        XCTAssertTrue(PowerScene70.inside70(SIMD2(0,0),polygon:polygon))
        XCTAssertFalse(PowerScene70.inside70(SIMD2(1.2,0),polygon:polygon))
        XCTAssertFalse(PowerScene70.inside70(SIMD2(.nan,0),polygon:polygon))
        XCTAssertFalse(PowerScene70.inside70(SIMD2(0,0),polygon:[]))
    }
    @MainActor func testKitDoesNotFireWhilePointingAtAnExistingInterface() {
        let view=ARSCNView(frame:CGRect(x:0,y:0,width:390,height:844));view.scene=SCNScene()
        let power=PowerScene70(view:view);power.select(.repulsor)
        let count=view.scene.rootNode.childNodes.count
        let sample=SpatialHandSample(point:CGPoint(x:100,y:100),ratio:0.1,menuPose:false,pointing:false,time:1)
        XCTAssertFalse(power.hand(sample,blocked:true,stable:true));XCTAssertEqual(view.scene.rootNode.childNodes.count,count)
        power.clear()
    }
    @MainActor func testMissingMolecularCoordinatesFailExplicitly() {
        XCTAssertThrowsError(try MegaGeometry70.molecule([:]))
        XCTAssertThrowsError(try MegaGeometry70.molecule(["atoms":["aid":[1],"element":[6]],"coords":[]]))
    }
    @MainActor func testTerrainIsAn81VertexGridWithoutInventedBuildings() {
        let node=MegaGeometry70.terrain(Array(repeating:10,count:81),latitude:-23.5)
        XCTAssertEqual(node.geometry?.sources(for:.vertex).first?.vectorCount,81)
        XCTAssertEqual(node.geometry?.elements.first?.primitiveCount,128)
        XCTAssertTrue(node.childNodes.isEmpty)
    }
    @MainActor func testPhysicalActionNeedsExplicitConfirmation() {
        let kit=MegaKitService70();var called=false
        kit.confirm("Ligar luz"){called=true}
        XCTAssertFalse(called)
        _=kit.handle("cancelar ação do kit");XCTAssertFalse(called)
        _=kit.handle("confirmar ação do kit");XCTAssertFalse(called)
        kit.confirm("Ligar luz"){called=true};_=kit.handle("confirmar ação do kit");XCTAssertTrue(called)
    }
    @MainActor func testExpiredPhysicalConfirmationCannotRunFromVoiceOrOldCard() {
        let kit=MegaKitService70();var called=false
        kit.confirm("Ligar luz"){called=true};let old=kit.choices[0]
        kit.confirmationDeadline = .distantPast
        old.run();XCTAssertFalse(called)
        _=kit.handle("confirmar ação do kit");XCTAssertFalse(called)
    }
    @MainActor func testVoiceIntegrationOpensExistingCatalogueWithoutTouch() {
        let kit=MegaKitService70();var opened=0;kit.onMenu={opened+=1}
        XCTAssertTrue(kit.handle("abrir museu"));XCTAssertEqual(opened,1);kit.stop()
    }
    @MainActor func testPortraitReferenceImagesKeepTheirAspectRatio() throws {
        let image=UIGraphicsImageRenderer(size:CGSize(width:100,height:200)).image{ctx in UIColor.cyan.setFill();ctx.fill(CGRect(x:0,y:0,width:100,height:200))}
        let file=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".jpg")
        try XCTUnwrap(image.jpegData(compressionQuality:0.8)).write(to:file);defer{try? FileManager.default.removeItem(at:file)}
        let node=try MegaGeometry70.photograph(file),plane=try XCTUnwrap(node.childNodes.first?.geometry as? SCNPlane)
        XCTAssertEqual(plane.width/plane.height,0.5,accuracy:0.001);XCTAssertLessThanOrEqual(plane.height,0.6)
    }
    @MainActor func testPalmPowersRenderOnMetal() throws {
        let view=ARSCNView(frame:CGRect(x:0,y:0,width:320,height:320));view.scene=SCNScene()
        let factory=PowerScene70(view:view),device=try XCTUnwrap(MTLCreateSystemDefaultDevice())
        let powers:[Power70]=[.shield,.fire,.energy,.bow,.swarm,.whip]
        var images:[UIImage]=[]
        for power in powers {
            let scene=SCNScene();scene.background.contents=UIColor(red:0.015,green:0.025,blue:0.04,alpha:1);scene.rootNode.addChildNode(factory.palmPreview70(power))
            let camera=SCNNode();camera.camera=SCNCamera();camera.camera?.zNear=0.01;camera.camera?.zFar=30;camera.position=SCNVector3(0,0,0.85);scene.rootNode.addChildNode(camera)
            let renderer=SCNRenderer(device:device,options:nil);renderer.scene=scene;renderer.pointOfView=camera
            var image:UIImage?
            for frame in 0..<5 {image=renderer.snapshot(atTime:Double(frame)*0.15,with:CGSize(width:320,height:320),antialiasingMode:.multisampling4X)}
            images.append(try XCTUnwrap(image))
            XCTAssertGreaterThan(visiblePixels(try XCTUnwrap(image)),5,"Power did not render visible geometry: "+power.title)
        }
        let format=UIGraphicsImageRendererFormat();format.scale=1
        let atlas=UIGraphicsImageRenderer(size:CGSize(width:960,height:720),format:format).image{ctx in
            UIColor.black.setFill();ctx.fill(CGRect(x:0,y:0,width:960,height:720))
            for i in images.indices {let x=CGFloat(i%3)*320,y=CGFloat(i/3)*360;images[i].draw(in:CGRect(x:x,y:y,width:320,height:320));(powers[i].title as NSString).draw(at:CGPoint(x:x+12,y:y+326),withAttributes:[.font:UIFont.systemFont(ofSize:18),.foregroundColor:UIColor.cyan])}
        }
        let attachment=XCTAttachment(image:atlas);attachment.name="MEGAKIT70-PALM-POWERS-METAL";attachment.lifetime = .keepAlways;add(attachment)
        XCTAssertEqual(images.count,6);factory.clear()
    }
}
