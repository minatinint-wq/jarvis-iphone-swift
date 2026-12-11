import SwiftUI

/// Rendered separately in each eye; analysis and microphone lifetime belong to the AR session.
struct FieldEvidenceHUD61: View {
    @ObservedObject var sound: AmbientSound61
    let product: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !product.isEmpty { badge(product, icon: "barcode", accent: .cyan) }
            if let recent = sound.latest {
                TimelineView(.periodic(from: recent.date, by: 2)) { tick in
                    if tick.date.timeIntervalSince(recent.date) < 8 {
                        let label = recent.species ? "\(recent.title) · \(Int(recent.confidence * 100))%" : recent.title
                        badge(label, icon: recent.species ? "bird" : "waveform", accent: .mint)
                    }
                }
            }
        }
    }

    private func badge(_ text: String, icon: String, accent: Color) -> some View {
        Label {
            Text(text).font(.caption.weight(.medium)).lineLimit(2)
        } icon: {
            Image(systemName: icon).foregroundStyle(accent)
        }
        .foregroundStyle(.white).padding(.horizontal, 8).padding(.vertical, 4)
        .background(.black.opacity(0.78), in: RoundedRectangle(cornerRadius: 7))
    }
}
