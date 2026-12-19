import Foundation

// Stands in for the real SettingsStore: the same UserDefaults keys and shapes, so the
// production routing code runs unchanged. Backed by an isolated suite domain, because a
// plain command-line binary gets a different standard domain than the app's.
final class SettingsStore {
    static let shared = SettingsStore(suite: "com.fluidvoice.cleanup-service-routing-tests")

    private let defaults: UserDefaults
    private let storedAPIKeys: UserDefaults

    init(suite: String) {
        self.defaults = UserDefaults(suiteName: suite) ?? .standard
        self.storedAPIKeys = UserDefaults(suiteName: suite) ?? .standard
    }

    enum DictationShortcutSlot: String, Codable, CaseIterable {
        case primary
        case secondary
    }

    enum DictationPromptSelection: Equatable {
        case off, `default`, privateAI
        case profile(String)
    }

    struct DictationPromptConfiguration: Codable, Equatable {
        var providerID: String
        var modelName: String

        init(providerID: String = "", modelName: String = "") {
            self.providerID = providerID
            self.modelName = modelName
        }
    }

    struct SavedProvider: Codable {
        let id: String
        let name: String
        let baseURL: String
        let apiKey: String
        let models: [String]

        init(id: String = UUID().uuidString, name: String, baseURL: String, apiKey: String = "", models: [String] = []) {
            self.id = id
            self.name = name
            self.baseURL = baseURL
            self.apiKey = apiKey
            self.models = models
        }
    }

    enum PromptRoutingScope: String, Codable {
        case allApps
        case selectedAppsOnly
    }

    enum PromptMode {
        case dictate, edit, write, rewrite
        var normalized: Self { self == .dictate ? .dictate : .edit }
    }

    // Key names mirror the real SettingsStore.Keys.
    private enum Keys {
        static let savedProviders = "SavedProviders"
        static let selectedProviderID = "SelectedProviderID"
        static let availableModelsByProvider = "AvailableModelsByProvider"
        static let selectedModelByProvider = "SelectedModelByProvider"
        static let verifiedProviderFingerprints = "VerifiedProviderFingerprints"
        static let dictationPromptConfigurations = "DictationPromptConfigurations"
        static let dictationPromptOff = "DictationPromptOff"
        static let selectedDictationPromptID = "SelectedDictationPromptID"
        static let promptModeSelectedPromptID = "PromptModeSelectedPromptID"
        static let secondaryDictationPromptOff = "SecondaryDictationPromptOff"
    }

    var savedProviders: [SavedProvider] {
        get {
            guard let data = self.defaults.data(forKey: Keys.savedProviders),
                  let decoded = try? JSONDecoder().decode([SavedProvider].self, from: data) else { return [] }
            return decoded
        }
        set {
            if let encoded = try? JSONEncoder().encode(newValue) {
                self.defaults.set(encoded, forKey: Keys.savedProviders)
            } else {
                self.defaults.removeObject(forKey: Keys.savedProviders)
            }
        }
    }

    var selectedProviderID: String {
        get { self.defaults.string(forKey: Keys.selectedProviderID) ?? "" }
        set { self.defaults.set(newValue, forKey: Keys.selectedProviderID) }
    }

    var availableModelsByProvider: [String: [String]] {
        get { (self.defaults.dictionary(forKey: Keys.availableModelsByProvider) as? [String: [String]]) ?? [:] }
        set { self.defaults.set(newValue, forKey: Keys.availableModelsByProvider) }
    }

    var selectedModelByProvider: [String: String] {
        get { (self.defaults.dictionary(forKey: Keys.selectedModelByProvider) as? [String: String]) ?? [:] }
        set { self.defaults.set(newValue, forKey: Keys.selectedModelByProvider) }
    }

    var verifiedProviderFingerprints: [String: String] {
        get {
            guard let data = self.defaults.data(forKey: Keys.verifiedProviderFingerprints),
                  let decoded = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
            return decoded
        }
        set {
            if let encoded = try? JSONEncoder().encode(newValue) {
                self.defaults.set(encoded, forKey: Keys.verifiedProviderFingerprints)
            } else {
                self.defaults.removeObject(forKey: Keys.verifiedProviderFingerprints)
            }
        }
    }

    /// The real store keeps API keys in the keychain; the harness keeps them in the
    /// same suite's defaults so a test can leave them empty like the real fresh state.
    var providerAPIKeys: [String: String] {
        get { (self.storedAPIKeys.dictionary(forKey: "ProviderAPIKeys") as? [String: String]) ?? [:] }
        set { self.storedAPIKeys.set(newValue, forKey: "ProviderAPIKeys") }
    }

    var dictationPromptConfigurations: [String: DictationPromptConfiguration] {
        get {
            guard let data = self.defaults.data(forKey: Keys.dictationPromptConfigurations),
                  let decoded = try? JSONDecoder().decode([String: DictationPromptConfiguration].self, from: data)
            else { return [:] }
            return decoded
        }
        set {
            if let encoded = try? JSONEncoder().encode(newValue) {
                self.defaults.set(encoded, forKey: Keys.dictationPromptConfigurations)
            } else {
                self.defaults.removeObject(forKey: Keys.dictationPromptConfigurations)
            }
        }
    }

    var dictationPromptRoutingScope: PromptRoutingScope {
        get {
            guard let rawValue = UserDefaults.standard.string(forKey: "DictationPromptRoutingScope"),
                  let scope = PromptRoutingScope(rawValue: rawValue)
            else { return .allApps }
            return scope
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "DictationPromptRoutingScope") }
    }

    func promptRoutingScope(for mode: PromptMode) -> PromptRoutingScope {
        mode.normalized == .dictate ? self.dictationPromptRoutingScope : .allApps
    }

    var selectedDictationPromptID: String? {
        get { self.defaults.string(forKey: Keys.selectedDictationPromptID) }
        set {
            if let id = newValue {
                self.defaults.set(id, forKey: Keys.selectedDictationPromptID)
            } else {
                self.defaults.removeObject(forKey: Keys.selectedDictationPromptID)
            }
        }
    }

    var promptModeSelectedPromptID: String? {
        get { self.defaults.string(forKey: Keys.promptModeSelectedPromptID) }
        set {
            if let id = newValue {
                self.defaults.set(id, forKey: Keys.promptModeSelectedPromptID)
            } else {
                self.defaults.removeObject(forKey: Keys.promptModeSelectedPromptID)
            }
        }
    }

    var isDictationPromptOff: Bool {
        get { self.defaults.bool(forKey: Keys.dictationPromptOff) }
        set { self.defaults.set(newValue, forKey: Keys.dictationPromptOff) }
    }

    var isSecondaryDictationPromptOff: Bool {
        get { self.defaults.bool(forKey: Keys.secondaryDictationPromptOff) }
        set { self.defaults.set(newValue, forKey: Keys.secondaryDictationPromptOff) }
    }

    func selectedDictationPromptID(for slot: DictationShortcutSlot) -> String? {
        slot == .primary ? self.selectedDictationPromptID : self.promptModeSelectedPromptID
    }

    func isDictationPromptOff(for slot: DictationShortcutSlot) -> Bool {
        slot == .primary ? self.isDictationPromptOff : self.isSecondaryDictationPromptOff
    }

    func setSelectedDictationPromptID(_ id: String?, for slot: DictationShortcutSlot) {
        if slot == .primary { self.selectedDictationPromptID = id } else { self.promptModeSelectedPromptID = id }
    }

    func setDictationPromptOff(_ isOff: Bool, for slot: DictationShortcutSlot) {
        if slot == .primary { self.isDictationPromptOff = isOff } else { self.isSecondaryDictationPromptOff = isOff }
    }

    func dictationPromptSelection(for slot: DictationShortcutSlot, privateAIAvailable: Bool? = nil) -> DictationPromptSelection {
        if self.isDictationPromptOff(for: slot) { return .off }
        if let promptID = self.selectedDictationPromptID(for: slot) {
            if promptID == PrivateAIProviderPromptFormat.promptSelectionID {
                return (privateAIAvailable ?? PrivateAIProviderPromptFormat.isAvailable(settings: self)) ? .privateAI : .default
            }
            return .profile(promptID)
        }
        return .default
    }

    func setDictationPromptSelection(_ selection: DictationPromptSelection, for slot: DictationShortcutSlot) {
        switch selection {
        case .off, .default:
            self.setDictationPromptOff(selection == .off, for: slot)
            self.setSelectedDictationPromptID(nil, for: slot)
        case .privateAI:
            self.setDictationPromptOff(false, for: slot)
            self.setSelectedDictationPromptID(PrivateAIProviderPromptFormat.promptSelectionID, for: slot)
        case let .profile(promptID):
            self.setDictationPromptOff(false, for: slot)
            self.setSelectedDictationPromptID(promptID, for: slot)
        }
    }

    func dictationPromptConfigurationKey(for selection: DictationPromptSelection) -> String? {
        switch selection {
        case .off: return "__off__"
        case .privateAI: return "__privateAI__"
        case .default: return "__default__"
        case let .profile(promptID):
            let trimmed = promptID.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : "profile:\(trimmed)"
        }
    }

    func dictationPromptConfiguration(for selection: DictationPromptSelection) -> DictationPromptConfiguration {
        guard let key = self.dictationPromptConfigurationKey(for: selection) else {
            return DictationPromptConfiguration()
        }
        return self.dictationPromptConfigurations[key] ?? DictationPromptConfiguration()
    }

    /// The harness never gives an app bundle, so no app binding or manual session choice applies.
    func appPromptBinding(for mode: PromptMode, appBundleID: String?) -> AppPromptBindingPlaceholder? { nil }

    func resolvedDictationPromptSelection(for slot: DictationShortcutSlot, appBundleID: String?, privateAIAvailable: Bool? = nil) -> DictationPromptSelection {
        self.dictationPromptSelection(for: slot, privateAIAvailable: privateAIAvailable)
    }

    struct AppPromptBindingPlaceholder {}
}

/// Matches the public build's unavailable Fluid Intelligence feature, which is what made
/// the cleanup card dead before this change.
enum PrivateAIProviderFeature {
    static var shared: Shared { Shared() }

    struct Shared {
        let providerID = "__private_ai_provider__"
        let promptSelectionID = "__PRIVATE_AI_PROVIDER__"
        let isAvailable = false
        let providerName = "Fluid Intelligence"
    }
}

enum PrivateAIProviderPromptFormat {
    static var promptSelectionID: String { PrivateAIProviderFeature.shared.promptSelectionID }

    /// The real type carries the settings snapshot; the harness never verifies private models.
    struct VerificationInput {
        init(settings: SettingsStore) {}
    }

    static func isAvailable(settings: SettingsStore = .shared) -> Bool { false }

    static func verifiedModelID(settings: SettingsStore = .shared) -> String? { nil }
}

/// Minimal model catalog for the harness: built-in IDs and base URLs only, since custom
/// providers never reach these lookups.
final class ModelRepository {
    static let shared = ModelRepository()
    private init() {}

    static var builtInProviderIDs: [String] {
        ["openai", "anthropic", "xai", "groq", "cerebras", "google", "openrouter", "ollama", "lmstudio"]
    }

    func defaultModels(for providerID: String) -> [String] {
        switch providerID {
        case "openai": return ["gpt-4.1"]
        case "anthropic": return ["claude-sonnet-4-20250514"]
        case "xai": return ["grok-3-fast"]
        case "groq": return ["openai/gpt-oss-120b"]
        case "cerebras": return ["gpt-oss-120b"]
        case "google": return ["gemini-2.5-flash"]
        case "openrouter": return ["openai/gpt-oss-20b"]
        case "ollama", "lmstudio": return []
        default: return []
        }
    }

    func defaultBaseURL(for providerID: String) -> String {
        switch providerID {
        case "openai": return "https://api.openai.com/v1"
        case "anthropic": return "https://api.anthropic.com/v1"
        case "xai": return "https://api.x.ai/v1"
        case "groq": return "https://api.groq.com/openai/v1"
        case "cerebras": return "https://api.cerebras.ai/v1"
        case "google": return "https://generativelanguage.googleapis.com/v1beta/openai"
        case "openrouter": return "https://openrouter.ai/api/v1"
        case "ollama": return "http://localhost:11434/v1"
        case "lmstudio": return "http://localhost:1234/v1"
        default: return ""
        }
    }

    func isBuiltIn(_ providerID: String) -> Bool {
        Self.builtInProviderIDs.contains(providerID)
    }
}

// Minimal checks, the same assertions the Xcode integration tests run.
@main
enum CleanupServiceRoutingTests {
    private static var failures = 0

    private static func expect(_ condition: Bool, _ message: String) {
        if !condition {
            failures += 1
            print("FAIL: \(message)")
        }
    }

    private static func withRestoredDefaults(keys: [String], run: () -> Void) {
        let defaults = UserDefaults.standard
        var snapshot: [String: Any] = [:]
        for key in keys {
            if let value = defaults.object(forKey: key) {
                snapshot[key] = value
            }
        }
        defer {
            for key in keys {
                if let previous = snapshot[key] {
                    defaults.set(previous, forKey: key)
                } else {
                    defaults.removeObject(forKey: key)
                }
            }
        }
        run()
    }

    static func main() {
        testCleanupServicesListVerifiedProvidersWithModelsAndPutTheSelectedOneFirst()
        testDefaultCleanupRunsThroughTheVerifiedCustomProviderWithoutFluidIntelligence()
        testSelectingTheProviderAppliesTheDefaultCleanupRoute()
        if failures > 0 {
            print("FAILURES: \(failures)")
            exit(1)
        }
        print("PASS: cleanup service routing (\(3) suites)")
    }

    /// Mirrors testCleanupServicesListVerifiedProvidersWithModelsAndPutTheSelectedOneFirst.
    /// The app's display name is the provider's saved name, so the harness closure
    /// reads it from the saved providers.
    private static func testCleanupServicesListVerifiedProvidersWithModelsAndPutTheSelectedOneFirst() {
        withRestoredDefaults(keys: ["SavedProviders"]) {
            let settings = SettingsStore.shared
            settings.savedProviders = [
                SettingsStore.SavedProvider(id: "beta-service", name: "Beta Service", baseURL: "http://127.0.0.1:1240/v1", models: ["beta-model"]),
                SettingsStore.SavedProvider(id: "alpha-service", name: "Alpha Service", baseURL: "http://127.0.0.1:1239/v1", models: ["alpha-model"]),
                SettingsStore.SavedProvider(id: "empty-service", name: "Empty Service", baseURL: "http://127.0.0.1:1241/v1", models: []),
            ]
        }

        let services = DictationProviderRoute.cleanupServices(
            settings: SettingsStore.shared,
            verifiedProviderIDs: ["beta-service", "alpha-service", "empty-service"],
            selectedProviderID: "beta-service",
            displayName: { id in SettingsStore.shared.savedProviders.first(where: { $0.id == id })?.name ?? id },
            models: { id in
                SettingsStore.shared.savedProviders.first(where: { $0.id == id })?.models ?? []
            }
        )

        expect(
            services.map(\.providerID) == ["beta-service", "alpha-service"],
            "The selected provider comes first; the one with no models is dropped"
        )
        expect(services.first?.name == "Beta Service", "The selected provider keeps its saved name")
        expect(services.last?.models == ["alpha-model"], "The other verified provider keeps its models")
    }

    /// Mirrors testDefaultCleanupRunsThroughTheVerifiedCustomProviderWithoutFluidIntelligence.
    private static func testDefaultCleanupRunsThroughTheVerifiedCustomProviderWithoutFluidIntelligence() {
        withRestoredDefaults(
            keys: [
                "SelectedProviderID",
                "SelectedModelByProvider",
                "AvailableModelsByProvider",
                "VerifiedProviderFingerprints",
                "DictationPromptConfigurations",
                "DictationPromptOff",
                "SelectedDictationPromptID",
                "PromptModeSelectedPromptID",
                "SecondaryDictationPromptOff",
            ]
        ) {
            let settings = SettingsStore.shared
            let providerID = "custom-cleanup-service"
            let baseURL = "http://127.0.0.1:1242/v1"
            settings.savedProviders = [
                SettingsStore.SavedProvider(id: providerID, name: "Custom Cleanup", baseURL: baseURL, models: ["cleanup-model"]),
            ]
            settings.selectedProviderID = providerID
            settings.selectedModelByProvider = ["custom:\(providerID)": "cleanup-model"]
            settings.verifiedProviderFingerprints = [
                "custom:\(providerID)": DictationAIPostProcessingGate.providerFingerprint(baseURL: baseURL, apiKey: "") ?? "",
            ]
            settings.setDictationPromptSelection(.default, for: .primary)
            settings.setDictationPromptSelection(.default, for: .secondary)

            expect(DictationProviderRoute.cleanupRunsThrough(settings: settings, providerID: providerID, selection: .default),
                   "Default cleanup runs through the verified custom provider")
            expect(!DictationProviderRoute.cleanupRunsThrough(settings: settings, providerID: "another-service", selection: .default),
                   "Another provider is not the default route")
            expect(DictationAIPostProcessingGate.isConfigured(for: .primary),
                   "The gate accepts the verified custom provider")

            // Removing the stored fingerprint un-verifies the route, so cleanup stops.
            settings.verifiedProviderFingerprints = [:]
            expect(!DictationProviderRoute.cleanupRunsThrough(settings: settings, providerID: providerID, selection: .default),
                   "An unverified fingerprint stops cleanup")
        }
    }

    /// The reported bug: a verified provider with models, but no selected provider,
    /// so nothing applied when the picker chose it. What choosing a service must do
    /// (select the provider and pick its model, clearing a stale default configuration)
    /// must make the default route resolve to it.
    private static func testSelectingTheProviderAppliesTheDefaultCleanupRoute() {
        withRestoredDefaults(
            keys: [
                "SelectedProviderID",
                "SelectedModelByProvider",
                "AvailableModelsByProvider",
                "VerifiedProviderFingerprints",
                "DictationPromptConfigurations",
                "DictationPromptOff",
                "SelectedDictationPromptID",
                "PromptModeSelectedPromptID",
                "SecondaryDictationPromptOff",
            ]
        ) {
            let settings = SettingsStore.shared
            let providerID = "custom-cleanup-service"
            let baseURL = "http://some-machine.local/v1"
            settings.savedProviders = [
                SettingsStore.SavedProvider(id: providerID, name: "Custom Cleanup", baseURL: baseURL, models: ["cleanup-model"]),
            ]
            settings.selectedProviderID = ""
            settings.selectedModelByProvider = [:]
            settings.verifiedProviderFingerprints = [
                "custom:\(providerID)": DictationAIPostProcessingGate.providerFingerprint(baseURL: baseURL, apiKey: "") ?? "",
            ]
            // A stale default configuration pins the route to an old provider.
            settings.dictationPromptConfigurations = [
                "__default__": SettingsStore.DictationPromptConfiguration(providerID: "old-service", modelName: "old-model"),
            ]
            settings.setDictationPromptSelection(.off, for: .primary)
            settings.setDictationPromptSelection(.off, for: .secondary)

            expect(!DictationProviderRoute.isDictationDefaultAvailable(settings: settings),
                   "Nothing applies while no provider is selected")

            // The steps the picker takes when choosing the service, on the store only.
            settings.selectedProviderID = providerID
            let models = settings.savedProviders.first(where: { $0.id == providerID })?.models ?? []
            if (settings.selectedModelByProvider["custom:\(providerID)"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                settings.selectedModelByProvider = ["custom:\(providerID)": models.first ?? ""]
            }
            var defaultConfiguration = settings.dictationPromptConfiguration(for: .default)
            defaultConfiguration.providerID = ""
            defaultConfiguration.modelName = ""
            settings.dictationPromptConfigurations["__default__"] = defaultConfiguration
            settings.setDictationPromptSelection(.default, for: .primary)
            settings.setDictationPromptSelection(.default, for: .secondary)

            expect(settings.selectedProviderID == providerID, "Choosing the service selects its provider")
            expect(settings.selectedModelByProvider["custom:\(providerID)"] == "cleanup-model",
                   "Choosing the service keeps a model selected for it")
            expect(DictationProviderRoute.isDictationDefaultAvailable(settings: settings),
                   "The default route is available after choosing the service")
            expect(DictationProviderRoute.cleanupRunsThrough(settings: settings, providerID: providerID, selection: .default),
                   "Cleanup runs through the chosen provider")
        }
    }
}
