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
    var productCode: String?
    var vegetation=false
    var text:[RealLifeText]=[]
    var message:String=""
    var milliseconds:Double=0
    var memorySummary68=""
}

/// Single-flight inference. Never opens a camera and never transmits a frame.
final class RealLifeFrameProcessor:@unchecked Sendable {
    private struct Observation {
        let label:String, confidence:Float, boundingBox:CGRect
    }
    private let productReader = ProductBarcodeReader61()
    private let brazilPlants = BrazilPlantRecognizer61()
    private var plantModel:VNCoreMLModel?
    private var plantLoadFailed=false
    private var plantVotes=[UUID:PlantVisualVote]()
    private var scenePlantVote=PlantVisualVote()
    private var vegetationInScene=false
    private var lastPlantInference = -Double.infinity
    private var lastCarSamples=[UUID:Double]()
    private var useDetailView=false
    private var nextDetailProbe = -Double.infinity

    private func objects(_ handler:VNImageRequestHandler,model:VNCoreMLModel,
                         region:CGRect=CGRect(x:0,y:0,width:1,height:1)) throws -> [Observation] {
        let req=VNCoreMLRequest(model:model)
        req.imageCropAndScaleOption = .scaleFit
        try handler.perform([req])
        return (req.results as? [VNRecognizedObjectObservation] ?? []).compactMap { observation in
            guard let top=observation.labels.first,top.confidence>=0.32 else { return nil }
            let b=observation.boundingBox
            let box=CGRect(x:region.minX+b.minX*region.width,y:region.minY+b.minY*region.height,
                           width:b.width*region.width,height:b.height*region.height)
            return Observation(label:RealLifeDetection.canonical(top.identifier),confidence:top.confidence,boundingBox:box)
        }
    }

    private func rankPlant(_ image:CIImage,region:CGRect)->PlantVisualMatch? {
        guard !isSuspended() else { return nil }
        let rect = VNImageRectForNormalizedRect(region, Int(image.extent.width), Int(image.extent.height)).intersection(image.extent)
        guard rect.width >= 64, rect.height >= 64, let pixels = context.createCGImage(image, from: rect) else { return nil }
        if plantModel == nil && !plantLoadFailed {
            do {
                guard let url = Bundle.main.url(forResource: "StreetFlora", withExtension: "mlmodelc") else { throw CocoaError(.fileNoSuchFile) }
                let config = MLModelConfiguration()
                config.computeUnits = .cpuAndNeuralEngine
                plantModel = try VNCoreMLModel(for: MLModel(contentsOf: url, configuration: config))
            } catch { plantLoadFailed = true }
        }
        var match: PlantVisualMatch?
        if let plantModel {
            let request = VNCoreMLRequest(model: plantModel)
            request.imageCropAndScaleOption = .scaleFill
            if (try? VNImageRequestHandler(cgImage: pixels).perform([request])) != nil,
               let ranked = request.results as? [VNClassificationObservation] {
                match = PlantVisualMatch.candidate(ranked.prefix(5).map { ($0.identifier, $0.confidence) })
            }
        }
        guard !isSuspended() else { return nil }
        return brazilPlants.refine(match, image: pixels)
    }

    private let queue=DispatchQueue(label:"jarvis.real-life.inference",qos:.utility)
    private let lock=NSLock()
    private var busy=false
    private var suspended=false
    func setSuspended(_ value:Bool) { lock.lock();suspended=value;lock.unlock() }
    private func isSuspended()->Bool { lock.lock();defer { lock.unlock() };return suspended }
    private var detector:VNCoreMLModel?
    private var modelError:String?
    private var tracks=RealLifeTracks()
    private var memory68=DetectionMemory68()
    func clearMemory68() { queue.async { [self] in memory68.clear();tracks=RealLifeTracks() } }
    private func signature68(_ image:CIImage,region:CGRect)->[UInt8] {
        let rect=VNImageRectForNormalizedRect(region,Int(image.extent.width),Int(image.extent.height)).intersection(image.extent)
        guard rect.width>8,rect.height>8 else{return []}
        let crop=image.cropped(to:rect).transformed(by:CGAffineTransform(translationX:-rect.minX,y:-rect.minY))
            .transformed(by:CGAffineTransform(scaleX:8/rect.width,y:8/rect.height))
        var rgba=[UInt8](repeating:0,count:256)
        rgba.withUnsafeMutableBytes{context.render(crop,toBitmap:$0.baseAddress!,rowBytes:32,bounds:CGRect(x:0,y:0,width:8,height:8),format:.RGBA8,colorSpace:CGColorSpaceCreateDeviceRGB())}
        var gray=[UInt8]()
        for i in stride(from:0,to:256,by:4) {
            let r=Int(rgba[i]),g=Int(rgba[i+1]),b=Int(rgba[i+2])
            gray.append(UInt8((r+g+b)/3))
        }
        return gray
    }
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
    // Cheap trigger for the botanical classifier when the general scene classifier
    // misses foliage. Color alone never supplies a genus or a species.
    private func hasFoliageColors(_ image:CIImage)->Bool {
        let n=20,e=image.extent
        guard e.width>0,e.height>0 else { return false }
        let small=image.transformed(by:CGAffineTransform(translationX:-e.minX,y:-e.minY))
            .transformed(by:CGAffineTransform(scaleX:CGFloat(n)/e.width,y:CGFloat(n)/e.height))
        var bytes=[UInt8](repeating:0,count:n*n*4)
        bytes.withUnsafeMutableBytes { data in
            context.render(small,toBitmap:data.baseAddress!,rowBytes:n*4,bounds:CGRect(x:0,y:0,width:n,height:n),format:.RGBA8,colorSpace:CGColorSpaceCreateDeviceRGB())
        }
        var green=0
        for i in stride(from:0,to:bytes.count,by:4) {
            let r=Int(bytes[i]),g=Int(bytes[i+1]),b=Int(bytes[i+2])
            if g>40,g*100>r*106,g-b>15 { green+=1 }
        }
        return green*5 >= n*n
    }
    func submit(_ pixels:CVPixelBuffer,orientation:CGImagePropertyOrientation,transform:CGAffineTransform,time:Double,mode:RealLifeMode,readText:Bool=false,enrich:Bool=true,plantRequested:Bool=false,plateTarget:UUID? = nil,completion:@escaping(RealLifeFrameResult)->Void) {
        lock.lock();guard !busy,!suspended else { lock.unlock();return };busy=true;lock.unlock()
        queue.async { [self] in
            let completed:RealLifeFrameResult?=autoreleasepool {
                guard !isSuspended() else { return nil }
                let start=ProcessInfo.processInfo.systemUptime
                var result=RealLifeFrameResult()
                if enrich && mode.identifiesObjects && ProcessInfo.processInfo.thermalState.rawValue < ProcessInfo.ThermalState.serious.rawValue {
                    result.productCode = productReader.scan(pixels, orientation: orientation, time: time)
                }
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
                        let image=CIImage(cvPixelBuffer:pixels).oriented(orientation)
                        var observations=try objects(VNImageRequestHandler(cvPixelBuffer:pixels,orientation:orientation),model:detector)
                        // Reinspect the middle at a larger scale when the overview misses a subject.
                        if enrich,!isSuspended(),!observations.contains(where:{["car","laptop","tv"].contains($0.label) && $0.confidence>=0.5}),time>=nextDetailProbe || useDetailView {
                            let region=CGRect(x:0.18,y:0.18,width:0.64,height:0.64)
                            let rect=VNImageRectForNormalizedRect(region,Int(image.extent.width),Int(image.extent.height))
                            let detail=(try? objects(VNImageRequestHandler(ciImage:image.cropped(to:rect)),model:detector,region:region)) ?? []
                            var added=false
                            for item in detail where !observations.contains(where:{
                                $0.label==item.label && RealLifeTracks.iou($0.boundingBox,item.boundingBox)>0.30
                            }) { observations.append(item);added=true }
                            useDetailView=added
                            nextDetailProbe=time+1.3
                        }
                        let detections=observations.compactMap { obs -> RealLifeDetection? in
                            let box=Self.displayBox(obs.boundingBox,orientation:orientation,transform:transform)
                            guard !box.isNull,box.width>0.001,box.height>0.001 else { return nil }
                            return RealLifeDetection(label:obs.label,box:box,confidence:obs.confidence)
                        }
                        result.detections=tracks.update(detections,time:time)
                        var signatures=[UUID:[UInt8]]()
                        for row in result.detections.prefix(8) where row.label != "person" {
                            if let obs=observations.first(where:{$0.label==row.label && Self.displayBox($0.boundingBox,orientation:orientation,transform:transform)==row.box}) {
                                signatures[row.id]=signature68(image,region:obs.boundingBox)
                            }
                        }
                        result.detections=memory68.recall(result.detections,signatures:signatures,at:time)
                        tracks.commit(result.detections)

                        if mode.identifiesObjects && enrich {
                            func observation(for row:RealLifeDetection)->Observation? {
                                observations.first{$0.label==row.label && Self.displayBox($0.boundingBox,orientation:orientation,transform:transform)==row.box}
                            }
                            for index in result.detections.indices.prefix(12) {
                                let row=result.detections[index]
                                guard !row.isVehicle,row.label != "person",let observation=observation(for:row) else { continue }
                                let r=observation.boundingBox
                                let rect=CGRect(x:r.minX*image.extent.width,y:r.minY*image.extent.height,width:r.width*image.extent.width,height:r.height*image.extent.height).intersection(image.extent)
                                guard rect.width>=32,rect.height>=32,let crop=context.createCGImage(image,from:rect) else { continue }
                                result.detections[index].color=Self.bodyColor(crop,vehicle:false)
                                if row.label=="cell phone",row.device==nil,time-lastDeviceRead>=1.2,!isSuspended() {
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
                            for vehicle in vehicles.sorted(by:{(lastCarSamples[$0.id] ?? -.infinity)<(lastCarSamples[$1.id] ?? -.infinity)}).prefix(3) {
                                guard let observation=observation(for:vehicle),let index=result.detections.firstIndex(where:{$0.id==vehicle.id}) else { continue }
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
                                result.detections[index].plate=votes[vehicle.id]?.confirmed ?? vehicle.plate
                                result.detections[index].color=Self.bodyColor(crop)
                                result.detections[index].type=["bus":"ônibus","truck":"caminhão","motorcycle":"moto"][vehicle.label]
                                // A second model names the car by appearance. At most one
                                // crop per 0.9 s; the live AR camera is never paused for it.
                                if !isSuspended(),vehicle.label=="car",vehicle.carMatch==nil,rect.width>=96,rect.height>=64 {
                                    if carClassifier==nil && !carClassifierError {
                                        do { carClassifier=try CarVisualClassifier() } catch { carClassifierError=true }
                                    }
                                    var vote=carVotes[vehicle.id] ?? CarVisualConsensus()
                                    if vote.confirmed==nil,time-lastCarInference>=0.9,let classifier=carClassifier,
                                       let input=classifier.image(image,box:r) {
                                        lastCarInference=time;lastCarSamples[vehicle.id]=time
                                        let prediction=try? classifier.classify(input)
                                        vote.observe(prediction,time:time);carVotes[vehicle.id]=vote
                                    }
                                    result.detections[index].carMatch=vote.confirmed
                                    result.detections[index].model=vote.confirmed?.model
                                }
                            }
                            let live=tracks.recentIDs;votes=votes.filter{live.contains($0.key)}
                            carVotes=carVotes.filter{live.contains($0.key)}
                            deviceVotes=deviceVotes.filter{live.contains($0.key)}
                            lastCarSamples=lastCarSamples.filter{time-$0.value<6}
                            if mode == .vision,time-lastSceneRead>=1.35,!isSuspended() {
                                lastSceneRead=time
                                let scene=VNClassifyImageRequest()
                                if (try? VNImageRequestHandler(cvPixelBuffer:pixels,orientation:orientation).perform([scene])) != nil {
                                    vegetationInScene=(scene.results ?? []).contains{PlantVisualMatch.vegetation($0.identifier,confidence:$0.confidence)}
                                    let tags=(scene.results ?? []).compactMap{RealLifeSceneTag.read($0.identifier,confidence:$0.confidence)}
                                    var unique:Set<String>=[]
                                    let current=tags.filter{unique.insert($0.name).inserted}.prefix(2)
                                    sceneTags=current.filter{previousTags.contains($0.name)}
                                    previousTags=Set(current.map(\.name))
                                } else { sceneTags=[];previousTags=[];vegetationInScene=false }
                                if !vegetationInScene,vehicles.isEmpty { vegetationInScene=hasFoliageColors(image) }
                            }
                            result.sceneTags=mode == .vision ? sceneTags:[]
                            result.vegetation=mode == .vision && vegetationInScene
                            let plants=result.detections.indices.filter{result.detections[$0].isPlant}
                            plantVotes=plantVotes.filter{time-$0.value.sampledAt<=4}
                            if !plants.isEmpty { scenePlantVote=PlantVisualVote() }
                            if time-lastPlantInference>=0.70,!isSuspended() {
                                if let i=plants.min(by:{(plantVotes[result.detections[$0].id]?.sampledAt ?? -.infinity)<(plantVotes[result.detections[$1].id]?.sampledAt ?? -.infinity)}),
                                   let obs=observation(for:result.detections[i]) {
                                    let id=result.detections[i].id
                                    var vote=plantVotes[id] ?? PlantVisualVote()
                                    vote.observe(rankPlant(image,region:obs.boundingBox),time:time)
                                    plantVotes[id]=vote;lastPlantInference=time
                                } else if vegetationInScene || plantRequested {
                                    // No tree class in COCO. Evaluate the actual view, without drawing a fictitious box.
                                    let region=CGRect(x:0.08,y:0.08,width:0.84,height:0.84)
                                    let match=rankPlant(image,region:region)
                                    scenePlantVote.observe(vegetationInScene || (match?.score ?? 0)>=0.70 ? match:nil,time:time)
                                    lastPlantInference=time
                                } else { scenePlantVote=PlantVisualVote() }
                            }
                            for i in plants {
                                result.detections[i].plant=plantVotes[result.detections[i].id]?.match ?? result.detections[i].plant
                            }
                            if plants.isEmpty,(vegetationInScene || plantRequested),time-scenePlantVote.sampledAt<1.5,let m=scenePlantVote.match {
                                result.sceneTags.insert(RealLifeSceneTag(name:m.qualifiedName,confidence:m.score,biological:true,plant:m),at:0)
                            }
                            tracks.commit(result.detections)
                            if mode == .cars { result.message=vehicles.isEmpty ? "Nenhum veículo confirmado na imagem." : carClassifierError ? "Classificador de carros indisponível neste pacote." : "Identificação visual local · mantenha o carro inteiro no quadro por um instante." }
                        }
                    }
                    if (mode == .translate || readText) && !isSuspended() {
                        let request=VNRecognizeTextRequest();request.recognitionLevel = .accurate
                        request.automaticallyDetectsLanguage=true;request.usesLanguageCorrection=true
                        try VNImageRequestHandler(cvPixelBuffer:pixels,orientation:orientation).perform([request])
                        result.text=(request.results ?? []).prefix(18).compactMap { line in
                            guard let text=line.topCandidates(1).first,text.confidence>=0.65,text.string.count<=240 else { return nil }
                            let box=Self.displayBox(line.boundingBox,orientation:orientation,transform:transform)
                            guard !box.isNull,box.width>0,box.height>0 else { return nil }
                            return RealLifeText(text:text.string,box:box,confidence:text.confidence)
                        }
                    }
                    memory68.commit(result.detections,at:time)
                    let names=Set(memory68.seenKinds.values).sorted().prefix(12)
                    result.memorySummary68=names.isEmpty ? "Ainda não confirmei objetos nesta sessão." : "Já vi nesta sessão: "+names.joined(separator:", ")+". Isso não confirma que continuam na câmera agora."
                    if result.message.isEmpty { result.message=modelError ?? (mode == .translate ? (result.text.isEmpty ? "Não consegui ler. Aproxime o texto e melhore a luz." : "Texto lido no iPhone.") : "Reconhecimento local · \(result.detections.count) objetos") }
                } catch { result.message="Não consegui analisar este quadro. A câmera continua ativa; melhore a luz e tente novamente." }
                result.milliseconds=(ProcessInfo.processInfo.systemUptime-start)*1000
                return result
            }
            lock.lock();busy=false;lock.unlock()
            if let completed { completion(completed) }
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
    func reset() { queue.async { [self] in plantVotes=[:];scenePlantVote=PlantVisualVote();lastPlantInference = -.infinity;vegetationInScene=false;lastCarSamples=[:];useDetailView=false;nextDetailProbe = -.infinity;votes=[:];carVotes=[:];deviceVotes=[:];lastDeviceRead = -.infinity;lastPlateRead = -.infinity;lastSceneRead = -.infinity;sceneTags=[];previousTags=[];carClassifier=nil;carClassifierError=false;lastCarInference = -.infinity;tracks=RealLifeTracks();detector=nil;modelError=nil } }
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
    let translation67=ARTranslation67()
    let mega70=MegaKitService70()
    let field67=FieldContext67()
    let sound67=SpatialSound67()
    let materials67=SurfaceMaterials67()
    let materialPlacement67=MaterialPlacement67()
    weak var spatialView67:ARSCNView?
    var extrasBound67=false
    var applyExistingMaterial67:((SurfaceMaterialReady67,SurfaceMaterialTarget67)->Bool)?
    var removeExistingMaterial67:((SurfaceMaterialTarget67)->Void)?
    var closeProjectedMenu67:(()->Void)?
    var translationActive67:Bool { mode == .translate || translation67.enabled }
    let visualMemory = VisualMemoryStore()
    let fieldUtilities = FieldUtilities63()
    let workbench = Workbench63()
    func interactiveHand(_ sample:SpatialHandSample?, size:CGSize)->Bool {
        guard !paused,!stopped else {return false}
        if visualMemory.hand(sample,size:size) || workbench.hand(sample,size:size) {return true}
        if fieldUtilities.solarActive {
            let pinch=(sample?.ratio ?? 1)<0.30
            fieldUtilities.scrubSun(x:(sample?.point.x ?? 0)/max(1,size.width),pinching:pinch)
            return pinch
        }
        return false
    }
    func suspendExtras() {mega70.suspend();visualMemory.suspend();fieldUtilities.stop();workbench.suspend();translation67.suspend();suspendAdvanced67()}
    let sky=SkyObservation()
    private let productLookup = ProductLookup61()
    private let fieldGuide = NearbyFieldGuide61()
    @Published private(set) var productLabel = ""
    private var recentGTIN: String?
    private var productSeenAt = Date.distantPast
    private var fieldQuery: Task<Void, Never>?
    private var fieldProductTarget: String?
    private var fieldRequest = UUID()

    func clearFieldQuery() {
        fieldQuery?.cancel()
        fieldQuery = nil
        fieldProductTarget = nil
        fieldRequest = UUID()
    }

    private func receiveProduct(_ code: String?) {
        mega70.observeCode(code)
        if let code {
            if let target = fieldProductTarget, target != code { clearFieldQuery() }
            if recentGTIN != code || productLabel.isEmpty { productLabel = productLookup.label(for: code) }
            recentGTIN = code
            productSeenAt = Date()
        } else if !productLabel.isEmpty && Date().timeIntervalSince(productSeenAt) > 6 {
            productLabel = ""
        }
    }

    private func requestFieldInfo(_ action: String) -> String? {
        guard !stopped, !paused else { return "Retome a detecção para consultar pelo HUD." }
        let product = action == "consultar produto" || action == "comparar precos"
        let code = recentGTIN
        if product && (code == nil || Date().timeIntervalSince(productSeenAt) > 30) {
            return "Mostre o código de barras da embalagem e repita o pedido."
        }
        clearFieldQuery()
        let request = fieldRequest
        fieldProductTarget = product ? code : nil
        fieldQuery = Task { [weak self] in
            guard let self else { return }
            let answer: String
            if product, let code {
                if action == "comparar precos" { answer = await self.productLookup.compare(gtin: code) }
                else { answer = await self.productLookup.identify(gtin: code) }
                if !Task.isCancelled, self.fieldRequest == request, self.recentGTIN == code, Date().timeIntervalSince(self.productSeenAt) <= 6 {
                    self.productLabel = self.productLookup.label(for: code)
                }
            } else {
                answer = await self.fieldGuide.lookup(action == "aves na regiao" ? .birds : .landmarks)
            }
            guard !Task.isCancelled, self.fieldRequest == request, !self.stopped, !self.paused, !answer.isEmpty else { return }
            self.fieldQuery = nil
            self.fieldProductTarget = nil
            self.identification = answer
            self.identificationReply = answer
        }
        return nil
    }
    private var vegetationInView=false
    private var lookingAtPlant:Bool {
        detections.contains(where:\.isPlant) || (detections.isEmpty && vegetationInView)
    }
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
        if value != .vision,mega70.conjuring71 {mega70.stop()}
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
        status = value == .libras ? "Letras e gestos locais · mostre uma mão inteira por um instante." : value == .strings ? "Pinça no espaço livre, estique e solte para criar. Puxe uma corda existente para tocar." : value == .sketch ? "Indicador estendido desenha. Abra a mão para interromper o traço." : value == .camera ? "Captura protegida na mesma câmera. Imagens exportadas têm fundo borrado." : "Modo \(value.title) · a câmera continua aberta."
    }
    func togglePause() { setPaused(!paused) }
    private(set) var exclusiveJutsu72=false
    func setExclusiveJutsu72(_ enabled:Bool) {
        guard exclusiveJutsu72 != enabled else{return}
        objectWillChange.send();exclusiveJutsu72=enabled;generation=UUID();lastFrameTime = -.infinity
        identificationTimeout?.cancel();identificationPending=false;identificationReply=nil;detections=[];text=[];sign=nil;carAnnouncements=[]
        if enabled {
            player.silence();airBoard.resetGesture();airStringsVisible=false;drawing.hand(nil,drawing:false);signs.reset()
            visualMemory.suspend();fieldUtilities.stop();workbench.suspend();translation67.suspend();suspendAdvanced67()
        }
    }
    private var budget68=PerceptionBudget68()
    private var handPriorityUntil68 = -Double.infinity
    private(set) var memorySummary68="Ainda não confirmei objetos nesta sessão."
    func prioritizeHand68(_ present:Bool) {
        if present {handPriorityUntil68=ProcessInfo.processInfo.systemUptime+0.55}
    }
    func clearDetectionMemory68() {
        generation=UUID();processor.clearMemory68();memorySummary68="Memória de objetos desta sessão apagada.";detections=[];lastFrameTime = -.infinity
    }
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
        if paused { suspendExtras(); clearFieldQuery(); recentGTIN = nil; productLabel = "" }
        if paused { sky.suspend();player.silence();airBoard.resetGesture();airStringsVisible = !airBoard.strings.isEmpty;drawing.hand(nil,drawing:false);carAnnouncements=[] }
        status=paused ? "Análise pausada · câmera continua ao vivo." : "Análise retomada."
    }
    func frame(_ frame:ARFrame,view:ARSCNView) {
        guard !stopped else { return }
        if exclusiveJutsu72 {pixels=frame.capturedImage;return}
        spatialView67=view;bindAdvanced67()
        if !paused {sound67.update(frame:frame,view:view);materialPlacement67.frame(frame,view:view)}
        pixels=frame.capturedImage
        let face=view.window?.windowScene?.interfaceOrientation ?? .portrait
        if !paused {
            sky.update(frame:frame,orientation:face,size:view.bounds.size)
            workbench.frame(frame,view:view)
            if !spatialCapturePriority {
                visualMemory.frame(frame,view:view)
                fieldUtilities.frame(frame,orientation:face,size:view.bounds.size)
            }
        }
        displayAspect=view.bounds.width/max(1,view.bounds.height)
        orientation=face == .landscapeLeft ? .down : face == .landscapeRight ? .up : face == .portraitUpsideDown ? .left : .right
        let handPriority68=ProcessInfo.processInfo.systemUptime<handPriorityUntil68 || mode.capturesHands || airStringGestureActive
        mega70.frame(frame,allowed:!paused && !mode.capturesHands && !mega70.conjuring71 && !airStringGestureActive && !spatialCapturePriority && ProcessInfo.processInfo.thermalState.rawValue<2,orientation:orientation)
        let interval68=max(translationActive67 ? 0.8:0,budget68.interval(hands:handPriority68,requested:identificationPending || yearRequested,thermal:ProcessInfo.processInfo.thermalState.rawValue))
        if ProcessInfo.processInfo.systemUptime-lastDetectionArrival>2,!detections.isEmpty {detections=[]}
        guard !paused,!spatialCapturePriority,frame.timestamp-lastFrameTime>=interval68 else { return }
        lastFrameTime=frame.timestamp
        let own=generation,selected=mode
        let transform=frame.displayTransform(for:face,viewportSize:view.bounds.size)
        let sampledCamera=frame.camera.transform
        processor.submit(frame.capturedImage,orientation:orientation,transform:transform,time:frame.timestamp,mode:.vision,readText:translationActive67 || fieldUtilities.needsOCR || workbench.needsOCR,enrich:!handPriority68 && ProcessInfo.processInfo.thermalState.rawValue<2,plantRequested:identificationPending && identificationKind=="planta",plateTarget:yearRequested ? yearTarget:nil) { [weak self] result in
            Task { @MainActor in
                guard let self,!self.stopped,self.generation==own,self.mode==selected,!self.paused,!self.spatialCapturePriority else { return }
                self.budget68.observe(milliseconds:result.milliseconds)
                if let current=self.spatialView67?.session.currentFrame?.camera.transform {
                    let a=current.columns.3,b=sampledCamera.columns.3
                    guard simd_distance(SIMD3(a.x,a.y,a.z),SIMD3(b.x,b.y,b.z))<0.15,
                          simd_dot(current.columns.2,sampledCamera.columns.2)>0.985 else {return}
                }

                self.memorySummary68=result.memorySummary68
                self.receiveProduct(result.productCode)
                self.fieldUtilities.receive(text:result.text)
                self.translation67.receive(result.text)
                self.workbench.receive(result.text,camera:sampledCamera)
                self.vegetationInView=result.vegetation
                self.sceneTags=result.sceneTags;self.receiveDetections(result.detections);self.text=result.text;self.status=result.message;self.latencyMS=result.milliseconds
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
        visualMemory.observe(rows,time:time)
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
        if SpatialWorkspace72.parse(command) == .normal {
            _=mega70.handle("modo normal");setMode(.vision);paused=false;status="Modo normal · interfaces e módulos disponíveis.";return nil
        }
        if mega70.handle(command) {return nil}
        if let action=LocalWorkspace68.parse(command) {
            if action == .memory {return memorySummary68}
            if action == .forgetObjects {clearDetectionMemory68();return memorySummary68}
        }

        if AdvancedLife67.recognizes(command) {return handleAdvanced67(command)}
        if let action=ARTranslationCommand67.parse(command) {
            objectWillChange.send()
            if action == .disable,mode == .translate {setMode(.vision)}
            if case .language(let code)=action { targetLanguage=code;translated=[:] }
            return translation67.perform(action)
        }
        let value=PhoneVoiceControl.words(command)
        if let action=WorkbenchAction.parse(command) {
            guard !paused else {return "Retome a análise para usar a bancada."}
            return workbench.perform(action)
        }
        if let action=FieldUtilityCommand.parse(command) {
            guard !paused else {return "Retome a análise para usar o guia."}
            return fieldUtilities.perform(action)
        }
        if let action=VisualMemoryCommand.parse(command) {
            guard !paused || action == .erase || action == .disable else {return "Retome a análise para usar a memória visual."}
            return visualMemory.perform(action)
        }
        if ["limpar cordas","apagar cordas","remover cordas"].contains(value) { clearAirStrings();return "Cordas removidas." }
        if ["desfazer corda","desfazer ultima corda"].contains(value) { undoAirString();return "Última corda removida." }
        if value.hasPrefix("rota para ") { sky.route.begin(String(value.dropFirst("rota para ".count)));return nil }
        if value == "cancelar rota" { sky.route.end(announce:true);return nil }
        if value == "reconhecer som" { return AmbientSound61.shared.answer() }
        if ["consultar produto", "comparar precos", "aves na regiao", "lugares na regiao"].contains(value) { return requestFieldInfo(value) }
        if value == "mostrar iss" { sky.focusISS();return "Localizando a Estação Espacial." }
        if value == "abrir ceu" { sky.select(true);return "God Eye ativo. Aponte para o céu." }
        if value == "fechar ceu" { sky.select(false);return "Céu desativado." }
        if value == "consultar ano veiculo" { requestVehicleYear();return nil }
        if let profile=RealLifeSignProfile.command(value) {
            setMode(.libras);setSignProfile(profile);return "Reconhecimento: "+profile.title+"."
        }
        if value.hasPrefix("identificar ") || value == "o que estou vendo" {
            requestIdentification(kind:value.hasPrefix("identificar ") ? String(value.dropFirst("identificar ".count)) : "cena");return nil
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
        identificationKind=kind;identificationPending=true;identification=kind=="planta" ? "Observando folhas, ramos e botões…":"Identificando animais e objetos…"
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
            self.identification=(self.identificationKind=="planta" || (self.identificationKind=="cena" && self.lookingAtPlant)) ? PlantVisualMatch.guidance : self.identificationKind=="veiculo" || self.mode == .cars ? "Ainda não confirmei o modelo do carro pela aparência. Aproxime e mantenha o veículo inteiro no quadro." : "A câmera ainda não confirmou uma identificação. Aponte e tente novamente."
            self.identificationReply=self.identification
        }
    }
    private func finishIdentification() {
        let botanical=detections.compactMap(\.plant).first ?? sceneTags.compactMap(\.plant).first
        if identificationKind=="planta" || (identificationKind=="cena" && (botanical != nil || lookingAtPlant)) {
            guard let botanical else { return }
            identificationPending=false;identificationTimeout?.cancel()
            identification=botanical.qualifiedName+"."
            identificationReply=identification
            return
        }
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
        suspendExtras();cancelYearRequest();Task { await plateLookup.cancelPending() }
        clearFieldQuery(); recentGTIN = nil; productLabel = ""
        sky.suspend();sky.route.end();stopped=true;generation=UUID();airBoard.clear();airStringsVisible=false;player.stop();pixels=nil;detections=[];sceneTags=[];text=[];translated=[:];sign=nil;selectedCar=nil;carAnnouncements=[]
        signs.reset();processor.reset()
    }
}
