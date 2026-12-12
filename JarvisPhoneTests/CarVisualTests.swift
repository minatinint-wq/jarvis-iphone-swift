import XCTest
import CoreLocation
import CoreML
import Vision
import CoreImage
import JavaScriptCore
import MapKit
import SwiftUI
@testable import JarvisPhone

private actor PlateTestTransport {
    private(set) var calls=0
    let status:Int
    init(status:Int=200) { self.status=status }
    func fetch(_ request:URLRequest) async throws ->(Data,HTTPURLResponse) {
        calls+=1
        try await Task.sleep(for:.milliseconds(20))
        let url=try XCTUnwrap(request.url)
        XCTAssertEqual(url.host,"fipe.parallelum.com.br")
        XCTAssertNil(request.value(forHTTPHeaderField:"X-Subscription-Token"))
        let body:[String:Any]=["plate":url.lastPathComponent,"brand":"Volkswagen","model":"TESTE","year":"2025","city":"DO NOT STORE","chassis":"DO NOT STORE"]
        return (try JSONSerialization.data(withJSONObject:body),HTTPURLResponse(url:url,statusCode:status,httpVersion:nil,headerFields:["X-Plate-Quota-Remaining":status==429 ? "0":"4"])!)
    }
}

final class CarVisualTests:XCTestCase {
    @MainActor func testUnifiedTargetHUDRendersPhoneVREmptyAndPartialStates() async throws {
        let engine=RealLifeEngine(),assistant=RemoteAssistant();defer { engine.stop() }
        let folder=try XCTUnwrap(Bundle(for:Self.self).url(forResource:"CarVision",withExtension:nil))
        let photo=try XCTUnwrap(UIImage(contentsOfFile:folder.appendingPathComponent("civic_test.jpg").path))
        let scene=try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let previous=scene.windows.first(where:\.isKeyWindow)
        let window=UIWindow(windowScene:scene)
        defer { window.isHidden=true;previous?.makeKeyAndVisible() }
        for (size,headset) in [(CGSize(width:390,height:844),false),(CGSize(width:820,height:400),true)] {
            for state in ["empty","partial","confirmed","paused","error","loading"] {
                var row=RealLifeDetection(label:"car",box:CGRect(x:0.1,y:0.25,width:0.8,height:0.52),confidence:0.94)
                row.color="cinza"
                if state == "confirmed" { row.carMatch=CarVisualMatch(key:"civic",brand:"Honda",model:"Civic",confidence:0.93,years:nil) }
                var rows=[row]
                if state == "confirmed" {
                    rows[0].box=CGRect(x:0.32,y:0.32,width:0.4,height:0.4)
                    rows.append(RealLifeDetection(label:"bottle",box:CGRect(x:0.04,y:0.15,width:0.14,height:0.23),confidence:0.92))
                    rows.append(RealLifeDetection(label:"laptop",box:CGRect(x:0.76,y:0.57,width:0.20,height:0.25),confidence:0.91))
                }
                engine.setSpatialCapturePriority(false);engine.setPaused(false);engine.receiveDetections(["empty","loading"].contains(state) ? []:rows)
                if state == "paused" { engine.setPaused(true) }
                if state == "error" { engine.showStatus("Detector local indisponível. Reinstale o pacote Vida Real.") }
                engine.setSpatialCapturePriority(state == "loading")
                engine.carAnnouncements.forEach { engine.finishCarAnnouncement($0.id) }
                let host=UIHostingController(rootView:ZStack {
                    GeometryReader { geometry in
                        let eyes=headset ? SpatialEyeLayout.frames(size:geometry.size):[CGRect(origin:.zero,size:geometry.size)]
                        ForEach(eyes.indices,id:\.self) { index in
                            let eye=eyes[index]
                            Image(uiImage:photo).resizable().scaledToFill().frame(width:eye.width,height:eye.height).clipped().position(x:eye.midX,y:eye.midY)
                        }
                    }
                    RealLifeOverlay(engine:engine,assistant:assistant,headset:headset,clean:headset)
                    JarvisVisorFrame(headset:headset,label:"1× · AR")
                })
                window.frame=CGRect(origin:.zero,size:size);window.rootViewController=host;window.makeKeyAndVisible()
                host.view.frame=window.bounds;host.view.layoutIfNeeded();try await Task.sleep(for:.milliseconds(200))
                let format=UIGraphicsImageRendererFormat();format.scale=1
                let image=UIGraphicsImageRenderer(size:size,format:format).image { _ in host.view.drawHierarchy(in:window.bounds,afterScreenUpdates:true) }
                if state == "confirmed" {
                    let cg=try XCTUnwrap(image.cgImage)
                    for eye in (headset ? SpatialEyeLayout.frames(size:size):[CGRect(origin:.zero,size:size)]) {
                        let crop=try XCTUnwrap(cg.cropping(to:eye)),ocr=VNRecognizeTextRequest();ocr.recognitionLevel = .accurate
                        try VNImageRequestHandler(cgImage:crop).perform([ocr])
                        let words=(ocr.results ?? []).compactMap{$0.topCandidates(1).first?.string}.joined(separator:" ")
                        XCTAssertTrue(words.lowercased().contains("honda civic"),words)
                        XCTAssertTrue(words.lowercased().contains("garrafa"),"The peripheral object must also appear in each eye: "+words)
                        XCTAssertTrue(words.lowercased().contains("notebook"),"Multiple tracks need independent cards: "+words)
                        XCTAssertFalse(words.lowercased().contains("modo carros"),"No tool carousel should cover the camera")
                    }
                }
                let attachment=XCTAttachment(image:image);attachment.name="VIDA-REAL-59-\(Int(size.width))x\(Int(size.height))-\(state)";attachment.lifetime = .keepAlways;add(attachment)
            }
        }
    }

    @MainActor func testYearLookupNeedsExplicitVoiceActionEvenWhenAPlateIsAlreadyVisible() async throws {
        let transport=PlateTestTransport(),lookup=FipePlateLookup(cacheURL:nil,transport:{try await transport.fetch($0)})
        let engine=RealLifeEngine(plateLookup:lookup);defer { engine.stop() }
        var row=RealLifeDetection(label:"car",box:CGRect(x:0.25,y:0.2,width:0.5,height:0.6),confidence:0.95)
        row.plate="ABC1D23"
        engine.receiveDetections([row]);try await Task.sleep(for:.milliseconds(40))
        let before=await transport.calls;XCTAssertEqual(before,0,"Reading the plate or recognizing the car must NEVER spend quota")
        for command in ["Jarvis, qual ano?","qual o ano","de que ano é esse carro"] {
            XCTAssertEqual(RemoteAssistant.realLifeLocalAction(command),"consultar ano veiculo")
        }
        _=engine.handleAction("consultar ano veiculo")
        for _ in 0..<50 where engine.detections.first?.registration==nil { try await Task.sleep(for:.milliseconds(10)) }
        XCTAssertEqual(engine.detections.first?.registration?.year,"2025")
        XCTAssertTrue(engine.identificationReply?.contains("ano 2025")==true)
        _=engine.handleAction("consultar ano veiculo")
        try await Task.sleep(for:.milliseconds(60))
        let after=await transport.calls;XCTAssertEqual(after,1,"The repeated spoken request must reuse the plate cache")
    }
    func testFreePlateBudgetCachePersistenceAndConcurrentRequests() async throws {
        let directory=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:directory) }
        let file=directory.appendingPathComponent("cache.json"),transport=PlateTestTransport()
        let lookup=FipePlateLookup(cacheURL:file,transport:{try await transport.fetch($0)})
        async let first=lookup.lookup("ABC1D23")
        async let duplicate=lookup.lookup("ABC1D23")
        let values=await [first,duplicate]
        XCTAssertEqual(values.map(\.state),[.found,.found])
        for plate in ["AAA1A01","AAA1A02","AAA1A03","AAA1A04"] { let value=await lookup.lookup(plate);XCTAssertEqual(value.state,.found) }
        let blocked=await lookup.lookup("AAA1A05");XCTAssertEqual(blocked.state,.quota)
        let count=await transport.calls;XCTAssertEqual(count,5)
        let stored=try String(contentsOf:file,encoding:.utf8)
        XCTAssertFalse(stored.contains("ABC1D23"));XCTAssertFalse(stored.contains("DO NOT STORE"))
        let reloaded=FipePlateLookup(cacheURL:file,transport:{try await transport.fetch($0)})
        let cached=await reloaded.lookup("ABC1D23"),stillBlocked=await reloaded.lookup("AAA1A05")
        XCTAssertEqual(cached.vehicle?.year,"2025");XCTAssertEqual(stillBlocked.state,.quota)
        let finalCount=await transport.calls;XCTAssertEqual(finalCount,5)
    }
    func testPlateProviderQuotaDoesNotRetryOrFallBackToVisualYear() async throws {
        let transport=PlateTestTransport(status:429),lookup=FipePlateLookup(cacheURL:nil,transport:{try await transport.fetch($0)})
        let first=await lookup.lookup("ABC1D23"),second=await lookup.lookup("AAA1A01")
        XCTAssertEqual(first.state,.quota);XCTAssertEqual(second.state,.quota)
        XCTAssertNil(first.vehicle)
        let count=await transport.calls;XCTAssertEqual(count,1)
    }
    func testBotanyFromAutomaticFramesWithBudsAndLeaves() throws {
        let folder=try XCTUnwrap(Bundle(for:Self.self).url(forResource:"Plants",withExtension:nil))
        for (file,expected) in [("bud1","Helianthus"),("bud2","Helianthus"),("fig","Ficus")] {
            let image=try XCTUnwrap(CIImage(contentsOf:folder.appendingPathComponent(file+".jpg")))
            var pixels:CVPixelBuffer?
            XCTAssertEqual(CVPixelBufferCreate(nil,Int(image.extent.width),Int(image.extent.height),kCVPixelFormatType_32BGRA,
                [kCVPixelBufferCGImageCompatibilityKey:true,kCVPixelBufferCGBitmapContextCompatibilityKey:true] as CFDictionary,&pixels),kCVReturnSuccess)
            let buffer=try XCTUnwrap(pixels);CIContext().render(image,to:buffer)
            let processor=RealLifeFrameProcessor()
            var frame=RealLifeFrameResult()
            for (frameIndex,t) in [1.0,2.1,3.2,4.3].enumerated() {
                let done=expectation(description:file)
                let began=ProcessInfo.processInfo.systemUptime
                processor.submit(buffer,orientation:.up,transform:.identity,time:t,mode:.vision) { frame=$0;done.fulfill() }
                // A fresh simulator may compile Vision/Core ML networks here.
                // Keep all four observed frames and taxon assertions unchanged.
                wait(for:[done],timeout:frameIndex==0 ? 120:25)
                if frameIndex==0 {
                    let elapsed=ProcessInfo.processInfo.systemUptime-began
                    let attachment=XCTAttachment(string:"\(file): first frame including simulator model startup = \(elapsed) seconds. Subsequent frame budget remains 25 seconds. Not an iPhone latency measurement.")
                    attachment.name="BOTANY-SIMULATOR-COLD-START-"+file;attachment.lifetime = .keepAlways;add(attachment)
                }
            }
            let observed=frame.detections.compactMap(\.plant)+frame.sceneTags.compactMap(\.plant)
            if !observed.contains(where:{$0.taxon.hasPrefix(expected)}) {
                let native=try MLModel(contentsOf:XCTUnwrap(Bundle.main.url(forResource:"StreetFlora",withExtension:"mlmodelc")))
                let request=VNCoreMLRequest(model:try VNCoreMLModel(for:native));request.imageCropAndScaleOption = .scaleFill
                let crop=image.extent.insetBy(dx:image.extent.width*0.08,dy:image.extent.height*0.08)
                let cg=try XCTUnwrap(CIContext().createCGImage(image,from:crop))
                try VNImageRequestHandler(cgImage:cg).perform([request])
                let rank=(request.results as? [VNClassificationObservation])?.prefix(5).map{"\($0.identifier) \($0.confidence)"} ?? []
                XCTFail("\(file): \(frame.message); foliage=\(frame.vegetation); objects=\(frame.detections.map(\.label)); rank=\(rank)")
            }
        }
    }
    func testWeakBoxesNeedTwoFramesAndSurviveOneMissWithoutGhostBoxes() {
        var tracks=RealLifeTracks()
        let car=RealLifeDetection(label:"car",box:CGRect(x:0.1,y:0.1,width:0.55,height:0.4),confidence:0.43)
        XCTAssertTrue(tracks.update([car],time:1).isEmpty)
        let id=tracks.update([car],time:1.35).first?.id
        XCTAssertNotNil(id);XCTAssertTrue(tracks.update([],time:1.7).isEmpty)
        XCTAssertEqual(tracks.update([car],time:2).first?.id,id)
        XCTAssertTrue(tracks.update([car],time:4).isEmpty)
    }
    @MainActor func testPlantVoiceAndADSBAircraftDirectionAndExpiry() throws {
        XCTAssertEqual(RemoteAssistant.realLifeLocalAction("Jarvis, que árvore é essa?"),"identificar planta")
        XCTAssertEqual(RemoteAssistant.realLifeLocalAction("mostrar aviões"),"abrir ceu")
        let json=#"{"now":1000000,"ac":[{"hex":"abc123","type":"adsb_icao","flight":"TEST","seen_pos":1,"lon":-46.50,"lat":-23.45,"alt_geom":10170,"alt_baro":10000},{"hex":"ground","type":"adsb_icao","seen_pos":0,"lon":-46.50,"lat":-23.45,"alt_baro":"ground","alt_geom":2000}]}"#
        let flights=try SkyFlight.decode(Data(json.utf8),now:1001)
        XCTAssertEqual(flights.count,1)
        let flight=try XCTUnwrap(flights.first)
        let loc=CLLocation(latitude:-23.50,longitude:-46.50)
        let (d,_,age)=try XCTUnwrap(flight.bearing(from:loc,now:1001))
        XCTAssertEqual(d.azimuth,0,accuracy:0.2);XCTAssertTrue((22...35).contains(d.altitude));XCTAssertEqual(age,2)
        let imprecise=CLLocation(coordinate:loc.coordinate,altitude:0,horizontalAccuracy:1200,verticalAccuracy:45,timestamp:Date())
        XCTAssertNil(flight.bearing(from:imprecise,now:1001))
        XCTAssertNil(flight.bearing(from:loc,now:1040))
        XCTAssertTrue(try SkyFlight.decode(Data(json.utf8),now:1040).isEmpty)
    }

    @MainActor func testSkyUsesPackagedEphemerisAndRejectsAnObstructedSightline() throws {
        let js=try XCTUnwrap(JSContext())
        for file in ["astronomy.browser.min","satellite.min","SkyEphemeris"] {
            let url=try XCTUnwrap(Bundle.main.url(forResource:file,withExtension:"js"))
            js.evaluateScript(try String(contentsOf:url,encoding:.utf8))
            XCTAssertNil(js.exception)
        }
        let url=try XCTUnwrap(Bundle.main.url(forResource:"SkyStars",withExtension:"json"))
        let stars=try XCTUnwrap(JSONSerialization.jsonObject(with:Data(contentsOf:url)) as? [[Any]])
        XCTAssertEqual(stars.count,62)
        let noon=try XCTUnwrap(ISO8601DateFormatter().date(from:"2026-12-10T15:00:00Z"))
        let result=js.objectForKeyedSubscript("skyAt")?.call(withArguments:[noon.timeIntervalSince1970*1000,-23.55,-46.63,760,stars])
        XCTAssertNil(js.exception)
        let rows=try XCTUnwrap(result?.toArray() as? [[Any]])
        let sun=try XCTUnwrap(rows.first{($0.first as? String)=="Sol"})
        XCTAssertGreaterThan(try XCTUnwrap(sun[3] as? Double),78)
        let epoch=noon.timeIntervalSince1970*1000
        let orbit:[String:Any]=["NORAD_CAT_ID":25544,"EPOCH":"2026-12-10T15:00:00","MEAN_MOTION":15.49,"INCLINATION":51.6,
                                "ECCENTRICITY":0.0004,"RA_OF_ASC_NODE":20,"ARG_OF_PERICENTER":12,"MEAN_ANOMALY":30,
                                "MEAN_MOTION_DOT":0.0001,"MEAN_MOTION_DDOT":0,"BSTAR":0.00015]
        XCTAssertTrue(js.objectForKeyedSubscript("loadISS").call(withArguments:[orbit,epoch]).toBool())
        let pass=js.objectForKeyedSubscript("nextISSPass").call(withArguments:[epoch,-23.55,-46.63,760]).toDouble()
        XCTAssertTrue((epoch...epoch+36*3600000).contains(pass))
        let station=try XCTUnwrap(js.objectForKeyedSubscript("issAt").call(withArguments:[pass,-23.55,-46.63,760]).toArray() as? [Double])
        XCTAssertTrue((0...1).contains(station[1]))
        XCTAssertFalse(js.objectForKeyedSubscript("loadISS").call(withArguments:[orbit,epoch+4*86400000]).toBool())
        func buffer(_ format:OSType)throws->CVPixelBuffer {
            var value:CVPixelBuffer?
            XCTAssertEqual(CVPixelBufferCreate(nil,2,1,format,nil,&value),kCVReturnSuccess)
            return try XCTUnwrap(value)
        }
        let map=try buffer(kCVPixelFormatType_DepthFloat32),confidence=try buffer(kCVPixelFormatType_OneComponent8)
        CVPixelBufferLockBaseAddress(map,[]);CVPixelBufferLockBaseAddress(confidence,[])
        let depths=try XCTUnwrap(CVPixelBufferGetBaseAddress(map)).assumingMemoryBound(to:Float.self)
        let qualities=try XCTUnwrap(CVPixelBufferGetBaseAddress(confidence)).assumingMemoryBound(to:UInt8.self)
        depths[0]=2.5;depths[1] = .nan;qualities[0]=2;qualities[1]=2
        CVPixelBufferUnlockBaseAddress(confidence,[]);CVPixelBufferUnlockBaseAddress(map,[])
        XCTAssertTrue(SkyObservation.occluded(map:map,quality:confidence,pixel:CGPoint(x:0.2,y:0.5)))
        XCTAssertFalse(SkyObservation.occluded(map:map,quality:confidence,pixel:CGPoint(x:0.8,y:0.5)))
    }

    @MainActor func testWalkingVoiceAnnouncesDistanceAndTurnOncePerManeuver() {
        var voice = WalkingVoiceGuidance()
        let left = "Vire à esquerda na Rua do Mercado"
        func check(_ leg: Int, _ distance: Double, _ action: String?, _ expected: String?, line: UInt = #line) {
            XCTAssertEqual(voice.instruction(leg:leg,remaining:distance,turnRadius:8,next:action),expected,line:line)
        }
        check(0,299,left,"Em 300 metros, vire à esquerda. Antes que você invente um atalho.")
        check(0,300,left,nil)
        check(0,170,left,nil)
        check(0,101,left,"Em 100 metros, vire à esquerda.")
        check(0,97,left,nil)
        check(0,103,left,nil)
        check(0,7,left,"Vire à esquerda.")
        check(0,11,left,nil)
        check(0,5,left,nil)
        check(1,32,"Turn right onto Main Street","Em 30 metros, vire à direita.")
        check(1,4,"Turn right onto Main Street","Vire à direita.")
        check(2,5,nil,nil)
        var replacement = WalkingVoiceGuidance()
        XCTAssertEqual(replacement.instruction(leg:0,remaining:4,turnRadius:8,next:left),"Vire à esquerda.")
        check(2,6,"Entre na rotatória e pegue a segunda saída","Pegue a segunda saída da rotatória.")
        check(3,7,"Procure a passagem na Rua Direita","Confira a próxima instrução no visor.")
        for phrase in ["Em 100 metros, vire à esquerda.","Em 30 metros, vire à direita.","Siga em frente.",
                       "Em 300 metros, vire à direita. Antes que você invente um atalho.",
                       "Em 70 metros, pegue a segunda saída da rotatória.","Confira a próxima instrução no visor.",
                       "Buscando o caminho a pé.","Rota encerrada.","Recalculando a rota.","Você chegou ao destino."] {
            let pcm = RemoteAssistant.walkingAudio(for:phrase)
            XCTAssertGreaterThan(pcm?.count ?? 0,4800,phrase)
            XCTAssertEqual((pcm?.count ?? 1) % 2,0,phrase)
        }
        XCTAssertNil(RemoteAssistant.walkingAudio(for:"Instrução específica de uma rua"))
    }

    func testBotanyCanReportGenusFromTwoLeadingSpeciesButRejectsCloseRivals() {
        let ranked:[(String,Float)] = [("Helianthus decapetalus",0.086),("Helianthus strumosus",0.041),("Knautia nevadensis",0.017)]
        XCTAssertEqual(PlantVisualMatch.candidate(ranked)?.taxon,"Helianthus")
        XCTAssertEqual(PlantVisualMatch.candidate(ranked)?.genusOnly,true)
        XCTAssertNil(PlantVisualMatch.candidate([ranked[0],("Knautia nevadensis",0.055),ranked[1]]))
        XCTAssertNil(PlantVisualMatch.candidate([("Helianthus decapetalus",0.026),("Helianthus strumosus",0.022)]))
    }

    @MainActor func testSpokenWalkingDestinationFollowsTheStreetCorner() throws {
        XCTAssertEqual(RemoteAssistant.realLifeLocalAction("Jarvis, ir para Avenida Paulista"),"rota para avenida paulista")
        XCTAssertEqual(RemoteAssistant.realLifeLocalAction("Jarvis, mostrar a ISS"),"mostrar iss")
        XCTAssertEqual(RemoteAssistant.realLifeLocalAction("Jarvis, cancelar a rota"),"cancelar rota")
        let start=MKMapPoint(CLLocationCoordinate2D(latitude:0,longitude:0))
        let scale=MKMapPointsPerMeterAtLatitude(0)
        let corner=MKMapPoint(x:start.x+100*scale,y:start.y),end=MKMapPoint(x:corner.x,y:corner.y-180*scale)
        let leg=WalkingLeg(instruction:"Siga",points:[start,corner,end])
        let result=try XCTUnwrap(leg.guidance(from:start))
        XCTAssertEqual(result.target.y,start.y,accuracy:0.001)
        XCTAssertEqual(start.distance(to:result.target),25,accuracy:0.5)
        XCTAssertEqual(result.remaining,280,accuracy:2)
        let atCorner=try XCTUnwrap(leg.guidance(from:corner))
        XCTAssertLessThan(atCorner.target.y,corner.y)
    }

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
    func testPlantAndAnimalGroupLabelsStayUncertainAboutExactSpecies() {
        let rose=RealLifeSceneTag.read("rose",confidence:0.94),parrot=RealLifeSceneTag.read("parrot",confidence:0.91)
        XCTAssertEqual(rose?.name,"Rosa");XCTAssertEqual(rose?.biological,true)
        XCTAssertEqual(parrot?.name,"Papagaio");XCTAssertEqual(parrot?.biological,true)
        XCTAssertNil(RealLifeSceneTag.read("rose",confidence:0.5))
        XCTAssertNil(RealLifeSceneTag.read("unverified_latin_species",confidence:0.99))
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
