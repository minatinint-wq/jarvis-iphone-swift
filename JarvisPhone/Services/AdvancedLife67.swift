import ARKit
import SwiftUI

enum AdvancedLife67 {
    static func recognizes(_ text:String)->Bool {
        let s=PhoneVoiceControl.wakeBody(text) ?? PhoneVoiceControl.words(text)
        return SpatialSoundCommand67.parse(s) != nil || FieldCommand67.parse(s) != nil || SurfaceMaterialCommand67.parse(s) != nil || ["compatibilidade ar","diagnostico ar","recursos ar disponiveis"].contains(s)
    }
}

@MainActor extension RealLifeEngine {
    func bindAdvanced67() {
        guard !extrasBound67 else {return};extrasBound67=true
        field67.speak={ [weak self] text in self?.identificationReply=text }
        field67.selectDestination={ [weak self] name,coordinate in self?.sky.route.begin(name,coordinate:coordinate) }
        materials67.onApply={ [weak self] ready,target in
            guard let self else {return false}
            return self.applyExistingMaterial67?(ready,target) ?? false
        }
        materials67.onDeferred={ [weak self] ready,target in
            guard let self else {return}
            self.materialPlacement67.arm(ready,target:target)
            self.closeProjectedMenu67?()
            self.identificationReply="Material pronto. Aponte o indicador por dois segundos para o "+target.title.lowercased()+"."
        }
        materials67.onRemove={ [weak self] target in self?.materialPlacement67.remove(target);self?.removeExistingMaterial67?(target) }
        materialPlacement67.onResult={ [weak self] success in
            guard let self else {return};self.materials67.confirmApplication(success)
            self.identificationReply=success ? "Material aplicado na superfície confirmada.":"Não confirmei a geometria desse trecho. Mostre um canto ou use uma superfície já medida."
        }
    }
    func handleAdvanced67(_ text:String)->String? {
        bindAdvanced67()
        let s=PhoneVoiceControl.wakeBody(text) ?? PhoneVoiceControl.words(text)
        guard !paused else {return "Retome a análise para usar os recursos do ambiente."}
        if ["compatibilidade ar","diagnostico ar","recursos ar disponiveis"].contains(s) {return ARCapabilities67.report(view:spatialView67)}
        if SpatialSoundCommand67.parse(s) != nil {
            guard let view=spatialView67 else {return "Aguarde a câmera do AR iniciar."}
            return sound67.handle(text:s,view:view)
        }
        if SurfaceMaterialCommand67.parse(s) != nil {materialPlacement67.cancelPending();_=materials67.handle(s);return materials67.status}
        if FieldCommand67.parse(s) != nil {field67.resume();_=field67.handle(text:s);return nil}
        return nil
    }
    func suspendAdvanced67() {field67.suspend();sound67.suspend();materials67.suspend();materialPlacement67.suspend()}
}
