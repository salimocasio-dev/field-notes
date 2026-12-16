import Capacitor
import Foundation

// What `writeAtomically(..., hiddenTemporary: true)` leaves in Documents when the app is killed
// before `rename`: `.<fileName>.<milliseconds>-<sequence>.tmp`, for a plain `fileName`.
private let backupStagingPattern = "^\\.[^./\\\\][^/\\\\]*\\.[0-9]+-[0-9]+\\.tmp$"

private let stateLock = NSLock()
private var purgedAtStart = false
private var activeTemporaryNames: Set<String> = []

/// Writes the backup file into the app's Documents folder, shown in the Files app.
@objc(CoquiBackupFilePlugin)
public class CoquiBackupFilePlugin: CAPPlugin, CAPBridgedPlugin {
    public let identifier = "CoquiBackupFilePlugin"
    public let jsName = "CoquiBackupFile"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "save", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "purgeStaging", returnType: CAPPluginReturnPromise)
    ]

    // No save can be active before the first load in this process, so any hidden temporary
    // backup in Documents is from an earlier interrupted run.
    override public func load() {
        let shouldPurge: Bool = {
            stateLock.lock()
            defer { stateLock.unlock() }
            if purgedAtStart { return false }
            purgedAtStart = true
            return true
        }()
        if shouldPurge {
            _ = try? purgeDocumentsStaging()
        }
    }

    @objc func purgeStaging(_ call: CAPPluginCall) {
        do {
            call.resolve(["remaining": try purgeDocumentsStaging()])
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
        do {
            let documents = try FileManager.default.url(
                for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            let target = documents.appendingPathComponent(fileName)
            let temporary = makeTemporaryURL(for: target, hidden: true)
            let temporaryName = temporary.lastPathComponent
            stateLock.lock()
            activeTemporaryNames.insert(temporaryName)
            stateLock.unlock()
            defer {
                stateLock.lock()
                activeTemporaryNames.remove(temporaryName)
                stateLock.unlock()
            }
            try writeAtomically(
                Data(text.utf8), to: target, hiddenTemporary: true, temporary: temporary)
            call.resolve(["location": target.path])
        } catch {
            call.reject(error.localizedDescription, isStorageFull(error) ? "STORAGE_FULL" : "IO", error)
        }
    }

    private func purgeDocumentsStaging() throws -> [String] {
        let documents = try FileManager.default.url(
            for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
        guard FileManager.default.fileExists(atPath: documents.path) else { return [] }
        let files = try FileManager.default
            .contentsOfDirectory(
                at: documents, includingPropertiesForKeys: [.isRegularFileKey], options: [])
            .filter { try $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true }
        var remaining: [String] = []
        for file in files {
            let name = file.lastPathComponent
            guard name.range(of: backupStagingPattern, options: .regularExpression) != nil else {
                continue
            }
            let inUse: Bool = {
                stateLock.lock()
                defer { stateLock.unlock() }
                return activeTemporaryNames.contains(name)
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
