import AVFoundation
import Speech
import UIKit

// The input tap and the recognizer use different queues. Changing requests must never let
// an old tap feed a new turn after the user disables listening.
private final class WakeAudioInput: @unchecked Sendable {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?

    // ASR partials sometimes stop changing before the speaker has finished. Measure
    // recent input energy too, so that a delayed partial cannot cut off a sentence.
    private var lastVoice: TimeInterval = -.infinity
    private var floorRMS = 0.002
    func latestActivity() -> TimeInterval { lock.lock(); defer { lock.unlock() }; return lastVoice }

    func replace(_ next: SFSpeechAudioBufferRecognitionRequest?) {
        lock.lock()
        let old = request
        request = next
        lastVoice = -.infinity
        lock.unlock()
        old?.endAudio()
    }

    func append(_ buffer: AVAudioPCMBuffer, at time: AVAudioTime) {
        lock.lock()
        if let request {
            if let data = buffer.floatChannelData?[0], buffer.frameLength > 0 {
                var energy = 0.0, count = 0
                for i in stride(from: 0, to: Int(buffer.frameLength), by: 8) {
                    let x = Double(data[i]); energy += x * x; count += 1
                }
                let rms = sqrt(energy / Double(max(1, count)))
                let threshold = max(0.006, floorRMS * 2.8)
                if rms > threshold {
                    lastVoice = ProcessInfo.processInfo.systemUptime
                } else {
                    // Learn background during gaps. Learning from speech raises the
                    // threshold until the end of a quieter sentence disappears.
                    floorRMS += (min(rms, 0.012) - floorRMS) * 0.018
                }
            }
            request.append(buffer)
        }
        lock.unlock()
        AmbientCapture61.shared.append(buffer)
        MegaAudioCapture70.shared.append(buffer)
    }
}

@MainActor final class PhoneWakeListener {
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "pt-BR"))
    private let input = WakeAudioInput()
    private let session = AVAudioSession.sharedInstance()
    private var engine: AVAudioEngine?
    private var recognition: SFSpeechRecognitionTask?
    private var deadline: Task<Void, Never>?
    private var rotation: Task<Void, Never>?
    private var muteDeadline: Task<Void, Never>?
    private var pendingMute = false
    private var microphonePolicy68 = MicrophonePolicy68()
    private var ambientReset68: Task<Void,Never>?
    var onMute: (() -> Void)?
    var isOutputEcho: ((String) -> Bool)?
    var isSpatialCallEnabled:(()->Bool)?
    var isSpatialCommand:((String)->Bool)?
    var onRecovery:((String)->Void)?
    private var continuousRequested=false
    private(set) var conversationEngaged=false
    private var generation = UUID()
    private var waiting = false
    private var pendingText = ""
    private var lastPartial: TimeInterval = 0
    private var needsNewPhrase = false
    private var greetIfSilent = false
    private var window = WakeConversationWindow()
    private var idleTimer: Task<Void, Never>?
    var onWindowChanged: ((Bool) -> Void)?
    var conversationOpen: Bool { window.phase != .standby }
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
    private var lastFailure = Date.distantPast
    private var rapidFailures = 0
    private(set) var paused = false
    var running: Bool { engine != nil }
    var receivingCommand: Bool { waiting || paused }
    var onPrompt: (() -> Void)?
    var onCommand: ((String) -> Void)?
    var onFailure: ((String) -> Void)?

    func authorize() async throws {
        guard recognizer?.supportsOnDeviceRecognition == true else { throw failure("O reconhecimento local em português não está disponível neste iPhone.") }
        let authorization = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
        guard authorization == .authorized else { throw failure("Permita o reconhecimento de fala em Ajustes para ativar Oi Jarvis.") }
        try Task.checkCancellation()
        guard await AVAudioApplication.requestRecordPermission() else { throw failure("Permita o microfone em Ajustes para ativar Oi Jarvis.") }
        try Task.checkCancellation()
    }

    func start() throws {
        if running { return }
        guard SFSpeechRecognizer.authorizationStatus() == .authorized,
              let recognizer, recognizer.isAvailable, recognizer.supportsOnDeviceRecognition else {
            throw failure("O reconhecimento local de fala está indisponível.")
        }
        try session.setCategory(.playAndRecord, mode: .voiceChat, options: [.defaultToSpeaker, .allowBluetooth, .mixWithOthers])
        try session.setActive(true)
        let engine = AVAudioEngine()
        let node = engine.inputNode
        do {
            try node.setVoiceProcessingEnabled(true)
            node.isVoiceProcessingAGCEnabled = true
            // The Jarvis reply uses a separate playback engine. Avoid ducking it.
            node.voiceProcessingOtherAudioDuckingConfiguration = .init(enableAdvancedDucking: false, duckingLevel: .min)
        } catch {
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            throw error
        }
        let format = node.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            throw failure("O microfone está indisponível.")
        }
        node.installTap(onBus: 0, bufferSize: 1024, format: format, block: input.append)
        self.engine = engine
        do {
            engine.prepare()
            try engine.start()
            paused = false
            AmbientSound61.shared.onCaptureModeChanged = { [weak self] in self?.updateMicrophoneProcessing() }
            updateMicrophoneProcessing()
            AmbientCapture61.shared.setMicrophone(true)
            rapidFailures = 0
            window.setContinuous(continuousRequested,at:now)
            waiting=continuousRequested;needsNewPhrase=waiting
            listen()
            onWindowChanged?(conversationOpen)
        } catch { stop(); throw error }
    }

    func setPaused(_ value: Bool) {
        guard running, paused != value else { return }
        paused = value
        AmbientCapture61.shared.setOutputPaused(value)
        MegaAudioCapture70.shared.setPaused(value)
        updateMicrophoneProcessing()
        clearRecognition()
        idleTimer?.cancel()
        if value { window.pause(at: now) } else { window.resume(at: now) }
        waiting = !value && conversationOpen
        needsNewPhrase = waiting
        greetIfSilent = false
        pendingText = ""
        if !value { armIdleTimer(); onWindowChanged?(waiting) }
        listen() // During output only the local interruption command is accepted.
    }

    /// The unified camera owns the listening lifetime, not individual Speech
    /// requests or whichever lens is currently visible on top of the camera.
    func setSpatialListening(_ value:Bool) {
        guard value != continuousRequested else { return }
        continuousRequested=value;idleTimer?.cancel()
        if !value { conversationEngaged=false }
        window.setContinuous(value,at:now)
        pendingText="";greetIfSilent=false;waiting=value;needsNewPhrase=value
        guard running,!paused else { return }
        listen();onWindowChanged?(value)
    }

    func stop(releaseSession: Bool = true) {
        ambientReset68?.cancel();ambientReset68=nil;microphonePolicy68.voice()
        AmbientCapture61.shared.setMicrophone(false)
        MegaAudioCapture70.shared.stop()
        if engine != nil { AmbientSound61.shared.onCaptureModeChanged = nil }
        idleTimer?.cancel()
        continuousRequested=false
        conversationEngaged=false
        window = WakeConversationWindow()
        clearRecognition()
        let previousEngine=engine
        previousEngine?.stop()
        previousEngine?.inputNode.removeTap(onBus: 0)
        self.engine = nil
        paused = false
        waiting = false
        needsNewPhrase = false
        greetIfSilent = false
        pendingText = ""
        if releaseSession,previousEngine != nil { try? session.setActive(false, options: .notifyOthersOnDeactivation) }
    }

    private func clearRecognition() {
        generation = UUID()
        muteDeadline?.cancel()
        pendingMute = false
        deadline?.cancel()
        rotation?.cancel()
        input.replace(nil)
        recognition?.cancel()
        recognition = nil
    }

    private func listen() {
        guard running, let recognizer else { return }
        clearRecognition()
        let id = generation
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.contextualStrings = ["Oi Jarvis", "Ei Jarvis", "Jarvis muta", "Jarvis", "Spotify", "lanterna", "luz do quarto", "salvar referência do quarto", "recuperar referência do quarto", "memória de objetos", "filtro de voz"] + SpatialCreatureVoice.profiles.map{$0.name}
        input.replace(request)
        recognition = recognizer.recognitionTask(with: request) { @Sendable [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            // A pause separates the user's interruption from words picked up from
            // the speaker. Never interpret an arbitrary suffix of a sentence.
            let segments = result?.bestTranscription.segments ?? []
            var start = 0
            for i in segments.indices.dropFirst() where segments[i].timestamp - (segments[i-1].timestamp + segments[i-1].duration) > 0.32 { start = i }
            let latestPhrase = segments[start...].map(\.substring).joined(separator:" ")
            let final = result?.isFinal == true
            let ns = error as NSError?
            let silence = ns?.domain == "kAFAssistantErrorDomain" && ns?.code == 1110
            let failed = error != nil && !silence
            Task { @MainActor in
                guard let self, self.generation == id else { return }
                if let text { self.receive(text, latestPhrase: latestPhrase, final: final) }
                guard self.generation == id else { return }
                if final || failed || silence { self.restart(afterFailure: failed) }
            }
        }
        // Speech may end an individual request even while the audio session remains active.
        rotation = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 52_000_000_000)
            guard !Task.isCancelled, let self, self.generation == id else { return }
            self.restart(afterFailure: false)
        }
        if waiting && (greetIfSilent || !pendingText.isEmpty) { scheduleCommand(after: pendingText.isEmpty ? 1.25 : 0.9) }
    }

    private func armIdleTimer() {
        idleTimer?.cancel()
        guard !window.continuous else { return }
        guard case let .listening(until) = window.phase else { return }
        idleTimer = Task { [weak self] in
            let remaining = max(0, until - ProcessInfo.processInfo.systemUptime)
            try? await Task.sleep(nanoseconds: UInt64(remaining * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            self.window.expire(at: self.now)
            guard !self.conversationOpen else { self.armIdleTimer(); return }
            self.waiting = false; self.needsNewPhrase = false; self.greetIfSilent = false; self.pendingText = ""
            self.onWindowChanged?(false)
            self.listen() // Dispose of the previous turn's cumulative transcript.
        }
    }

    func openConversation() {
        guard running, !paused else { return }
        clearRecognition()
        conversationEngaged=true
        window.listen(at: now); waiting = true; needsNewPhrase = true; greetIfSilent = false; pendingText = ""
        armIdleTimer(); listen(); onPrompt?(); onWindowChanged?(true)
    }

    func endConversation() {
        idleTimer?.cancel(); conversationEngaged=false; window = WakeConversationWindow()
        window.setContinuous(continuousRequested,at:now)
        waiting=continuousRequested;needsNewPhrase=continuousRequested;greetIfSilent=false;pendingText=""
        if running && !paused { listen() }
        onWindowChanged?(conversationOpen)
    }

    func standbyAfterMute() {
        continuousRequested=false
        paused = false
        AmbientCapture61.shared.setOutputPaused(false)
        updateMicrophoneProcessing()
        endConversation() // Also discards the previous recognition request and its timers.
    }

    func setNoiseProfile68(ambient:Bool) {
        ambientReset68?.cancel();ambientReset68=nil
        if ambient {
            microphonePolicy68.ambient(at:now)
            ambientReset68=Task { [weak self] in
                try? await Task.sleep(for:.seconds(12))
                guard !Task.isCancelled,let self else{return}
                self.microphonePolicy68.voice();self.updateMicrophoneProcessing()
            }
        } else {microphonePolicy68.voice()}
        updateMicrophoneProcessing()
    }

    private func updateMicrophoneProcessing() {
        // Preserve environmental calls while listening. Restore echo cancellation
        // during Jarvis playback so that the local interruption command still works.
        engine?.inputNode.isVoiceProcessingBypassed = microphonePolicy68.bypass(at:now,speaking:paused)
    }

    private func restart(afterFailure: Bool) {
        if afterFailure {
            let now = Date()
            rapidFailures = now.timeIntervalSince(lastFailure) < 3 ? rapidFailures + 1 : 1
            lastFailure = now
            if rapidFailures >= 4 {
                if continuousRequested,SFSpeechRecognizer.authorizationStatus() == .authorized {
                    // A busy local recognizer is recoverable. Keep the camera's
                    // listening intent and retry with a bounded rate, not a hot loop.
                    clearRecognition();let id=generation
                    onRecovery?("Reconectando a escuta local; a câmera continua aberta.")
                    rotation=Task { [weak self] in
                        try? await Task.sleep(for:.seconds(3))
                        guard !Task.isCancelled,let self,self.generation==id,self.continuousRequested else { return }
                        self.rapidFailures=0;self.listen()
                    }
                    return
                }
                stop()
                onFailure?("A escuta local foi interrompida. Ative Oi Jarvis novamente.")
                return
            }
        }
        if pendingMute, !afterFailure { onMute?(); return }
        if waiting, !pendingText.isEmpty { dispatchCommand(); return }
        needsNewPhrase = waiting
        clearRecognition()
        let id = generation
        rotation = Task { [weak self] in
            try? await Task.sleep(nanoseconds: afterFailure ? 700_000_000 : 90_000_000)
            guard !Task.isCancelled, let self, self.generation == id else { return }
            self.listen()
        }
    }

    private func receive(_ text: String, latestPhrase: String, final: Bool) {
        let control = PhoneVoiceControl.isMute(text) ? text : ((paused || waiting) ? latestPhrase : "")
        if PhoneVoiceControl.isMute(control), isOutputEcho?(control) != true {
            deadline?.cancel()
            if final { onMute?() }
            else if !pendingMute {
                pendingMute = true
                let id = generation
                muteDeadline = Task { [weak self] in
                    try? await Task.sleep(for:.milliseconds(550))
                    guard !Task.isCancelled, let self, self.generation == id, self.pendingMute else { return }
                    self.onMute?()
                }
            }
            return
        }
        pendingMute = false; muteDeadline?.cancel()
        guard !paused else { return }
        if case let .listening(until) = window.phase, now >= until {
            window.expire(at: now); waiting = false; needsNewPhrase = false; pendingText = ""; greetIfSilent = false
            onWindowChanged?(false); listen(); return
        }
        if !waiting,isSpatialCallEnabled?()==true,SpatialCreatureVoice.named(text) != nil {
            waiting=true;needsNewPhrase=true;greetIfSilent=false;lastPartial=now
            window.listen(at:now);armIdleTimer();onWindowChanged?(true)
        }
        let body=PhoneVoiceControl.wakeBody(text) ?? PhoneVoiceControl.wakeBody(latestPhrase)
        let spatialText=conversationEngaged || isSpatialCommand?(text)==true ? text : latestPhrase
        if continuousRequested,body==nil,
           !WakeSpeechGate.accepts(spatial:true,muted:false,addressed:false,knownCommand:isSpatialCommand?(spatialText)==true,echo:isOutputEcho?(spatialText)==true,conversationEngaged:conversationEngaged) {
            pendingText="";deadline?.cancel();greetIfSilent=false
            return
        }
        var next: String
        if let body {
            conversationEngaged=true
            next = body
            if !waiting || (continuousRequested && pendingText.isEmpty) {
                waiting=true;greetIfSilent=true;lastPartial=now;window.listen(at:now);armIdleTimer();onPrompt?();scheduleCommand(after:1.25)
            }
            needsNewPhrase = false
        } else if waiting && (needsNewPhrase || continuousRequested) {
            next = continuousRequested ? spatialText : text
        } else { return }
        next = next.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        guard !next.isEmpty else { return }
        greetIfSilent = false
        if next != pendingText {
            window.listen(at: now); armIdleTimer()
            pendingText = next
            lastPartial = now
            scheduleCommand(after: 0.9)
        }
        if final { dispatchCommand() }
    }

    private func scheduleCommand(after seconds: Double) {
        deadline?.cancel()
        deadline = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled, let self, self.waiting else { return }
            if self.pendingText.isEmpty {
                if self.greetIfSilent {
                    let wait = WakeConversationWindow.endpointDelay(at: self.now, partial: self.lastPartial, voice: self.input.latestActivity())
                    if wait > 0 { self.scheduleCommand(after: wait); return }
                    self.setPaused(true)
                    self.onCommand?("Oi Jarvis")
                    return
                }
                self.waiting = self.continuousRequested
                self.needsNewPhrase = self.continuousRequested
                self.listen()
            } else {
                let wait = WakeConversationWindow.endpointDelay(at: self.now, partial: self.lastPartial, voice: self.input.latestActivity())
                if wait > 0 { self.scheduleCommand(after: wait) } else { self.dispatchCommand() }
            }
        }
    }

    private func dispatchCommand() {
        guard waiting, !pendingText.isEmpty else { return }
        let text = String(pendingText.prefix(2000))
        setPaused(true)
        onCommand?(text)
    }

    #if DEBUG
    /// Exercises the production transcript router without opening a microphone.
    func previewTranscript(_ text:String, latestPhrase:String?=nil) {
        receive(text,latestPhrase:latestPhrase ?? text,final:true)
    }
    #endif

    private func failure(_ message: String) -> NSError {
        NSError(domain: "JarvisWake", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
