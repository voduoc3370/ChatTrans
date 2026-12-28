import Foundation
#if canImport(Security)
import Security
#endif

/// Persists Gemini API credentials and model configuration across Host App and Keyboard Extension.
///
/// Sideloading resilience (Free Apple ID via Sideloadly / AltStore / SideStore):
/// - Paid Apple Developer accounts provision `group.com.chattrans.shared`, syncing automatically
///   (including an explicit cleared-key tombstone so deleted keys never resurrect from local Keychain).
/// - Free Personal Teams strip or reject App Groups and cross-target Keychain access groups.
///   `SettingsStore` detects whether the App Group container is actually mounted at runtime (avoiding
///   unmounted `UserDefaults(suiteName:)` `cfprefsd` warnings) and stores keys in each target's private
///   hardware-backed Keychain (`AfterFirstUnlockThisDeviceOnly`) with 1-tap Clipboard import (`🔑`).
final class SettingsStore {
    static let appGroupID = "group.com.chattrans.shared"
    static let defaultModelName = "gemini-3.5-flash-lite"
    static let highQualityModelName = "gemini-3.8-flash"
    static let configClipboardPrefix = "CHATTRANS_CFG:"
    static let defaultKeychainService = "com.chattrans.local.keystore"

    private static let apiKeyStorageKey = "gemini_api_key"
    private static let apiKeyClearedKey = "gemini_api_key_cleared"
    private static let modelNameStorageKey = "gemini_model_name"
    private static let keychainAccount = "gemini_api_key"

    enum ClipboardImportResult: Equatable {
        case importedConfig(modelName: String)
        case importedRawKey
        case clearedKey
        case invalidOrEmpty
    }

    private struct ClipboardConfigPayload: Codable {
        let apiKey: String
        let modelName: String?
        let clearKey: Bool?
    }

    let isAppGroupAvailable: Bool
    private let sharedDefaults: UserDefaults?
    private let localDefaults: UserDefaults
    private let useKeychain: Bool
    private let keychainService: String

    init(
        sharedDefaults: UserDefaults? = nil,
        localDefaults: UserDefaults = .standard,
        useKeychain: Bool = true,
        appGroupAvailable: Bool? = nil,
        keychainService: String = SettingsStore.defaultKeychainService
    ) {
        let groupMounted = appGroupAvailable ?? Self.isSystemAppGroupContainerMounted
        self.isAppGroupAvailable = groupMounted
        self.sharedDefaults = groupMounted ? (sharedDefaults ?? UserDefaults(suiteName: Self.appGroupID)) : nil
        self.localDefaults = localDefaults
        self.useKeychain = useKeychain
        self.keychainService = keychainService

        if useKeychain {
            self.localDefaults.removeObject(forKey: Self.apiKeyStorageKey)
        }
    }

    var apiKey: String {
        get {
            if let sharedDefaults {
                if sharedDefaults.bool(forKey: Self.apiKeyClearedKey) {
                    if useKeychain {
                        deleteLocalKeychain()
                    }
                    localDefaults.removeObject(forKey: Self.apiKeyStorageKey)
                    return ""
                }
                if let shared = sharedDefaults.string(forKey: Self.apiKeyStorageKey)?
                    .trimmingCharacters(in: .whitespacesAndNewlines),
                   !shared.isEmpty {
                    if useKeychain {
                        _ = writeLocalKeychain(shared)
                    }
                    return shared
                }
            }
            if useKeychain,
               let keychainValue = readLocalKeychain()?
                .trimmingCharacters(in: .whitespacesAndNewlines),
               !keychainValue.isEmpty {
                return keychainValue
            }
            guard !useKeychain else { return "" }
            return localDefaults.string(forKey: Self.apiKeyStorageKey)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        }
        set {
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                sharedDefaults?.removeObject(forKey: Self.apiKeyStorageKey)
                sharedDefaults?.set(true, forKey: Self.apiKeyClearedKey)
                if useKeychain {
                    deleteLocalKeychain()
                }
                localDefaults.removeObject(forKey: Self.apiKeyStorageKey)
                return
            }

            sharedDefaults?.set(false, forKey: Self.apiKeyClearedKey)
            sharedDefaults?.set(trimmed, forKey: Self.apiKeyStorageKey)
            if useKeychain {
                _ = writeLocalKeychain(trimmed)
                localDefaults.removeObject(forKey: Self.apiKeyStorageKey)
            } else {
                localDefaults.set(trimmed, forKey: Self.apiKeyStorageKey)
            }
        }
    }

    var modelName: String {
        get {
            if let shared = sharedDefaults?.string(forKey: Self.modelNameStorageKey)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
               !shared.isEmpty,
               Self.isValidModelIdentifier(shared) {
                return shared
            }
            if let local = localDefaults.string(forKey: Self.modelNameStorageKey)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
               !local.isEmpty,
               Self.isValidModelIdentifier(local) {
                return local
            }
            return Self.defaultModelName
        }
        set {
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            let resolved = (trimmed.isEmpty || !Self.isValidModelIdentifier(trimmed))
                ? Self.defaultModelName
                : trimmed
            sharedDefaults?.set(resolved, forKey: Self.modelNameStorageKey)
            localDefaults.set(resolved, forKey: Self.modelNameStorageKey)
        }
    }

    /// Allowlists safe Gemini model identifier characters (`[A-Za-z0-9._-]`, leading alphanumeric) to prevent URL path injection.
    static func isValidModelIdentifier(_ model: String) -> Bool {
        let trimmed = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed.count <= 128,
              !trimmed.contains(".."),
              let first = trimmed.unicodeScalars.first,
              first.isASCII && CharacterSet.alphanumerics.contains(first) else {
            return false
        }
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._-")
        return trimmed.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    /// Validates a raw Gemini API key string (starts with `AIza`, no whitespace, safe token characters).
    static func isLikelyGeminiAPIKey(_ candidate: String) -> Bool {
        let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("AIza"),
              trimmed.count >= 20,
              trimmed.count <= 128 else {
            return false
        }
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-")
        return trimmed.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    /// Validates printable ASCII HTTP header-safe API key tokens (`0x21...0x7E`, length `16...256`).
    static func isValidCredentialToken(_ candidate: String) -> Bool {
        let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (16...256).contains(trimmed.count) else { return false }
        return trimmed.unicodeScalars.allSatisfy { $0.value >= 0x21 && $0.value <= 0x7E }
    }

    /// Detects whether clipboard text holds a `CHATTRANS_CFG:` packet or `AIza...` API key so it is never leaked into chat or LLM context.
    static func looksLikeCredentialPayload(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix(configClipboardPrefix) || isLikelyGeminiAPIKey(trimmed) {
            return true
        }
        return trimmed.range(of: #"AIza[0-9A-Za-z_-]{16,}"#, options: .regularExpression) != nil
    }

    /// Exports a compact 1-line configuration packet for transferring settings to the Keyboard Extension on Free Apple IDs.
    func exportClipboardPayload() -> String? {
        let currentKey = apiKey
        guard Self.isValidCredentialToken(currentKey) else { return nil }
        let payload = ClipboardConfigPayload(apiKey: currentKey, modelName: modelName, clearKey: nil)
        guard let data = try? JSONEncoder().encode(payload),
              let json = String(data: data, encoding: .utf8) else {
            return nil
        }
        return Self.configClipboardPrefix + json
    }

    /// Exports an explicit key-clearing packet so Free Apple ID users can wipe the Keyboard Extension's local Keychain via `🔑`.
    func exportClearKeyClipboardPayload() -> String? {
        let payload = ClipboardConfigPayload(apiKey: "", modelName: modelName, clearKey: true)
        guard let data = try? JSONEncoder().encode(payload),
              let json = String(data: data, encoding: .utf8) else {
            return nil
        }
        return Self.configClipboardPrefix + json
    }

    /// Imports a `CHATTRANS_CFG:` packet from Host App (including clear-key packets) or a raw `AIza...` key from Google AI Studio.
    /// Rejects ordinary chat text so accidental taps never overwrite saved credentials.
    @discardableResult
    func importFromClipboardString(_ raw: String?) -> ClipboardImportResult {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return .invalidOrEmpty
        }

        if trimmed.hasPrefix(Self.configClipboardPrefix) {
            let jsonPart = String(trimmed.dropFirst(Self.configClipboardPrefix.count))
            guard let data = jsonPart.data(using: .utf8),
                  let payload = try? JSONDecoder().decode(ClipboardConfigPayload.self, from: data) else {
                return .invalidOrEmpty
            }

            if payload.clearKey == true,
               payload.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                self.apiKey = ""
                if let model = payload.modelName?.trimmingCharacters(in: .whitespacesAndNewlines),
                   Self.isValidModelIdentifier(model) {
                    self.modelName = model
                }
                return .clearedKey
            }

            let cleanedKey = payload.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
            guard Self.isValidCredentialToken(cleanedKey) else {
                return .invalidOrEmpty
            }
            self.apiKey = cleanedKey
            if let model = payload.modelName?.trimmingCharacters(in: .whitespacesAndNewlines),
               Self.isValidModelIdentifier(model) {
                self.modelName = model
            }
            return .importedConfig(modelName: self.modelName)
        }

        if Self.isLikelyGeminiAPIKey(trimmed) {
            self.apiKey = trimmed
            return .importedRawKey
        }

        return .invalidOrEmpty
    }

    private static var isSystemAppGroupContainerMounted: Bool {
        #if os(iOS) || os(macOS)
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) != nil
        #else
        return false
        #endif
    }

    // MARK: - Private Single-Target Keychain Helpers (Works on Free Personal Team without entitlements)

    #if canImport(Security)
    private func readLocalKeychain() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: Self.keychainAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess,
              let data = item as? Data,
              let value = String(data: data, encoding: .utf8) else {
            return nil
        }
        return value
    }

    @discardableResult
    private func writeLocalKeychain(_ value: String) -> Bool {
        guard let data = value.data(using: .utf8) else { return false }
        deleteLocalKeychain()
        let attributes: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: Self.keychainAccount,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        return SecItemAdd(attributes as CFDictionary, nil) == errSecSuccess
    }

    private func deleteLocalKeychain() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: Self.keychainAccount
        ]
        _ = SecItemDelete(query as CFDictionary)
    }
    #else
    private func readLocalKeychain() -> String? { nil }
    @discardableResult
    private func writeLocalKeychain(_ value: String) -> Bool { false }
    private func deleteLocalKeychain() {}
    #endif
}
