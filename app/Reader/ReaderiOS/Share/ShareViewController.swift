import SwiftUI
import UIKit
import Security
import UniformTypeIdentifiers

/// The share extension: "Reader" in another app's share sheet saves the
/// shared link to the Library, with a summary.
///
/// It is deliberately separate from ReaderKit: an extension has little
/// memory and a short life, and this needs only the backend key and one
/// request. The key is the one the app saved at sign-in; the extension's
/// entitlements let it read the app's Keychain group. IOSAPP.md has the
/// details.
final class ShareViewController: UIViewController {
    private let model = ShareModel()

    override func viewDidLoad() {
        super.viewDidLoad()
        let host = UIHostingController(rootView: ShareView(model: model) { [weak self] in
            self?.extensionContext?.completeRequest(returningItems: nil)
        })
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)

        let items = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
        Task { await model.save(from: items) }
    }
}

@MainActor
final class ShareModel: ObservableObject {
    enum Phase: Equatable {
        case working
        case saved(String)
        case failed(String)
    }

    @Published var phase: Phase = .working

    func save(from items: [NSExtensionItem]) async {
        guard let key = SharedBackendKey.read() else {
            phase = .failed("Open Reader and sign in first.")
            return
        }
        guard let url = await Self.firstWebURL(in: items) else {
            phase = .failed("There is no link here to save.")
            return
        }
        do {
            let title = try await LibraryUpload.add(url, apiKey: key)
            phase = .saved(title)
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    /// The first http or https link among the shared attachments.
    private static func firstWebURL(in items: [NSExtensionItem]) async -> URL? {
        for provider in items.flatMap({ $0.attachments ?? [] })
        where provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
            let item = try? await provider.loadItem(forTypeIdentifier: UTType.url.identifier)
            if let url = item as? URL, let scheme = url.scheme?.lowercased(),
               scheme == "http" || scheme == "https" {
                return url
            }
        }
        return nil
    }
}

struct ShareView: View {
    @ObservedObject var model: ShareModel
    let done: () -> Void

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                switch model.phase {
                case .working:
                    ProgressView()
                    Text("Saving to the Library…")
                        .foregroundStyle(.secondary)
                case .saved(let title):
                    Image(systemName: "checkmark.circle.fill")
                        .font(.largeTitle)
                        .foregroundStyle(.green)
                        .accessibilityHidden(true)
                    Text("Saved to the Library")
                        .font(.headline)
                    Text(title)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                case .failed(let message):
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.largeTitle)
                        .foregroundStyle(.orange)
                        .accessibilityHidden(true)
                    Text("Couldn't Save")
                        .font(.headline)
                    Text(message)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle("Reader")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: done)
                }
            }
        }
    }
}

/// Reads the backend key the app saved. The service and account match
/// `KeychainService` in ReaderKit.
enum SharedBackendKey {
    static func read() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.datapointsai.apikeys",
            kSecAttrAccount as String: "backend_api_key",
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data,
              let key = String(data: data, encoding: .utf8), !key.isEmpty else { return nil }
        return key
    }
}

/// Adds a link to the Library: the same request as the app's Add Link.
enum LibraryUpload {
    /// The hosted backend; matches `APIClient.defaultBaseURL` in ReaderKit.
    static let baseURL = URL(string: "https://macreader-production.up.railway.app")!

    struct Failure: LocalizedError {
        let errorDescription: String?
    }

    /// Returns the saved item's title.
    static func add(_ link: URL, apiKey: String) async throws -> String {
        var components = URLComponents(url: baseURL.appendingPathComponent("/standalone/url"),
                                       resolvingAgainstBaseURL: true)!
        components.queryItems = [URLQueryItem(name: "auto_summarize", value: "true")]
        var request = URLRequest(url: components.url!)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "X-API-Key")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["url": link.absoluteString])

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw Failure(errorDescription: "The backend didn't answer.")
        }
        guard (200...299).contains(http.statusCode) else {
            if http.statusCode == 401 || http.statusCode == 403 {
                throw Failure(errorDescription: "The backend refused the key. Sign in again in Reader.")
            }
            throw Failure(errorDescription: "The backend answered with error \(http.statusCode).")
        }
        let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        return (object?["title"] as? String) ?? link.host() ?? link.absoluteString
    }
}
