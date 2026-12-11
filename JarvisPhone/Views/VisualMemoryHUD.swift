import SwiftUI

/// This view uses one eye's local viewport. RealLifeOverlay hosts it once in
/// handset mode and once in each eye when the headset is active.
@MainActor struct VisualMemoryHUD: View {
    @ObservedObject var memory: VisualMemoryStore

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            ZStack {
                if memory.display == .bench, let photo = memory.preview {
                    Image(uiImage: photo)
                        .resizable().scaledToFill().frame(width: size.width, height: size.height)
                        .clipped().mask(alignment: .leading) { Rectangle().frame(width: size.width * memory.fraction) }
                    Rectangle().fill(.white.opacity(0.9)).frame(width: 2, height: size.height)
                        .position(x: size.width * memory.fraction, y: size.height / 2)
                }
                if let target = memory.target {
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(.mint, lineWidth: 3)
                        .frame(width: max(2, target.width * size.width), height: max(2, target.height * size.height))
                        .position(x: target.midX * size.width, y: target.midY * size.height)
                }
                if let p = memory.rememberedPoint {
                    Image(systemName: "mappin.circle.fill").font(.title2)
                        .foregroundStyle(.white, .mint).position(x: p.x * size.width, y: p.y * size.height)
                        .accessibilityLabel("Última posição registrada")
                }
                if let photo = memory.preview, memory.display == .replay || memory.display == .recall {
                    VStack(alignment: .trailing) {
                        HStack {
                            Spacer()
                            Image(uiImage: photo).resizable().scaledToFit()
                                .frame(maxWidth: min(size.width * 0.45, 260), maxHeight: size.height * 0.42)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                .overlay { RoundedRectangle(cornerRadius: 8).stroke(.white.opacity(0.6)) }
                                .accessibilityLabel(memory.display == .recall ? "Foto registrada do objeto" : "Repetição da câmera")
                        }
                        Spacer()
                    }.padding(.horizontal, 12).padding(.top, min(74, size.height * 0.18))
                }
                if !memory.caption.isEmpty {
                    VStack {
                        Spacer()
                        HStack(spacing: 5) {
                            if memory.frozen { Image(systemName: "pause.fill") }
                            Text(memory.caption).lineLimit(2)
                        }
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(.black.opacity(0.76), in: Capsule())
                    }.padding(.bottom, size.height * 0.22)
                } else if memory.recording {
                    VStack {
                        HStack {
                            Spacer()
                            Label("15 s", systemImage: "clock.arrow.circlepath")
                                .font(.caption2).padding(5).foregroundStyle(.white)
                                .background(.black.opacity(0.72), in: Capsule())
                                .accessibilityLabel("Memória curta de imagem ativa")
                        }
                        Spacer()
                    }.padding(.top, 36).padding(.horizontal, 12)
                }
            }
        }.allowsHitTesting(false)
    }
}
