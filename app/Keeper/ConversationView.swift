import AppKit
import SwiftUI

enum ChatSurfaceMode {
    case floating
    case full
}

struct ConversationView: View {
    @ObservedObject var model: ConversationViewModel
    let mode: ChatSurfaceMode
    var onExpand: (() -> Void)? = nil
    var onOpenSettings: (() -> Void)? = nil
    @FocusState private var questionFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            header
            bannerArea
            messageArea
            Divider()
            footer
            Divider()
            inputBar
        }
        .frame(minWidth: mode == .floating ? 340 : 420, minHeight: mode == .floating ? 360 : 420)
        .background {
            VisualEffectBackground(material: mode == .floating ? .hudWindow : .underWindowBackground, blendingMode: .behindWindow)
                .ignoresSafeArea()
        }
        .background(Color(nsColor: .windowBackgroundColor).opacity(mode == .floating ? 0.72 : 0.92))
        .onChange(of: model.focusQuestionTrigger) { _, _ in
            questionFocused = true
        }
    }

    @ViewBuilder
    private var header: some View {
        if mode == .floating {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Keeper")
                        .font(.headline)
                    Text("Ask your Mac.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    onExpand?()
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.borderless)
                .help("Open full window")
                .accessibilityLabel("Open full window")
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 10)
            Divider()
        }
    }

    @ViewBuilder
    private var bannerArea: some View {
        if let banner = model.pauseBanner {
            VStack(alignment: .leading, spacing: 8) {
                Text(banner.line)
                    .font(.callout)
                    .foregroundStyle(.primary)
                bannerActionButton(for: banner)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.75))
            Divider()
        }
        if model.isIndexing && !model.isAnswering {
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text("Indexing recent changes...")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            Divider()
        }
    }

    @ViewBuilder
    private func bannerActionButton(for banner: KeeperPauseBanner) -> some View {
        switch banner {
        case .noFullDiskAccess:
            Button(banner.actionTitle) {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
                    NSWorkspace.shared.open(url)
                }
            }
            .buttonStyle(.link)
        case .paused, .noPickedFolders:
            Button(banner.actionTitle) { onOpenSettings?() }
                .buttonStyle(.link)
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
            Text("Ask about a file, a change, or a day.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            Button("Ask a question") {
                questionFocused = true
            }
            .buttonStyle(.link)
            .font(.subheadline)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func messageRow(_ message: ConversationMessage) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                if message.role == .keeper {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(message.text)
                            .font(.body)
                            .foregroundStyle(message.kind == .normal ? .primary : .secondary)
                            .textSelection(.enabled)
                        if message.id == model.messages.last(where: { $0.role == .keeper })?.id,
                           let action = model.actionForLastResult() {
                            actionButton(for: action)
                        }
                    }
                    .padding(10)
                    .background(Color(nsColor: .controlBackgroundColor).opacity(0.85))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    Spacer(minLength: 24)
                } else {
                    Spacer(minLength: 24)
                    Text(message.text)
                        .font(.body)
                        .padding(10)
                        .background(Color.accentColor.opacity(0.16))
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }

            if !message.citations.isEmpty {
                citationChips(for: message)
            }
        }
    }

    @ViewBuilder
    private func actionButton(for action: KeeperPanelAction) -> some View {
        switch action {
        case .focusQuestion:
            Button("Try a file name, folder, or date") {
                questionFocused = true
                model.requestFocusQuestion()
            }
            .buttonStyle(.link)
            .font(.callout)
        case .openSettings:
            Button("Open Settings") { onOpenSettings?() }
                .buttonStyle(.link)
                .font(.callout)
        case .tryAgain:
            Button("Try again") { model.retryLastQuestion() }
                .buttonStyle(.link)
                .font(.callout)
        case .openSystemSettings:
            Button("Open System Settings") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
                    NSWorkspace.shared.open(url)
                }
            }
            .buttonStyle(.link)
            .font(.callout)
        case .openSightLimits:
            Button("Open Settings") { onOpenSettings?() }
                .buttonStyle(.link)
                .font(.callout)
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
                        Image(systemName: citationIconName(for: citation.kind))
                            .font(.caption2)
                        Text(chipLabel(for: citation))
                            .font(.caption)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Color(nsColor: .controlBackgroundColor).opacity(0.9))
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
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.85))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.snapshotSummaryLine)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(model.snapshotDetailLine)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            HStack {
                Text(model.isIndexing ? "Indexing recent changes" : "On this Mac")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                if mode == .floating {
                    Button("Settings") { onOpenSettings?() }
                        .buttonStyle(.link)
                        .font(.caption)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var inputBar: some View {
        HStack(spacing: 8) {
            TextField("Ask Keeper", text: $model.draft)
                .textFieldStyle(.plain)
                .focused($questionFocused)
                .disabled(model.isAnswering)
                .onSubmit {
                    model.submitDraft()
                }
            Button {
                model.submitDraft()
            } label: {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .symbolRenderingMode(.hierarchical)
            }
            .buttonStyle(.plain)
            .foregroundStyle((model.isAnswering || model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) ? Color.secondary : Color.accentColor)
            .disabled(model.isAnswering || model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityLabel("Ask")
            .help("Ask")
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
        case .systemSnapshot:
            return "System snapshot · \(citation.eventDateText)"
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
        case .systemSnapshot:
            return citation.snippet.isEmpty ? "System snapshot \(citation.eventDateText)" : citation.snippet
        }
    }

    private func accessibilityLabel(for citation: Citation) -> String {
        switch citation.kind {
        case .file:
            return "Open \(citation.path)"
        case .gitCommit:
            let repo = citation.repoPath ?? citation.path
            return "Open repository folder \(repo)"
        case .systemSnapshot:
            return "System snapshot \(citation.eventDateText)"
        }
    }

    private func citationIconName(for kind: CitationKind) -> String {
        switch kind {
        case .file: return "doc"
        case .gitCommit: return "arrow.triangle.branch"
        case .systemSnapshot: return "clock"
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
            case .systemSnapshot:
                key = "snapshot|" + citation.eventDateText
            }
            if seen.contains(key) { continue }
            seen.insert(key)
            out.append(citation)
        }
        return out
    }
}

private struct VisualEffectBackground: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = .active
    }
}
