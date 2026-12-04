import AppIntents

struct OpenRealLifeIntent:AppIntent {
    static var title:LocalizedStringResource="Abrir Vida Real"
    static var description=IntentDescription("Abre a câmera unificada para AR, Libras, instrumentos, desenho e leitura local.")
    static var openAppWhenRun=true
    @MainActor func perform()async throws->some IntentResult {
        PhoneController.shared.requestedRealLife = .vision
        return .result()
    }
}

struct ScanCarsIntent:AppIntent {
    static var title:LocalizedStringResource="Abrir scanner de carros"
    static var openAppWhenRun=true
    @MainActor func perform()async throws->some IntentResult {
        PhoneController.shared.requestedRealLife = .cars
        return .result()
    }
}
