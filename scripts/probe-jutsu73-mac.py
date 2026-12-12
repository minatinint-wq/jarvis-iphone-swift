from pathlib import Path
import subprocess,json
repo=Path(__file__).resolve().parents[1];root=repo/'jutsu73-model'
subprocess.run(['xcrun','coremlcompiler','compile',str(root/'JutsuSeals73.mlpackage'),str(root)],check=True)
power=(repo/'JarvisPhone/Core/MegaKit70.swift').read_text().split('enum Integration70:')[0]
core=(repo/'JarvisPhone/Core/VisualJutsu73.swift').read_text()
processor=(repo/'JarvisPhone/Services/VisualSealDetector73.swift').read_text().split('enum JutsuModelError73',1)[1].split('struct JutsuDetectorResult73',1)[0]
code='import Foundation\nimport CoreML\nimport CoreImage\nimport CoreGraphics\nimport ImageIO\n'+power+'\n'+core+'\nenum JutsuModelError73'+processor+r'''
extension JutsuImageProcessor73 {
    func rawProbe(_ input:MLMultiArray)throws->MLMultiArray {
        try load()
        return try model!.prediction(from:MLDictionaryFeatureProvider(dictionary:["images":MLFeatureValue(multiArray:input)])).featureValue(for:"detections")!.multiArrayValue!
    }
}
let resources=URL(fileURLWithPath:CommandLine.arguments[1]),processor=JutsuImageProcessor73()
var failures=[String]()
for seal in JutsuSeal73.allCases {
    let url=resources.appendingPathComponent("Jutsu73Reference-"+seal.rawValue+".jpg")
    let source=CGImageSourceCreateWithURL(url as CFURL,nil)!
    let image=CGImageSourceCreateImageAtIndex(source,0,nil)!
    let input=try JutsuImageProcessor73.input(image)
    if seal == .rat || seal == .monkey || seal == .dog || seal == .boar {
        let data=Data(bytes:input.dataPointer,count:input.count*4)
        try data.write(to:URL(fileURLWithPath:CommandLine.arguments[2]).appendingPathComponent("swift-"+seal.rawValue+"-input.f32"))
    }
    let result=try processor.predict(image)
    print(seal.rawValue,result.map{$0.seal.rawValue+" "+String($0.score)} ?? "NONE")
    if result?.seal != seal {
        failures.append(seal.rawValue)
        let out=try processor.rawProbe(input)
        var values=[Float]()
        for p in 0..<3549 {for c in 0..<21 {values.append(out[[0,NSNumber(value:p),NSNumber(value:c)]].floatValue)}}
        try values.withUnsafeBytes{try Data($0).write(to:rootProbeURL(seal.rawValue))}
    }
    if seal == .tiger {
        var value:CVPixelBuffer?
        precondition(CVPixelBufferCreate(nil,image.width,image.height,kCVPixelFormatType_32BGRA,[kCVPixelBufferIOSurfacePropertiesKey:[:]] as CFDictionary,&value)==kCVReturnSuccess)
        let pixels=value!;CVPixelBufferLockBaseAddress(pixels,[])
        let info=CGBitmapInfo.byteOrder32Little.rawValue|CGImageAlphaInfo.premultipliedFirst.rawValue
        let bitmap=CGContext(data:CVPixelBufferGetBaseAddress(pixels),width:image.width,height:image.height,bitsPerComponent:8,bytesPerRow:CVPixelBufferGetBytesPerRow(pixels),space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:info)!
        bitmap.draw(image,in:CGRect(x:0,y:0,width:image.width,height:image.height));CVPixelBufferUnlockBaseAddress(pixels,[])
        let camera=try processor.predict(pixels,orientation:.up)
        print("camera-buffer",camera?.seal.rawValue ?? "NONE")
        if camera?.seal != .tiger {failures.append("camera-buffer")}
    }
}
if !failures.isEmpty {print("FAILED",failures);exit(1)}
func rootProbeURL(_ name:String)->URL {URL(fileURLWithPath:CommandLine.arguments[2]).appendingPathComponent("swift-"+name+"-output.f32")}
'''
(root/'main.swift').write_text(code)
subprocess.run(['swiftc',str(root/'main.swift'),'-o',str(root/'probe')],check=True)
result=subprocess.run([str(root/'probe'),str(repo/'JarvisPhone/Resources'),str(root)],capture_output=True,text=True)
(root/'swift-probe.txt').write_text(result.stdout+result.stderr);print(result.stdout)
print(result.stderr)
result.check_returncode()
