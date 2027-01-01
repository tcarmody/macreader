#if os(iOS)
import SwiftUI
import DPUI

/// Ask: questions about one article or Library item, answered by the
/// backend's chat. The conversation is the same one the Mac app shows.
struct MobileAskView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    let articleID: Int
    let title: String

    @State private var messages: [ChatMessage] = []
    @State private var question = ""
    /// The question being answered, shown until the history reloads with it.
    @State private var pendingQuestion: String?
    @State private var isLoading = true
    @State private var failure: String?
    @State private var confirmClear = false
    @FocusState private var fieldFocused: Bool

    private static let bottomID = "ask-bottom"

    private var trimmedQuestion: String {
        question.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: Spacing.medium) {
                        Text(title)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)

                        if isLoading {
                            ProgressView()
                                .frame(maxWidth: .infinity)
                                .padding(.top, Spacing.large)
                        } else if messages.isEmpty && pendingQuestion == nil {
                            ContentUnavailableView("No Questions Yet",
                                                   systemImage: FeatureSymbol.ask,
                                                   description: Text("Ask about this article, or ask for a different summary."))
                        }

                        ForEach(messages) { message in
                            bubble(message.content, fromUser: message.isUser, time: message.timeDisplay)
                        }
                        if let pendingQuestion {
                            bubble(pendingQuestion, fromUser: true, time: nil)
                            HStack(spacing: Spacing.small) {
                                ProgressView()
                                Text("Thinking…")
                                    .foregroundStyle(.secondary)
                            }
                            .font(.callout)
                        }
                        if let failure {
                            Label(failure, systemImage: "exclamationmark.triangle")
                                .font(.callout)
                                .foregroundStyle(StatusTone.negative.accent)
                        }
                        Color.clear
                            .frame(height: 1)
                            .id(Self.bottomID)
                    }
                    .padding(Spacing.large)
                }
                .onChange(of: messages.count) { _, _ in
                    withAnimation { proxy.scrollTo(Self.bottomID, anchor: .bottom) }
                }
                .onChange(of: pendingQuestion) { _, _ in
                    withAnimation { proxy.scrollTo(Self.bottomID, anchor: .bottom) }
                }
            }
            .safeAreaInset(edge: .bottom) { inputBar }
            .navigationTitle("Ask")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Clear", role: .destructive) { confirmClear = true }
                        .disabled(messages.isEmpty || pendingQuestion != nil)
                }
            }
            .confirmationDialog("Clear This Conversation?",
                                isPresented: $confirmClear,
                                titleVisibility: .visible) {
                Button("Clear Conversation", role: .destructive) { clear() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This deletes every message here, on the Mac too. It can't be undone.")
            }
            .task { await load() }
        }
    }

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: Spacing.small) {
            TextField("Ask about this article", text: $question, axis: .vertical)
                .lineLimit(1...5)
                .textFieldStyle(.roundedBorder)
                .focused($fieldFocused)
            Button {
                send()
            } label: {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.title2)
            }
            .accessibilityLabel("Send")
            .disabled(trimmedQuestion.isEmpty || pendingQuestion != nil)
        }
        .padding(Spacing.medium)
        .background(.bar)
    }

    private func bubble(_ text: String, fromUser: Bool, time: String?) -> some View {
        VStack(alignment: fromUser ? .trailing : .leading, spacing: Spacing.xsmall) {
            Text(text)
                .textSelection(.enabled)
                .padding(Spacing.medium)
                .background(fromUser ? Color.accentColor.opacity(0.15) : Color(.secondarySystemBackground),
                            in: RoundedRectangle(cornerRadius: 12))
            if let time {
                Text(fromUser ? time : "Generated · \(time)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: fromUser ? .trailing : .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(fromUser ? "You asked: \(text)" : "Answer: \(text)")
    }

    private func load() async {
        defer { isLoading = false }
        do {
            messages = try await appState.apiClient.getChatHistory(articleId: articleID).messages
        } catch {
            if !error.isCancellation {
                failure = "Couldn't load the conversation. \(error.localizedDescription)"
            }
        }
    }

    private func send() {
        let text = trimmedQuestion
        guard !text.isEmpty, pendingQuestion == nil else { return }
        question = ""
        failure = nil
        pendingQuestion = text
        Task { @MainActor in
            defer { pendingQuestion = nil }
            do {
                _ = try await appState.apiClient.sendChatMessage(articleId: articleID, message: text)
                // The history carries both sides with the server's ids.
                messages = try await appState.apiClient.getChatHistory(articleId: articleID).messages
            } catch {
                // Give the question back so it isn't lost.
                question = text
                failure = "That didn't go through. \(error.localizedDescription)"
            }
        }
    }

    private func clear() {
        Task { @MainActor in
            do {
                _ = try await appState.apiClient.clearChatHistory(articleId: articleID)
                messages = []
            } catch {
                failure = "Couldn't clear the conversation. \(error.localizedDescription)"
            }
        }
    }
}
#endif
