import AVKit
import SwiftUI

@MainActor struct VideoStatusView69: View {
    @ObservedObject var library:VideoLibrary69
    @State private var player:AVPlayer?
    var body:some View {
        if let job=library.latest {
            VStack(alignment:.leading,spacing:9) {
                HStack {
                    Image(systemName:job.finished ? "video.badge.checkmark" : "film.stack")
                    Text("Vídeo · qualidade alta").font(.subheadline.bold())
                    Spacer()
                    if !job.terminal {ProgressView().controlSize(.small)}
                }
                Text(job.label).foregroundStyle(job.stage=="failed" ? Color.orange : Color.cyan)
                if let progress=job.progress {ProgressView(value:progress);Text("Passo \(job.step) de \(job.steps)").font(.caption.monospacedDigit())}
                if !job.etaLabel.isEmpty {Text(job.etaLabel).font(.caption).foregroundStyle(.secondary)}
                if !library.notice.isEmpty {Text(library.notice).font(.caption).foregroundStyle(.secondary)}
                if let url=library.localURL,job.finished {
                    VideoPlayer(player:player).frame(height:200).clipShape(RoundedRectangle(cornerRadius:10))
                        .onAppear {player=AVPlayer(url:url)}
                        .onChange(of:url) {_,value in player?.pause();player=AVPlayer(url:value)}
                        .onDisappear {player?.pause()}
                    ShareLink(item:url) {Label("Compartilhar vídeo",systemImage:"square.and.arrow.up")}
                }
            }.padding(14).background(.white.opacity(0.05),in:RoundedRectangle(cornerRadius:14))
        }
    }
}
