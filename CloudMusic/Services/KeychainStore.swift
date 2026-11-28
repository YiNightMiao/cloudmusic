import Foundation
import Security

enum KeychainStore {
    private static func query(server: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.miao.cloudmusic.session",
         kSecAttrAccount as String: server]
    }

    static func load(server: String) -> String {
        var query = query(server: server)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }

    static func save(_ cookie: String, server: String) throws {
        let query = query(server: server)
        let data = Data(cookie.utf8)
        var status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var entry = query
            entry[kSecValueData as String] = data
            entry[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            status = SecItemAdd(entry as CFDictionary, nil)
        }
        guard status == errSecSuccess else {
            throw MusicError.message("无法安全保存登录状态（\(status)），请重新尝试登录。")
        }
    }

    static func clear(server: String) {
        SecItemDelete(query(server: server) as CFDictionary)
    }
}
