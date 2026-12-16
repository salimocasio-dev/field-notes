import Capacitor
import Foundation

/// Writes the backup file into the app's Documents folder, shown in the Files app.
@objc(CoquiBackupFilePlugin)
public class CoquiBackupFilePlugin: CAPPlugin, CAPBridgedPlugin {
    public let identifier = "CoquiBackupFilePlugin"
    public let jsName = "CoquiBackupFile"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "save", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "purgeStaging", returnType: CAPPluginReturnPromise)
    ]

    // Saving stages nothing here: the file is written straight to Documents.
    @objc func purgeStaging(_ call: CAPPluginCall) {
        call.resolve(["remaining": [String]()])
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
            try writeAtomically(Data(text.utf8), to: target, hiddenTemporary: true)
            call.resolve(["location": target.path])
        } catch {
            call.reject(error.localizedDescription, isStorageFull(error) ? "STORAGE_FULL" : "IO", error)
        }
    }
}
