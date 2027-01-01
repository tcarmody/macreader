#if os(iOS)
import SwiftUI
import DPUI

/// Feature a story, edit its note, or take it out of Featured. The iOS
/// counterpart of the Mac's Feature sheet, with the same wording and the
/// same 500-character note.
struct MobileFeatureSheet: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    let article: Article

    @State private var note = ""
    @State private var isSubmitting = false
    @State private var failure: String?

    private static let noteLimit = 500
    private var isOverLimit: Bool { note.count > Self.noteLimit }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(article.displayTitle)
                        .font(.headline)
                } footer: {
                    Text("Featured stories are visible to everyone with an account. Up to 32 at a time; older ones fall off automatically.")
                }

                Section {
                    TextField("Why is this worth featuring?", text: $note, axis: .vertical)
                        .lineLimit(4...10)
                } header: {
                    Text("Editorial note (optional)")
                } footer: {
                    Text("\(note.count)/\(Self.noteLimit)")
                        .monospacedDigit()
                        .foregroundStyle(isOverLimit ? StatusTone.negative.accent : Color.secondary)
                        .accessibilityLabel("\(note.count) of \(Self.noteLimit) characters")
                }

                if let failure {
                    Section {
                        Label(failure, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(StatusTone.negative.accent)
                    }
                }

                if article.isFeatured {
                    Section {
                        Button("Remove from Featured", role: .destructive) {
                            submit("Couldn't remove it from Featured.") {
                                try await appState.unfeatureArticle(articleId: article.id)
                            }
                        }
                        .disabled(isSubmitting)
                    }
                }
            }
            .navigationTitle(article.isFeatured ? "Edit Featured Note" : "Feature This Story")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(article.isFeatured ? "Save" : "Feature") {
                        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
                        submit("Couldn't feature it.") {
                            try await appState.featureArticle(articleId: article.id,
                                                              note: trimmed.isEmpty ? nil : trimmed)
                        }
                    }
                    .disabled(isSubmitting || isOverLimit)
                }
            }
            .onAppear { note = article.featuredNote ?? "" }
        }
    }

    private func submit(_ message: String, _ action: @escaping @MainActor () async throws -> Void) {
        isSubmitting = true
        failure = nil
        Task { @MainActor in
            defer { isSubmitting = false }
            do {
                try await action()
                dismiss()
            } catch {
                failure = "\(message) \(error.localizedDescription)"
            }
        }
    }
}

/// Opens the Feature sheet for a row or the open article.
struct MobileFeatureButton: View {
    @EnvironmentObject private var appState: AppState
    let article: Article

    var body: some View {
        Button {
            appState.beginFeatureFlow(for: article)
        } label: {
            Label(article.isFeatured ? "Edit Featured…" : "Feature…",
                  systemImage: article.isFeatured ? "star.fill" : "star")
        }
    }
}
#endif
