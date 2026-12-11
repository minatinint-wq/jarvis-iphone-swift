import ARKit
import Foundation

@MainActor enum ARCapabilities67 {
    static func report(view:ARSCNView?)->String {
        let depth=ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth)
        let mesh=ARWorldTrackingConfiguration.supportsSceneReconstruction(.meshWithClassification)
        let people=ARWorldTrackingConfiguration.supportsFrameSemantics(.personSegmentationWithDepth)
        let thermal=ProcessInfo.processInfo.thermalState
        var parts=["ARKit: "+(ARWorldTrackingConfiguration.isSupported ? "disponível":"indisponível"),
                   "Profundidade LiDAR: "+(depth ? "disponível":"não disponível neste aparelho"),
                   "Malha classificada: "+(mesh ? "disponível":"não disponível; use superfícies medidas"),
                   "Oclusão de pessoas: "+(people ? "compatível":"não disponível")]
        if let frame=view?.session.currentFrame {
            switch frame.camera.trackingState {
            case .normal: parts.append("Rastreamento estável")
            case .limited: parts.append("Rastreamento limitado; materiais aguardam confirmação")
            case .notAvailable: parts.append("Rastreamento indisponível")
            }
        }
        if thermal == .serious || thermal == .critical { parts.append("Aparelho aquecido; reduza os efeitos") }
        parts.append("VR Box usa a mesma câmera nos dois olhos; não cria duas câmeras físicas")
        return parts.joined(separator:". ")+"."
    }
}
