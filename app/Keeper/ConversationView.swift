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

    private var keeperBlueGradient: LinearGradient { KeeperTheme.gradient }

    var body: some View {
        Group {
            switch mode {
            case .floating:
                floatingBody
            case .full:
                fullBody
            }
        }
        .onChange(of: model.focusQuestionTrigger) { _, _ in
            questionFocused = true
        }
    }

    // MARK: - Floating (Siri/Eney) surface

    private var floatingBody: some View {
        // Owl sits outside the chat window. Window itself is invisible
        // and integrated: only chat column carries 0.15 shade, owl
        // area is transparent. Panel background alpha 0.01 keeps
        // whole frame capturing scroll, gaps included.
        HStack(alignment: .bottom, spacing: 8) {
            owlCharacter
            VStack(spacing: 10) {
                floatingTopControls
                floatingMessageArea
                floatingInputPill
                floatingStatusHint
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 12)
            .background {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(KeeperTheme.panelShade)
                    .overlay {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
                    }
            }
        }
        .padding(.leading, 4)
        .padding(.trailing, 10)
        .padding(.vertical, 10)
        .frame(minWidth: 400, minHeight: 360)
        .contentShape(Rectangle())
        .tint(KeeperTheme.accent)
    }

    private var owlCharacter: some View {
        Image("OwlFace")
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(width: 52, height: 52)
            .accessibilityHidden(true)
            .shadow(color: Color.black.opacity(0.10), radius: 4, x: 0, y: 2)
            .padding(.bottom, 8)
    }

    private var floatingTopControls: some View {
        HStack(spacing: 8) {
            Text("Keeper")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
            Spacer()
            Button { onOpenSettings?() } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.primary)
            .help("Settings")
            .accessibilityLabel("Settings")
            .accessibilityHint("Opens Keeper settings")

            Button { onExpand?() } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.primary)
            .help("Open full window")
            .accessibilityLabel("Open full window")
            .accessibilityHint("Expands the mini panel to the full window")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background {
            // Material pill: top label/icons keep AA contrast over any
            // backdrop showing through the 0.15 panel shade.
            Capsule(style: .continuous).fill(Color(nsColor: .controlBackgroundColor).opacity(0.94))
        }
        .overlay {
            Capsule(style: .continuous)
                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5)
        }
    }

    private var floatingMessageArea: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                if let banner = model.pauseBanner {
                    floatingBannerCard(banner)
                }
                if model.isIndexing && !model.isAnswering {
                    floatingIndexingCard
                }

                if model.messages.isEmpty && !model.isAnswering {
                    floatingEmptyCard
                } else {
                    ForEach(model.messages) { message in
                        messageRow(message, floating: true)
                    }
                    if model.isAnswering {
                        floatingAnsweringCard
                    }
                }

                if let notice = model.inlineNotice {
                    Text(notice)
                        .font(.caption)
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Capsule(style: .continuous).fill(Color(nsColor: .controlBackgroundColor).opacity(0.94)))
                }
            }
            .padding(.vertical, 4)
            .padding(.horizontal, 2)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollContentBackground(.hidden)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func floatingBannerCard(_ banner: KeeperPauseBanner) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(banner.line, systemImage: "exclamationmark.triangle.fill")
                .font(.callout)
                .foregroundStyle(.primary)
                .symbolRenderingMode(.hierarchical)
            bannerActionButton(for: banner)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .floatingCardBackground()
        .accessibilityElement(children: .contain)
    }

    private var floatingIndexingCard: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text("Indexing recent changes...")
                .font(.caption)
                .foregroundStyle(KeeperTheme.secondaryText)
            Spacer()
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .floatingCardBackground()
    }

    private var floatingEmptyCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Ask about a file, a change, or a day.")
                .font(.subheadline)
                .foregroundStyle(KeeperTheme.secondaryText)
            Button("Ask a question") { questionFocused = true }
                .buttonStyle(.link)
                .font(.subheadline)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .floatingCardBackground()
    }

    private var floatingAnsweringCard: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text("Finding an answer...")
                .font(.callout)
                .foregroundStyle(KeeperTheme.secondaryText)
            Spacer()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .floatingCardBackground()
    }

    private var floatingInputPill: some View {
        HStack(spacing: 8) {
            TextField("Ask Keeper", text: $model.draft)
                .textFieldStyle(.plain)
                .focused($questionFocused)
                .disabled(model.isAnswering)
                .onSubmit { model.submitDraft() }

            Button { model.submitDraft() } label: {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 22, weight: .semibold))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(sendButtonEnabled ? AnyShapeStyle(keeperBlueGradient) : AnyShapeStyle(Color.secondary.opacity(0.5)))
            }
            .buttonStyle(.plain)
            .frame(width: 28, height: 28)
            .contentShape(Rectangle())
            .disabled(!sendButtonEnabled)
            .keyboardShortcut(.return, modifiers: .command)
            .accessibilityLabel("Ask")
            .accessibilityHint("Sends the question. Command Return also sends.")
            .help("Ask (Command Return)")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background {
            Capsule(style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.94))
                .shadow(color: Color.black.opacity(0.10), radius: 10, x: 0, y: 4)
        }
        .overlay {
            Capsule(style: .continuous)
                .strokeBorder(questionFocused ? KeeperTheme.accent : Color.white.opacity(0.18),
                              lineWidth: questionFocused ? 2 : 0.5)
        }
    }

    private var sendButtonEnabled: Bool {
        !model.isAnswering && !model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    @ViewBuilder
    private var floatingStatusHint: some View {
        if model.isIndexing && model.isAnswering {
            Text("Indexing recent changes")
                .font(.caption2)
                .foregroundStyle(.primary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule(style: .continuous).fill(Color(nsColor: .controlBackgroundColor).opacity(0.94)))
        } else if let notice = model.inlineNotice {
            // notice shown in message area; avoid duplicate
            EmptyView()
        } else {
            // Keep surface minimal: no permanent footer bar.
            EmptyView()
        }
    }

    // MARK: - Full window surface (standard chrome)

    private var fullBody: some View {
        VStack(spacing: 0) {
            bannerArea
            fullMessageArea
            Divider()
            footer
            Divider()
            inputBar
        }
        .frame(minWidth: 420, minHeight: 420)
        .background {
            VisualEffectBackground(material: .underWindowBackground, blendingMode: .behindWindow)
                .ignoresSafeArea()
        }
        .background(Color(nsColor: .windowBackgroundColor).opacity(0.92))
        .tint(KeeperTheme.accent)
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
                ProgressView().controlSize(.small)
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

    private var fullMessageArea: some View {
        Group {
            if model.messages.isEmpty && !model.isAnswering {
                emptyState
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(model.messages) { message in
                            messageRow(message, floating: false)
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
            Button("Ask a question") { questionFocused = true }
                .buttonStyle(.link)
                .font(.subheadline)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Shared message rendering

    private func messageRow(_ message: ConversationMessage, floating: Bool) -> some View {
        HStack {
            if message.role == .keeper {
                keeperCard(message, floating: floating)
                Spacer(minLength: floating ? 28 : 24)
            } else {
                Spacer(minLength: floating ? 28 : 24)
                userCard(message, floating: floating)
            }
        }
    }

    @ViewBuilder
    private func keeperCard(_ message: ConversationMessage, floating: Bool) -> some View {
        let isLastKeeper = message.id == model.messages.last(where: { $0.role == .keeper })?.id
        VStack(alignment: .leading, spacing: 8) {
            Text(message.text)
                .font(.body)
                .foregroundStyle(message.kind == .normal || floating
                    ? AnyShapeStyle(Color.primary)
                    : AnyShapeStyle(Color.secondary))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)

            if isLastKeeper, let action = model.actionForLastResult() {
                actionButton(for: action)
            }

            if !message.citations.isEmpty {
                citationChips(for: message)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if floating {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.94))
                    .shadow(color: Color.black.opacity(0.10), radius: 8, x: 0, y: 3)
            } else {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.85))
            }
        }
        .overlay {
            if floating {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.5)
            }
        }
    }

    @ViewBuilder
    private func userCard(_ message: ConversationMessage, floating: Bool) -> some View {
        Text(message.text)
            .font(.body)
            .foregroundStyle(Color.white)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .padding(12)
            .background {
                if floating {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(keeperBlueGradient)
                        .shadow(color: Color.black.opacity(0.12), radius: 8, x: 0, y: 3)
                } else {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(keeperBlueGradient)
                }
            }
            .overlay {
                if floating {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5)
                }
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
        return FlowLayout(spacing: 6) {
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
                    .padding(.horizontal, 10)
                    .frame(minHeight: 28)
                    .background(Color(nsColor: .controlBackgroundColor).opacity(0.82))
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                    }
                }
                .buttonStyle(.plain)
                .help(chipTooltip(for: citation))
                .accessibilityLabel(accessibilityLabel(for: citation))
                .accessibilityHint("Opens the cited record")
            }
        }
    }

    private var answeringRow: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text("Finding an answer...")
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(10)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.85))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: - Full mode footer/input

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
                .onSubmit { model.submitDraft() }
            Button { model.submitDraft() } label: {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .symbolRenderingMode(.hierarchical)
            }
            .buttonStyle(.plain)
            .foregroundStyle(sendButtonEnabled ? AnyShapeStyle(keeperBlueGradient) : AnyShapeStyle(Color.secondary.opacity(0.5)))
            .frame(width: 28, height: 28)
            .contentShape(Rectangle())
            .disabled(!sendButtonEnabled)
            .keyboardShortcut(.return, modifiers: .command)
            .accessibilityLabel("Ask")
            .accessibilityHint("Sends the question. Command Return also sends.")
            .help("Ask (Command Return)")
        }
        .padding(12)
    }

    // MARK: - Citation helpers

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

private extension View {
    func floatingCardBackground() -> some View {
        self
            .background {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.94))
                    .shadow(color: Color.black.opacity(0.10), radius: 8, x: 0, y: 3)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.5)
            }
    }
}

private struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? 320
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for sub in subviews {
            let size = sub.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            rowHeight = max(rowHeight, size.height)
            x += size.width + spacing
        }
        return CGSize(width: maxWidth, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let maxWidth = bounds.width
        var x: CGFloat = bounds.minX
        var y: CGFloat = bounds.minY
        var rowHeight: CGFloat = 0
        for sub in subviews {
            let size = sub.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            sub.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            rowHeight = max(rowHeight, size.height)
            x += size.width + spacing
        }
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
