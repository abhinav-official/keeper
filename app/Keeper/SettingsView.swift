import AppKit
import SwiftUI

struct SettingsView: View {
    @ObservedObject var sightLimitsModel: WhatKeeperCannotSeeViewModel
    @ObservedObject var chatSettingsModel: ChatSettingsViewModel
    let preferences: PermissionPreferences

    @State private var selectedTab: SettingsTab = .permission
    @State private var pendingRemoval: PendingRemoval? = nil

    enum PendingRemoval: Identifiable {
        case folder(String)
        case excluded(String)
        case apiKey
        var id: String {
            switch self {
            case .folder(let p): return "folder-" + p
            case .excluded(let p): return "excluded-" + p
            case .apiKey: return "apiKey"
            }
        }
        var title: String {
            switch self {
            case .folder: return "Remove this folder?"
            case .excluded: return "Remove this exclusion?"
            case .apiKey: return "Remove the saved API key?"
            }
        }
        var message: String {
            switch self {
            case .folder(let p): return "Keeper stops watching \(p). Past records stay."
            case .excluded(let p): return "Keeper may record \(p) again."
            case .apiKey: return "The key is deleted from Keychain. BYOK turns off."
            }
        }
    }

    enum SettingsTab: String, CaseIterable, Identifiable {
        case permission = "Permission"
        case folders = "Folders"
        case privacy = "Privacy"
        case answering = "Answering"

        var id: String { rawValue }
        var title: String { rawValue }

        var systemImage: String {
            switch self {
            case .permission: return "hand.raised"
            case .folders: return "folder"
            case .privacy: return "eye.slash"
            case .answering: return "sparkles"
            }
        }
    }

    var body: some View {
        NavigationSplitView {
            List(SettingsTab.allCases, selection: $selectedTab) { tab in
                Label(tab.title, systemImage: tab.systemImage)
                    .tag(tab)
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 260)
            .listStyle(.sidebar)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .navigationSplitViewStyle(.prominentDetail)
        .tint(KeeperTheme.accent)
        .frame(minWidth: 720, minHeight: 520)
        .onAppear { sightLimitsModel.refresh() }
        .confirmationDialog(
            pendingRemoval?.title ?? "",
            isPresented: Binding(get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } }),
            titleVisibility: .visible,
            presenting: pendingRemoval
        ) { removal in
            Button("Remove", role: .destructive) {
                switch removal {
                case .folder(let p): removePickedFolder(p)
                case .excluded(let p): sightLimitsModel.removeExcludedPath(p)
                case .apiKey: chatSettingsModel.removeKey()
                }
                pendingRemoval = nil
            }
            Button("Cancel", role: .cancel) { pendingRemoval = nil }
        } message: { removal in
            Text(removal.message)
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch selectedTab {
        case .permission:
            permissionTab
        case .folders:
            foldersTab
        case .privacy:
            privacyTab
        case .answering:
            answeringTab
        }
    }

    private var permissionTab: some View {
        Form {
            Section("Permission state") {
                LabeledContent("Scope") {
                    Text(scopeLabel)
                        .foregroundStyle(.secondary)
                }
                LabeledContent("Full Disk Access") {
                    if sightLimitsModel.state == .activeFull {
                        Text("Granted")
                            .foregroundStyle(.secondary)
                    } else if preferences.scopeMode == .fullDiskAccess {
                        Text("Not granted")
                            .foregroundStyle(KeeperTheme.warning)
                    } else {
                        Text("Not required for picked folders")
                            .foregroundStyle(.secondary)
                    }
                }
                LabeledContent("Watch level") {
                    Text(sightLimitsModel.watchLevelStatusLine)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.trailing)
                }
                HStack(spacing: 12) {
                    Button("Open System Settings") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    Button("Check access") { sightLimitsModel.refresh() }
                }
            }

            Section("How Keeper watches") {
                Text("Full Disk Access lets Keeper watch files across your Mac. If you choose folders instead, Keeper only watches the folders you pick.")
                    .foregroundStyle(.secondary)
                Text("Keeper installs to /Applications. Full Disk Access should be granted to /Applications/Keeper.app.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var foldersTab: some View {
        Form {
            Section("Watched folders") {
                if sightLimitsModel.managedFolders.isEmpty {
                    Text("No folders are configured for watching.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(sightLimitsModel.managedFolders) { folder in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(folder.path)
                                    .font(.system(.callout, design: .monospaced))
                                    .textSelection(.enabled)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                    .help(folder.path)
                                Spacer()
                                Button("Show in Finder") {
                                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: folder.path)])
                                }
                                .buttonStyle(.link)
                                if preferences.scopeMode == .pickedFolders {
                                    Button("Remove", role: .destructive) { pendingRemoval = .folder(folder.path) }
                                        .buttonStyle(.link)
                                }
                            }
                            Toggle("Watching enabled", isOn: Binding(
                                get: { !folder.isPaused },
                                set: { _ in sightLimitsModel.togglePause(for: folder.path) }
                            ))
                            Text(folder.isPaused ? "Paused. Keeper does not record this folder." : "Watching allowed unless excluded.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 2)
                    }
                }
                HStack(spacing: 12) {
                    Button("Add folder...") { pickFolder() }
                    Button("Refresh") { sightLimitsModel.refresh() }
                }
                Text("Paused folders and excluded paths write no records.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Exclude list") {
                LabeledContent("Path") {
                    HStack(spacing: 8) {
                        TextField("Path to exclude", text: $sightLimitsModel.newExcludedPath)
                            .textFieldStyle(.roundedBorder)
                        Button("Add") { sightLimitsModel.addExcludedPath() }
                            .disabled(sightLimitsModel.newExcludedPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }

                if sightLimitsModel.excludedPaths.isEmpty {
                    Text("No excluded paths.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(sightLimitsModel.excludedPaths, id: \.self) { path in
                        HStack(alignment: .firstTextBaseline) {
                            Text(path)
                                .font(.system(.callout, design: .monospaced))
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Button("Remove", role: .destructive) { pendingRemoval = .excluded(path) }
                        }
                    }
                }

                Text("Excluded paths write no records.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var privacyTab: some View {
        Form {
            Section("What Keeper cannot see") {
                Text(sightLimitsModel.neverClaimFullSightText)
                    .font(.body.weight(.medium))
                Text(sightLimitsModel.scopeText)
                    .foregroundStyle(.secondary)
                Text(sightLimitsModel.appNameLimitText)
                    .foregroundStyle(.secondary)
                Text("Keeper reads file text later, only when needed for an answer. It does not read file text at watch time.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(sightLimitsModel.systemSnapshotLimitText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Closed by macOS") {
                ForEach(sightLimitsModel.systemRows) { row in
                    LabeledContent {
                        Text(row.reason)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.trailing)
                    } label: {
                        Text(row.path)
                            .font(.system(.body, design: .monospaced))
                    }
                }
            }

            Section("Current status") {
                LabeledContent("Status") {
                    Text(sightLimitsModel.state.statusLine)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.trailing)
                }
                LabeledContent("Level") {
                    Text(sightLimitsModel.levelRowText)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.trailing)
                }
            }
        }
        .formStyle(.grouped)
    }

    private var answeringTab: some View {
        Form {
            Section("Route") {
                Picker("Route", selection: Binding(
                    get: { chatSettingsModel.settings.route },
                    set: { chatSettingsModel.setRoute($0) }
                )) {
                    Text("On this Mac (Apple Intelligence)").tag(AnswerRouteKind.foundationModels)
                    Text("My provider (BYOK)").tag(AnswerRouteKind.byok)
                }
                .pickerStyle(.radioGroup)
            }

            Section("Bring your own key (BYOK)") {
                Text(ChatSettings.byokDisclosureText)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)

                Text("BYOK is off by default. Keeper sends only the question and selected record chunks to your provider when BYOK is on.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Toggle("I understand", isOn: Binding(
                    get: { chatSettingsModel.settings.byokDisclosureAcknowledged },
                    set: { chatSettingsModel.setDisclosureAcknowledged($0) }
                ))

                Toggle("Turn BYOK on", isOn: Binding(
                    get: { chatSettingsModel.settings.byokEnabled },
                    set: { chatSettingsModel.setBYOKEnabled($0) }
                ))
                .disabled(!chatSettingsModel.settings.byokDisclosureAcknowledged)

                LabeledContent("Endpoint") {
                    TextField("", text: Binding(
                        get: { chatSettingsModel.settings.byokEndpoint },
                        set: { chatSettingsModel.updateEndpoint($0) }
                    ), prompt: Text("https://api.example.com/v1/chat/completions"))
                    .textFieldStyle(.roundedBorder)
                    .frame(minWidth: 260)
                }

                LabeledContent("Model") {
                    TextField("", text: Binding(
                        get: { chatSettingsModel.settings.byokModel },
                        set: { chatSettingsModel.updateModel($0) }
                    ), prompt: Text("gpt-4o-mini"))
                    .textFieldStyle(.roundedBorder)
                    .frame(minWidth: 220)
                }

                LabeledContent("API key") {
                    SecureField("", text: $chatSettingsModel.apiKeyDraft, prompt: Text("Enter API key"))
                        .textFieldStyle(.roundedBorder)
                        .frame(minWidth: 220)
                        .accessibilityLabel("API key")
                        .accessibilityHint("Stored in Keychain, never shown again")
                }

                HStack(spacing: 12) {
                    Button("Save key") { chatSettingsModel.saveKey() }
                        .disabled(chatSettingsModel.apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Button("Remove key", role: .destructive) { pendingRemoval = .apiKey }
                        .disabled(!chatSettingsModel.keySaved)
                    if chatSettingsModel.keySaved {
                        Text("Key saved in Keychain")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("No key saved")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if chatSettingsModel.settings.route == .byok && !chatSettingsModel.canUseBYOKRoute {
                    Text(chatSettingsModel.byokRouteBlockedReason())
                        .font(.caption)
                        .foregroundStyle(KeeperTheme.warning)
                }

                if let status = chatSettingsModel.statusMessage {
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }

    private var scopeLabel: String {
        switch preferences.scopeMode {
        case .fullDiskAccess:
            return "Full Disk Access"
        case .pickedFolders:
            return "Picked folders"
        }
    }

    private func pickFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = "Choose"
        panel.message = "Pick folders for Keeper to watch."
        guard panel.runModal() == .OK else { return }
        let existing = preferences.pickedFolderPaths
        let newOnes = panel.urls.map { $0.path }
        let merged = Array(Set(existing + newOnes)).sorted()
        preferences.pickedFolderPaths = merged
        if preferences.scopeMode != .fullDiskAccess {
            preferences.scopeMode = .pickedFolders
        }
        preferences.hasCompletedFirstRun = true
        sightLimitsModel.refresh()
        NotificationCenter.default.post(name: .keeperPolicyDidChange, object: nil)
    }

    private func removePickedFolder(_ path: String) {
        let normalized = PermissionPreferences.normalize(path: path)
        preferences.pickedFolderPaths = preferences.pickedFolderPaths.filter { PermissionPreferences.normalize(path: $0) != normalized }
        sightLimitsModel.refresh()
        NotificationCenter.default.post(name: .keeperPolicyDidChange, object: nil)
    }
}

extension Notification.Name {
    static let keeperPolicyDidChange = Notification.Name("keeperPolicyDidChange")
}
