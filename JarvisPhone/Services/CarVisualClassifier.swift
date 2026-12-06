import Vision
import CoreML
import CoreImage

/// Used on the existing inference queue. No second camera, network or plate.
final class CarVisualClassifier {
    let catalog:CarVisualCatalog
    private let model:VNCoreMLModel
    private let context=CIContext(options:[.cacheIntermediates:false])
    init(bundle:Bundle = .main,directory:URL? = nil,modelURL:URL? = nil,computeUnits:MLComputeUnits = .cpuAndNeuralEngine)throws {
        catalog=try CarVisualCatalog(bundle:bundle,directory:directory)
        guard let url=modelURL ?? bundle.url(forResource:"AutoVisionCars",withExtension:"mlmodelc") else { throw CocoaError(.fileNoSuchFile) }
        let config=MLModelConfiguration();config.computeUnits=computeUnits
        let native=try MLModel(contentsOf:url,configuration:config)
        guard native.modelDescription.inputDescriptionsByName["image"]?.imageConstraint?.pixelsWide==384,
              native.modelDescription.outputDescriptionsByName["logits"]?.multiArrayConstraint?.shape.map(\.intValue)==[1,897] else { throw CocoaError(.fileReadCorruptFile) }
        model=try VNCoreMLModel(for:native)
    }
    /// Keep the entire vehicle plus context, then pad to a square. A tight or
    /// stretched crop loses the front/rear shapes needed to distinguish models.
    func image(_ source:CIImage,box:CGRect)->CGImage? {
        let e=source.extent
        let rect=CGRect(x:e.minX+box.minX*e.width,y:e.minY+box.minY*e.height,width:box.width*e.width,height:box.height*e.height).intersection(e)
        guard !rect.isNull,rect.width>=48,rect.height>=32 else { return nil }
        let side=max(rect.width,rect.height)*1.18
        let square=CGRect(x:rect.midX-side/2,y:rect.midY-side/2,width:side,height:side)
        let background=CIImage(color:CIColor(red:0.45,green:0.45,blue:0.45)).cropped(to:square)
        let filled=source.cropped(to:square.intersection(e)).composited(over:background)
        return context.createCGImage(filled,from:square)
    }
    func logits(_ image:CGImage)throws->[Double] {
        let request=VNCoreMLRequest(model:model);request.imageCropAndScaleOption = .scaleFill
        try VNImageRequestHandler(cgImage:image,orientation:.up).perform([request])
        guard let result=(request.results as? [VNCoreMLFeatureValueObservation])?.first(where:{$0.featureName=="logits"})?.featureValue.multiArrayValue,result.count==897 else { throw CocoaError(.fileReadCorruptFile) }
        return (0..<result.count).map{result[$0].doubleValue}
    }
    func classify(_ image:CGImage)throws->CarVisualMatch? { catalog.accepted(logits:try logits(image)) }
}
