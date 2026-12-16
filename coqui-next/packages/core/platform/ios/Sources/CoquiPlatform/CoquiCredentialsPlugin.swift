import Capacitor
import Foundation
import Security

/// Generic passwords in the Keychain, on this device only and never synchronised.
@objc(CoquiCredentialsPlugin)
public class CoquiCredentialsPlugin: CAPPlugin, CAPBridgedPlugin {
    public let identifier = "CoquiCredentialsPlugin"
    public let jsName = "CoquiCredentials"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "get", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "set", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "delete", returnType: CAPPluginReturnPromise)
    ]

    @objc func get(_ call: CAPPluginCall) {
        guard var query = query(call) else { return }
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var found: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &found)
        if status == errSecItemNotFound {
            call.resolve(["value": NSNull()])
        } else if status == errSecSuccess, let data = found as? Data,
            let value = String(data: data, encoding: .utf8) {
            call.resolve(["value": value])
        } else {
            fail(call, status)
        }
    }

    @objc func set(_ call: CAPPluginCall) {
        guard let query = query(call) else { return }
        guard let value = call.getString("value") else {
            call.reject("value must be a string", "BAD_ARGUMENT")
            return
        }
        let attributes: [String: Any] = [
            kSecValueData as String: Data(value.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        var status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query.merging(attributes) { _, new in new } as CFDictionary, nil)
        }
        if status == errSecSuccess {
            call.resolve()
        } else {
            fail(call, status)
        }
    }

    @objc func delete(_ call: CAPPluginCall) {
        guard let query = query(call) else { return }
        let status = SecItemDelete(query as CFDictionary)
        if status == errSecSuccess || status == errSecItemNotFound {
            call.resolve()
        } else {
            fail(call, status)
        }
    }

    private func query(_ call: CAPPluginCall) -> [String: Any]? {
        let allowed = Set("abcdefghijklmnopqrstuvwxyz0123456789_.-".unicodeScalars)
        guard let name = call.getString("name"), (1...64).contains(name.unicodeScalars.count),
            name.unicodeScalars.allSatisfy(allowed.contains),
            let bundle = Bundle.main.bundleIdentifier
        else {
            call.reject("Not a credential name", "BAD_ARGUMENT")
            return nil
        }
        return [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "\(bundle).credentials",
            kSecAttrAccount as String: name,
            kSecAttrSynchronizable as String: false
        ]
    }

    private func fail(_ call: CAPPluginCall, _ status: OSStatus) {
        call.reject("Keychain error \(status)", "KEYCHAIN")
    }
}
