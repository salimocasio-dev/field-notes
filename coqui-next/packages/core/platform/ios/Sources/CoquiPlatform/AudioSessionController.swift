import AVFoundation

/// The one place that changes the AVAudioSession, used by the speech, voice and session plugins.
/// Main thread only, so their changes happen one after another, in the order they were asked for.
///
/// Speech and voice only set the session they need when they start. None of them puts an earlier
/// one back when it ends: the TypeScript coordinator asks for `playback` itself, so a late end can
/// never change the session of what came after it.
final class AudioSessionController {
    enum Mode: String {
        case playback, record, duplex, spoken
    }

    static let shared = AudioSessionController()

    private let session = AVAudioSession.sharedInstance()

    private var recordOptions: AVAudioSession.CategoryOptions {
        #if compiler(>=6.2)
        return [.defaultToSpeaker, .allowBluetoothHFP]
        #else
        return [.defaultToSpeaker, .allowBluetooth]
        #endif
    }

    func apply(_ mode: Mode) throws {
        dispatchPrecondition(condition: .onQueue(.main))
        switch mode {
        case .playback:
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        case .record:
            try session.setCategory(.playAndRecord, mode: .measurement, options: recordOptions)
        case .duplex:
            try session.setCategory(.playAndRecord, mode: .voiceChat, options: recordOptions)
        case .spoken:
            try session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        }
        try session.setActive(true)
    }
}

/// The system's microphone permission.
enum MicrophonePermission {
    enum Status {
        case undetermined, granted, denied
    }

    static var status: Status {
        if #available(iOS 17.0, *) {
            switch AVAudioApplication.shared.recordPermission {
            case .granted: return .granted
            case .denied: return .denied
            default: return .undetermined
            }
        }
        switch AVAudioSession.sharedInstance().recordPermission {
        case .granted: return .granted
        case .denied: return .denied
        default: return .undetermined
        }
    }

    /// `done` runs on the main thread.
    static func request(_ done: @escaping (Bool) -> Void) {
        let finish: (Bool) -> Void = { granted in DispatchQueue.main.async { done(granted) } }
        if #available(iOS 17.0, *) {
            AVAudioApplication.requestRecordPermission(completionHandler: finish)
        } else {
            AVAudioSession.sharedInstance().requestRecordPermission(finish)
        }
    }
}
