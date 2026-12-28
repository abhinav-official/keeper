import SwiftUI

@MainActor
final class ChatSettingsViewModel: ObservableObject {
    @Published var settings: ChatSettings
    @Published var apiKeyDraft: String = ""
    @Published var keySaved: Bool = false
    @Published var statusMessage: String? = nil

    private let store: ChatSettingsStore
    private let keyStore: any BYOKKeyStore

    init(store: ChatSettingsStore, keyStore: any BYOKKeyStore) {
        self.store = store
        self.keyStore = keyStore
        self.settings = store.load()
        let existing = (try? keyStore.loadKey()) ?? nil
        self.keySaved = (existing?.isEmpty == false)
    }

    var hasValidEndpoint: Bool {
        let trimmed = settings.byokEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed) else { return false }
        return url.scheme == "https" && url.host != nil
    }

    var canUseBYOKRoute: Bool {
        settings.byokEnabled && settings.byokDisclosureAcknowledged && hasValidEndpoint && keySaved
    }

    func setRoute(_ route: AnswerRouteKind) {
        if route == .byok && !canUseBYOKRoute {
            statusMessage = byokRouteBlockedReason()
            settings.route = .foundationModels
            persist()
            return
        }
        settings.route = route
        statusMessage = nil
        persist()
    }

    func setDisclosureAcknowledged(_ acknowledged: Bool) {
        settings.byokDisclosureAcknowledged = acknowledged
        if !acknowledged {
            settings.byokEnabled = false
            if settings.route == .byok { settings.route = .foundationModels }
        }
        statusMessage = nil
        persist()
    }

    func setBYOKEnabled(_ enabled: Bool) {
        if enabled && !settings.byokDisclosureAcknowledged {
            statusMessage = "Read the disclosure before turning BYOK on."
            settings.byokEnabled = false
            persist()
            return
        }
        settings.byokEnabled = enabled
        if !enabled && settings.route == .byok {
            settings.route = .foundationModels
        }
        statusMessage = nil
        persist()
    }

    func updateEndpoint(_ value: String) {
        settings.byokEndpoint = value
        if settings.route == .byok && !canUseBYOKRoute {
            // keep saved value but do not silently break; route is validated on selection/use
        }
        statusMessage = nil
        persist()
    }

    func updateModel(_ value: String) {
        settings.byokModel = value
        statusMessage = nil
        persist()
    }

    func saveKey() {
        let trimmed = apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            statusMessage = "Add an API key before saving."
            return
        }
        do {
            try keyStore.saveKey(trimmed)
            apiKeyDraft = ""
            keySaved = true
            statusMessage = "API key saved in Keychain."
        } catch {
            statusMessage = "Keeper couldn't save the API key."
        }
    }

    func removeKey() {
        do {
            try keyStore.deleteKey()
            keySaved = false
            apiKeyDraft = ""
            if settings.route == .byok { settings.route = .foundationModels }
            statusMessage = "API key removed."
            persist()
        } catch {
            statusMessage = "Keeper couldn't remove the API key."
        }
    }

    func byokRouteBlockedReason() -> String {
        if !settings.byokDisclosureAcknowledged { return "Read the disclosure before using BYOK." }
        if !settings.byokEnabled { return "Turn BYOK on before choosing it." }
        if !hasValidEndpoint { return "Enter a valid https:// endpoint before using BYOK." }
        if !keySaved { return "Save an API key in Keychain before using BYOK." }
        return "BYOK isn't ready yet."
    }

    private func persist() {
        store.save(settings)
    }
}

struct ChatSettingsView: View {
    @ObservedObject var model: ChatSettingsViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var confirmRemoveKey = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Answer settings")
                    .font(.headline)
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Route")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Picker("Route", selection: Binding(
                    get: { model.settings.route },
                    set: { model.setRoute($0) }
                )) {
                    Text("On this Mac (Apple Intelligence)").tag(AnswerRouteKind.foundationModels)
                    Text("My provider (BYOK)").tag(AnswerRouteKind.byok)
                }
                .pickerStyle(.radioGroup)
            }

            GroupBox("Bring your own key (BYOK)") {
                VStack(alignment: .leading, spacing: 10) {
                    Text(ChatSettings.byokDisclosureText)
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)

                    Text("BYOK is off by default. Keeper sends only the question and selected record chunks to your provider when BYOK is on.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    Toggle("I understand", isOn: Binding(
                        get: { model.settings.byokDisclosureAcknowledged },
                        set: { model.setDisclosureAcknowledged($0) }
                    ))
                    .toggleStyle(.checkbox)

                    Toggle("Turn BYOK on", isOn: Binding(
                        get: { model.settings.byokEnabled },
                        set: { model.setBYOKEnabled($0) }
                    ))
                    .toggleStyle(.checkbox)
                    .disabled(!model.settings.byokDisclosureAcknowledged)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Endpoint (https://)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        TextField("https://api.example.com/v1/chat/completions", text: Binding(
                            get: { model.settings.byokEndpoint },
                            set: { model.updateEndpoint($0) }
                        ))
                        .textFieldStyle(.roundedBorder)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Model")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        TextField("gpt-4o-mini", text: Binding(
                            get: { model.settings.byokModel },
                            set: { model.updateModel($0) }
                        ))
                        .textFieldStyle(.roundedBorder)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("API key")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        SecureField("Enter API key", text: $model.apiKeyDraft)
                            .textFieldStyle(.roundedBorder)
                            .accessibilityLabel("API key")
                            .accessibilityHint("Stored in Keychain, never shown again")
                        HStack(spacing: 8) {
                            Button("Save key") { model.saveKey() }
                                .disabled(model.apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            Button("Remove key", role: .destructive) { confirmRemoveKey = true }
                                .disabled(!model.keySaved)
                            if model.keySaved {
                                Text("Key saved in Keychain")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            } else {
                                Text("No key saved")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    if model.settings.route == .byok && !model.canUseBYOKRoute {
                        Text(model.byokRouteBlockedReason())
                            .font(.caption)
                            .foregroundStyle(KeeperTheme.warning)
                    }
                }
                .padding(.top, 4)
            }

            if let status = model.statusMessage {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)
        }
        .padding(20)
        .frame(width: 480, height: 560)
        .confirmationDialog("Remove the saved API key?", isPresented: $confirmRemoveKey, titleVisibility: .visible) {
            Button("Remove key", role: .destructive) { model.removeKey() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The key is deleted from Keychain. BYOK turns off.")
        }
    }
}
