import Capacitor
import Foundation

/// The SSRF-guarded page download.
@objc(CoquiWebPagePlugin)
public class CoquiWebPagePlugin: CAPPlugin, CAPBridgedPlugin {
    public let identifier = "CoquiWebPagePlugin"
    public let jsName = "CoquiWebPage"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "fetch", returnType: CAPPluginReturnPromise)
    ]

    @objc func fetch(_ call: CAPPluginCall) {
        guard let url = call.getString("url") else {
            call.reject("url must be a string", "BAD_URL")
            return
        }
        let limits = DownloadLimits(
            maxBytes: call.getDouble("maxBytes") ?? .infinity,
            timeoutMs: call.getDouble("timeoutMs") ?? .infinity,
            maxRedirects: call.getDouble("maxRedirects") ?? .infinity)
        let userAgent = call.getString("userAgent") ?? "Coqui/1.0"
        GuardedDownload(limits: limits, userAgent: userAgent).start(url) { result in
            switch result {
            case .success(let page):
                call.resolve([
                    "url": page.url,
                    "status": page.status,
                    "contentType": page.contentType.map { $0 as Any } ?? NSNull(),
                    "bodyBase64": page.body.base64EncodedString()
                ])
            case .failure(let failure):
                let data: PluginCallResultData? = failure.status.map { ["status": $0] }
                call.reject(failure.message, failure.code, nil, data)
            }
        }
    }
}
