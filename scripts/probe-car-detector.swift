import Foundation
import CoreML
import Vision
import CoreImage
let url=try MLModel.compileModel(at:URL(fileURLWithPath:"JarvisPhone/Resources/YOLOv3TinyInt8LUT.mlmodel"))
let config=MLModelConfiguration();config.computeUnits = .cpuOnly
let native=try MLModel(contentsOf:url,configuration:config)
print("INPUT",native.modelDescription.inputDescriptionsByName)
print("OUTPUT",native.modelDescription.outputDescriptionsByName)
let model=try VNCoreMLModel(for:native)
for name in ["civic_test","civic_calibration","corolla_test","tcross_test"] {
 for (title,option) in [("fill",VNImageCropAndScaleOption.scaleFill),("fit",.scaleFit),("crop",.centerCrop)] {
  let request=VNCoreMLRequest(model:model);request.imageCropAndScaleOption=option
  try VNImageRequestHandler(url:URL(fileURLWithPath:"JarvisPhoneTests/Resources/CarVision/"+name+".jpg")).perform([request])
  print(name,title,"RESULTS",request.results?.count ?? 0)
  for result in (request.results ?? []).prefix(8) {
   if let object=result as? VNRecognizedObjectObservation { print("OBJECT",object.labels.prefix(3).map{($0.identifier,$0.confidence)},object.boundingBox) }
   else if let feature=result as? VNCoreMLFeatureValueObservation { print("TENSOR",feature.featureName,feature.featureValue.multiArrayValue?.shape ?? []) }
   else {print(type(of:result),result)}
  }
 }
}

let labels=try VNClassifyImageRequest().supportedIdentifiers()
print("BIOLOGICAL_LABELS",labels.filter{ value in ["flower","rose","plant","orchid","bird","parrot","fern","tree","palm","dog","labrador","butterfly"].contains(where:value.contains)})
