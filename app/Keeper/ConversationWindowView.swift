import SwiftUI

struct ConversationWindowView: View {
    @ObservedObject var model: ConversationViewModel
    var onOpenSettings: (() -> Void)? = nil
    var onShowMini: (() -> Void)? = nil

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 220, ideal: 260, max: 320)
        } detail: {
            ConversationView(model: model, mode: .full, onOpenSettings: onOpenSettings)
                .toolbar {
                    ToolbarItemGroup(placement: .primaryAction) {
                        if let onShowMini {
                            Button {
                                onShowMini()
                            } label: {
                                Label("Show mini", systemImage: "arrow.down.right.and.arrow.up.left")
                            }
                            .help("Show mini window")
                            .accessibilityLabel("Show mini window")
                        }

                        Button {
                            model.createNewConversation()
                        } label: {
                            Label("New conversation", systemImage: "square.and.pencil")
                        }
                        .help("New conversation")

                        Button {
                            onOpenSettings?()
                        } label: {
                            Label("Settings", systemImage: "gearshape")
                        }
                        .help("Settings")
                    }
                }
                .navigationTitle(model.activeConversationTitle.isEmpty ? "Keeper" : model.activeConversationTitle)
        }
        .frame(minWidth: 760, minHeight: 520)
    }

    private var sidebar: some View {
        List(selection: Binding(
            get: { model.activeConversationID },
            set: { newValue in
                if let newValue { model.selectConversation(id: newValue) }
            }
        )) {
            Section("Conversations") {
                if model.conversationSummaries.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("No conversations yet.")
                            .font(.callout)
                        Text("Ask a question to start one.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 8)
                } else {
                    ForEach(model.conversationSummaries) { summary in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(summary.title)
                                .font(.body)
                                .lineLimit(1)
                            Text(summary.lastMessageAt.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .padding(.vertical, 4)
                        .tag(summary.id)
                        .contextMenu {
                            Button("Delete Conversation", role: .destructive) {
                                model.deleteConversation(id: summary.id)
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    model.createNewConversation()
                } label: {
                    Label("New conversation", systemImage: "square.and.pencil")
                }
                .help("New conversation")
            }
        }
    }
}
