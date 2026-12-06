import ARKit

/// A failed capture is another observation window, never a new coordinate frame.
struct SpatialRoomRecoveryCycle {
    static let maximumAttempts=3
    private(set) var attempt=0
    private(set) var active=false
    private(set) var exhausted=false
    mutating func start() { attempt=0;active=true;exhausted=false }
    mutating func nextAttempt()->Int? {
        guard active else { return nil }
        guard attempt<Self.maximumAttempts else { active=false;exhausted=true;return nil }
        attempt+=1;return attempt
    }
    mutating func matched() { active=false;exhausted=false }
    mutating func cancel() { active=false }
}

/// Projection and interaction have different requirements. Retain loaded nodes
/// through tracking dips, but never manufacture localization for a fresh map.
struct SpatialProjectionContinuity {
    private(set) var localizedOnce=false
    mutating func update(localized:Bool)->Bool {
        if localized { localizedOnce=true }
        return localizedOnce
    }
    func shouldReleaseUnlocalizedSavedMap(hasSavedMap:Bool,suspended:Bool)->Bool {
        hasSavedMap && !suspended && !localizedOnce
    }
    mutating func reset() { localizedOnce=false }
}

/// Dynamic people occlusion stays active without rebuilding the room mesh.
/// Acquiring new static surfaces remains an explicit, short-lived operation.
enum SpatialCaptureProfile {
    static let scanSeconds: Double=8
    static func semantics(scanning:Bool,people:Bool,sceneDepth:Bool)->ARConfiguration.FrameSemantics {
        var result:ARConfiguration.FrameSemantics=[]
        if people { result.insert(.personSegmentationWithDepth) }
        if sceneDepth {
            result.insert(.sceneDepth)
            if scanning { result.insert(.smoothedSceneDepth) }
        }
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
            sceneDepth:ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth))
        if !ARWorldTrackingConfiguration.supportsFrameSemantics(configuration.frameSemantics) {
            configuration.frameSemantics.remove(.smoothedSceneDepth)
            if !ARWorldTrackingConfiguration.supportsFrameSemantics(configuration.frameSemantics) {
                configuration.frameSemantics.remove(.sceneDepth)
            }
        }
        return configuration
    }
}

/// Conservative camera-space foreground mesh. Invalid depth and large jumps
/// never become triangles across the gaps between fingers.
enum SpatialNearDepthMath {
    struct Mesh { let points:[SIMD3<Float>];let indices:[UInt32] }
    static func mesh(values:[Float],confidence:[UInt8]?,width:Int,height:Int,fx:Float,fy:Float,cx:Float,cy:Float)->Mesh? {
        guard width>=2,height>=2,width*height<=65536,values.count==width*height,
              confidence == nil || confidence?.count==values.count,fx.isFinite,fy.isFinite,fx>0,fy>0,cx.isFinite,cy.isFinite else { return nil }
        var points=[SIMD3<Float>](repeating:.zero,count:values.count),valid=[Bool](repeating:false,count:values.count)
        for y in 0..<height { for x in 0..<width {
            let i=y*width+x,d=values[i]
            guard d.isFinite,d>=0.18,d<=1.2,confidence.map({$0[i]>=1}) ?? true else { continue }
            let z=d+0.018 // leave surfaces painted at the real depth visible
            points[i]=SIMD3((Float(x)+0.5-cx)*z/fx,-(Float(y)+0.5-cy)*z/fy,-z);valid[i]=true
        } }
        var indices:[UInt32]=[];indices.reserveCapacity(values.count*3)
        func add(_ a:Int,_ b:Int,_ c:Int) {
            guard valid[a],valid[b],valid[c] else { return }
            let near=min(values[a],min(values[b],values[c])),far=max(values[a],max(values[b],values[c]))
            guard far-near<=max(0.035,near*0.06) else { return }
            indices.append(UInt32(a));indices.append(UInt32(b));indices.append(UInt32(c))
        }
        for y in 0..<(height-1) { for x in 0..<(width-1) { let i=y*width+x;add(i,i+width,i+1);add(i+1,i+width,i+width+1) } }
        return indices.isEmpty ? nil : Mesh(points:points,indices:indices)
    }
}
