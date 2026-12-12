import SwiftUI

struct WhatKeeperCannotSeeView: View {
    @ObservedObject var model: WhatKeeperCannotSeeViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("What Keeper cannot see")
                    .font(.title3.weight(.semibold))
                Spacer()
                Button("Done") { dismiss() }
            }

            Text(model.neverClaimFullSightText)
                .foregroundStyle(.secondary)

            GroupBox("Status") {
                VStack(alignment: .leading, spacing: 6) {
                    Text(model.state.statusLine)
                    Text(model.scopeText)
                        .foregroundStyle(.secondary)
                    Text(model.levelRowText)
                    Text(model.watchLevelStatusLine)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 4)
            }

            GroupBox("Limits") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Keeper never claims full sight.")
                        .font(.body.weight(.medium))
                    Text(model.appNameLimitText)
                        .foregroundStyle(.secondary)
                    Text("Keeper reads file text later, only when needed for an answer. It does not read file text at watch time.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(model.systemSnapshotLimitText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 4)
            }

            GroupBox("Closed by macOS") {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(model.systemRows) { row in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.path)
                                .font(.system(.body, design: .monospaced))
                            Text(row.reason)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Divider()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 4)
            }

            GroupBox("Folder pause switches") {
                VStack(alignment: .leading, spacing: 8) {
                    if model.managedFolders.isEmpty {
                        Text("No folders are configured for watching.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(model.managedFolders) { folder in
                            Toggle(isOn: Binding(
                                get: { !folder.isPaused },
                                set: { _ in model.togglePause(for: folder.path) }
                            )) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(folder.path)
                                        .font(.system(.callout, design: .monospaced))
                                    Text(folder.isPaused ? "Paused. Keeper does not record this folder." : "Watching allowed (unless excluded).")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Divider()
                        }
                    }
                    Text("Paused folders write no records.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 4)
            }

            GroupBox("Exclude list") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        TextField("Path to exclude", text: $model.newExcludedPath)
                            .textFieldStyle(.roundedBorder)
                        Button("Add") { model.addExcludedPath() }
                            .disabled(model.newExcludedPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    if model.excludedPaths.isEmpty {
                        Text("No excluded paths.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(model.excludedPaths, id: \.self) { path in
                            HStack(alignment: .top) {
                                Text(path)
                                    .font(.system(.callout, design: .monospaced))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Button("Remove") { model.removeExcludedPath(path) }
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

            Spacer(minLength: 0)
        }
        .padding(20)
        .frame(minWidth: 620, minHeight: 620)
        .onAppear { model.refresh() }
    }
}
