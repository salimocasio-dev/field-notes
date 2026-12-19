/// Audio, speech recognition, the call connection, storage and haptics. The only package with plugins or browser code.
///
/// Order 18: the contracts' `ClipPlayer`, `SpeechListener`, `KeyValueStore` (per space, `CoquiStorage`),
/// `Haptics` and `AppInfo`, ported from how the old web app does these things (historia/juego.js,
/// app.html, palabras.js; docs/hablar/01-decisiones.md).
///
/// - On the web: the browser's own Web Audio, SpeechRecognition, localStorage and vibrate, by interop.
/// - In a phone build (Android, iOS): just_audio, the app's own speech channel (`dev.salimocasio.coqui/speech`),
///   shared_preferences and the platform's haptics. The browser code is behind a conditional import and is not loaded there.
///
/// Biblioteca imports: `createImportFilePicker()` is the browser's file input on the web and the native
/// document picker (file_selector) on Android and iOS, where a cancel gives null and an unreadable file
/// throws, and null on any other non-web host; `createBookFileStore()` keeps book bodies in IndexedDB on
/// the web and in app-private files in path_provider's application support folder in a phone build; `createWebPageFetcher()` fetches web pages with
/// a 20 MiB streaming cap (CORS `fetch` on the web, `dart:io` `HttpClient` in a phone build).
///
/// Backup: `CoquiStorage` spaces implement `ListableKeyValueStore` (only `coqui.` keys, the space's prefix
/// stripped) and both book stores implement `ListableBookFileStore`; `createBackupFileSaver()` saves the
/// backup file the learner keeps (a download on the web, the system save screen on Android over the
/// method channel `coqui/backup_file`, whose native side is in the app, the Files app on iOS), null on any
/// other host and null from `save` only on a cancel; a missing native side or an error throws.
///
/// `createPhoneVoice()` is the browser's `speechSynthesis` on the web, offline voices only (`localService`),
/// and on Android and iOS the phone's own offline text-to-speech over the method channel
/// `dev.salimocasio.coqui/phone_voice` (native side in the app, offline voices only); null on any other host, so
/// screens hide the speaker.
///
/// `createExternalUrlOpener()` opens an http/https link outside Coquí (a new tab on the web, the method
/// channel `coqui/external_url` to the app's native side on Android and iOS); any other link, a blocked
/// tab, a missing native side or an error gives false, never a throw.
///
/// Speech errors: every result of `createSpeechListener()` keeps its Web Speech error name and is a
/// `ClassifiedSpeechResult` whose `SpeechErrorKind` tells a cancel from an interruption, a capture
/// timeout from a failed microphone, offline from a failed service; only a refused permission, a
/// disabled service or an unsupported language turns speaking off for the session, and a granted
/// permission seen again clears it.
///
/// In a phone build `createAppInfo().callsAllowed` is always false, as `createCallSession` has no calls there.
///
/// Dynamic clips (lines made at run time, not in the course catalog): `createQuestMediaCache()` is a
/// 50 MiB least-recently-used store of them (app-private files and an index on a phone, IndexedDB on the
/// web, 8 MiB in RAM when IndexedDB cannot open). `createClipPlayer(dynamicClips:)` (null by default)
/// plays a clip the catalog does not know from a `DynamicClipSource`; the catalog always wins, and the
/// web player keeps at most `defaultMaxDynamicBuffers` decoded dynamic clips in RAM.
///
/// Storage spaces: `CoquiStorage.progress` is the progress store's (its own key, `coqui.palabras.v1`, is
/// the key in storage); `space('juego')` holds `ult` and `mem` (the old `coqui.juego.ult`,
/// `coqui.juego.mem`); `space('leer')` holds `tam` (the old `coqui.leer.tam`).
library;

export 'package:coqui_platform/src/audio/graph_clip_player.dart'
    show ClipLookup;
export 'package:coqui_platform/src/backup/backup_file_saver.dart'
    show backupFileChannelName;
export 'package:coqui_platform/src/call/call_session.dart'
    show elevenLabsClientUrl;
export 'package:coqui_platform/src/call/call_stub.dart'
    show CallStub, CallStubScript;
export 'package:coqui_platform/src/call/call_token.dart'
    show CallToken, CallTokenSource;
export 'package:coqui_platform/src/external_url/external_url.dart'
    show externalUrlChannelName;
export 'package:coqui_platform/src/info/app_info.dart'
    show coquiBuild, coquiCallsAllowed, iosAudioSessionType;
export 'package:coqui_platform/src/io/io_platform.dart'
    if (dart.library.js_interop) 'package:coqui_platform/src/web/web_platform.dart'
    show
        createAppInfo,
        createBackupFileSaver,
        createBookFileStore,
        createCallSession,
        createClipPlayer,
        createExternalUrlOpener,
        createHaptics,
        createImportFilePicker,
        createPhoneVoice,
        createQuestMediaCache,
        createSpeechListener,
        createWebPageFetcher,
        openStorage;
export 'package:coqui_platform/src/media/memory_quest_media_cache.dart'
    show MemoryQuestMediaCache;
export 'package:coqui_platform/src/media/quest_media_cache.dart'
    show
        DynamicClipBytes,
        DynamicClipData,
        DynamicClipSource,
        QuestMediaCache,
        StoredClip,
        defaultMaxDynamicBuffers,
        dynamicClipExtensions,
        questMediaCacheMaxBytes,
        questMediaMemoryMaxBytes;
export 'package:coqui_platform/src/speech/plugin_errors.dart'
    show
        ClassifiedSpeechResult,
        SpeechErrorKind,
        SpeechErrorKindRules,
        classifySpeechError,
        speechErrorKindOf;
export 'package:coqui_platform/src/storage/spaces.dart' show CoquiStorage;
