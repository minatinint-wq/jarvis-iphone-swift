import Foundation

enum VideoIntent69 {
    static func matches(_ text:String)->Bool {
        let words=PhoneVoiceControl.wakeBody(text) ?? PhoneVoiceControl.words(text)
        if words.range(of:#"^(?:gera|gere|gerar|cria|crie|criar|faz|faca|fazer) (?:um )?video(?: |$)"#,options:.regularExpression) != nil {return true}
        return words.range(of:#"^(?:(?:como esta|como ta|qual (?:o )?(?:status|progresso)|quanto (?:tempo )?falta|ver|mostrar|mostre) (?:o |do |para o )?(?:meu )?video|status do video)$"#,options:.regularExpression) != nil
    }
}

struct VideoJob69: Identifiable, Equatable, Sendable {
    let id: String
    let stage: String
    let label: String
    let createdAt: Double
    let step: Int
    let steps: Int
    let etaSeconds: Int?
    let measured: Bool
    let bytes: Int?
    let sha256: String?
    var finished: Bool { stage == "complete" }
    var terminal: Bool { finished || stage == "failed" || stage == "cancelled" }
    var progress: Double? { stage == "rendering" && steps > 0 ? Double(step)/Double(steps) : nil }
    var etaLabel: String {
        guard measured, let seconds=etaSeconds, seconds>0,stage=="rendering" else {
            return terminal ? "" : "Tempo estimado após o aquecimento da GPU"
        }
        let minutes=max(1,Int(ceil(Double(seconds)/60)))
        return "Renderização: ~\(minutes) min · depois finalização"
    }
    init?(_ value: [String:Any]) {
        guard let id=value["id"] as? String,UUID(uuidString:id) != nil,
              let stage=value["stage"] as? String,
              ["queued","submitting","installing","loading_text","encoding_prompt","loading_video","hardware","rendering","decoding","saving","downloading","complete","failed","submission_unknown","cancelled"].contains(stage),
              let label=value["label"] as? String,label.count<=120 else {return nil}
        self.id=id.lowercased();self.stage=stage;self.label=label
        createdAt=value["created_at"] as? Double ?? 0
        steps=min(100,max(1,value["steps"] as? Int ?? 50))
        step=min(steps,max(0,value["step"] as? Int ?? 0))
        let eta=value["eta_seconds"] as? Int
        etaSeconds=eta.flatMap { (0...86400).contains($0) ? $0 : nil }
        measured=value["eta_measured"] as? Bool == true
        let size=value["bytes"] as? Int
        bytes=size.flatMap { (1000...VideoTransfer69.maxBytes).contains($0) ? $0 : nil }
        let hash=value["sha256"] as? String
        sha256=hash.flatMap { $0.range(of:"^[0-9a-f]{64}$",options:.regularExpression) != nil ? $0 : nil }
    }
}

enum VideoTransfer69 {
    static let chunkBytes=192000
    static let maxBytes=80*1024*1024
    static func valid(offset:Int,total:Int,count:Int,expected:Int)->Bool {
        total>=1000 && total<=maxBytes && offset==expected && offset>=0 && offset%chunkBytes==0 &&
        count>0 && count<=chunkBytes && count==min(chunkBytes,total-offset)
    }
}
