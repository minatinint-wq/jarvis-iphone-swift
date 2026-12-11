import SwiftUI

struct SpatialSoundHUD67:View {
    @ObservedObject var sound:SpatialSound67
    var body:some View {
        if sound.isPresented || sound.enabled || sound.isSearching || sound.isDownloading {
            VStack(alignment:.leading,spacing:3) {
                Label(sound.playingTitle ?? "Sons espaciais",systemImage:"speaker.wave.2").foregroundStyle(.cyan)
                Text(sound.status).font(.system(size:10)).lineLimit(3)
                if let item=sound.choices.first(where:{$0.title==sound.playingTitle}) {Text(item.attribution).font(.system(size:8)).lineLimit(2)}
                Text("Escolha na Central → Cenários ou diga tocar som e o número.").font(.system(size:8)).foregroundStyle(.white.opacity(0.7))
            }.font(.system(size:11)).padding(8).frame(maxWidth:258,alignment:.leading)
                .background(.black.opacity(0.78),in:RoundedRectangle(cornerRadius:9)).allowsHitTesting(false)
        }
    }
}

struct SpatialSoundSettings67:View {
    @State private var key=""
    @State private var message=""
    var body:some View {
        DisclosureGroup("Biblioteca Freesound") {
            Text("Chuva e portal funcionam localmente. A busca na biblioteca usa uma chave pessoal gratuita do Freesound e procura sons CC0.").font(.caption)
            SecureField("Chave pessoal Freesound",text:$key).autocorrectionDisabled().textInputAutocapitalization(.never)
            HStack {
                Button("Salvar chave") {
                    message=SpatialSoundKey67.save(key) ? "Chave salva somente neste iPhone.":"Não consegui salvar a chave."
                    key=""
                }.disabled(key.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                Spacer()
                Button("Remover chave") {message=SpatialSoundKey67.save(nil) ? "Chave removida.":"Não consegui remover a chave.";key=""}
            }
            Link("Obter chave no Freesound",destination:URL(string:"https://freesound.org/apiv2/apply/")!)
            if !message.isEmpty {Text(message).font(.caption)}
        }
    }
}
