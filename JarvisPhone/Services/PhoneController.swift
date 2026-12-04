import AVFoundation
import Combine
import EventKit
import MapKit
import Photos
import UIKit

enum PhoneSheet: String, Identifiable {
    case volume, brightness, camera, reminder, note, notes, setup
    var id: String { rawValue }
}

@MainActor
final class PhoneController: ObservableObject {
    static let shared = PhoneController()

    @Published var sheet: PhoneSheet?
    @Published var requestedRealLife:RealLifeMode?
    @Published var message = "Seu iPhone, sob comando."
    @Published var isError = false
    @Published private(set) var isBusy = false
    @Published private(set) var battery: Int?
    @Published private(set) var torchOn = false
    @Published var brightness = Double(UIScreen.main.brightness) * 100
    @Published private(set) var history: [String] = []
    @Published private(set) var notes: [LocalNote] = []

    private let eventStore = EKEventStore()
    private let location = LocationService()
    private let noteStore = NoteStore()

    private init() {
        UIDevice.current.isBatteryMonitoringEnabled = true
        refreshBattery()
        do { notes = try noteStore.load() }
        catch { report("Não foi possível abrir as notas locais: \(error.localizedDescription)", error: true) }
    }

    func refreshBattery() {
        let level = UIDevice.current.batteryLevel
        battery = level >= 0 ? Int((level * 100).rounded()) : nil
        torchOn = AVCaptureDevice.default(for: .video)?.isTorchActive ?? false
        brightness = Double(UIScreen.main.brightness) * 100
    }

    func report(_ value: String, error: Bool = false) {
        message = value
        isError = error
        history.insert(value, at: 0)
        if history.count > 8 { history.removeLast(history.count - 8) }
    }

    func run(_ action: PhoneAction) async {
        do { await run(try PhoneCommand(action: action)) }
        catch { report(error.localizedDescription, error: true) }
    }

    func run(_ command: PhoneCommand) async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        do { report(try await perform(command)) }
        catch { report(error.localizedDescription, error: true) }
    }

    func handle(url: URL) async {
        do { await run(try PhoneCommand.decode(url)) }
        catch { report(error.localizedDescription, error: true) }
    }

    func perform(_ command: PhoneCommand) async throws -> String {
        switch command.action {
        case .realLife,.scanner:
            guard UIApplication.shared.applicationState == .active else { throw PhoneCommandError.unavailable("Desbloqueie o iPhone e abra o Jarvis para usar a câmera Vida Real.") }
            requestedRealLife=command.action == .scanner ? .cars : .vision
            return "Abrindo Vida Real no iPhone."
        case .torchOn, .torchOff:
            let enabled = command.action == .torchOn
            try await setTorch(enabled)
            return enabled ? "Lanterna ligada." : "Lanterna desligada."
        case .brightness:
            if let value = command.percentage {
                guard UIApplication.shared.applicationState == .active else {
                    throw PhoneCommandError.unavailable("Desbloqueie o iPhone e abra o Jarvis para ajustar o brilho.")
                }
                UIScreen.main.brightness = CGFloat(value / 100)
                brightness = Double(UIScreen.main.brightness) * 100
                guard abs(brightness - value) <= 2 else {
                    throw PhoneCommandError.unavailable("O iPhone não confirmou o brilho solicitado.")
                }
                return "Brilho da tela em \(Int(brightness.rounded()))%."
            }
            brightness = Double(UIScreen.main.brightness) * 100
            sheet = .brightness
            return "Controle de brilho aberto."
        case .volume:
            if command.percentage != nil { return try await openSystemShortcut(command) }
            sheet = .volume
            return "Controle de volume aberto. Ajuste a barra do iPhone."
        case .battery:
            refreshBattery()
            guard let battery else {
                throw PhoneCommandError.unavailable("Bateria indisponível neste dispositivo ou simulador.")
            }
            return "Bateria em \(battery)%."
        case .meeting, .endMeeting, .lowPower, .pause, .play, .next, .lock, .wallet, .wifiOn, .wifiOff, .bluetoothOn, .bluetoothOff, .cellularOn, .cellularOff, .rotationLock, .rotationUnlock, .lowPowerOff, .shortcutCheck:
            return try await openSystemShortcut(command)
        case .whatsapp:
            return try await openExternalApp("whatsapp://", name: "WhatsApp")
        case .instagram:
            return try await openExternalApp("instagram://app", name: "Instagram")
        case .camera, .photo:
            guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
                throw PhoneCommandError.unavailable("Câmera indisponível. Teste esta ação no iPhone físico.")
            }
            try await authorizeCamera()
            if torchOn { try await setTorch(false) }
            sheet = .camera
            return "Câmera aberta. Ao capturar, a foto será salva em Fotos."
        case .location:
            let coordinate = try await location.currentCoordinate()
            let place = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
            place.name = "Minha localização"
            guard place.openInMaps() else {
                throw PhoneCommandError.unavailable("Não foi possível abrir o app Mapas.")
            }
            return "Sua localização foi aberta no Mapas."
        case .reminder:
            sheet = .reminder
            return "Editor de lembrete aberto. Preencha o texto e toque em Salvar."
        case .note:
            sheet = .note
            return "Editor de nota aberto. As notas ficam neste iPhone."
        }
    }

    private func authorizeCamera() async throws {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        if status == .authorized { return }
        if status == .notDetermined, await AVCaptureDevice.requestAccess(for: .video) { return }
        throw PhoneCommandError.permission("Permita acesso à câmera em Ajustes → JARVIS XLV.")
    }

    private func setTorch(_ enabled: Bool) async throws {
        if enabled && UIApplication.shared.applicationState != .active && AVCaptureDevice.authorizationStatus(for:.video) != .authorized {
            throw PhoneCommandError.permission("Permita a câmera uma vez com o Jarvis aberto para poder usar a lanterna.")
        }
        if enabled { try await authorizeCamera() }
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back), device.hasTorch else {
            throw PhoneCommandError.unavailable("Este dispositivo não tem lanterna disponível.")
        }
        guard device.isTorchModeSupported(enabled ? .on : .off), !enabled || device.isTorchAvailable else {
            throw PhoneCommandError.unavailable("A lanterna está ocupada ou temporariamente indisponível.")
        }
        try device.lockForConfiguration()
        do {
            defer { device.unlockForConfiguration() }
            if enabled { try device.setTorchModeOn(level: 0.5) }
            else { device.torchMode = .off }
        }
        for _ in 0..<8 where device.isTorchActive != enabled { try await Task.sleep(for:.milliseconds(65)) }
        torchOn = device.isTorchActive
        guard torchOn == enabled else { throw PhoneCommandError.unavailable("O iPhone não confirmou a mudança da lanterna.") }
    }

    private func openExternalApp(_ rawURL: String, name: String) async throws -> String {
        guard let url = URL(string: rawURL), UIApplication.shared.canOpenURL(url) else {
            throw PhoneCommandError.unavailable("Instale o \(name) para usar esta ação.")
        }
        guard await UIApplication.shared.open(url) else {
            throw PhoneCommandError.unavailable("O iPhone não conseguiu abrir o \(name).")
        }
        return "Abertura do \(name) solicitada."
    }

    private var shortcutProbe: (token: String, expires: Date)?
    @Published private(set) var shortcutVerified = false

    func acceptShortcutReceipt(_ url: URL) -> Bool {
        guard let probe = shortcutProbe,
              PhoneShortcutReceipt.accepts(url, token: probe.token, expires: probe.expires) else { return false }
        shortcutProbe = nil
        shortcutVerified = true
        report("JARVIS Sistema revisão 14 respondeu. Os controles estão conectados ao Atalhos.")
        return true
    }

    private func openSystemShortcut(_ command: PhoneCommand) async throws -> String {
        guard UIApplication.shared.applicationState == .active else {
            throw PhoneCommandError.unavailable("Desbloqueie e abra o Jarvis para encaminhar esta ação ao Atalhos.")
        }
        var target = command.systemShortcutURL
        if command.action == .shortcutCheck {
            let token = UUID().uuidString
            shortcutVerified = false
            shortcutProbe = (token, Date().addingTimeInterval(120))
            target = PhoneShortcutReceipt.probeURL(token: token)
        }
        guard await UIApplication.shared.open(target) else {
            throw PhoneCommandError.unavailable("Não foi possível abrir o app Atalhos.")
        }
        return "Comando encaminhado."
    }

    func savePhoto(_ image: UIImage) async {
        do {
            let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard status == .authorized || status == .limited else {
                throw PhoneCommandError.permission("Permita adicionar imagens em Fotos nos Ajustes do JARVIS XLV.")
            }
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAsset(from: image)
            }
            report("Foto salva em Fotos.")
        } catch { report(error.localizedDescription, error: true) }
    }

    func saveReminder(title: String, due: Date?) async throws {
        let value = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { throw PhoneCommandError.unavailable("Escreva o lembrete antes de salvar.") }
        guard try await eventStore.requestFullAccessToReminders() else {
            throw PhoneCommandError.permission("Permita acesso a Lembretes nos Ajustes do JARVIS XLV.")
        }
        guard let calendar = eventStore.defaultCalendarForNewReminders() else {
            throw PhoneCommandError.unavailable("Configure uma lista padrão no app Lembretes e tente novamente.")
        }
        let reminder = EKReminder(eventStore: eventStore)
        reminder.calendar = calendar
        reminder.title = value
        if let due {
            reminder.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: due)
            reminder.addAlarm(EKAlarm(absoluteDate: due))
        }
        try eventStore.save(reminder, commit: true)
        report("Lembrete salvo no app Lembretes.")
    }

    func saveNote(text: String) throws {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { throw PhoneCommandError.unavailable("Escreva a nota antes de salvar.") }
        let updated = [LocalNote(id: UUID(), text: value, date: Date())] + notes
        try noteStore.save(updated)
        notes = updated
        report("Nota salva neste iPhone.")
    }

    func deleteNotes(at offsets: IndexSet) {
        do {
            let updated = notes.enumerated().filter { !offsets.contains($0.offset) }.map(\.element)
            try noteStore.save(updated)
            notes = updated
        } catch { report(error.localizedDescription, error: true) }
    }
}
