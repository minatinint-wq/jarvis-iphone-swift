import XCTest
import CoreML
import Vision
import CoreImage
import SwiftUI
@testable import JarvisPhone

final class CarVisualTests:XCTestCase {
    func testGeneralARClassifiesCarsFromAutomaticCameraFramesWithoutACommand()throws {
        let folder=try XCTUnwrap(Bundle(for:Self.self).url(forResource:"CarVision",withExtension:nil))
        let image=try XCTUnwrap(CIImage(contentsOf:folder.appendingPathComponent("civic_test.jpg")))
        var pixels:CVPixelBuffer?
        XCTAssertEqual(CVPixelBufferCreate(nil,Int(image.extent.width),Int(image.extent.height),kCVPixelFormatType_32BGRA,[kCVPixelBufferCGImageCompatibilityKey:true,kCVPixelBufferCGBitmapContextCompatibilityKey:true] as CFDictionary,&pixels),kCVReturnSuccess)
        let buffer=try XCTUnwrap(pixels);CIContext().render(image,to:buffer)
        let processor=RealLifeFrameProcessor()
        var last:RealLifeFrameResult?
        for time in [1.0,2.1,3.2] {
            let done=expectation(description:"automatic frame")
            processor.submit(buffer,orientation:.up,transform:.identity,time:time,mode:.vision) { value in last=value;done.fulfill() }
            wait(for:[done],timeout:30)
        }
        let row=try XCTUnwrap(last?.detections.first{$0.label=="car"})
        XCTAssertEqual(row.carMatch?.name,"Honda Civic","The default AR pipeline, not only scanner mode, must enrich the automatic car box")
        XCTAssertNotNil(row.color)
    }
    @MainActor func testAutomaticARAnnouncesCarsWithoutOpeningScannerOrRequestingIdentification() {
        let engine=RealLifeEngine();defer { engine.stop() }
        XCTAssertEqual(engine.mode,.vision)
        var row=RealLifeDetection(label:"car",box:CGRect(x:0.1,y:0.1,width:0.8,height:0.6),confidence:0.9)
        row.carMatch=CarVisualMatch(key:"civic",brand:"Honda",model:"Civic",confidence:0.93,years:nil)
        engine.receiveDetections([row],time:10)
        XCTAssertEqual(engine.carAnnouncements.map(\.text),["Parece ser um Honda Civic."])
        let id=engine.carAnnouncements[0].id;engine.finishCarAnnouncement(id)
        engine.receiveDetections([row],time:11);XCTAssertTrue(engine.carAnnouncements.isEmpty)
    }
    @MainActor func testObjectColorsAndDeviceModelsComeFromVisibleEvidence()throws {
        let format=UIGraphicsImageRendererFormat();format.scale=1;format.opaque=true
        let solid=UIGraphicsImageRenderer(size:CGSize(width:240,height:160),format:format).image { _ in UIColor.red.setFill();UIBezierPath(rect:CGRect(x:0,y:0,width:240,height:160)).fill() }
        XCTAssertEqual(RealLifeFrameProcessor.bodyColor(try XCTUnwrap(solid.cgImage),vehicle:false),"vermelho")
        let label=UIGraphicsImageRenderer(size:CGSize(width:700,height:150),format:format).image { _ in
            UIColor.white.setFill();UIBezierPath(rect:CGRect(x:0,y:0,width:700,height:150)).fill()
            ("Samsung Galaxy A54" as NSString).draw(at:CGPoint(x:25,y:42),withAttributes:[.font:UIFont.systemFont(ofSize:46),.foregroundColor:UIColor.black])
        }
        let ocr=VNRecognizeTextRequest();ocr.recognitionLevel = .accurate;ocr.usesLanguageCorrection=false
        try VNImageRequestHandler(cgImage:try XCTUnwrap(label.cgImage)).perform([ocr])
        let reading=RealLifeDeviceText.read((ocr.results ?? []).compactMap{$0.topCandidates(1).first?.string})
        XCTAssertEqual(reading?.name,"Samsung Galaxy A54")
        XCTAssertEqual(RealLifeDeviceText.read(["iPhone 13 Pro Max"])?.name,"Apple iPhone 13 Pro Max")
        XCTAssertNil(RealLifeDeviceText.read(["13 Pro","hello world"]))
        XCTAssertNil(RealLifeDeviceText.read(["Samsung"])?.model,"Brand-only text must not invent a model")
        var votes=RealLifeDeviceVote();votes.observe(reading,time:1);XCTAssertNil(votes.confirmed)
        votes.observe(reading,time:2);XCTAssertEqual(votes.confirmed,reading)
        votes.observe(nil,time:3);XCTAssertNil(votes.confirmed)
    }
    func testExtraSceneCategoriesUseSupportedNativeIdentifiersAndRejectUncertainLabels()throws {
        let supported=try VNClassifyImageRequest().supportedIdentifiers()
        let mapped=supported.compactMap{RealLifeSceneTag.read($0,confidence:0.95)}
        XCTAssertGreaterThan(mapped.count,5,"Additional labels must exist in Apple's actual image classifier taxonomy")
        XCTAssertNil(RealLifeSceneTag.read("guitar",confidence:0.4))
        XCTAssertNil(RealLifeSceneTag.read("unverified_device_model",confidence:0.99))
        let attachment=XCTAttachment(data:try JSONSerialization.data(withJSONObject:mapped.map(\.name),options:.prettyPrinted),uniformTypeIdentifier:"public.json")
        attachment.name="SUPPORTED-EXTRA-OBJECTS";attachment.lifetime = .keepAlways;add(attachment)
    }
    @MainActor func testAskedCarModelWaitsForVisualConsensusAndDoesNotSpeakGenericCarFirst() {
        let engine=RealLifeEngine();defer { engine.stop() };engine.setMode(.cars);engine.requestIdentification(kind:"veiculo")
        var row=RealLifeDetection(label:"car",box:CGRect(x:0.1,y:0.2,width:0.8,height:0.5),confidence:0.9)
        engine.receiveDetections([row]);XCTAssertNil(engine.identificationReply);XCTAssertTrue(engine.carAnnouncements.isEmpty)
        row.carMatch=CarVisualMatch(key:"civic",brand:"Honda",model:"Civic",confidence:0.9,years:nil)
        engine.receiveDetections([row]);XCTAssertEqual(engine.carAnnouncements.count,1)
        XCTAssertEqual(engine.carAnnouncements[0].text,"Parece ser um Honda Civic.")
        XCTAssertNil(engine.identificationReply,"The explicit request must share the speech queue instead of speaking twice")
    }
    func testCatalogRejectsBackgroundAmbiguityAndMalformedScores()throws {
        let catalog=try CarVisualCatalog()
        XCTAssertEqual(catalog.labels.count,897)
        let car=try XCTUnwrap(catalog.labels.first{$0.className=="honda_civic_10th_gen"})
        let background=try XCTUnwrap(catalog.labels.first{$0.rarity=="BACKGROUND"})
        var logits=[Double](repeating:-20,count:897);logits[car.index]=20
        XCTAssertEqual(catalog.accepted(logits:logits)?.name,"Honda Civic")
        logits[background.index]=30;XCTAssertNil(catalog.accepted(logits:logits))
        XCTAssertNil(catalog.accepted(logits:[Double](repeating:0,count:897)))
        logits[0] = .nan;XCTAssertNil(catalog.accepted(logits:logits))
        XCTAssertNil(catalog.accepted(logits:[1,2,3]))
    }
    func testConsensusRequiresRepeatedFramesAndDoesNotBridgeARecognitionGap() {
        let match=CarVisualMatch(key:"civic",brand:"Honda",model:"Civic",confidence:0.9,years:nil)
        var vote=CarVisualConsensus();vote.observe(match,time:1);XCTAssertNil(vote.confirmed)
        vote.observe(nil,time:2);vote.observe(match,time:3);XCTAssertNil(vote.confirmed)
        vote.observe(match,time:3);XCTAssertNil(vote.confirmed,"The same frame must not confirm a car")
        vote.observe(match,time:10);XCTAssertNil(vote.confirmed,"A large gap must restart evidence")
        vote.observe(match,time:11);XCTAssertEqual(vote.confirmed?.name,"Honda Civic")
    }
    @MainActor func testCarAnnouncementsAreDeduplicatedAcrossTrackingIDsAndClearedOnExit() {
        let engine=RealLifeEngine();defer { engine.stop() };engine.setMode(.cars)
        let match=CarVisualMatch(key:"civic",brand:"Honda",model:"Civic",confidence:0.9,years:nil)
        var row=RealLifeDetection(label:"car",box:CGRect(x:0.1,y:0.2,width:0.8,height:0.5),confidence:0.9)
        row.carMatch=match;row.model=match.model
        engine.receiveDetections([row],time:10);XCTAssertEqual(engine.carAnnouncements.count,1)
        let id=engine.carAnnouncements[0].id;engine.finishCarAnnouncement(id)
        row.id=UUID();engine.receiveDetections([row],time:11)
        XCTAssertTrue(engine.carAnnouncements.isEmpty,"New detector ID for the same model must not chatter")
        engine.receiveDetections([row],time:75);XCTAssertEqual(engine.carAnnouncements.count,1)
        engine.setMode(.libras);XCTAssertTrue(engine.carAnnouncements.isEmpty)
    }
    func testRealCoreMLModelRecognizesCleanAndMotionBlurPhotosWithoutConfidentWrongNames()throws {
        let classifier=try CarVisualClassifier(computeUnits:.cpuOnly)
        let folder=try XCTUnwrap(Bundle(for:Self.self).url(forResource:"CarVision",withExtension:nil))
        let fixtures=try XCTUnwrap(try JSONSerialization.jsonObject(with:Data(contentsOf:folder.appendingPathComponent("fixtures.json"))) as? [[String:Any]])
        var accepted=0,rows:[[String:Any]]=[]
        for fixture in fixtures where fixture["split"] as? String == "test" {
            let file=try XCTUnwrap(fixture["file"] as? String),label=try XCTUnwrap(fixture["label"] as? String)
            let source=try XCTUnwrap(CIImage(contentsOf:folder.appendingPathComponent(file)))
            for radius in [0.0,3.0,5.0] {
                let image=radius==0 ? source:source.clampedToExtent().applyingFilter("CIMotionBlur",parameters:[kCIInputRadiusKey:radius,kCIInputAngleKey:0.4]).cropped(to:source.extent)
                let input=try XCTUnwrap(classifier.image(image,box:CGRect(x:0,y:0,width:1,height:1)))
                let prediction=try classifier.classify(input)
                if let prediction { accepted+=1;XCTAssertEqual(prediction.key,label,"Confident wrong name for \(file), blur \(radius)") }
                rows.append(["file":file,"motionPixels":radius,"accepted":prediction != nil,"prediction":prediction?.key ?? "uncertain","confidence":prediction?.confidence ?? 0])
            }
        }
        XCTAssertGreaterThanOrEqual(accepted,2,"The classifier must identify something, not pass by rejecting everything")
        let attachment=XCTAttachment(data:try JSONSerialization.data(withJSONObject:rows,options:.prettyPrinted),uniformTypeIdentifier:"public.json")
        attachment.name="CAR-VISUAL-NATIVE-MOTION";attachment.lifetime = .keepAlways;add(attachment)
    }
    func testCarCropKeepsASquareWithoutStretchingOrAcceptingTinyRegions()throws {
        let classifier=try CarVisualClassifier(computeUnits:.cpuOnly)
        let source=CIImage(color:CIColor(red:0.5,green:0.5,blue:0.5)).cropped(to:CGRect(x:0,y:0,width:800,height:500))
        let image=try XCTUnwrap(classifier.image(source,box:CGRect(x:0.70,y:0.1,width:0.3,height:0.3)))
        XCTAssertLessThanOrEqual(abs(image.width-image.height),1)
        XCTAssertNil(classifier.image(source,box:CGRect(x:0,y:0,width:0.001,height:0.001)))
    }
    @MainActor func testCarHUDShowsTheVisualNameInBothVREyes() async throws {
        let engine=RealLifeEngine(),assistant=RemoteAssistant()
        var row=RealLifeDetection(label:"car",box:CGRect(x:0.1,y:0.2,width:0.8,height:0.55),confidence:0.9)
        row.carMatch=CarVisualMatch(key:"civic",brand:"Honda",model:"Civic",confidence:0.93,years:nil)
        engine.receiveDetections([row]);engine.finishCarAnnouncement(engine.carAnnouncements[0].id)
        let scene=try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let previous=scene.windows.first(where:\.isKeyWindow),window=UIWindow(windowScene:scene)
        window.frame=CGRect(x:0,y:0,width:1000,height:500)
        let host=UIHostingController(rootView:ZStack { Color.black;RealLifeOverlay(engine:engine,assistant:assistant,headset:true,clean:true) })
        window.rootViewController=host;window.makeKeyAndVisible()
        defer { engine.stop();window.isHidden=true;previous?.makeKeyAndVisible() }
        host.view.frame=window.bounds;host.view.layoutIfNeeded();try await Task.sleep(for:.milliseconds(400))
        let image=UIGraphicsImageRenderer(size:window.bounds.size).image { _ in host.view.drawHierarchy(in:window.bounds,afterScreenUpdates:true) }
        let cg=try XCTUnwrap(image.cgImage)
        for half in 0..<2 {
            let crop=try XCTUnwrap(cg.cropping(to:CGRect(x:half*cg.width/2,y:0,width:cg.width/2,height:cg.height)))
            let request=VNRecognizeTextRequest();request.recognitionLevel = .accurate
            try VNImageRequestHandler(cgImage:crop).perform([request])
            let words=(request.results ?? []).compactMap{$0.topCandidates(1).first?.string}.joined(separator:" ")
            XCTAssertTrue(words.lowercased().contains("honda civic"),"Missing visual car name in eye \(half): \(words)")
        }
        let attachment=XCTAttachment(image:image);attachment.name="CAR-VISUAL-VR-HUD";attachment.lifetime = .keepAlways;add(attachment)
    }
}
