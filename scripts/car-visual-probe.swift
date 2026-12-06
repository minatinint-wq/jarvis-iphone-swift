import Foundation
import CoreML
import CoreImage
import ImageIO

let args=CommandLine.arguments
let resources=URL(fileURLWithPath:args[1]),folder=URL(fileURLWithPath:args[2]),model=URL(fileURLWithPath:args[3])
let classifier=try CarVisualClassifier(directory:resources,modelURL:model,computeUnits:.cpuOnly)
let fixtures=try JSONSerialization.jsonObject(with:Data(contentsOf:folder.appendingPathComponent("fixtures.json"))) as! [[String:Any]]
let context=CIContext(options:[.cacheIntermediates:false])
var rows:[[String:Any]]=[]
for fixture in fixtures {
    let file=fixture["file"] as! String,url=folder.appendingPathComponent(file)
    let source=CIImage(contentsOf:url)!
    for variant in ["clean","motion3","motion5","shake","dim"] {
        var image=source
        if variant.hasPrefix("motion") { image=image.clampedToExtent().applyingFilter("CIMotionBlur",parameters:[kCIInputRadiusKey:variant=="motion3" ? 3.0:5.0,kCIInputAngleKey:0.4]).cropped(to:source.extent) }
        if variant=="shake" {
            image=image.clampedToExtent().transformed(by:CGAffineTransform(translationX:4,y:-3).rotated(by:0.02)).cropped(to:source.extent)
        }
        if variant=="dim" { image=image.applyingFilter("CIExposureAdjust",parameters:[kCIInputEVKey:-0.65]) }
        let input=classifier.image(image,box:CGRect(x:0,y:0,width:1,height:1))!
        let start=ProcessInfo.processInfo.systemUptime,logits=try classifier.logits(input)
        rows.append(["file":file,"split":fixture["split"]!,"label":fixture["label"]!,"variant":variant,"milliseconds":(ProcessInfo.processInfo.systemUptime-start)*1000,"logits":logits])
    }
}
try JSONSerialization.data(withJSONObject:rows,options:[.sortedKeys]).write(to:URL(fileURLWithPath:args[4]))
print("Real Core ML inference completed: \(rows.count) cases; motion 3/5px, affine shake and dim exposure")
