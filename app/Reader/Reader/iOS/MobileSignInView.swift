#if os(iOS)
import SwiftUI
import UIKit
import DPUI

/// First launch. A reader signs in with Google or GitHub; the curator enters
/// the backend's API key. Either is checked against the backend and kept in
/// the Keychain.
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
                    ForEach(SignInProvider.allCases) { provider in
                        Button {
                            signIn(with: provider)
                        } label: {
                            Text("Sign In with \(provider.displayName)")
                                .frame(maxWidth: .infinity)
                        }
                        .disabled(isChecking)
                    }
                } footer: {
                    Text("For readers. Your reading history and saved stories follow your account.")
                }

                Section {
                    SecureField("API key", text: $apiKey)
                        .textContentType(.password)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.go)
                        .onSubmit(signIn)
                } header: {
                    Text("Curator")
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
                            Text(isChecking ? "Checking…" : "Sign In with Key")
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

    private func signIn(with provider: SignInProvider) {
        guard !isChecking else { return }
        isChecking = true
        failure = nil
        Task {
            defer { isChecking = false }
            do {
                try await appState.signIn(with: provider)
                onSignedIn()
            } catch SignInError.cancelled {
                // They closed the sheet; nothing to report.
            } catch {
                failure = error.localizedDescription
            }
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
