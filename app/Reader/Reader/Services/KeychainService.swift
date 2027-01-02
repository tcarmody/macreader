import Foundation
import Security

/// Service for securely storing and retrieving API keys from macOS Keychain
final class KeychainService: Sendable {
    static let shared = KeychainService()

    private let serviceName = "com.datapointsai.apikeys"

    private init() {}

    // MARK: - Keychain Keys

    enum KeychainKey: String, CaseIterable, Sendable {
        case anthropicAPIKey = "anthropic_api_key"
        case openaiAPIKey = "openai_api_key"
        case googleAPIKey = "google_api_key"

        var displayName: String {
            switch self {
            case .anthropicAPIKey: return "Anthropic API Key"
            case .openaiAPIKey: return "OpenAI API Key"
            case .googleAPIKey: return "Google API Key"
            }
        }

        /// Maps to the environment variable name expected by the backend
        var environmentVariable: String {
            switch self {
            case .anthropicAPIKey: return "ANTHROPIC_API_KEY"
            case .openaiAPIKey: return "OPENAI_API_KEY"
            case .googleAPIKey: return "GOOGLE_API_KEY"
            }
        }

        /// Maps to the LLMProvider enum
        var provider: LLMProvider {
            switch self {
            case .anthropicAPIKey: return .anthropic
            case .openaiAPIKey: return .openai
            case .googleAPIKey: return .google
            }
        }

        /// Creates KeychainKey from LLMProvider
        static func from(provider: LLMProvider) -> KeychainKey {
            switch provider {
            case .anthropic: return .anthropicAPIKey
            case .openai: return .openaiAPIKey
            case .google: return .googleAPIKey
            }
        }
    }

    // MARK: - Public API

    /// Save an API key to the Keychain
    func save(key: String, for keychainKey: KeychainKey) throws {
        let data = Data(key.utf8)

        // First try to delete any existing key
        try? delete(keychainKey)

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: keychainKey.rawValue,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlocked
        ]

        let status = SecItemAdd(query as CFDictionary, nil)

        guard status == errSecSuccess else {
            throw KeychainError.saveFailed(status)
        }
    }

    /// Retrieve an API key from the Keychain
    func retrieve(_ keychainKey: KeychainKey) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: keychainKey.rawValue,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        guard status == errSecSuccess,
              let data = result as? Data,
              let key = String(data: data, encoding: .utf8) else {
            return nil
        }

        return key
    }

    /// Delete an API key from the Keychain
    func delete(_ keychainKey: KeychainKey) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: keychainKey.rawValue
        ]

        let status = SecItemDelete(query as CFDictionary)

        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.deleteFailed(status)
        }
    }

    /// Check if an API key exists in the Keychain
    func hasKey(_ keychainKey: KeychainKey) -> Bool {
        return retrieve(keychainKey) != nil
    }

    /// Get all configured API keys as environment variables for the backend
    func getEnvironmentVariables() -> [String: String] {
        var env: [String: String] = [:]

        for key in KeychainKey.allCases {
            if let value = retrieve(key), !value.isEmpty {
                env[key.environmentVariable] = value
            }
        }

        if let exaKey = exaAPIKey(), !exaKey.isEmpty {
            env["EXA_API_KEY"] = exaKey
        }

        return env
    }

    /// Check if any API key is configured
    func hasAnyAPIKey() -> Bool {
        return KeychainKey.allCases.contains { hasKey($0) }
    }

    /// Get the list of configured providers
    func configuredProviders() -> [LLMProvider] {
        return KeychainKey.allCases.compactMap { key in
            hasKey(key) ? key.provider : nil
        }
    }

    /// Save API key for a specific provider
    func save(key: String, for provider: LLMProvider) throws {
        try save(key: key, for: KeychainKey.from(provider: provider))
    }

    /// Retrieve API key for a specific provider
    func retrieve(for provider: LLMProvider) -> String? {
        return retrieve(KeychainKey.from(provider: provider))
    }

    /// Delete API key for a specific provider
    func delete(provider: LLMProvider) throws {
        try delete(KeychainKey.from(provider: provider))
    }

    /// Check if a provider has an API key configured
    func hasKey(for provider: LLMProvider) -> Bool {
        return hasKey(KeychainKey.from(provider: provider))
    }
}

// MARK: - Backend API Key

/// The shared backend (`AUTH_API_KEY`) credential, stored separately from the
/// per-provider LLM keys above so it doesn't have to fit the LLMProvider model.
extension KeychainService {
    private var backendKeyAccount: String { "backend_api_key" }

    func saveBackendAPIKey(_ key: String) throws {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: backendKeyAccount,
        ]
        SecItemDelete(base as CFDictionary)
        var add = base
        add[kSecValueData as String] = Data(trimmed.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
        let status = SecItemAdd(add as CFDictionary, nil)
        guard status == errSecSuccess else { throw KeychainError.saveFailed(status) }
    }

    func backendAPIKey() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: backendKeyAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func deleteBackendAPIKey() throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: backendKeyAccount,
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.deleteFailed(status)
        }
    }

    var hasBackendAPIKey: Bool { backendAPIKey() != nil }
}

// MARK: - Reader Session Token

/// The session token a reader gets from Google or GitHub sign-in. Kept beside
/// the backend key, so the share extension can read either one.
extension KeychainService {
    private var sessionTokenAccount: String { "reader_session_token" }

    func saveSessionToken(_ token: String) throws {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: sessionTokenAccount,
        ]
        SecItemDelete(base as CFDictionary)
        var add = base
        add[kSecValueData as String] = Data(token.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        let status = SecItemAdd(add as CFDictionary, nil)
        guard status == errSecSuccess else { throw KeychainError.saveFailed(status) }
    }

    func sessionToken() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: sessionTokenAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func deleteSessionToken() throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: sessionTokenAccount,
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.deleteFailed(status)
        }
    }

    /// Signed in either way: the curator's key or a reader's session.
    var hasBackendCredential: Bool { BackendCredential.stored(in: self) != nil }
}

// MARK: - Exa API Key

/// The Exa neural search (`EXA_API_KEY`) credential for Related Links. Not an
/// LLM provider, so it stays out of KeychainKey and doesn't count towards
/// hasAnyAPIKey().
extension KeychainService {
    private var exaKeyAccount: String { "exa_api_key" }

    func saveExaAPIKey(_ key: String) throws {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: exaKeyAccount,
        ]
        SecItemDelete(base as CFDictionary)
        var add = base
        add[kSecValueData as String] = Data(trimmed.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
        let status = SecItemAdd(add as CFDictionary, nil)
        guard status == errSecSuccess else { throw KeychainError.saveFailed(status) }
    }

    func exaAPIKey() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: exaKeyAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func deleteExaAPIKey() throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: exaKeyAccount,
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.deleteFailed(status)
        }
    }

    var hasExaAPIKey: Bool { exaAPIKey() != nil }
}

// MARK: - Errors

enum KeychainError: Error, LocalizedError {
    case saveFailed(OSStatus)
    case deleteFailed(OSStatus)

    var errorDescription: String? {
        switch self {
        case .saveFailed(let status):
            return "Failed to save to Keychain (error \(status))"
        case .deleteFailed(let status):
            return "Failed to delete from Keychain (error \(status))"
        }
    }
}
