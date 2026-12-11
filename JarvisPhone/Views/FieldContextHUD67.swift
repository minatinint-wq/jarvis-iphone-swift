import SwiftUI

/// A screen-space information card, never a precision AR anchor. Owner places it in each eye.
struct FieldContextHUD67: View {
    @ObservedObject var context: FieldContext67
    var body: some View {
        if !context.title.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    Image(systemName: context.environment == nil ? "mappin.and.ellipse" : "leaf")
                    Text(context.title).fontWeight(.semibold)
                    if context.busy { ProgressView().scaleEffect(0.65) }
                    if context.automatic { Image(systemName: "arrow.clockwise") }
                }.foregroundStyle(.mint)
                ForEach(context.rows) { row in
                    HStack(spacing: 6) {
                        if let angle = row.angle {
                            Image(systemName: "location.north.fill").rotationEffect(.degrees(angle)).foregroundStyle(.mint)
                        }
                        VStack(alignment: .leading, spacing: 1) {
                            Text(row.name).lineLimit(1)
                            Text(row.detail).foregroundStyle(.white.opacity(0.8)).font(.system(size: 10))
                        }
                    }
                }
                if let report = context.environment {
                    ForEach(report.lines, id: \.self) { Text($0).lineLimit(1) }
                }
                Text(context.message).font(.system(size: 9)).foregroundStyle(.white.opacity(0.85)).fixedSize(horizontal: false, vertical: true)
                if !context.source.isEmpty { Text(context.source).font(.system(size: 8)).foregroundStyle(.white.opacity(0.7)).lineLimit(2) }
            }
            .font(.system(size: 11)).foregroundStyle(.white)
            .padding(8).frame(maxWidth: 258, alignment: .leading)
            .background(.black.opacity(0.78), in: RoundedRectangle(cornerRadius: 9))
            .allowsHitTesting(false)
        }
    }
}
