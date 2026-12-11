import SwiftUI

struct SurfaceMaterialsHUD67: View {
    @ObservedObject var materials: SurfaceMaterials67
    var compact: Bool = true
    var body: some View {
        if materials.isPresented {
            if compact {
                VStack(alignment: .leading, spacing: 3) {
                    Text(materials.status).font(.caption)
                    if let selected = materials.selected { Text(selected.name).font(.caption.bold()) }
                    if !materials.results.isEmpty {
                        Text(materials.results.enumerated().map { "\($0.offset + 1) · \($0.element.name)" }.joined(separator: "  "))
                            .font(.caption2).lineLimit(3)
                    }
                    Text("Powered by Poly Haven · CC0").font(.caption2).foregroundStyle(.secondary)
                }.padding(8).frame(maxWidth: 380, alignment: .leading)
                    .background(.black.opacity(0.78), in: RoundedRectangle(cornerRadius: 10))
                    .padding(.horizontal).allowsHitTesting(false)
            } else {
              VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Materiais · Poly Haven").font(.subheadline.bold())
                    Spacer()
                    Button(action: materials.close) { Image(systemName: "xmark.circle.fill") }
                        .accessibilityLabel("Fechar materiais")
                }
                Picker("Superfície", selection: $materials.target) {
                    ForEach(SurfaceMaterialTarget67.allCases) { Text($0.title).tag($0) }
                }.pickerStyle(.segmented)
                HStack {
                    TextField("Madeira, metal, pedra…", text: $materials.query)
                        .textFieldStyle(.roundedBorder).submitLabel(.search)
                        .onSubmit { materials.search() }
                    Button { materials.search() } label: { Image(systemName: "magnifyingglass") }
                        .accessibilityLabel("Buscar material")
                }
                if materials.isBusy { ProgressView().controlSize(.small) }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(materials.results.enumerated()), id: \.element.id) { index, item in
                            Button { materials.apply(number: index + 1) } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("\(index + 1) · \(item.name)").lineLimit(2)
                                    Text("Aplicar no \(materials.target.title.lowercased())").font(.caption2)
                                }.frame(width: 132, alignment: .leading).padding(8)
                                    .background(materials.selected?.id == item.id ? Color.cyan.opacity(0.22) : Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                            }.buttonStyle(.plain).disabled(materials.isBusy)
                        }
                    }
                }.frame(maxHeight: materials.results.isEmpty ? 0 : 70)
                Text(materials.status).font(.caption).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Link("Powered by Poly Haven · CC0", destination: URL(string: "https://polyhaven.com")!).font(.caption2)
                    Spacer()
                    Button("Remover") { materials.remove() }.font(.caption)
                }
                if let selected = materials.selected {
                    Link("Fonte: \(selected.name)", destination: selected.sourceURL).font(.caption2)
                }
            }.padding(12).frame(maxWidth: 380)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
                .padding(.horizontal)
            }
        }
    }
}
