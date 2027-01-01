#if os(iOS)
import SwiftUI
import UIKit
import DPUI

/// First launch: asks for the backend's API key, checks it against the
/// backend, and keeps it in the Keychain.
struct MobileSignInView: View {
    @EnvironmentObject private var appState: AppState
    let onSignedIn: () -> Void

    @State private var apiKey = ""
    @State private var isChecking = false
    @State private var failure: String?

    private var trimmedKey: String {
        apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("API key", text: $apiKey)
                        .textContentType(.password)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.go)
                        .onSubmit(signIn)
                } header: {
                    Text("Backend")
                } footer: {
                    Text("The same key the Mac app uses. It is kept in this device's Keychain.")
                }

                if let failure {
                    Section {
                        Label(failure, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(StatusTone.negative.accent)
                    }
                }

                Section {
                    Button(action: signIn) {
                        HStack(spacing: Spacing.small) {
                            if isChecking {
                                ProgressView()
                            }
                            Text(isChecking ? "Checking…" : "Sign In")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(trimmedKey.isEmpty || isChecking)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
            }
            // A readable column on iPad, where the form would otherwise run
            // the full width of the screen.
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Reader")
        }
    }

    private func signIn() {
        let key = trimmedKey
        guard !key.isEmpty, !isChecking else { return }
        isChecking = true
        failure = nil
        Task {
            defer { isChecking = false }
            do {
                try appState.updateBackendAPIKey(key)
                // /status is public, so ask for something the key guards.
                _ = try await appState.apiClient.getFeeds()
                onSignedIn()
            } catch {
                try? KeychainService.shared.deleteBackendAPIKey()
                appState.apiClient = APIClient()
                failure = "That key didn't work. \(error.localizedDescription)"
            }
        }
    }
}
#endif
