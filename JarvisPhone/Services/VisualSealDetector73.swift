import ARKit
import CoreML
import CoreImage
import ImageIO
import UIKit

enum JutsuModelError73:Error {case missing,shape,pixels}

/// The processor owns its model/context on one serial queue. It never starts a camera.
final class JutsuImageProcessor73:@unchecked Sendable {
    private var model:MLModel?
    private let context=CIContext(options:[.cacheIntermediates:false])
    func load() throws {
        guard model==nil else{return}
        guard let url=Bundle.main.url(forResource:"JutsuSeals73",withExtension:"mlmodelc") else{throw JutsuModelError73.missing}
        let config=MLModelConfiguration();config.computeUnits = .cpuAndNeuralEngine
        model=try MLModel(contentsOf:url,configuration:config)
    }
    func predict(_ pixels:CVPixelBuffer,orientation:CGImagePropertyOrientation)throws->JutsuDetection73? {
        let image=CIImage(cvPixelBuffer:pixels).oriented(orientation)
        guard let cg=context.createCGImage(image,from:image.extent) else{throw JutsuModelError73.pixels}
        return try predict(cg)
    }
    func predict(_ image:CGImage)throws->JutsuDetection73? {
        try load();guard let model else{throw JutsuModelError73.missing}
        let input=try Self.input(image)
        let provider=try MLDictionaryFeatureProvider(dictionary:["images":MLFeatureValue(multiArray:input)])
        let result=try model.prediction(from:provider)
        guard let output=result.featureValue(for:"detections")?.multiArrayValue,output.shape.map(\.intValue)==[1,3549,21] else{throw JutsuModelError73.shape}
        let strides=output.strides.map(\.intValue)
        var values=[Float](repeating:0,count:3549*21)
        if output.dataType == .float32 {
            let base=output.dataPointer.assumingMemoryBound(to:Float.self)
            for p in 0..<3549 {for c in 0..<21 {values[p*21+c]=base[p*strides[1]+c*strides[2]]}}
        } else {
            for p in 0..<3549 {for c in 0..<21 {values[p*21+c]=output[[0,NSNumber(value:p),NSNumber(value:c)]].floatValue}}
        }
        return JutsuOutput73.decode(values,imageSize:CGSize(width:image.width,height:image.height))
    }
    /// Byte order, range and pad origin must match the model's training pipeline.
    static func input(_ image:CGImage)throws->MLMultiArray {
        guard image.width>0,image.height>0,image.width<=16384,image.height<=16384 else{throw JutsuModelError73.pixels}
        let size=416,plane=size*size,ratio=min(Double(size)/Double(image.width),Double(size)/Double(image.height))
        let w=max(1,Int(Double(image.width)*ratio)),h=max(1,Int(Double(image.height)*ratio))
        var pixels=[UInt8](repeating:114,count:plane*4)
        try pixels.withUnsafeMutableBytes { raw in
            guard let bitmap=CGContext(data:raw.baseAddress,width:size,height:size,bitsPerComponent:8,bytesPerRow:size*4,
                                       space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else{throw JutsuModelError73.pixels}
            bitmap.setFillColor(red:114/255,green:114/255,blue:114/255,alpha:1);bitmap.fill(CGRect(x:0,y:0,width:size,height:size))
            bitmap.interpolationQuality = .low
            // CGImage -> raw CGBitmap rows already agree. A UIKit-style Y flip
            // mirrors the pose inside the letterbox and destroys model parity.
            bitmap.draw(image,in:CGRect(x:0,y:0,width:w,height:h))
        }
        let array=try MLMultiArray(shape:[1,3,416,416],dataType:.float32)
        let values=array.dataPointer.assumingMemoryBound(to:Float.self)
        for i in 0..<plane {values[i]=Float(pixels[i*4+2]);values[plane+i]=Float(pixels[i*4+1]);values[plane*2+i]=Float(pixels[i*4])}
        return array
    }
}

struct JutsuDetectorResult73 {
    let detection:JutsuDetection73?
    let point:CGPoint?
    let time:Double
    let failed:Bool
}

@MainActor final class VisualSealDetector73 {
    var onResult:((JutsuDetectorResult73)->Void)?
    private let processor=JutsuImageProcessor73()
    private let queue=DispatchQueue(label:"jarvis.jutsu.visual73",qos:.userInitiated)
    private var enabled=false,busy=false,generation=0
    private var submitted = -Double.infinity
    private(set) var latency=LatencySamples72()
    func setEnabled(_ value:Bool) {
        guard enabled != value else{return};enabled=value;generation+=1;submitted = -.infinity
    }
    func update(_ frame:ARFrame,view:ARSCNView,enabled:Bool) {
        setEnabled(enabled)
        let now=ProcessInfo.processInfo.systemUptime
        let interval=ProcessInfo.processInfo.thermalState.rawValue>=2 ? 0.22:0.12
        guard enabled,!busy,now-submitted>=interval,view.bounds.width>0,view.bounds.height>0 else{return}
        busy=true;submitted=now
        let ticket=generation,pixels=frame.capturedImage,stamp=frame.timestamp,size=view.bounds.size,pose=frame.camera.transform
        let orientation=view.window?.windowScene?.interfaceOrientation ?? .portrait
        let imageOrientation:CGImagePropertyOrientation=orientation == .landscapeLeft ? .down:orientation == .landscapeRight ? .up:orientation == .portraitUpsideDown ? .left:.right
        let transform=frame.displayTransform(for:orientation,viewportSize:size)
        queue.async { [weak self] in
            guard let self else{return}
            let result:Result<JutsuDetection73?,Error>=autoreleasepool{Result{try self.processor.predict(pixels,orientation:imageOrientation)}}
            let finished=ProcessInfo.processInfo.systemUptime
            Task { @MainActor [weak self,weak view] in
                guard let self else{return};self.busy=false
                guard self.enabled,self.generation==ticket,let view,let current=view.session.currentFrame else{return}
                guard ProcessInfo.processInfo.systemUptime-now<0.30,current.timestamp-stamp<0.30,
                      simd_distance(SIMD3(current.camera.transform.columns.3.x,current.camera.transform.columns.3.y,current.camera.transform.columns.3.z),SIMD3(pose.columns.3.x,pose.columns.3.y,pose.columns.3.z))<0.10,
                      simd_dot(SIMD3(current.camera.transform.columns.2.x,current.camera.transform.columns.2.y,current.camera.transform.columns.2.z),SIMD3(pose.columns.2.x,pose.columns.2.y,pose.columns.2.z))>0.97 else{return}
                self.latency.observe((finished-now)*1000)
                switch result {
                case .success(let detection):
                    let point=detection.map{d->CGPoint in
                        let raw=SpatialHandMath.rawPoint(CGPoint(x:d.rect.midX,y:1-d.rect.midY),orientation:imageOrientation),p=raw.applying(transform)
                        return CGPoint(x:p.x*size.width,y:p.y*size.height)
                    }
                    self.onResult?(.init(detection:detection,point:point,time:stamp,failed:false))
                case .failure:self.onResult?(.init(detection:nil,point:nil,time:stamp,failed:true))
                }
            }
        }
    }
}
