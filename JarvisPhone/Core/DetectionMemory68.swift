import Foundation

/// Session-only appearance memory; no images, face identity or coordinates on disk.
/// Only freshly detected boxes are returned. A remembered object is not proof
/// that it is currently visible, nor that two similar monitors are the same PC.
struct DetectionMemory68 {
    struct Entry {
        var row: RealLifeDetection
        var signature: [UInt8]
        var seen: Double
        var hits: Int
    }
    private(set) var entries: [UUID:Entry] = [:]
    private(set) var reuseCount = 0
    private(set) var seenKinds: [String:String] = [:]
    static func distance(_ a:[UInt8],_ b:[UInt8])->Double {
        guard a.count == 64, b.count == 64 else { return 1 }
        return Double(zip(a,b).reduce(0) { $0 + abs(Int($1.0)-Int($1.1)) }) / (64*255)
    }
    mutating func recall(_ input: [RealLifeDetection], signatures: [UUID:[UInt8]], at time:Double) -> [RealLifeDetection] {
        entries = entries.filter { time >= $0.value.seen && time-$0.value.seen < 120 }
        var used=Set<UUID>()
        return input.map { row in
            guard row.label != "person", let signature=signatures[row.id], signature.count == 64 else { return row }
            var result=row
            let mean=Double(signature.reduce(0){$0+Int($1)})/64
            let textured=signature.reduce(0.0){$0+pow(Double($1)-mean,2)}/64>100
            if entries[row.id] == nil,textured {
                let ranked=entries.values.filter { $0.hits >= 2 && $0.row.label == row.label && !used.contains($0.row.id) && time-$0.seen > 1.5 }
                    .map { ($0,Self.distance(signature,$0.signature)) }.sorted { $0.1 < $1.1 }
                if let first=ranked.first, first.1 < 0.055, (ranked.dropFirst().first?.1 ?? 1)-first.1 > 0.035 {
                    result.id=first.0.row.id; result.color=first.0.row.color;result.device=first.0.row.device
                    result.carMatch=first.0.row.carMatch;result.plant=first.0.row.plant
                    // Registration and licence plates are never carried by appearance.
                    result.recalled68=true;reuseCount+=1
                }
            }
            used.insert(result.id)
            let old=entries[result.id]
            entries[result.id]=Entry(row:result,signature:signature,seen:time,hits:(old?.hits ?? 0)+1)
            return result
        }
    }
    mutating func commit(_ rows:[RealLifeDetection],at time:Double) {
        for row in rows where entries[row.id] != nil {
            entries[row.id]?.row=row
            if (entries[row.id]?.hits ?? 0)>=2,seenKinds.count<64 || seenKinds[row.label] != nil {seenKinds[row.label]=row.visualName}
        }
        if entries.count > 64 {
            let keep=Set(entries.sorted{$0.value.seen > $1.value.seen}.prefix(64).map(\.key))
            entries=entries.filter{keep.contains($0.key)}
        }
    }
    mutating func clear() { entries.removeAll();seenKinds.removeAll();reuseCount=0 }
}
