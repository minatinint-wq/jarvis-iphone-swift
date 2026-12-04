import Foundation
import CoreImage

enum HandPoseInput {
    static let jointConfidence:Float=0.18
    static let pointerConfidence:Float=0.28
    static let pinchConfidence:Float=0.35
    static func recognizable(_ confidence:[Float]) -> Bool {
        confidence.filter { $0>=jointConfidence }.count>=5
    }
    /// A cropped hand can still provide an observed cursor. Missing fingers do
    /// not become a guessed pinch, click or Libras letter.
    static func partialPointer(_ confidence:[Float])->Bool {
        guard confidence.count==21,confidence[8]>=pinchConfidence else { return false }
        return [5,6,7].filter{confidence[$0]>=jointConfidence}.count>=2
    }
    /// Normalized joint coordinates remain unchanged by this aspect-preserving resize.
    static func prepare(_ image:CIImage,luminance:Double) -> CIImage {
        let side=max(image.extent.width,image.extent.height)
        guard side.isFinite,side>0 else { return image }
        var result=image.transformed(by:CGAffineTransform(scaleX:min(1,640/side),y:min(1,640/side)))
        if luminance<0.16 { result=result.applyingFilter("CIExposureAdjust",parameters:[kCIInputEVKey:0.65]) }
        return result
    }
}
