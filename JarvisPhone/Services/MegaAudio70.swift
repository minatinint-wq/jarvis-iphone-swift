import AVFoundation
import ShazamKit
import Foundation

/// One optional consumer of the existing microphone tap. Bounded copying and a
/// serial worker keep Shazam/signature work off the audio callback and AR thread.
final class MegaAudioCapture70:@unchecked Sendable {
    static let shared=MegaAudioCapture70()
    private let lock=NSLock(),queue=DispatchQueue(label:"jarvis.megakit.audio",qos:.utility)
    private var enabled=false,paused=false,pending=0,epoch=UUID()
    private var processor:MegaAudioProcessor70?
    func start(_ processor:MegaAudioProcessor70) {
        lock.lock();epoch=UUID();self.processor=processor;enabled=true;lock.unlock()
    }
    func stop() {lock.lock();enabled=false;processor=nil;epoch=UUID();lock.unlock()}
    func setPaused(_ value:Bool) {lock.lock();paused=value;lock.unlock()}
    func append(_ input:AVAudioPCMBuffer) {
        lock.lock()
        guard enabled,!paused,pending<2,let processor else{lock.unlock();return}
        let own=epoch;pending+=1;lock.unlock()
        guard let copy=AVAudioPCMBuffer(pcmFormat:input.format,frameCapacity:input.frameLength) else {lock.lock();pending-=1;lock.unlock();return}
        copy.frameLength=input.frameLength
        let src=UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating:input.audioBufferList)),dst=UnsafeMutableAudioBufferListPointer(copy.mutableAudioBufferList)
        for (s,d) in zip(src,dst) {if let source=s.mData,let dest=d.mData {memcpy(dest,source,min(Int(s.mDataByteSize),Int(d.mDataByteSize)))}}
        queue.async { [weak self] in
            guard let self else{return}
            self.lock.lock();let current=self.enabled && self.epoch==own && !self.paused;self.lock.unlock()
            if current {processor.append(copy)}
            self.lock.lock();self.pending-=1;self.lock.unlock()
        }
    }
}

final class MegaAudioProcessor70:NSObject,SHSessionDelegate,@unchecked Sendable {
    let recording:Bool,custom:Bool,file:URL
    var result:((String,Bool)->Void)?
    private var generator=SHSignatureGenerator(),seconds:Double=0
    private var session:SHSession?
    private var completed=false
    private let completionLock=NSLock()
    private var converter:AVAudioConverter?
    private var inputFormat:AVAudioFormat?
    init(recording:Bool,custom:Bool,file:URL) throws {
        self.recording=recording;self.custom=custom;self.file=file;super.init()
        if !recording {
            if custom {let catalog=SHCustomCatalog();try catalog.add(from:file);session=SHSession(catalog:catalog)}
            else {session=SHSession()}
            session?.delegate=self
        }
    }
    func normalized48(_ input:AVAudioPCMBuffer) throws->AVAudioPCMBuffer {
        if input.format.sampleRate==48000,input.format.channelCount==1,input.format.commonFormat == .pcmFormatFloat32 {return input}
        guard let target=AVAudioFormat(standardFormatWithSampleRate:48000,channels:1) else{throw MegaError70.message("Formato de áudio indisponível.")}
        if inputFormat != input.format {
            converter=AVAudioConverter(from:input.format,to:target);converter?.primeMethod = .none;inputFormat=input.format
        }
        guard let converter,let buffer=AVAudioPCMBuffer(pcmFormat:target,frameCapacity:AVAudioFrameCount(Double(input.frameLength)*48000/input.format.sampleRate)+64) else{throw MegaError70.message("Não consegui converter o áudio deste microfone.")}
        var error:NSError?,supplied=false
        converter.convert(to:buffer,error:&error){_,state in
            if supplied {state.pointee = .noDataNow;return nil}
            supplied=true;state.pointee = .haveData;return input
        }
        if let error {throw error};return buffer
    }
    func append(_ raw:AVAudioPCMBuffer) {
        completionLock.lock();let done=completed;completionLock.unlock()
        guard !done,raw.frameLength>0 else{return}
        do {
            let input=try normalized48(raw)
            guard input.frameLength>0 else{return}
            seconds+=Double(input.frameLength)/input.format.sampleRate
            if recording {
                try generator.append(input,at:nil)
                if seconds>=10 {
                    let catalog=SHCustomCatalog()
                    if FileManager.default.fileExists(atPath:file.path) {
                        guard ((try? file.resourceValues(forKeys:[.fileSizeKey]).fileSize) ?? 0)<1_000_000 else{finish("O catálogo está cheio. Apague os trechos antigos antes de cadastrar mais.");return}
                        try catalog.add(from:file)
                    }
                    let title="Trecho "+Date().formatted(date:.omitted,time:.shortened)
                    try catalog.addReferenceSignature(generator.signature(),representing:[SHMediaItem(properties:[.title:title,.artist:"Catálogo local JARVIS"])])
                    try FileManager.default.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
                    try catalog.write(to:file);finish("Trecho cadastrado. Escolha reconhecer trechos salvos para testar.")
                }
            } else {
                session?.matchStreamingBuffer(input,at:nil)
                if seconds>22 {finish("Não confirmei uma correspondência. Tente um trecho mais longo e claro.")}
            }
        } catch {finish("Não consegui analisar este formato de áudio: "+error.localizedDescription)}
    }
    private func finish(_ text:String,cue:Bool=false) {
        completionLock.lock();guard !completed else{completionLock.unlock();return};completed=true;completionLock.unlock();result?(text,cue)
    }
    func session(_ session:SHSession,didFind match:SHMatch) {
        guard let item=match.mediaItems.first else{return}
        finish((item.title ?? "Trecho identificado")+(item.artist.map{" · "+$0} ?? ""),cue:custom)
    }
    func session(_ session:SHSession,didNotFindMatchFor signature:SHSignature,error:Error?) {
        if let error {finish("Reconhecimento indisponível. Confira ShazamKit na assinatura e a conexão. "+error.localizedDescription)}
    }
}

@MainActor final class MegaAudio70 {
    static let shared=MegaAudio70()
    var onResult:((String)->Void)?
    var onCue:(()->Void)?
    private var processor:MegaAudioProcessor70?
    private var deadline:Task<Void,Never>?
    private var epoch=UUID()
    private let file=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("Mega70/custom.shazamcatalog")
    func stop() {epoch=UUID();deadline?.cancel();deadline=nil;processor=nil;MegaAudioCapture70.shared.stop()}
    func recognize(custom:Bool) {begin(recording:false,custom:custom)}
    func record() {begin(recording:true,custom:true)}
    func erase() {stop();try? FileManager.default.removeItem(at:file);onResult?("Catálogo local removido.")}
    private func begin(recording:Bool,custom:Bool) {
        stop();let own=epoch
        do {
            let p=try MegaAudioProcessor70(recording:recording,custom:custom,file:file)
            p.result={ [weak self] text,cue in Task { @MainActor in
                guard let self,self.epoch==own else{return}
                let fire=self.onCue;self.stop();self.onResult?(text);if cue {fire?()}
            }}
            processor=p;MegaAudioCapture70.shared.start(p)
            onResult?(recording ? "Gravando dez segundos do trecho. O microfone deve estar com a escuta do Jarvis ativa.":"Ouvindo por até 22 segundos, sem abrir outro microfone.")
            deadline=Task{[weak self] in
                try? await Task.sleep(for:.seconds(recording ? 15:28))
                guard !Task.isCancelled,let self,self.epoch==own else{return}
                self.stop();self.onResult?("Não recebi áudio suficiente. Ative a escuta e tente novamente.")
            }
        } catch {onResult?(custom ? "Cadastre um trecho antes de reconhecer sons locais.":"Não consegui iniciar o reconhecimento musical.")}
    }
}
