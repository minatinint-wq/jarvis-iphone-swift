import XCTest
import ARKit
import SceneKit
import Vision
import CoreML
import SwiftUI
@testable import JarvisPhone

final class RealLifeCoreTests:XCTestCase {
    func testAutomaticAirStringsCreateAndPluckWithoutSwitchingModes() throws {
        var board=AirStringBoard();board.mode = .automatic
        let a=CGPoint(x:0.2,y:0.35),b=CGPoint(x:0.65,y:0.35)
        _=board.consume(point:a,pinchRatio:0.8,time:1)
        _=board.consume(point:a,pinchRatio:0.1,time:1.05)
        _=board.consume(point:a,pinchRatio:0.1,time:1.15)
        XCTAssertEqual(board.anchor,a)
        for (x,t) in [(0.3,1.20),(0.45,1.25),(0.65,1.30)] { _=board.consume(point:CGPoint(x:x,y:0.35),pinchRatio:0.1,time:t) }
        _=board.consume(point:b,pinchRatio:0.8,time:1.35)
        XCTAssertTrue(board.consume(point:b,pinchRatio:0.8,time:1.44).isEmpty)
        XCTAssertEqual(board.strings.count,1);XCTAssertNil(board.anchor)
        let midpoint=CGPoint(x:0.425,y:0.35),pull=CGPoint(x:0.425,y:0.46)
        _=board.consume(point:midpoint,pinchRatio:0.8,time:1.6)
        _=board.consume(point:midpoint,pinchRatio:0.1,time:1.65)
        _=board.consume(point:midpoint,pinchRatio:0.1,time:1.75)
        XCTAssertNotNil(board.held)
        _=board.consume(point:pull,pinchRatio:0.1,time:1.8)
        _=board.consume(point:pull,pinchRatio:0.8,time:1.85)
        let plucks=board.consume(point:pull,pinchRatio:0.8,time:1.94)
        XCTAssertEqual(plucks.count,1);XCTAssertEqual(plucks.first?.note,board.strings.first?.note)
        XCTAssertEqual(board.strings.count,1,"Pulling an existing string must not create another")
        XCTAssertTrue(board.consume(point:pull,pinchRatio:0.8,time:2).isEmpty)
    }
    @MainActor func testAWindowReservesTheHandAndTrackingLossCancelsStringCreation() {
        let engine=RealLifeEngine();defer { engine.stop() }
        let size=CGSize(width:400,height:400)
        func hand(_ x:Double,_ ratio:Double,_ time:Double)->SpatialHandSample { .init(point:CGPoint(x:x,y:160),ratio:ratio,menuPose:false,pointing:false,time:time) }
        for (x,r,t) in [(80.0,0.8,1.0),(80,0.1,1.05),(80,0.1,1.15),(160,0.1,1.2),(240,0.8,1.3),(240,0.8,1.4)] {
            engine.ambientHand(hand(x,r,t),size:size,blocked:true)
        }
        XCTAssertTrue(engine.airStrings.strings.isEmpty);XCTAssertFalse(engine.airStringGestureActive)
        engine.ambientHand(hand(80,0.8,2),size:size,blocked:false)
        engine.ambientHand(hand(80,0.1,2.05),size:size,blocked:false)
        engine.ambientHand(hand(80,0.1,2.15),size:size,blocked:false)
        XCTAssertTrue(engine.airStringGestureActive)
        engine.ambientHand(nil,size:size,blocked:false)
        engine.ambientHand(hand(240,0.8,2.3),size:size,blocked:false)
        XCTAssertTrue(engine.airStrings.strings.isEmpty);XCTAssertFalse(engine.airStringGestureActive)
    }
    @MainActor func testIdentificationKeepsTheCurrentHandToolAndSharedWorld() {
        let controller=WallARController();defer { controller.stop() }
        let session=controller.view.session,world=controller.view.scene
        for mode in [RealLifeMode.sketch,.libras,.translate,.camera] {
            controller.realLife.setMode(mode)
            let row=RealLifeDetection(label:"bottle",box:CGRect(x:0.35,y:0.2,width:0.3,height:0.6),confidence:0.95)
            controller.realLife.receiveDetections([row])
            controller.realLife.requestIdentification(kind:"objeto")
            XCTAssertEqual(controller.realLife.mode,mode)
            XCTAssertEqual(controller.realLife.detections.first?.id,row.id)
            XCTAssertTrue(controller.view.session === session);XCTAssertTrue(controller.view.scene === world)
            XCTAssertTrue(mode.identifiesObjects)
        }
        XCTAssertFalse(RealLifeMode.cars.capturesHands);XCTAssertFalse(RealLifeMode.translate.capturesHands)
        XCTAssertGreaterThanOrEqual(RealLifeMode.libras.frameInterval,1,"Background classification must leave time for the hands")
    }
    func testMultipleAutomaticObjectCardsStaySeparateInsideBothVREyes() {
        let central=RealLifeDetection(label:"bottle",box:CGRect(x:0.4,y:0.3,width:0.2,height:0.4),confidence:0.9)
        let side=RealLifeDetection(label:"chair",box:CGRect(x:0.05,y:0.1,width:0.2,height:0.3),confidence:0.99)
        XCTAssertTrue(RealLifeHUDLayout.entries([],size:CGSize(width:400,height:400),headset:true).isEmpty)
        let rows=[side,central]+(0..<4).map { index in RealLifeDetection(label:"laptop",box:CGRect(x:0.1+Double(index)*0.2,y:0.65,width:0.12,height:0.2),confidence:0.85) }
        for (size,headset) in [(CGSize(width:390,height:844),false),(CGSize(width:400,height:400),true)] {
            let cards=RealLifeHUDLayout.entries(rows,size:size,headset:headset)
            XCTAssertEqual(cards.count,headset ? 4:6)
            XCTAssertTrue(cards.contains{$0.id==side.id},"Objects away from the center must receive automatic information too")
            for (index,card) in cards.enumerated() {
                XCTAssertTrue(CGRect(origin:.zero,size:size).contains(card.rect))
                for other in cards.dropFirst(index+1) { XCTAssertFalse(card.rect.intersects(other.rect),"Independent information cards must not cover each other") }
            }
            let reversed=RealLifeHUDLayout.entries(Array(rows.reversed()),size:size,headset:headset)
            XCTAssertEqual(cards.map(\.id),reversed.map(\.id),"Detector result ordering must not reshuffle the card assignments")
            XCTAssertEqual(cards.map(\.rect),reversed.map(\.rect))
        }
    }

    @MainActor func testRestoredOldForestCannotOverwriteANewCyberpunkRequest() {
        let key="jarvis.room.cyberpunk.v43",previous=UserDefaults.standard.object(forKey:key)
        defer { if let previous { UserDefaults.standard.set(previous,forKey:key) } else { UserDefaults.standard.removeObject(forKey:key) } }
        let controller=WallARController()
        let saved=SpatialScannedRoomRecord(anchor:UUID(),transform:SpatialArchive.values(matrix_identity_float4x4),sourceSHA256:String(repeating:"a",count:64),forest:true,kitchen:false,cyberpunk:false)
        controller.apply(.roomCyberpunk(true))
        let current=controller.roomRecordForRestoration(saved)
        XCTAssertEqual(current.cyberpunk,true);XCTAssertEqual(current.forest,true)
        XCTAssertEqual(current.anchor,saved.anchor);XCTAssertEqual(current.transform,saved.transform)
        controller.apply(.roomCyberpunk(false));XCTAssertEqual(controller.roomRecordForRestoration(saved).forest,false)
        controller.stop()
    }
    func testRoomRecoveryContinuesObservationWindowsUntilMatchedOrCancelled() {
        var cycle=SpatialRoomRecoveryCycle();XCTAssertNil(cycle.nextAttempt())
        cycle.start()
        XCTAssertEqual(cycle.nextAttempt(),1)
        XCTAssertEqual(cycle.nextAttempt(),2,"Missing geometry must trigger another window, not stop recovery")
        XCTAssertEqual(cycle.nextAttempt(),3,"An ambiguous fit must keep collecting references")
        cycle.matched();XCTAssertNil(cycle.nextAttempt())
        cycle.start();XCTAssertEqual(cycle.nextAttempt(),1);cycle.cancel();XCTAssertNil(cycle.nextAttempt())
        XCTAssertEqual(SpatialCaptureProfile.scanSeconds,8)
    }
    func testRecoveryStopsAfterThreeWindowsAndRequiresAnExplicitRestart() {
        var cycle=SpatialRoomRecoveryCycle();cycle.start()
        XCTAssertEqual([cycle.nextAttempt(),cycle.nextAttempt(),cycle.nextAttempt()],[1,2,3])
        for _ in 0..<1000 { XCTAssertNil(cycle.nextAttempt()) }
        XCTAssertFalse(cycle.active);XCTAssertTrue(cycle.exhausted)
        cycle.cancel();XCTAssertTrue(cycle.exhausted,"View cleanup cannot restart an exhausted scan")
        cycle.start();XCTAssertFalse(cycle.exhausted);XCTAssertEqual(cycle.nextAttempt(),1)
        _=cycle.nextAttempt();_=cycle.nextAttempt();cycle.matched()
        XCTAssertFalse(cycle.exhausted,"A successful third window is not a timeout")
    }
    func testUnrecognizedSavedMapCanFallBackOnceButConfirmedSceneNeverResets() {
        var continuity=SpatialProjectionContinuity()
        XCTAssertTrue(continuity.shouldReleaseUnlocalizedSavedMap(hasSavedMap:true,suspended:false))
        XCTAssertFalse(continuity.shouldReleaseUnlocalizedSavedMap(hasSavedMap:true,suspended:true),"The same failed archive cannot start a reset loop")
        XCTAssertFalse(continuity.shouldReleaseUnlocalizedSavedMap(hasSavedMap:false,suspended:false))
        XCTAssertTrue(continuity.update(localized:true))
        _=continuity.update(localized:false)
        XCTAssertFalse(continuity.shouldReleaseUnlocalizedSavedMap(hasSavedMap:true,suspended:false),"Keep a scene that was physically localized, including during tracking dips")
    }

    func testProjectionKeepsTheConfirmedWorldAcrossTrackingDipsUntilExplicitReset() {
        var projection=SpatialProjectionContinuity()
        XCTAssertFalse(projection.update(localized:false),"A fresh unresolved map is not a located room")
        XCTAssertTrue(projection.update(localized:true))
        for _ in 0..<120 { XCTAssertTrue(projection.update(localized:false),"Keep already loaded scene nodes while references recover") }
        projection.reset();XCTAssertFalse(projection.update(localized:false))
    }
    func testRememberedScenePreservesRoomObjectsAndPanelsButLegacyMapsStayNeutral() throws {
        let room=SpatialRoom(id:UUID(),name:"Quarto",origin:SpatialArchive.values(matrix_identity_float4x4))
        let object=SpatialObjectRecord(id:UUID(),model:"animated_robot",room:room.id,anchor:UUID(),localTransform:room.origin,scale:0.4,updated:Date())
        let scanned=SpatialScannedRoomRecord(anchor:UUID(),transform:room.origin,sourceSHA256:String(repeating:"a",count:64),forest:true,kitchen:false,cyberpunk:true)
        var archive=SpatialArchive(world:UUID(),rooms:[room],objects:[object],panel:.init(anchor:UUID(),module:"spotify",scale:0.5),desktop:.init(anchor:UUID(),scale:0.7),map:Data([1,2,3]),saved:Date(),scannedRoom:scanned)
        XCTAssertTrue(archive.entryState.objects.isEmpty);XCTAssertEqual(archive.entryState.scannedRoom?.forest,false)
        archive.rememberScene=true
        let decoded=try JSONDecoder().decode(SpatialArchive.self,from:JSONEncoder().encode(archive)),restored=decoded.entryState
        XCTAssertEqual(restored.map,archive.map);XCTAssertEqual(restored.objects.first?.anchor,object.anchor)
        XCTAssertEqual(restored.panel?.module,"spotify");XCTAssertNotNil(restored.desktop)
        XCTAssertEqual(restored.scannedRoom?.cyberpunk,true);XCTAssertEqual(restored.scannedRoom?.forest,true)
        XCTAssertEqual(restored.scannedRoom?.transform,room.origin)
        XCTAssertTrue(restored.mappingOnly.objects.isEmpty);XCTAssertEqual(restored.mappingOnly.rememberScene,false)
    }
    @MainActor func testCyberpunkSelectionReturnsFromImageLensWithoutReplacingWorld() {
        let cyberKey="jarvis.room.cyberpunk.v43",before=UserDefaults.standard.object(forKey:cyberKey)
        defer { if let before { UserDefaults.standard.set(before,forKey:cyberKey) } else { UserDefaults.standard.removeObject(forKey:cyberKey) } }
        let controller=WallARController(),session=controller.view.session,scene=controller.view.scene
        let existing=SCNNode();scene.rootNode.addChildNode(existing)
        controller.realLife.setMode(.cars);controller.apply(.roomCyberpunk(true))
        XCTAssertEqual(controller.realLife.mode,.vision);XCTAssertTrue(controller.environmentRequested)
        XCTAssertTrue(controller.view.session === session);XCTAssertTrue(controller.view.scene === scene);XCTAssertTrue(existing.parent === scene.rootNode)
        XCTAssertTrue(controller.spatial.rememberScene)
        XCTAssertFalse(WallARCommand.headset(true).requiresSpatialWorkspace,"Putting on VR must not close Libras or strings")
        controller.stop()
    }
    @MainActor func testIdentificationWaitsForLidarPriorityThenResumesItsOwnDeadline() async throws {
        let engine=RealLifeEngine();defer { engine.stop() }
        engine.setSpatialCapturePriority(true);engine.requestIdentification()
        try await Task.sleep(for:.milliseconds(4150))
        XCTAssertNil(engine.identificationReply);XCTAssertTrue(engine.identification.contains("quarto"))
        engine.setSpatialCapturePriority(false)
        try await Task.sleep(for:.milliseconds(4150))
        XCTAssertNotNil(engine.identificationReply,"Recognition must resume after the room reading finishes")
    }
    func testCroppedIndexCanKeepAnObservedPointerWithoutInventingACompleteHand() {
        var confidence=[Float](repeating:0,count:21)
        for index in [5,6,8] { confidence[index]=0.9 }
        XCTAssertTrue(HandPoseInput.partialPointer(confidence));XCTAssertFalse(HandPoseInput.recognizable(confidence))
        confidence[8]=0.2;XCTAssertFalse(HandPoseInput.partialPointer(confidence))
        XCTAssertFalse(HandPoseInput.partialPointer([0.9,0.9,0.9]))
        let points:[CGPoint?]=(0..<21).map{index in [5,6,8].contains(index) ? CGPoint(x:100,y:CGFloat(200-index*10)) : nil}
        XCTAssertFalse(SpatialHandMath.pointing(points));XCTAssertFalse(SpatialHandMath.openPalm(points));XCTAssertFalse(SpatialHandMath.closedFist(points))
    }
    func testIdentificationSpeaksOnlyRecognizedClassesAndFiltersRequestedCategory() {
        func row(_ label:String,_ confidence:Float)->RealLifeDetection {
            var value=RealLifeDetection(label:label,box:CGRect(x:0.2,y:0.3,width:0.2,height:0.3),confidence:confidence)
            value.plate="ABC1234";return value
        }
        let values=[row("dog",0.9),row("chair",0.8),row("truck",0.85),row("cat",0.2),row("imaginary species",0.99)]
        XCTAssertEqual(RealLifeDetection.spokenSummary(values,kind:"animal"),"Identifiquei: Cachorro.")
        XCTAssertEqual(RealLifeDetection.spokenSummary(values,kind:"veiculo"),"Identifiquei: Caminhão.")
        let summary=RealLifeDetection.spokenSummary(values)
        XCTAssertTrue(summary.contains("Cadeira"));XCTAssertFalse(summary.contains("ABC1234"));XCTAssertFalse(summary.contains("Gato"));XCTAssertFalse(summary.contains("imaginary"))
        XCTAssertTrue(RealLifeDetection.spokenSummary([]).contains("não consegui"))
        for value in ["Jarvis, o que é isso?","Jarvis, identifica","Oi Jarvis, qual é esse bicho?","Jarvis, qual esse carro?"] {
            XCTAssertNotNil(PhoneVoiceControl.wakeBody(value))
        }
    }
    func testRequestedWeatherAliasesRemainForecastQueriesAndNeverCameraCommands() {
        for text in ["Jarvis, como tá o tempo hoje?","Jarvis, como está o clima hoje?","Jarvis, vai chover amanhã?"] {
            let words=PhoneVoiceControl.wakeBody(text) ?? ""
            guard case .weather = PhoneAlmanac.request(words) else { XCTFail(text);continue }
            XCTAssertNil(RealLifeMode.command(words))
        }
    }
    @MainActor func testUnifiedOverlayRendersModesAndSigningWithoutStartingAnotherCamera() async throws {
        let engine=RealLifeEngine(),assistant=RemoteAssistant()
        let scene=try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let previous=scene.windows.first(where: \.isKeyWindow)
        let window=UIWindow(windowScene:scene);window.frame=CGRect(x:0,y:0,width:428,height:850)
        let host=UIHostingController(rootView:ZStack {
            Color(red:0.07,green:0.10,blue:0.12)
            RealLifeOverlay(engine:engine,assistant:assistant,headset:false,clean:false)
        })
        window.rootViewController=host;window.makeKeyAndVisible()
        defer { engine.stop();window.isHidden=true;previous?.makeKeyAndVisible() }
        for mode in [RealLifeMode.vision,.libras,.strings,.sketch] {
            engine.setMode(mode)
            if mode == .vision { engine.requestIdentification() }
            if mode == .libras { engine.signingText="ABC" }
            host.view.frame=window.bounds;host.view.layoutIfNeeded()
            try await Task.sleep(for:.milliseconds(450))
            let image=UIGraphicsImageRenderer(size:window.bounds.size).image { _ in
                host.view.drawHierarchy(in:window.bounds,afterScreenUpdates:true)
            }
            let bytes=try XCTUnwrap(image.cgImage?.dataProvider?.data)
            XCTAssertGreaterThan(Set(Data(bytes:CFDataGetBytePtr(bytes)!,count:CFDataGetLength(bytes))).count,30)
            let attachment=XCTAttachment(image:image);attachment.name="VidaReal-47-\(mode.rawValue)";attachment.lifetime = .keepAlways;add(attachment)
        }
    }
    @MainActor func testIdentificationHudIsRepeatedInBothVrEyeViewports() async throws {
        let engine=RealLifeEngine(),assistant=RemoteAssistant()
        let scene=try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let previous=scene.windows.first(where: \.isKeyWindow)
        let window=UIWindow(windowScene:scene);window.frame=CGRect(x:0,y:0,width:1440,height:700)
        let host=UIHostingController(rootView:ZStack { Color.black;RealLifeOverlay(engine:engine,assistant:assistant,headset:true,clean:true) }.ignoresSafeArea())
        window.rootViewController=host;window.makeKeyAndVisible()
        defer { engine.stop();window.isHidden=true;previous?.makeKeyAndVisible() }
        engine.requestIdentification();host.view.frame=window.bounds;host.view.layoutIfNeeded()
        try await Task.sleep(for:.milliseconds(450))
        let format=UIGraphicsImageRendererFormat();format.scale=1
        let image=UIGraphicsImageRenderer(size:window.bounds.size,format:format).image { _ in host.view.drawHierarchy(in:window.bounds,afterScreenUpdates:true) }
        let cg=try XCTUnwrap(image.cgImage),eyes=SpatialEyeLayout.frames(size:window.bounds.size)
        for eye in eyes {
            let crop=UIGraphicsImageRenderer(size:eye.size,format:format).image { _ in
                UIImage(cgImage:cg).draw(at:CGPoint(x:-eye.minX,y:-eye.minY))
            }
            let bytes=try XCTUnwrap(crop.cgImage?.dataProvider?.data)
            XCTAssertGreaterThan(Set(Data(bytes:CFDataGetBytePtr(bytes)!,count:CFDataGetLength(bytes))).count,30,"Each eye must actually contain the identification HUD")
        }
        let attachment=XCTAttachment(image:image);attachment.name="VidaReal-47-VR-identification-both-eyes";attachment.lifetime = .keepAlways;add(attachment)
    }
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
        let controller=WallARController(),session=controller.view.session,scene=controller.view.scene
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
        XCTAssertTrue(rows.contains{row in row.labels.contains{$0.identifier == "dog" && $0.confidence>0.15}},"Actual bundled model must also recognize an animal")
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
