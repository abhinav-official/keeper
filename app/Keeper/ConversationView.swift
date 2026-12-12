import AppKit
import SwiftUI

struct ConversationView: View {
    @ObservedObject var model: ConversationViewModel
    let sightLimitsModel: WhatKeeperCannotSeeViewModel?
    let chatSettingsStore: ChatSettingsStore
    let byokKeyStore: any BYOKKeyStore
    @State private var showingSightLimits = false
    @State private var showingSettings = false

    init(
        model: ConversationViewModel,
        sightLimitsModel: WhatKeeperCannotSeeViewModel? = nil,
        chatSettingsStore: ChatSettingsStore = ChatSettingsStore(),
        byokKeyStore: any BYOKKeyStore = InMemoryBYOKKeyStore()
    ) {
        self.model = model
        self.sightLimitsModel = sightLimitsModel
        self.chatSettingsStore = chatSettingsStore
        self.byokKeyStore = byokKeyStore
    }

    var body: some View {
        VStack(spacing: 0) {
            messageArea
            Divider()
            footer
            Divider()
            inputBar
        }
        .frame(minWidth: 320, minHeight: 320)
        .background(Color(nsColor: .windowBackgroundColor))
        .sheet(isPresented: $showingSightLimits) {
            if let sightLimitsModel {
                WhatKeeperCannotSeeView(model: sightLimitsModel)
            } else {
                VStack(spacing: 12) {
                    Text("What Keeper cannot see")
                        .font(.headline)
                    Text("Sight limits are not available.")
                        .foregroundStyle(.secondary)
                    Button("Done") { showingSightLimits = false }
                }
                .padding(24)
                .frame(width: 420, height: 200)
            }
        }
        .sheet(isPresented: $showingSettings) {
            ChatSettingsView(model: ChatSettingsViewModel(store: chatSettingsStore, keyStore: byokKeyStore))
        }
    }

    private var messageArea: some View {
        Group {
            if model.messages.isEmpty && !model.isAnswering {
                emptyState
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(model.messages) { message in
                            messageRow(message)
                        }
                        if model.isAnswering {
                            answeringRow
                        }
                        if let notice = model.inlineNotice {
                            Text(notice)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 4)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Spacer()
            Text("Keeper")
                .font(.headline)
                .foregroundStyle(.secondary)
            Text("Ask about a file, a change, or a day.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func messageRow(_ message: ConversationMessage) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                if message.role == .keeper {
                    Text(message.text)
                        .font(.body)
                        .foregroundStyle(message.kind == .normal ? .primary : .secondary)
                        .textSelection(.enabled)
                        .padding(10)
                        .background(Color(nsColor: .controlBackgroundColor))
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    Spacer(minLength: 24)
                } else {
                    Spacer(minLength: 24)
                    Text(message.text)
                        .font(.body)
                        .padding(10)
                        .background(Color(nsColor: .selectedContentBackgroundColor).opacity(0.18))
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }

            if !message.citations.isEmpty {
                citationChips(for: message)
            }
        }
    }

    private func citationChips(for message: ConversationMessage) -> some View {
        let items = dedupedCitations(message.citations)
        return VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, citation in
                Button {
                    model.openCitation(citation)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: citation.kind == .gitCommit ? "arrow.triangle.branch" : "doc")
                            .font(.caption2)
                        Text(chipLabel(for: citation))
                            .font(.caption)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Color(nsColor: .controlBackgroundColor))
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
                .help(chipTooltip(for: citation))
                .accessibilityLabel(accessibilityLabel(for: citation))
            }
        }
        .padding(.leading, 2)
    }

    private var answeringRow: some View {
        HStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)
            Text("Finding an answer...")
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(10)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var footer: some View {
        HStack {
            Button("What Keeper cannot see") {
                showingSightLimits = true
            }
            .buttonStyle(.link)
            .font(.caption)
            Spacer()
            Button("Settings") {
                showingSettings = true
            }
            .buttonStyle(.link)
            .font(.caption)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var inputBar: some View {
        HStack(spacing: 8) {
            TextField("Ask Keeper", text: $model.draft)
                .textFieldStyle(.plain)
                .disabled(model.isAnswering)
                .onSubmit {
                    model.submitDraft()
                }
            Button("Ask") {
                model.submitDraft()
            }
            .disabled(model.isAnswering || model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(12)
    }

    private func chipLabel(for citation: Citation) -> String {
        switch citation.kind {
        case .file:
            let name = URL(fileURLWithPath: citation.path).lastPathComponent
            return "\(name) · \(citation.eventDateText)"
        case .gitCommit:
            let short = citation.shortHash ?? String((citation.commitHash ?? "").prefix(7))
            return "\(short) · \(citation.eventDateText)"
        }
    }

    private func chipTooltip(for citation: Citation) -> String {
        switch citation.kind {
        case .file:
            return citation.path
        case .gitCommit:
            let repo = citation.repoPath ?? citation.path
            let message = citation.messageSubject ?? ""
            if message.isEmpty { return repo }
            return "\(repo)\n\(message)"
        }
    }

    private func accessibilityLabel(for citation: Citation) -> String {
        switch citation.kind {
        case .file:
            return "Open \(citation.path)"
        case .gitCommit:
            let repo = citation.repoPath ?? citation.path
            return "Open repository folder \(repo)"
        }
    }

    private func dedupedCitations(_ citations: [Citation]) -> [Citation] {
        var seen: Set<String> = []
        var out: [Citation] = []
        for citation in citations {
            let key: String
            switch citation.kind {
            case .file:
                key = "file|" + PermissionPreferences.normalize(path: citation.path) + "|" + citation.eventDateText
            case .gitCommit:
                key = "git|" + (citation.commitHash ?? "") + "|" + citation.eventDateText
            }
            if seen.contains(key) { continue }
            seen.insert(key)
            out.append(citation)
        }
        return out
    }
}
