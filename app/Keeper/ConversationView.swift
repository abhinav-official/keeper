import SwiftUI

struct ConversationView: View {
    @ObservedObject var model: ConversationViewModel

    var body: some View {
        VStack(spacing: 0) {
            messageArea
            Divider()
            inputBar
        }
        .frame(minWidth: 320, minHeight: 320)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var messageArea: some View {
        Group {
            if model.messages.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(model.messages) { message in
                            messageRow(message)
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
        HStack {
            Text(message.text)
                .padding(10)
                .background(Color(nsColor: .controlBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            Spacer(minLength: 24)
        }
    }

    private var inputBar: some View {
        HStack(spacing: 8) {
            TextField("Ask Keeper", text: $model.draft)
                .textFieldStyle(.plain)
                .onSubmit {
                    model.submitDraft()
                }
            Button("Ask") {
                model.submitDraft()
            }
            .disabled(model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(12)
    }
}
