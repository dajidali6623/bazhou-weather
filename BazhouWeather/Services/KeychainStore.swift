import Foundation
import Security

/// 用户自填 API Key 的存储：放 Keychain，不进代码、不进 UserDefaults 明文。
/// 代码里绝不内置任何 Key，用户在设置页填自己的。
enum KeychainStore {
    private static let service = "com.example.bazhouweather.apikeys"

    enum Account: String {
        case qweather = "qweather-api-key"
        case caiyun = "caiyun-api-key"
        case tencent = "tencent-api-key"
        case amap = "amap-api-key"
    }

    static func read(_ account: Account) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account.rawValue,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let value = String(data: data, encoding: .utf8),
              !value.isEmpty else { return nil }
        return value
    }

    static func save(_ value: String, for account: Account) {
        delete(account)
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        // 彩云 Token 同步 App Group 共享区，小组件靠它调彩云（纯彩云定版）。
        if account == .caiyun {
            SharedPlaceStore.saveCaiyunToken(trimmed.isEmpty ? nil : trimmed)
        }
        if account == .tencent {
            SharedPlaceStore.saveTencentKey(trimmed.isEmpty ? nil : trimmed)
        }
        if account == .amap {
            SharedPlaceStore.saveAmapKey(trimmed.isEmpty ? nil : trimmed)
        }
        guard !trimmed.isEmpty else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account.rawValue,
            kSecValueData as String: Data(trimmed.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]
        SecItemAdd(query as CFDictionary, nil)
    }

    static func delete(_ account: Account) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account.rawValue
        ]
        SecItemDelete(query as CFDictionary)
    }
}
