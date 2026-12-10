import ARKit
import AVFoundation
import CoreImage
import CoreML
import SwiftUI
import Vision

struct RealLifeText:Identifiable {
    var id:String { text+"#"+String(Int(box.midX*10))+"#"+String(Int(box.midY*10)) }
    var text:String
    var box:CGRect
    var confidence:Float
}

struct RealLifeFrameResult {
    var detections:[RealLifeDetection]=[]
    var sceneTags:[RealLifeSceneTag]=[]
    var text:[RealLifeText]=[]
    var message:String=""
    var milliseconds:Double=0
}

/// Single-flight inference. Never opens a camera and never transmits a frame.
final class RealLifeFrameProcessor:@unchecked Sendable {
    private let queue=DispatchQueue(label:"jarvis.real-life.inference",qos:.userInitiated)
    private let lock=NSLock()
    private var busy=false
    private var suspended=false
    func setSuspended(_ value:Bool) { lock.lock();suspended=value;lock.unlock() }
    private func isSuspended()->Bool { lock.lock();defer { lock.unlock() };return suspended }
    private var detector:VNCoreMLModel?
    private var modelError:String?
    private var tracks=RealLifeTracks()
    private var votes:[UUID:RealLifePlateVote]=[:]
    private var carClassifier:CarVisualClassifier?
    private var carClassifierError=false
    private var carVotes:[UUID:CarVisualConsensus]=[:]
    private var lastCarInference = -Double.infinity
    private var deviceVotes:[UUID:RealLifeDeviceVote]=[:]
    private var lastDeviceRead = -Double.infinity
    private var lastPlateRead = -Double.infinity
    private var lastSceneRead = -Double.infinity
    private var previousTags:Set<String>=[]
    private var sceneTags:[RealLifeSceneTag]=[]
    private let context=CIContext(options:[.cacheIntermediates:false])
    func submit(_ pixels:CVPixelBuffer,orientation:CGImagePropertyOrientation,transform:CGAffineTransform,time:Double,mode:RealLifeMode,readText:Bool=false,enrich:Bool=true,plateTarget:UUID? = nil,completion:@escaping(RealLifeFrameResult)->Void) {
        lock.lock();guard !busy,!suspended else { lock.unlock();return };busy=true;lock.unlock()
        queue.async { [self] in
            defer { lock.lock();busy=false;lock.unlock() }
            autoreleasepool {
                guard !isSuspended() else { return }
                let start=ProcessInfo.processInfo.systemUptime
                var result=RealLifeFrameResult()
                do {
                    if detector==nil && modelError==nil && (mode == .vision || mode == .cars) {
                        do {
                            let config=MLModelConfiguration();config.computeUnits = .cpuAndNeuralEngine
                            let compiled=Bundle.main.url(forResource:"YOLOv3TinyInt8LUT",withExtension:"mlmodelc")
                            let source=Bundle.main.url(forResource:"YOLOv3TinyInt8LUT",withExtension:"mlmodel")
                            guard let file=compiled ?? source else { throw CocoaError(.fileNoSuchFile) }
                            let location=compiled != nil ? file : try MLModel.compileModel(at:file)
                            detector=try VNCoreMLModel(for:MLModel(contentsOf:location,configuration:config))
                        } catch { modelError="Detector local indisponível. Reinstale o pacote Vida Real." }
                    }
                    if let detector,mode == .vision || mode == .cars {
                        let request=VNCoreMLRequest(model:detector);request.imageCropAndScaleOption = .scaleFit
                        try VNImageRequestHandler(cvPixelBuffer:pixels,orientation:orientation).perform([request])
                        let detections=(request.results as? [VNRecognizedObjectObservation] ?? []).compactMap { observation -> RealLifeDetection? in
                            guard let label=observation.labels.first,label.confidence>=0.50 else { return nil }
                            let box=Self.displayBox(observation.boundingBox,orientation:orientation,transform:transform)
                            guard !box.isNull,box.width>0.001,box.height>0.001 else { return nil }
                            return RealLifeDetection(label:RealLifeDetection.canonical(label.identifier),box:box,confidence:label.confidence)
                        }
                        result.detections=tracks.update(detections,time:time)
                        if mode.identifiesObjects && enrich {
                            let image=CIImage(cvPixelBuffer:pixels).oriented(orientation)
                            // General AR enriches the same automatic boxes without a command.
                            for index in result.detections.indices.prefix(12) {
                                let row=result.detections[index]
                                guard !row.isVehicle,row.label != "person",let observation=(request.results as? [VNRecognizedObjectObservation])?.first(where:{Self.displayBox($0.boundingBox,orientation:orientation,transform:transform)==row.box}) else { continue }
                                let r=observation.boundingBox
                                let rect=CGRect(x:r.minX*image.extent.width,y:r.minY*image.extent.height,width:r.width*image.extent.width,height:r.height*image.extent.height).intersection(image.extent)
                                guard rect.width>=32,rect.height>=32,let crop=context.createCGImage(image,from:rect) else { continue }
                                result.detections[index].color=Self.bodyColor(crop,vehicle:false)
                                if row.label=="cell phone",time-lastDeviceRead>=1.2,!isSuspended() {
                                    lastDeviceRead=time
                                    let ocr=VNRecognizeTextRequest();ocr.recognitionLevel = .accurate;ocr.usesLanguageCorrection=false
                                    if (try? VNImageRequestHandler(cgImage:crop).perform([ocr])) != nil {
                                        let lines=(ocr.results ?? []).compactMap{$0.topCandidates(1).first}.filter{$0.confidence>=0.75}.map(\.string)
                                        var vote=deviceVotes[row.id] ?? RealLifeDeviceVote();vote.observe(RealLifeDeviceText.read(lines),time:time);deviceVotes[row.id]=vote
                                        result.detections[index].device=vote.confirmed
                                    }
                                }
                            }
                            let vehicles=result.detections.filter(\.isVehicle)
                            for vehicle in vehicles.prefix(3) {
                                // OCR uses a vehicle crop in Vision's original oriented coordinates.
                                guard let observation=(request.results as? [VNRecognizedObjectObservation])?.first(where:{
                                    Self.displayBox($0.boundingBox,orientation:orientation,transform:transform)==vehicle.box
                                }),let index=result.detections.firstIndex(where:{$0.id==vehicle.id}) else { continue }
                                let r=observation.boundingBox
                                let rect=CGRect(x:r.minX*image.extent.width,y:r.minY*image.extent.height,width:r.width*image.extent.width,height:r.height*image.extent.height).intersection(image.extent)
                                guard rect.width>=48,rect.height>=32,let crop=context.createCGImage(image,from:rect) else { continue }
                                if votes[vehicle.id]?.confirmed==nil,time-lastPlateRead>=0.8,(plateTarget==nil || plateTarget==vehicle.id),!isSuspended() {
                                    lastPlateRead=time
                                    let ocr=VNRecognizeTextRequest();ocr.recognitionLevel = .accurate;ocr.usesLanguageCorrection=false
                                    try VNImageRequestHandler(cgImage:crop).perform([ocr])
                                    var vote=votes[vehicle.id] ?? RealLifePlateVote()
                                    for line in ocr.results ?? [] { if let text=line.topCandidates(1).first { vote.observe(text.string,confidence:text.confidence,time:time) } }
                                    votes[vehicle.id]=vote
                                }
                                result.detections[index].plate=votes[vehicle.id]?.confirmed
                                result.detections[index].color=Self.bodyColor(crop)
                                result.detections[index].type=["bus":"ônibus","truck":"caminhão","motorcycle":"moto"][vehicle.label]
                                // A second model names the car by appearance. At most one
                                // crop per 0.9 s; the live AR camera is never paused for it.
                                if !isSuspended(),vehicle.label=="car",rect.width>=96,rect.height>=64 {
                                    if carClassifier==nil && !carClassifierError {
                                        do { carClassifier=try CarVisualClassifier() } catch { carClassifierError=true }
                                    }
                                    var vote=carVotes[vehicle.id] ?? CarVisualConsensus()
                                    if vote.confirmed==nil,time-lastCarInference>=0.9,let classifier=carClassifier,
                                       let input=classifier.image(image,box:r) {
                                        lastCarInference=time
                                        let prediction=try? classifier.classify(input)
                                        vote.observe(prediction,time:time);carVotes[vehicle.id]=vote
                                    }
                                    result.detections[index].carMatch=vote.confirmed
                                    result.detections[index].model=vote.confirmed?.model
                                }
                            }
                            let live=Set(result.detections.map(\.id));votes=votes.filter{live.contains($0.key)}
                            carVotes=carVotes.filter{live.contains($0.key)}
                            deviceVotes=deviceVotes.filter{live.contains($0.key)}
                            tracks.commit(result.detections)
                            if mode == .vision,time-lastSceneRead>=2,time-lastCarInference>0.1,time-lastDeviceRead>0.1,!isSuspended() {
                                lastSceneRead=time
                                let scene=VNClassifyImageRequest()
                                if (try? VNImageRequestHandler(cvPixelBuffer:pixels,orientation:orientation).perform([scene])) != nil {
                                    let tags=(scene.results ?? []).compactMap{RealLifeSceneTag.read($0.identifier,confidence:$0.confidence)}
                                    var unique:Set<String>=[]
                                    let current=tags.filter{unique.insert($0.name).inserted}.prefix(2)
                                    sceneTags=current.filter{previousTags.contains($0.name)}
                                    previousTags=Set(current.map(\.name))
                                } else { sceneTags=[];previousTags=[] }
                            }
                            result.sceneTags=mode == .vision ? sceneTags:[]
                            if mode == .cars { result.message=vehicles.isEmpty ? "Nenhum veículo confirmado na imagem." : carClassifierError ? "Classificador de carros indisponível neste pacote." : "Identificação visual local · mantenha o carro inteiro no quadro por um instante." }
                        }
                    }
                    if (mode == .translate || readText) && !isSuspended() {
                        let request=VNRecognizeTextRequest();request.recognitionLevel = mode == .translate ? .accurate : .fast
                        request.automaticallyDetectsLanguage=true;request.usesLanguageCorrection=true
                        try VNImageRequestHandler(cvPixelBuffer:pixels,orientation:orientation).perform([request])
                        result.text=(request.results ?? []).prefix(18).compactMap { line in
                            guard let text=line.topCandidates(1).first,text.confidence>=0.65,text.string.count<=240 else { return nil }
                            let box=Self.displayBox(line.boundingBox,orientation:orientation,transform:transform)
                            guard !box.isNull,box.width>0,box.height>0 else { return nil }
                            return RealLifeText(text:text.string,box:box,confidence:text.confidence)
                        }
                    }
                    if result.message.isEmpty { result.message=modelError ?? (mode == .translate ? (result.text.isEmpty ? "Não consegui ler. Aproxime o texto e melhore a luz." : "Texto lido no iPhone.") : "Reconhecimento local · \(result.detections.count) objetos") }
                } catch { result.message="Não consegui analisar este quadro. A câmera continua ativa; melhore a luz e tente novamente." }
                result.milliseconds=(ProcessInfo.processInfo.systemUptime-start)*1000;completion(result)
            }
        }
    }
    static func displayBox(_ box:CGRect,orientation:CGImagePropertyOrientation,transform:CGAffineTransform)->CGRect {
        let corners=[CGPoint(x:box.minX,y:box.minY),CGPoint(x:box.maxX,y:box.minY),CGPoint(x:box.minX,y:box.maxY),CGPoint(x:box.maxX,y:box.maxY)]
            .map{SpatialHandMath.rawPoint($0,orientation:orientation).applying(transform)}
        guard let x=corners.map(\.x).min(),let y=corners.map(\.y).min(),let right=corners.map(\.x).max(),let bottom=corners.map(\.y).max() else { return .zero }
        return CGRect(x:x,y:y,width:right-x,height:bottom-y).intersection(CGRect(x:0,y:0,width:1,height:1))
    }
    static func bodyColor(_ image:CGImage,vehicle:Bool = true)->String? {
        let band=vehicle ? CGRect(x:CGFloat(image.width)*0.15,y:CGFloat(image.height)*0.45,width:CGFloat(image.width)*0.70,height:CGFloat(image.height)*0.25) : CGRect(x:CGFloat(image.width)*0.25,y:CGFloat(image.height)*0.25,width:CGFloat(image.width)*0.5,height:CGFloat(image.height)*0.5)
        guard let body=image.cropping(to:band) else { return nil }
        var data=[UInt8](repeating:0,count:32*16*4)
        data.withUnsafeMutableBytes { p in
            if let context=CGContext(data:p.baseAddress,width:32,height:16,bitsPerComponent:8,bytesPerRow:128,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) { context.draw(body,in:CGRect(x:0,y:0,width:32,height:16)) }
        }
        return RealLifeColor.dominant(stride(from:0,to:data.count,by:4).map{SIMD3(data[$0],data[$0+1],data[$0+2])})?.name
    }
    func reset() { queue.async { [self] in votes=[:];carVotes=[:];deviceVotes=[:];lastDeviceRead = -.infinity;lastPlateRead = -.infinity;lastSceneRead = -.infinity;sceneTags=[];previousTags=[];carClassifier=nil;carClassifierError=false;lastCarInference = -.infinity;tracks=RealLifeTracks();detector=nil;modelError=nil } }
}

private final class RealLifeSignProcessor:@unchecked Sendable {
    private let queue=DispatchQueue(label:"jarvis.real-life.signs",qos:.userInteractive)
    private var recognizer=RealLifeSignReader()
    func reset() { queue.async { [self] in recognizer.reset() } }
    func consume(_ hands:[[CGPoint?]],time:Double,profile:RealLifeSignProfile,completion:@escaping(RealLifeLibrasResult)->Void) {
        queue.async { [self] in completion(recognizer.consume(hands:hands,timestamp:time,profile:profile)) }
    }
}

@MainActor final class RealLifeEngine:ObservableObject {
    @Published private(set) var mode=RealLifeMode.vision
    @Published private(set) var detections:[RealLifeDetection]=[]
    @Published private(set) var sceneTags:[RealLifeSceneTag]=[]
    @Published private(set) var text:[RealLifeText]=[]
    @Published var translated:[String:String]=[:]
    @Published private(set) var status="A câmera AR também alimenta os modos Vida Real."
    @Published private(set) var latencyMS:Double=0
    @Published private(set) var paused=false
    @Published private(set) var spatialCapturePriority=false
    @Published private(set) var drawing=RealLifeDrawing()
    @Published private(set) var note:String?
    @Published private(set) var notePoint:CGPoint?
    @Published private(set) var noteTime:Double=0
    @Published private(set) var musicNotes=RealLifeMusicMap.standard.notes
    @Published private(set) var sign:RealLifeLibrasResult?
    @Published private(set) var signProfile=RealLifeSignProfile.combined
    @Published private(set) var signHistory:[String]=[]
    @Published var signingText=""
    @Published var targetLanguage="pt"
    @Published var instrument=StudioInstrument.electricGuitar { didSet { if mode == .strings { _=player.configure(instrument) } } }
    @Published var exportedFile:URL?
    @Published var selectedCar:RealLifeDetection?
    @Published private(set) var identification=""
    @Published var identificationReply:String?
    @Published private(set) var carAnnouncements:[CarVisualAnnouncement]=[]
    private var carAnnounced:[String:Double]=[:]
    private let plateLookup:any FipePlateLookingUp
    private var yearRequested=false
    private var yearTarget:UUID?
    private var yearGeneration=UUID()
    private var yearTimeout:Task<Void,Never>?
    private var yearLookupJob:Task<Void,Never>?
    private var yearResults:[UUID:FipeVehicle]=[:]
    private var identificationPending=false
    private var identificationKind="cena"
    private var identificationTimeout:Task<Void,Never>?
    private var lastDetectionArrival = -Double.infinity
    private let processor=RealLifeFrameProcessor()
    private let player=InstrumentPlayer()
    private let signs=RealLifeSignProcessor()
    private var airBoard:AirStringBoard = { var board=AirStringBoard();board.mode = .automatic;return board }()
    @Published private(set) var airStringsVisible=false
    var airStrings:AirStringBoard { airBoard }
    private(set) var airStringCursor:CGPoint?
    var airStringGestureActive:Bool { airBoard.anchor != nil || airBoard.held != nil }
    private var music=RealLifeMusicGesture()
    private var musicMap=RealLifeMusicMap.standard
    private var lastFrameTime = -Double.infinity
    private var generation=UUID()
    private var stopped=false
    @Published private(set) var exporting=false
    private var pixels:CVPixelBuffer?
    private var orientation=CGImagePropertyOrientation.right
    private var displayAspect:CGFloat=0.75
    private let context=CIContext(options:[.cacheIntermediates:false])
    init(plateLookup:any FipePlateLookingUp = FipePlateLookup()) { self.plateLookup=plateLookup }
    var recognitionNotice:String? {
        if paused { return "Análise pausada · diga retomar detecção" }
        if status.hasPrefix("Detector local indisponível") || status.hasPrefix("Não consegui analisar") { return status }
        return nil
    }
    var hasPrivateDetections:Bool { !detections.isEmpty || !text.isEmpty }
    func setMode(_ value:RealLifeMode) {
        guard mode != value else { return }
        cancelYearRequest()
        identificationTimeout?.cancel();identificationPending=false;identification="";identificationReply=nil;lastDetectionArrival = -.infinity
        player.silence();airBoard.resetGesture();music=RealLifeMusicGesture(map:musicMap);drawing.hand(nil,drawing:false)
        generation=UUID();mode=value;paused=false;text=[];translated=[:];sign=nil;note=nil;lastFrameTime = -.infinity
        carAnnouncements=[]
        signs.reset()
        if value == .strings {
            if airBoard.strings.isEmpty { airBoard.preset(guitar:instrument == .guitar || instrument == .electricGuitar);airBoard.mode = .automatic }
            airStringsVisible=true;player.sharesVoiceSession=true;_=player.configure(instrument)
        }
        status = value == .libras ? "Letras e gestos locais · mostre uma mão inteira por um instante." : value == .strings ? "Una indicador e polegar para tocar; abra para soltar. A altura escolhe a nota." : value == .sketch ? "Indicador estendido desenha. Abra a mão para interromper o traço." : value == .camera ? "Captura protegida na mesma câmera. Imagens exportadas têm fundo borrado." : "Modo \(value.title) · a câmera continua aberta."
    }
    func togglePause() { setPaused(!paused) }
    func setSpatialCapturePriority(_ value:Bool) {
        guard spatialCapturePriority != value else { return }
        spatialCapturePriority=value;processor.setSuspended(value)
        if value {
            generation=UUID();identificationTimeout?.cancel();lastDetectionArrival = -.infinity
            detections=[];sceneTags=[];text=[]
            if identificationPending { identification="Reconhecendo o quarto. A identificação volta quando a leitura terminar." }
        } else {
            lastFrameTime = -.infinity
            if identificationPending { armIdentificationTimeout() }
        }
    }
    func setPaused(_ value:Bool) {
        paused=value
        if paused { player.silence();airBoard.resetGesture();airStringsVisible = !airBoard.strings.isEmpty;drawing.hand(nil,drawing:false);carAnnouncements=[] }
        status=paused ? "Análise pausada · câmera continua ao vivo." : "Análise retomada."
    }
    func frame(_ frame:ARFrame,view:ARSCNView) {
        guard !stopped else { return }
        pixels=frame.capturedImage
        let face=view.window?.windowScene?.interfaceOrientation ?? .portrait
        displayAspect=view.bounds.width/max(1,view.bounds.height)
        orientation=face == .landscapeLeft ? .down : face == .landscapeRight ? .up : face == .portraitUpsideDown ? .left : .right
        guard !paused,!spatialCapturePriority,frame.timestamp-lastFrameTime>=max(ProcessInfo.processInfo.thermalState == .serious ? 0.8 : 0,identificationPending || yearRequested ? 0.35:(airStringGestureActive ? 1.0:mode.frameInterval)) else { return }
        lastFrameTime=frame.timestamp
        let own=generation,selected=mode
        let transform=frame.displayTransform(for:face,viewportSize:view.bounds.size)
        processor.submit(frame.capturedImage,orientation:orientation,transform:transform,time:frame.timestamp,mode:.vision,readText:selected == .translate,enrich:(!selected.capturesHands && !airStringGestureActive) || identificationPending || yearRequested,plateTarget:yearRequested ? yearTarget:nil) { [weak self] result in
            Task { @MainActor in
                guard let self,!self.stopped,self.generation==own,self.mode==selected,!self.paused,!self.spatialCapturePriority else { return }
                self.receiveDetections(result.detections);self.sceneTags=result.sceneTags;self.text=result.text;self.status=result.message;self.latencyMS=result.milliseconds
                self.lastDetectionArrival=ProcessInfo.processInfo.systemUptime
                if self.identificationPending { self.finishIdentification() }
            }
        }
    }
    func receiveDetections(_ input:[RealLifeDetection],time:Double = ProcessInfo.processInfo.systemUptime) {
        guard !stopped,!paused else { return }
        var rows=input
        let live=Set(rows.map(\.id));yearResults=yearResults.filter{live.contains($0.key)}
        for i in rows.indices { if let record=yearResults[rows[i].id] { rows[i].registration=record } }
        detections=rows
        resolveYearRequest()
        if let selected=selectedCar { selectedCar=rows.first{$0.id==selected.id} }
        guard mode.identifiesObjects else { return }
        carAnnounced=carAnnounced.filter{time-$0.value<60}
        for row in rows where row.isVehicle {
            guard let match=row.carMatch,carAnnounced[match.key]==nil else { continue }
            carAnnounced[match.key]=time
            if carAnnouncements.count<3 { carAnnouncements.append(CarVisualAnnouncement(text:match.spoken)) }
        }
        if identificationPending { finishIdentification() }
    }
    func finishCarAnnouncement(_ id:UUID) { carAnnouncements.removeAll{$0.id==id} }
    func hand(_ sample:SpatialHandSample?,size:CGSize) {
        guard !stopped,!paused else { return }
        let point=sample.map{CGPoint(x:$0.point.x/max(1,size.width),y:$0.point.y/max(1,size.height))}
        if mode == .strings { ambientHand(sample,size:size,blocked:false,focused:true) } else if mode == .sketch { drawing.hand(point,drawing:sample?.pointing == true) }
    }
    @discardableResult func ambientHand(_ sample:SpatialHandSample?,size:CGSize,blocked:Bool,focused:Bool=false)->Bool {
        guard !stopped,!paused,(!mode.capturesHands || focused),!blocked,let sample,
              !sample.closedFist,!sample.palmUp,size.width>0,size.height>0 else {
            airBoard.resetGesture();airStringCursor=nil;airStringsVisible = !airBoard.strings.isEmpty;return false
        }
        let point=CGPoint(x:sample.point.x/size.width,y:sample.point.y/size.height)
        airStringCursor=point
        let notes=airBoard.consume(point:point,pinchRatio:sample.ratio,time:sample.time)
        let visible = !airBoard.strings.isEmpty || airBoard.anchor != nil
        if airStringsVisible != visible { airStringsVisible=visible }
        for hit in notes {
            player.sharesVoiceSession=true
            _=player.play(hit.note,instrument:instrument,velocity:hit.velocity,duration:1400,volume:0.55)
            if let error=player.error { status=error }
        }
        return airStringGestureActive || !notes.isEmpty
    }
    func clearAirStrings() {
        airBoard.clear();airStringsVisible=false;player.silence()
    }
    func undoAirString() {
        airBoard.undo();airStringsVisible = !airBoard.strings.isEmpty;player.silence()
    }

    func landmarks(_ hands:[[CGPoint?]],time:Double) {
        guard !stopped,!paused,mode == .libras else { return }
        let own=generation,profile=signProfile,start=ProcessInfo.processInfo.systemUptime
        signs.consume(hands,time:time,profile:profile) { [weak self] result in
            Task { @MainActor [weak self] in
                guard let self,!self.stopped,self.mode == .libras,self.generation==own,self.signProfile==profile,!self.paused else { return }
                self.sign=result;self.status=result.status;self.latencyMS=(ProcessInfo.processInfo.systemUptime-start)*1000
                if result.isNew,let label=result.label {
                    self.signHistory.append(label);self.signHistory=Array(self.signHistory.suffix(8))
                }
            }
        }
    }
    func setSignProfile(_ value:RealLifeSignProfile) {
        guard signProfile != value else { return }
        signProfile=value;sign=nil;signs.reset();status="Reconhecimento: "+value.title+". Mostre uma mão inteira."
    }
    func clearSignHistory() { signHistory=[] }
    func undoDrawing() { drawing.undo() }
    func showStatus(_ text:String) { status=String(text.prefix(500)) }
    func clearDrawing() { drawing.clear() }
    func setBrush(color:String,width:CGFloat) { drawing.color=color;drawing.width=max(1,min(24,width)) }
    func importMusicMap(_ data:Data)throws {
        guard data.count<=65536 else { throw CocoaError(.fileReadTooLarge) }
        let map=try JSONDecoder().decode(RealLifeMusicMap.self,from:data);try map.validate()
        player.silence();airBoard.clear();airBoard.notePalette=map.notes;airBoard.mode = .automatic;airStringsVisible=false;musicMap=map;musicNotes=map.notes;music=RealLifeMusicGesture(map:map);status="Mapa de notas atualizado."
    }
    func handleAction(_ command:String)->String? {
        let value=PhoneVoiceControl.words(command)
        if ["limpar cordas","apagar cordas","remover cordas"].contains(value) { clearAirStrings();return "Cordas removidas." }
        if ["desfazer corda","desfazer ultima corda"].contains(value) { undoAirString();return "Última corda removida." }
        if value == "consultar ano veiculo" { requestVehicleYear();return nil }
        if let profile=RealLifeSignProfile.command(value) {
            setMode(.libras);setSignProfile(profile);return "Reconhecimento: "+profile.title+"."
        }
        if value.hasPrefix("identificar ") || value == "o que estou vendo" {
            requestIdentification(kind:value.hasPrefix("identificar ") ? String(value.dropFirst(12)) : "cena");return nil
        }
        if value.hasPrefix("soletrar ") { signingText=String(command.dropFirst(9).prefix(80));return nil }
        if value.contains("desfazer") { undoDrawing();return "Último traço desfeito." }
        if value.contains("limpar") || value.contains("apagar desenho") { clearDrawing();return "Desenho limpo." }
        if value.contains("pausar") { setPaused(true);return status }
        if value.contains("retomar") { setPaused(false);return status }
        if value.contains("ingles") { targetLanguage="en";return "Destino: inglês." }
        if value.contains("espanhol") { targetLanguage="es";return "Destino: espanhol." }
        if value.contains("portugues") { targetLanguage="pt";return "Destino: português." }
        if value.contains("foto") || value.contains("captura") { captureProtectedPhoto();return nil }
        if value.contains("video") { status="Gravação de vídeo ainda não disponível nesta integração. A câmera e a captura de foto continuam ativas.";return nil }
        if value.contains("carro") { status="Scanner local ativo. Toque numa caixa para ver os campos confirmados.";return nil }
        if value.contains("sinal") || value.contains("libras") { status=sign?.status ?? "Mostre uma das letras suportadas; ainda não confirmei um sinal.";return nil }
        return nil
    }
    private func cancelYearRequest() {
        yearGeneration=UUID();yearRequested=false;yearTarget=nil;yearTimeout?.cancel();yearTimeout=nil;yearLookupJob?.cancel();yearLookupJob=nil
    }
    func requestVehicleYear() {
        guard !stopped else { return }
        if yearLookupJob != nil { identification="A consulta de ano já está em andamento.";return }
        if !mode.identifiesObjects { setMode(.vision) }
        if paused { setPaused(false) }
        cancelYearRequest();identificationReply=nil;yearRequested=true
        yearTarget=selectedCar?.id;identification="Lendo a placa do veículo enquadrado para consultar o ano…"
        let own=yearGeneration
        yearTimeout=Task { [weak self] in
            do { try await Task.sleep(for:.seconds(8)) } catch { return }
            guard let self,self.yearGeneration==own,self.yearRequested else { return }
            self.cancelYearRequest();self.identification="Não confirmei a placa. Enquadre a placa com boa luz e peça qual ano novamente. Nenhuma consulta foi gasta."
            self.identificationReply=self.identification
        }
        resolveYearRequest()
    }
    private func resolveYearRequest() {
        guard yearRequested,!paused,!stopped else { return }
        if yearTarget==nil {
            yearTarget=detections.filter(\.isVehicle).min{a,b in
                hypot(a.box.midX-0.5,a.box.midY-0.5)<hypot(b.box.midX-0.5,b.box.midY-0.5)
            }?.id
        }
        guard let target=yearTarget,let row=detections.first(where:{$0.id==target}),let plate=row.plate.flatMap(RealLifePlate.normalized) else { return }
        yearRequested=false;yearTimeout?.cancel();yearTimeout=nil
        identification="Consultando o ano pela placa…";let own=yearGeneration
        yearLookupJob=Task { [weak self] in
            guard let self else { return }
            let result=await self.plateLookup.lookup(plate)
            guard !Task.isCancelled,self.yearGeneration==own,!self.stopped,self.mode.identifiesObjects else { return }
            self.yearLookupJob=nil
            guard self.detections.contains(where:{$0.id==target && $0.plate==plate}) else { self.identification="O veículo saiu do quadro. O resultado fica salvo para a próxima consulta.";return }
            if result.state == .found,let vehicle=result.vehicle {
                self.yearResults[target]=vehicle
                if let index=self.detections.firstIndex(where:{$0.id==target}) { self.detections[index].registration=vehicle }
                self.identification=vehicle.spokenText
            } else { self.identification=result.message }
            self.identificationReply=self.identification
        }
    }
    func requestIdentification(kind:String="cena") {

        if paused { setPaused(false) }
        identificationTimeout?.cancel();identificationReply=nil
        identificationKind=kind;identificationPending=true;identification="Identificando animais e objetos…"
        if spatialCapturePriority { identification="Reconhecendo o quarto. A identificação volta quando a leitura terminar.";return }
        armIdentificationTimeout()
        if ProcessInfo.processInfo.systemUptime-lastDetectionArrival<1.2 { finishIdentification() }
    }
    private func armIdentificationTimeout() {
        identificationTimeout?.cancel()
        identificationTimeout=Task { [weak self] in
            do { try await Task.sleep(for:.seconds(4)) } catch { return }
            guard let self,self.identificationPending,!self.stopped,!self.spatialCapturePriority else { return }
            self.identificationPending=false
            self.identification=self.mode == .cars ? "Ainda não confirmei o modelo do carro pela aparência. Aproxime e mantenha o veículo inteiro no quadro." : "A câmera ainda não confirmou uma identificação. Aponte e tente novamente."
            self.identificationReply=self.identification
        }
    }
    private func finishIdentification() {
        if identificationKind == "veiculo" {
            guard let match=detections.first(where:{$0.isVehicle && $0.carMatch != nil})?.carMatch else {
                identification="Identificando o modelo pela aparência…";return
            }
            identificationPending=false;identificationTimeout?.cancel();identification=match.spoken
            if let index=carAnnouncements.firstIndex(where:{$0.text==match.spoken}) { carAnnouncements[index].requested=true }
            else { carAnnouncements.append(CarVisualAnnouncement(text:match.spoken,requested:true)) }
            return
        }
        identificationPending=false;identificationTimeout?.cancel()
        identification=RealLifeDetection.spokenSummary(detections,kind:identificationKind)
        identificationReply=identification
    }
    func captureProtectedPhoto() {
        guard !exporting else { status="Aguarde a captura atual terminar.";return }
        guard let pixels else { status="A câmera ainda não entregou um quadro. Aguarde e tente novamente.";return }
        exporting=true
        let source=CIImage(cvPixelBuffer:pixels).oriented(orientation),own=generation,strokes=drawing.strokes
        let e=source.extent,r=e.width/e.height
        let crop=r>displayAspect ? CGRect(x:e.midX-e.height*displayAspect/2,y:e.minY,width:e.height*displayAspect,height:e.height) : CGRect(x:e.minX,y:e.midY-e.width/displayAspect/2,width:e.width,height:e.width/displayAspect)
        let image=source.cropped(to:crop)
        status="Preparando captura com fundo borrado…"
        Task.detached(priority:.userInitiated) { [weak self] in
            let context=CIContext(options:[.cacheIntermediates:false])
            // Strongly blur the entire background, including unreadable/unconfirmed plates.
            let safe=image.clampedToExtent().applyingFilter("CIGaussianBlur",parameters:[kCIInputRadiusKey:max(image.extent.width,image.extent.height)*0.09]).cropped(to:image.extent)
            guard let cg=context.createCGImage(safe,from:image.extent) else { await self?.exportFailed(own);return }
            let rendered=UIGraphicsImageRenderer(size:CGSize(width:cg.width,height:cg.height)).image { ctx in
                UIImage(cgImage:cg).draw(in:CGRect(x:0,y:0,width:cg.width,height:cg.height))
                for stroke in strokes {
                    guard let first=stroke.points.first else { continue }
                    let path=UIBezierPath();path.lineWidth=stroke.width*CGFloat(cg.width)/400;path.lineCapStyle = .round
                    path.move(to:CGPoint(x:first.x*CGFloat(cg.width),y:first.y*CGFloat(cg.height)))
                    for p in stroke.points.dropFirst() { path.addLine(to:CGPoint(x:p.x*CGFloat(cg.width),y:p.y*CGFloat(cg.height))) }
                    UIColor.cyan.setStroke();path.stroke()
                }
            }
            do {
                guard let data=rendered.pngData() else { throw CocoaError(.fileWriteUnknown) }
                let file=FileManager.default.temporaryDirectory.appendingPathComponent("Jarvis-captura-"+UUID().uuidString+".png")
                try data.write(to:file,options:.atomic)
                await MainActor.run {
                    self?.exporting=false
                    guard let self,self.generation==own,!self.stopped else { try? FileManager.default.removeItem(at:file);return }
                    self.exportedFile=file;self.status="Captura protegida pronta para salvar ou compartilhar."
                }
            } catch { await self?.exportFailed(own) }
        }
    }
    private func exportFailed(_ own:UUID) { exporting=false;guard generation==own else { return };status="Não consegui preparar a captura. Libere espaço e tente novamente." }
    func stop() {
        identificationTimeout?.cancel();identificationPending=false;identification="";identificationReply=nil
        cancelYearRequest();Task { await plateLookup.cancelPending() }
        stopped=true;generation=UUID();airBoard.clear();airStringsVisible=false;player.stop();pixels=nil;detections=[];sceneTags=[];text=[];translated=[:];sign=nil;selectedCar=nil;carAnnouncements=[]
        signs.reset();processor.reset()
    }
}
