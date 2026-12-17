import Capacitor
import Foundation

// In Library/Caches; holds only backups on their way into Documents. Nothing in Documents is
// ever listed or deleted: every file there may be the learner's own.
private let stagingFolderName = "coqui_backup_staging"

private let stateLock = NSLock()
private var purgedAtStart = false
private var stagingSequence = 0
private var activeStagingNames: Set<String> = []

/// Writes the backup file into the app's Documents folder, shown in the Files app.
@objc(CoquiBackupFilePlugin)
public class CoquiBackupFilePlugin: CAPPlugin, CAPBridgedPlugin {
    public let identifier = "CoquiBackupFilePlugin"
    public let jsName = "CoquiBackupFile"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "save", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "saveText", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "purgeStaging", returnType: CAPPluginReturnPromise)
    ]

    // No save can be active before the first load in this process, so every staged file is
    // from an earlier interrupted run.
    override public func load() {
        let shouldPurge: Bool = {
            stateLock.lock()
            defer { stateLock.unlock() }
            if purgedAtStart { return false }
            purgedAtStart = true
            return true
        }()
        if shouldPurge {
            _ = try? purgeStagingFolder()
        }
    }

    @objc func purgeStaging(_ call: CAPPluginCall) {
        do {
            call.resolve(["remaining": try purgeStagingFolder()])
        } catch {
            call.reject(error.localizedDescription, isStorageFull(error) ? "STORAGE_FULL" : "IO", error)
        }
    }

    @objc func save(_ call: CAPPluginCall) {
        guard let fileName = call.getString("fileName"), let text = call.getString("text"),
            !fileName.isEmpty, !fileName.hasPrefix("."), !fileName.contains("/"),
            !fileName.contains("\\")
        else {
            call.reject("save needs a plain fileName and text", "BAD_ARGUMENT")
            return
        }
        writeToDocuments(call, fileName: fileName, text: text)
    }

    /// Saves UTF-8 text under the exact name; the MIME type is checked, not used, on iOS.
    @objc func saveText(_ call: CAPPluginCall) {
        guard let fileName = call.getString("fileName"), let mimeType = call.getString("mimeType"),
            let text = call.getString("text"), TextMime.isPlainFileName(fileName),
            TextMime.essence(mimeType) != nil
        else {
            call.reject("saveText needs a plain fileName, a UTF-8 text mimeType and text", "BAD_ARGUMENT")
            return
        }
        writeToDocuments(call, fileName: fileName, text: text)
    }

    private func writeToDocuments(_ call: CAPPluginCall, fileName: String, text: String) {
        do {
            let documents = try FileManager.default.url(
                for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            let target = documents.appendingPathComponent(fileName)
            let staged = try stagingFolder().appendingPathComponent(beginStaging())
            defer { endStaging(staged.lastPathComponent) }
            try writeAtomically(Data(text.utf8), to: staged)
            // Same volume, so the finished export appears all at once or not at all.
            guard rename(staged.path, target.path) == 0 else {
                let code = errno
                unlink(staged.path)
                throw PosixFailure(code: code)
            }
            call.resolve(["location": target.path])
        } catch {
            call.reject(error.localizedDescription, isStorageFull(error) ? "STORAGE_FULL" : "IO", error)
        }
    }

    private func stagingFolder() throws -> URL {
        let caches = try FileManager.default.url(
            for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        return caches.appendingPathComponent(stagingFolderName, isDirectory: true)
    }

    /// The name of a new staged file, in use until `endStaging`.
    private func beginStaging() -> String {
        stateLock.lock()
        defer { stateLock.unlock() }
        stagingSequence += 1
        let milliseconds = Int(Date().timeIntervalSince1970 * 1000)
        let name = "\(milliseconds)-\(stagingSequence).json.tmp"
        activeStagingNames.insert(name)
        return name
    }

    private func endStaging(_ name: String) {
        stateLock.lock()
        defer { stateLock.unlock() }
        activeStagingNames.remove(name)
    }

    /// Deletes the abandoned staged files and returns the names of those still there.
    private func purgeStagingFolder() throws -> [String] {
        let folder = try stagingFolder()
        guard FileManager.default.fileExists(atPath: folder.path) else { return [] }
        let files = try FileManager.default
            .contentsOfDirectory(
                at: folder, includingPropertiesForKeys: [.isRegularFileKey], options: [])
            .filter { try $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true }
        var remaining: [String] = []
        for file in files {
            let name = file.lastPathComponent
            // The running save's file, or the temporary file it is being written to.
            let inUse: Bool = {
                stateLock.lock()
                defer { stateLock.unlock() }
                return activeStagingNames.contains { name == $0 || name.hasPrefix("\($0).") }
            }()
            if inUse {
                remaining.append(name)
                continue
            }
            do {
                try deleteIfPresent(file)
            } catch {
                if FileManager.default.fileExists(atPath: file.path) {
                    remaining.append(name)
                } else {
                    throw error
                }
            }
        }
        return remaining
    }
}
