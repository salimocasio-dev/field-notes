import Capacitor
import Foundation

private let keyPrefix = "coqui."
private let bookFolderName = "coqui_books"
private let journalFileName = "coqui_restore_journal.json"
private let maxBookFileName = 205

private struct BadArgument: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// Preferences, book files and the restore journal, where the Flutter app kept them.
/// Capacitor runs plugin methods one at a time, in call order.
@objc(CoquiStoragePlugin)
public class CoquiStoragePlugin: CAPPlugin, CAPBridgedPlugin {
    public let identifier = "CoquiStoragePlugin"
    public let jsName = "CoquiStorage"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "prefsGetAll", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "prefsSet", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "prefsRemove", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "booksWrite", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "booksRead", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "booksDelete", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "booksList", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "journalRead", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "journalWrite", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "journalClear", returnType: CAPPluginReturnPromise)
    ]

    // shared_preferences_foundation (the async API): the app's standard defaults, keys as given.
    @objc func prefsGetAll(_ call: CAPPluginCall) {
        run(call) {
            guard let domain = Bundle.main.bundleIdentifier else {
                throw BadArgument(message: "The app has no bundle identifier")
            }
            var entries: [String: String] = [:]
            for (key, value) in UserDefaults.standard.persistentDomain(forName: domain) ?? [:] {
                if key.hasPrefix(keyPrefix), let text = value as? String {
                    entries[key] = text
                }
            }
            return ["entries": entries]
        }
    }

    @objc func prefsSet(_ call: CAPPluginCall) {
        run(call) {
            let key = try preferenceKey(call)
            UserDefaults.standard.set(try string(call, "value"), forKey: key)
            return nil
        }
    }

    @objc func prefsRemove(_ call: CAPPluginCall) {
        run(call) {
            UserDefaults.standard.removeObject(forKey: try preferenceKey(call))
            return nil
        }
    }

    @objc func booksWrite(_ call: CAPPluginCall) {
        run(call) {
            let file = try bookFile(call)
            try writeAtomically(Data(try string(call, "content").utf8), to: file)
            return nil
        }
    }

    @objc func booksRead(_ call: CAPPluginCall) {
        run(call) {
            let content = try readUtf8(try bookFile(call))
            return ["content": content.map { $0 as Any } ?? NSNull()]
        }
    }

    @objc func booksDelete(_ call: CAPPluginCall) {
        run(call) {
            try deleteIfPresent(try bookFile(call))
            return nil
        }
    }

    @objc func booksList(_ call: CAPPluginCall) {
        run(call) {
            let folder = try bookFolder()
            guard FileManager.default.fileExists(atPath: folder.path) else {
                return ["fileNames": [String]()]
            }
            let files = try FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: [.isRegularFileKey])
            let names = try files
                .filter { try $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true }
                .map { $0.lastPathComponent }
            return ["fileNames": names]
        }
    }

    @objc func journalRead(_ call: CAPPluginCall) {
        run(call) {
            let text = try readUtf8(try journalFile())
            return ["text": text.map { $0 as Any } ?? NSNull()]
        }
    }

    @objc func journalWrite(_ call: CAPPluginCall) {
        run(call) {
            try writeAtomically(Data(try string(call, "text").utf8), to: try journalFile())
            return nil
        }
    }

    @objc func journalClear(_ call: CAPPluginCall) {
        run(call) {
            try deleteIfPresent(try journalFile())
            return nil
        }
    }

    private func run(_ call: CAPPluginCall, _ action: () throws -> PluginCallResultData?) {
        do {
            if let result = try action() {
                call.resolve(result)
            } else {
                call.resolve()
            }
        } catch let error as BadArgument {
            call.reject(error.message, "BAD_ARGUMENT")
        } catch {
            call.reject(error.localizedDescription, isStorageFull(error) ? "STORAGE_FULL" : "IO", error)
        }
    }

    private func string(_ call: CAPPluginCall, _ name: String) throws -> String {
        guard let value = call.getString(name) else {
            throw BadArgument(message: "\(name) must be a string")
        }
        return value
    }

    private func preferenceKey(_ call: CAPPluginCall) throws -> String {
        let key = try string(call, "key")
        guard key.hasPrefix(keyPrefix) else { throw BadArgument(message: "Not a \(keyPrefix) key") }
        return key
    }

    // path_provider's application support folder on iOS: Library/Application Support.
    private func supportFolder() throws -> URL {
        try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    }

    private func bookFolder() throws -> URL {
        try supportFolder().appendingPathComponent(bookFolderName, isDirectory: true)
    }

    private func journalFile() throws -> URL {
        try supportFolder().appendingPathComponent(journalFileName)
    }

    private func bookFile(_ call: CAPPluginCall) throws -> URL {
        let name = try string(call, "fileName")
        let suffix = ".book"
        let stem = name.utf8.dropLast(suffix.utf8.count)
        let isHex = { (byte: UInt8) in (48...57).contains(byte) || (97...102).contains(byte) }
        guard name.utf8.count <= maxBookFileName, name.hasSuffix(suffix), !stem.isEmpty,
            stem.allSatisfy(isHex)
        else { throw BadArgument(message: "Not a book file name") }
        return try bookFolder().appendingPathComponent(name)
    }
}
