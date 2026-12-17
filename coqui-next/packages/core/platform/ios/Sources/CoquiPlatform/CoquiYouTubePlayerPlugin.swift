import Capacitor
import Foundation
import UIKit
import WebKit

/// A call that cannot be done now; the code is the one JavaScript sees.
private struct PlayerFailure: Error {
    let code: String
    let message: String

    static func badArgument(_ message: String) -> PlayerFailure {
        PlayerFailure(code: "BAD_ARGUMENT", message: message)
    }
}

/// The isolated YouTube player: one child web view per player id over the app's web view, with no
/// channel from its page to native code. Everything JavaScript sends is checked again here, and
/// everything runs on the main thread.
@objc(CoquiYouTubePlayerPlugin)
public class CoquiYouTubePlayerPlugin: CAPPlugin, CAPBridgedPlugin {
    public let identifier = "CoquiYouTubePlayerPlugin"
    public let jsName = "CoquiYouTubePlayer"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "mount", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "updateBounds", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "play", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "pause", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "seekTo", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "setRate", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "loadVideo", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "getCurrentTime", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "destroy", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "destroyAll", returnType: CAPPluginReturnPromise)
    ]

    // Main thread only.
    private var players: [String: IsolatedYouTubeView] = [:]

    @objc func mount(_ call: CAPPluginCall) {
        let emit: (String, [String: Any]) -> Void = { [weak self] event, data in
            self?.notifyListeners(event, data: data)
        }
        onMain(call) {
            let options = call.options as? [String: Any] ?? [:]
            guard options["bridgeFree"] as? Bool == true, options["allowCapacitorBridge"] as? Bool == false,
                options["allowMicrophone"] as? Bool == false, options["allowCamera"] as? Bool == false,
                options["showControls"] as? Bool == true, options["enableCaption"] as? Bool == true
            else { throw PlayerFailure.badArgument("The player must be isolated") }
            let playerId = try self.playerId(options)
            let videoId = try self.string(options, "videoId")
            guard YouTubeEmbedPolicy.isVideoId(videoId) else {
                throw PlayerFailure.badArgument("videoId is not accepted")
            }
            guard let appOrigin = YouTubeEmbedPolicy.validateAppOrigin(try self.string(options, "appOrigin")),
                try self.string(options, "referer") == appOrigin + "/"
            else { throw PlayerFailure.badArgument("appOrigin or referer is not accepted") }
            // The caller's URL is only checked; native builds the one it loads.
            let embedHost = try self.string(options, "host")
            guard
                YouTubeEmbedPolicy.validateEmbedUrl(
                    try self.string(options, "embedUrl"), videoId: videoId, host: embedHost) != nil
            else { throw PlayerFailure.badArgument("embedUrl is not accepted") }
            let captionLanguage = try self.string(options, "captionLanguage")
            guard YouTubeEmbedPolicy.isCaptionLanguage(captionLanguage) else {
                throw PlayerFailure.badArgument("captionLanguage is not accepted")
            }
            guard let autoPlay = options["autoPlay"] as? Bool else {
                throw PlayerFailure.badArgument("autoPlay must be a boolean")
            }
            let bounds = try self.bounds(options["bounds"])
            let host = try self.hostView()

            // A second mount of the same id replaces the first.
            self.players.removeValue(forKey: playerId)?.destroy()
            guard self.players.count < YouTubeEmbedPolicy.maxPlayers else {
                throw PlayerFailure(code: "BUSY", message: "Too many players are mounted")
            }
            let view = IsolatedYouTubeView(
                playerId: playerId, embedHost: embedHost, videoId: videoId,
                captionLanguage: captionLanguage, autoPlay: autoPlay, appOrigin: appOrigin, emit: emit,
                // Only the same instance: a newer mount of this id must stay.
                onGone: { [weak self] gone in
                    if self?.players[gone.playerId] === gone { self?.players.removeValue(forKey: gone.playerId) }
                })
            guard view.attach(to: host, bounds: bounds) else {
                view.destroy()
                throw PlayerFailure(code: "UNAVAILABLE", message: "The web view has no parent")
            }
            self.players[playerId] = view
            return nil
        }
    }

    @objc func updateBounds(_ call: CAPPluginCall) {
        onMain(call) {
            let options = call.options as? [String: Any] ?? [:]
            let view = try self.player(options)
            view.place(over: try self.hostView(), bounds: try self.bounds(options["bounds"]))
            return nil
        }
    }

    @objc func play(_ call: CAPPluginCall) {
        onMain(call) {
            try self.player(call.options as? [String: Any] ?? [:]).play()
            return nil
        }
    }

    @objc func pause(_ call: CAPPluginCall) {
        onMain(call) {
            try self.player(call.options as? [String: Any] ?? [:]).pause()
            return nil
        }
    }

    @objc func seekTo(_ call: CAPPluginCall) {
        onMain(call) {
            let options = call.options as? [String: Any] ?? [:]
            let view = try self.player(options)
            let seconds = try self.number(options, "seconds")
            guard seconds >= 0 else { throw PlayerFailure.badArgument("seconds must not be negative") }
            view.seekTo(seconds)
            return nil
        }
    }

    @objc func setRate(_ call: CAPPluginCall) {
        onMain(call) {
            let options = call.options as? [String: Any] ?? [:]
            let view = try self.player(options)
            let rate = try self.number(options, "rate")
            guard YouTubeEmbedPolicy.isValidRate(rate) else { throw PlayerFailure.badArgument("rate is not accepted") }
            view.setRate(rate)
            return nil
        }
    }

    @objc func loadVideo(_ call: CAPPluginCall) {
        onMain(call) {
            let options = call.options as? [String: Any] ?? [:]
            let view = try self.player(options)
            let videoId = try self.string(options, "videoId")
            let embedUrl = try self.string(options, "embedUrl")
            let host = embedUrl.components(separatedBy: "/embed/").first ?? ""
            guard YouTubeEmbedPolicy.validateEmbedUrl(embedUrl, videoId: videoId, host: host) != nil
            else { throw PlayerFailure.badArgument("embedUrl is not accepted") }
            view.loadVideo(embedHost: host, videoId: videoId)
            return nil
        }
    }

    @objc func getCurrentTime(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            do {
                let view = try self.player(call.options as? [String: Any] ?? [:])
                view.currentTime { call.resolve(["seconds": $0]) }
            } catch {
                self.reject(call, error)
            }
        }
    }

    @objc func destroy(_ call: CAPPluginCall) {
        onMain(call) {
            let id = try self.playerId(call.options as? [String: Any] ?? [:])
            self.players.removeValue(forKey: id)?.destroy()
            return nil
        }
    }

    @objc func destroyAll(_ call: CAPPluginCall) {
        onMain(call) {
            let all = Array(self.players.values)
            self.players.removeAll()
            all.forEach { $0.destroy() }
            return nil
        }
    }

    private func onMain(_ call: CAPPluginCall, _ work: @escaping () throws -> [String: Any]?) {
        DispatchQueue.main.async {
            do {
                if let result = try work() { call.resolve(result) } else { call.resolve() }
            } catch {
                self.reject(call, error)
            }
        }
    }

    private func reject(_ call: CAPPluginCall, _ error: Error) {
        if let failure = error as? PlayerFailure {
            call.reject(failure.message, failure.code)
        } else {
            call.reject(error.localizedDescription, "UNAVAILABLE")
        }
    }

    private func hostView() throws -> WKWebView {
        guard let host = bridge?.webView else {
            throw PlayerFailure(code: "UNAVAILABLE", message: "The web view is not there")
        }
        return host
    }

    private func string(_ options: [String: Any], _ name: String) throws -> String {
        guard let value = options[name] as? String else { throw PlayerFailure.badArgument("\(name) must be a string") }
        return value
    }

    private func playerId(_ options: [String: Any]) throws -> String {
        let id = try string(options, "playerId")
        guard YouTubeEmbedPolicy.isPlayerId(id) else { throw PlayerFailure.badArgument("playerId is not accepted") }
        return id
    }

    private func player(_ options: [String: Any]) throws -> IsolatedYouTubeView {
        guard let view = players[try playerId(options)] else {
            throw PlayerFailure(code: "NOT_MOUNTED", message: "No such player")
        }
        return view
    }

    // A JSON number: not a boolean, finite.
    private func number(_ options: [String: Any], _ name: String) throws -> Double {
        guard let value = options[name] as? NSNumber, CFGetTypeID(value) != CFBooleanGetTypeID(),
            value.doubleValue.isFinite
        else { throw PlayerFailure.badArgument("\(name) must be a number") }
        return value.doubleValue
    }

    private func bounds(_ value: Any?) throws -> PlayerBounds {
        guard let data = value as? [String: Any] else { throw PlayerFailure.badArgument("bounds must be an object") }
        let width = try number(data, "width")
        let height = try number(data, "height")
        let ratio = try number(data, "devicePixelRatio")
        guard width > 0, height > 0, ratio > 0, ratio <= YouTubeEmbedPolicy.maxPixelRatio else {
            throw PlayerFailure.badArgument("bounds are not accepted")
        }
        return PlayerBounds(x: try number(data, "x"), y: try number(data, "y"), width: width, height: height)
    }
}
