import ARKit

/// Dynamic people occlusion stays active without rebuilding the room mesh.
/// Acquiring new static surfaces remains an explicit, short-lived operation.
enum SpatialCaptureProfile {
    static let scanSeconds: Double=8
    static func semantics(scanning:Bool,people:Bool,sceneDepth:Bool)->ARConfiguration.FrameSemantics {
        var result:ARConfiguration.FrameSemantics=[]
        if people { result.insert(.personSegmentationWithDepth) }
        if scanning && sceneDepth { result.insert(.smoothedSceneDepth) }
        return result
    }
    static func configuration(scanning: Bool) -> ARWorldTrackingConfiguration {
        let configuration=ARWorldTrackingConfiguration()
        configuration.planeDetection=scanning ? [.horizontal,.vertical] : []
        configuration.sceneReconstruction = []
        configuration.environmentTexturing = .none
        configuration.isLightEstimationEnabled=false
        configuration.frameSemantics=semantics(scanning:scanning,
            people:ARWorldTrackingConfiguration.supportsFrameSemantics(.personSegmentationWithDepth),
            sceneDepth:ARWorldTrackingConfiguration.supportsFrameSemantics(.smoothedSceneDepth))
        return configuration
    }
}
