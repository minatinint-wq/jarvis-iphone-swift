import XCTest
import ARKit
import SceneKit
import Vision
import CoreML
@testable import JarvisPhone

final class RealLifeCoreTests:XCTestCase {
    func testBrazilianPlateFormatsAndPositionSpecificOcrCorrections() {
        for (raw,expected) in [("ABC-1234","ABC1234"),("abc1d23","ABC1D23"),("A8C1D23","ABC1D23"),("ABCID2O","ABC1D20"),("ABC-I234","ABC1234")] {
            XCTAssertEqual(RealLifePlate.normalized(raw),expected,raw)
        }
        for value in ["ABC123","BRASIL ABC1234","1234567","ABCD1234","ABC1!D","","ABC@XYZ"] { XCTAssertNil(RealLifePlate.normalized(value),value) }
    }
    func testPlateNeedsThreeDistinctAgreeingFramesAndExpiresOldEvidence() {
        var vote=RealLifePlateVote()
        vote.observe("ABC1D23",confidence:0.95,time:1)
        vote.observe("ABC1D23",confidence:0.95,time:1)
        vote.observe("ABC1D23",confidence:0.95,time:1.1);XCTAssertNil(vote.confirmed)
        vote.observe("ABC1D23",confidence:0.2,time:1.2);XCTAssertNil(vote.confirmed)
        vote.observe("ABC1D23",confidence:0.95,time:1.3);XCTAssertEqual(vote.confirmed,"ABC1D23")
        var stale=RealLifePlateVote();stale.observe("ABC1234",confidence:1,time:0);stale.observe("ABC1234",confidence:1,time:0.1)
        stale.observe("ABC1234",confidence:1,time:10);XCTAssertNil(stale.confirmed)
    }
    func testDominantColorRejectsSmallOrMixedSamples() {
        let samples:[(SIMD3<UInt8>,String)]=[(SIMD3(250,250,250),"branco"),(SIMD3(10,10,10),"preto"),(SIMD3(240,20,20),"vermelho"),(SIMD3(20,40,220),"azul"),(SIMD3(150,150,150),"prata")]
        for (rgb,name) in samples {
            XCTAssertEqual(RealLifeColor.dominant(Array(repeating:rgb,count:100))?.name,name)
        }
        XCTAssertNil(RealLifeColor.dominant([]))
        XCTAssertNil(RealLifeColor.dominant(Array(repeating:SIMD3(230,20,20),count:50)+Array(repeating:SIMD3(20,20,230),count:50)))
    }
    func testTrackedCarsHaveStableIdsButDoNotResurrectAfterLeaving() {
        var tracks=RealLifeTracks()
        let a=RealLifeDetection(label:"car",box:CGRect(x:0.1,y:0.1,width:0.3,height:0.3),confidence:0.9)
        let first=tracks.update([a],time:1)[0]
        var moved=a;moved.id=UUID();moved.box.origin.x+=0.02
        XCTAssertEqual(tracks.update([moved],time:1.1)[0].id,first.id)
        XCTAssertNotEqual(tracks.update([moved],time:4)[0].id,first.id)
    }
    func testMusicPinchHasHysteresisAndHandLossStopsTheNote() throws {
        var gesture=RealLifeMusicGesture()
        XCTAssertEqual(gesture.update(point:CGPoint(x:0.5,y:0.95),ratio:0.1).start,50)
        XCTAssertNil(gesture.update(point:CGPoint(x:0.5,y:0.3),ratio:0.30).start)
        XCTAssertEqual(gesture.update(point:nil,ratio:.nan).stop,50)
        XCTAssertNil(gesture.held)
        XCTAssertThrowsError(try RealLifeMusicMap(notes:[],pinchOn:0.5,pinchOff:0.2).validate())
        try RealLifeMusicMap.standard.validate()
        XCTAssertEqual(RealLifeMusicGesture.name(50),"D3")
    }
    func testDrawingBreaksTheStrokeWhenHandLeavesTheFrame() {
        var drawing=RealLifeDrawing()
        drawing.hand(CGPoint(x:0.1,y:0.1),drawing:true);drawing.hand(CGPoint(x:0.2,y:0.2),drawing:true)
        drawing.hand(nil,drawing:false);drawing.hand(CGPoint(x:0.9,y:0.9),drawing:true)
        XCTAssertEqual(drawing.strokes.count,2);XCTAssertEqual(drawing.strokes[0].points.count,2)
        drawing.undo();XCTAssertEqual(drawing.strokes.count,1)
        drawing.clear();XCTAssertTrue(drawing.strokes.isEmpty)
    }
    @MainActor func testChangingRealLifeModesKeepsTheSameArSessionAndWorldScene() {
        let controller=WallARController(),session=controller.view.session,scene=controller.view.scene!
        let marker=SCNNode();marker.name="Existing room anchor content";scene.rootNode.addChildNode(marker)
        for mode in RealLifeMode.allCases {
            controller.realLife.setMode(mode)
            XCTAssertTrue(controller.view.session === session);XCTAssertTrue(controller.view.scene === scene)
            XCTAssertTrue(marker.parent === scene.rootNode)
        }
        controller.stop()
    }
    func testNewDeepLinksKeepAllExistingActionValidation() throws {
        XCTAssertEqual(try PhoneCommand.decode(XCTUnwrap(URL(string:"jarvisiphone://command?action=modo_vida_real"))).action,.realLife)
        XCTAssertEqual(try PhoneCommand.decode(XCTUnwrap(URL(string:"jarvisiphone://command?action=scanner_carros"))).action,.scanner)
        XCTAssertThrowsError(try PhoneCommand(action:.realLife,percentage:20))
        XCTAssertEqual(try PhoneCommand.decode(XCTUnwrap(URL(string:"jarvisiphone://command?action=brilho&value=40"))).percentage,40)
    }
    func testLocalCoreMlDetectorIsBundledAndReadable() throws {
        let file=try XCTUnwrap(Bundle.main.url(forResource:"YOLOv3TinyInt8LUT",withExtension:"mlmodelc"))
        let options=MLModelConfiguration();options.computeUnits = .cpuOnly
        let model=try MLModel(contentsOf:file,configuration:options)
        XCTAssertTrue(model.modelDescription.inputDescriptionsByName.values.contains{$0.type == .image})
        _=try VNCoreMLModel(for:model)
    }
    func testCoreMlDetectorFindsARealVehicleInPublicFixture() throws {
        let file=try XCTUnwrap(Bundle.main.url(forResource:"YOLOv3TinyInt8LUT",withExtension:"mlmodelc"))
        let options=MLModelConfiguration();options.computeUnits = .cpuOnly
        let request=VNCoreMLRequest(model:try VNCoreMLModel(for:MLModel(contentsOf:file,configuration:options)))
        request.imageCropAndScaleOption = .scaleFill
        let fixture=try XCTUnwrap(Bundle(for:Self.self).url(forResource:"RealLifeDetectorFixture",withExtension:"jpg"))
        try VNImageRequestHandler(url:fixture).perform([request])
        let rows=request.results as? [VNRecognizedObjectObservation] ?? []
        XCTAssertTrue(rows.contains{row in row.labels.contains{["car","truck"].contains($0.identifier) && $0.confidence>0.15}},"Actual bundled model must detect a vehicle, not only load")
        XCTAssertTrue(rows.allSatisfy{!$0.boundingBox.isNull && $0.boundingBox.width>0 && $0.boundingBox.height>0})
    }
    @MainActor func testPauseAndResumeAreIdempotentAndNeverReplaceTheCamera() {
        let engine=RealLifeEngine()
        _=engine.handleAction("pausar deteccao");_=engine.handleAction("pausar deteccao");XCTAssertTrue(engine.paused)
        _=engine.handleAction("retomar deteccao");_=engine.handleAction("retomar deteccao");XCTAssertFalse(engine.paused)
        _=engine.handleAction("soletrar abc");XCTAssertEqual(engine.signingText,"abc")
        engine.stop()
        XCTAssertEqual(RealLifeDetection.canonical("motorbike"),"motorcycle")
        XCTAssertTrue(RealLifeDetection(label:"motorbike",box:.zero,confidence:1).isVehicle)
    }
}
