import AppKit
import SwiftUI

struct SettingsView: View {
    @ObservedObject var sightLimitsModel: WhatKeeperCannotSeeViewModel
    @ObservedObject var chatSettingsModel: ChatSettingsViewModel
    let preferences: PermissionPreferences

    @State private var selectedTab: SettingsTab = .permission

    enum SettingsTab: String, CaseIterable, Identifiable {
        case permission = "Permission"
        case folders = "Folders"
        case privacy = "Privacy"
        case answering = "Answering"
        var id: String { rawValue }
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            permissionTab
                .tabItem { Label("Permission", systemImage: "hand.raised") }
                .tag(SettingsTab.permission)
            foldersTab
                .tabItem { Label("Folders", systemImage: "folder") }
                .tag(SettingsTab.folders)
            privacyTab
                .tabItem { Label("Privacy", systemImage: "eye.slash") }
                .tag(SettingsTab.privacy)
            answeringTab
                .tabItem { Label("Answering", systemImage: "sparkles") }
                .tag(SettingsTab.answering)
        }
        .padding(20)
        .frame(minWidth: 640, minHeight: 480)
        .onAppear { sightLimitsModel.refresh() }
    }

    private var permissionTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                GroupBox("Permission state") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack { Text("Scope"); Spacer(); Text(scopeLabel).foregroundStyle(.secondary) }
                        HStack { 
                            Text("Full Disk Access")
                            Spacer()
                            if sightLimitsModel.state == .activeFull {
                                Text("Granted").foregroundStyle(.secondary)
                            } else if preferences.scopeMode == .fullDiskAccess {
                                Text("Not granted").foregroundStyle(.orange)
                            } else {
                                Text("Not required for picked folders").foregroundStyle(.secondary)
                            }
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Watch level")
                            Text(sightLimitsModel.watchLevelStatusLine).font(.caption).foregroundStyle(.secondary)
                        }
                        HStack(spacing: 12) {
                            Button("Open System Settings") {
                                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
                                    NSWorkspace.shared.open(url)
                                }
                            }
                            Button("Check access") { sightLimitsModel.refresh() }
                        }
                        .padding(.top, 4)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 4)
                }

                GroupBox("How Keeper watches") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Full Disk Access lets Keeper watch files across your Mac. If you choose folders instead, Keeper only watches the folders you pick.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        Text("Keeper installs to /Applications. Full Disk Access should be granted to /Applications/Keeper.app.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 4)
                }
            }
            .padding(20)
        }
    }

    private var foldersTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                GroupBox("Watched folders") {
                    VStack(alignment: .leading, spacing: 10) {
                        if sightLimitsModel.managedFolders.isEmpty {
                            Text("No folders are configured for watching.")
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(sightLimitsModel.managedFolders) { folder in
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        Text(folder.path)
                                            .font(.system(.callout, design: .monospaced))
                                            .textSelection(.enabled)
                                        Spacer()
                                        Button("Show in Finder") {
                                            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: folder.path)])
                                        }
                                        .buttonStyle(.link)
                                        if preferences.scopeMode == .pickedFolders {
                                            Button("Remove") { removePickedFolder(folder.path) }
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
                                .padding(.vertical, 4)
                                Divider()
                            }
                        }
                        HStack {
                            Button("Add folder...") { pickFolder() }
                            Button("Refresh") { sightLimitsModel.refresh() }
                        }
                        Text("Paused folders and excluded paths write no records.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 4)
                }

                GroupBox("Exclude list") {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            TextField("Path to exclude", text: $sightLimitsModel.newExcludedPath)
                                .textFieldStyle(.roundedBorder)
                            Button("Add") { sightLimitsModel.addExcludedPath() }
                                .disabled(sightLimitsModel.newExcludedPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                        if sightLimitsModel.excludedPaths.isEmpty {
                            Text("No excluded paths.")
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(sightLimitsModel.excludedPaths, id: \.self) { path in
                                HStack(alignment: .top) {
                                    Text(path)
                                        .font(.system(.callout, design: .monospaced))
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    Button("Remove") { sightLimitsModel.removeExcludedPath(path) }
                                }
                                Divider()
                            }
                        }
                        Text("Excluded paths write no records.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 4)
                }
            }
            .padding(20)
        }
    }

    private var privacyTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                GroupBox("What Keeper cannot see") {
                    VStack(alignment: .leading, spacing: 8) {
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
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 4)
                }

                GroupBox("Closed by macOS") {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(sightLimitsModel.systemRows) { row in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(row.path)
                                    .font(.system(.body, design: .monospaced))
                                Text(row.reason)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 2)
                            Divider()
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 4)
                }

                GroupBox("Current status") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(sightLimitsModel.state.statusLine)
                        Text(sightLimitsModel.levelRowText)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 4)
                }
            }
            .padding(20)
        }
    }

    private var answeringTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                GroupBox("Route") {
                    VStack(alignment: .leading, spacing: 10) {
                        Picker("Route", selection: Binding(
                            get: { chatSettingsModel.settings.route },
                            set: { chatSettingsModel.setRoute($0) }
                        )) {
                            Text("On this Mac (Apple Intelligence)").tag(AnswerRouteKind.foundationModels)
                            Text("My provider (BYOK)").tag(AnswerRouteKind.byok)
                        }
                        .pickerStyle(.radioGroup)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 4)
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
                            get: { chatSettingsModel.settings.byokDisclosureAcknowledged },
                            set: { chatSettingsModel.setDisclosureAcknowledged($0) }
                        ))
                        .toggleStyle(.checkbox)

                        Toggle("Turn BYOK on", isOn: Binding(
                            get: { chatSettingsModel.settings.byokEnabled },
                            set: { chatSettingsModel.setBYOKEnabled($0) }
                        ))
                        .toggleStyle(.checkbox)
                        .disabled(!chatSettingsModel.settings.byokDisclosureAcknowledged)

                        VStack(alignment: .leading, spacing: 6) {
                            Text("Endpoint (https://)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            TextField("https://api.example.com/v1/chat/completions", text: Binding(
                                get: { chatSettingsModel.settings.byokEndpoint },
                                set: { chatSettingsModel.updateEndpoint($0) }
                            ))
                            .textFieldStyle(.roundedBorder)
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text("Model")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            TextField("gpt-4o-mini", text: Binding(
                                get: { chatSettingsModel.settings.byokModel },
                                set: { chatSettingsModel.updateModel($0) }
                            ))
                            .textFieldStyle(.roundedBorder)
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            SecureField("Enter API key", text: $chatSettingsModel.apiKeyDraft)
                                .textFieldStyle(.roundedBorder)
                            HStack(spacing: 8) {
                                Button("Save key") { chatSettingsModel.saveKey() }
                                Button("Remove key") { chatSettingsModel.removeKey() }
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
                        }

                        if chatSettingsModel.settings.route == .byok && !chatSettingsModel.canUseBYOKRoute {
                            Text(chatSettingsModel.byokRouteBlockedReason())
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }

                        if let status = chatSettingsModel.statusMessage {
                            Text(status)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 4)
                }
            }
            .padding(20)
        }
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
