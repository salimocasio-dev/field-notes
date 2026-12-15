import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:coqui_contracts/coqui_contracts.dart'
    show
        AppInfo,
        BackupFileSaver,
        BookFileStore,
        CallSession,
        ClipPlayer,
        ExternalUrlOpener,
        Haptics,
        ImportFilePicker,
        PhoneVoice,
        SpeechListener,
        WebPageFetcher;
import 'package:coqui_platform/src/audio/graph_clip_player.dart';
import 'package:coqui_platform/src/audio/sound_core.dart';
import 'package:coqui_platform/src/call/call_session.dart';
import 'package:coqui_platform/src/call/call_stub.dart';
import 'package:coqui_platform/src/call/call_token.dart';
import 'package:coqui_platform/src/web/el_conv.dart';
import 'package:coqui_platform/src/info/app_info.dart';
import 'package:coqui_platform/src/media/quest_media_cache.dart';
import 'package:coqui_platform/src/speech/plugin_errors.dart';
import 'package:coqui_platform/src/speech/recognition.dart';
import 'package:coqui_platform/src/storage/spaces.dart';
import 'package:coqui_platform/src/web/web_audio_graph.dart';
import 'package:coqui_platform/src/web/web_backup_file_saver.dart';
import 'package:coqui_platform/src/web/web_book_file_store.dart';
import 'package:coqui_platform/src/web/web_external_url_opener.dart';
import 'package:coqui_platform/src/web/web_import_file_picker.dart';
import 'package:coqui_platform/src/web/web_quest_media_cache.dart';
import 'package:coqui_platform/src/web/web_phone_voice.dart';
import 'package:coqui_platform/src/web/web_recognizer.dart';
import 'package:coqui_platform/src/web/web_web_page_fetcher.dart';
import 'package:web/web.dart' as web;

/// The page's one sound core: one AudioContext for the clips, the made sounds and the speech guard
/// (juego.js: AC).
final SoundCore webSoundCore = SoundCore(WebAudioGraph.create);

/// The [ClipPlayer] of the web: Web Audio by interop, as juego.js plays. A clip's file is
/// `base.resolve(clipInfo(id).url)`. [dynamicClips] (null by default) is where a clip the catalog does
/// not know is looked up, e.g. the [createQuestMediaCache] store.
ClipPlayer createClipPlayer({
  required ClipLookup clipInfo,
  required Uri base,
  DynamicClipSource? dynamicClips,
}) => GraphClipPlayer(
  core: webSoundCore,
  clipInfo: clipInfo,
  base: base,
  fetch: webFetchBytes,
  onUnlock: _audioSession,
  dynamicClips: dynamicClips,
);

QuestMediaCache? _questMedia;

/// The page's one [QuestMediaCache]: IndexedDB `coqui_quest_media`, 50 MiB, least recently used clips
/// evicted first; kept in RAM (8 MiB) when IndexedDB cannot be opened.
QuestMediaCache createQuestMediaCache() => _questMedia ??= WebQuestMediaCache();

void _audioSession() {
  final type = iosAudioSessionType;
  if (type == null) return;
  try {
    final nav = web.window.navigator as JSObject;
    if (!nav.has('audioSession')) return;
    nav
        .getProperty<JSObject>('audioSession'.toJS)
        .setProperty('type'.toJS, type.toJS);
  } catch (_) {}
}

/// The page's session latch (juego.js: HAB.nd and habNd / habPon), kept in sessionStorage under
/// coqui.habla.nodisp as the reason's name. An older build wrote '1' for every reason, "network" and
/// "audio-capture" included: that reads as [SpeechErrorKind.other], which a granted permission clears.
class _SessionSpeechLatch implements SpeechLatch {
  static const _key = 'coqui.habla.nodisp';
  SpeechErrorKind? _mem;

  @override
  SpeechErrorKind? get reason {
    try {
      final v = web.window.sessionStorage.getItem(_key);
      if (v != null && v.isNotEmpty) {
        return SpeechErrorKind.values.asNameMap()[v] ?? SpeechErrorKind.other;
      }
    } catch (_) {}
    return _mem;
  }

  @override
  void set(SpeechErrorKind reason) {
    _mem = reason;
    try {
      web.window.sessionStorage.setItem(_key, reason.name);
    } catch (_) {}
  }

  @override
  void clear() {
    _mem = null;
    try {
      web.window.sessionStorage.removeItem(_key);
    } catch (_) {}
  }
}

final SpeechLatch _latch = _SessionSpeechLatch();

/// The [SpeechListener] of the web: the browser's own recogniser, by interop, as juego.js uses it.
SpeechListener createSpeechListener() {
  final cls = webRecognizerClass();
  return RecognizerSpeechListener(
    makeRecognizer: cls == null ? null : () => WebRecognizer(cls),
    online: () async => web.window.navigator.onLine,
    onlineNow: () => web.window.navigator.onLine,
    micDenied: () async => await _micState() == 'denied',
    micGranted: () async => await _micState() == 'granted',
    latch: _latch,
    afterRecognition: () {
      try {
        webSoundCore.ac().resume();
      } catch (_) {}
    },
    nowMs: () => web.window.performance.now().toDouble(),
  );
}

/// The microphone permission's state ("granted", "denied", "prompt"), or null when the browser
/// cannot tell.
Future<String?> _micState() async {
  final nav = web.window.navigator as JSObject;
  if (!nav.has('permissions')) return null;
  final p = await web.window.navigator.permissions
      .query({'name': 'microphone'}.jsify() as JSObject)
      .toDart;
  return p.state;
}

class _LocalStorage implements StringBackend {
  @override
  String? read(String key) {
    try {
      return web.window.localStorage.getItem(key);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(String key, String value) async {
    try {
      web.window.localStorage.setItem(key, value);
    } catch (_) {}
  }

  @override
  Future<void> delete(String key) async {
    try {
      web.window.localStorage.removeItem(key);
    } catch (_) {}
  }

  // No try/catch: a failed listing must not look like an empty one.
  @override
  Iterable<String> keys() {
    final ls = web.window.localStorage;
    final out = <String>[];
    for (var i = 0; i < ls.length; i++) {
      final k = ls.key(i);
      if (k != null) out.add(k);
    }
    return out;
  }
}

/// The browser's localStorage, read and written directly (the old app's keys are simply there).
Future<CoquiStorage> openStorage() async => CoquiStorage(_LocalStorage());

/// The page as the browser tells it.
BrowserFacts browserFacts() {
  final nav = web.window.navigator;
  var standalone = false;
  try {
    standalone = web.window.matchMedia('(display-mode: standalone)').matches;
  } catch (_) {}
  try {
    final v = (nav as JSObject).getProperty<JSAny?>('standalone'.toJS);
    if (v != null && v.isA<JSBoolean>() && (v as JSBoolean).toDart) {
      standalone = true;
    }
  } catch (_) {}
  return BrowserFacts(
    userAgent: nav.userAgent,
    platform: nav.platform,
    maxTouchPoints: nav.maxTouchPoints,
    standalone: standalone,
  );
}

/// The tap tick: `navigator.vibrate(8)` (app.html, tick); nothing on an iPhone.
Haptics createHaptics() {
  final nav = web.window.navigator;
  final has = (nav as JSObject).has('vibrate');
  return WebHaptics(
    isIos: browserFacts().isIos,
    vibrate: has ? (ms) => nav.vibrate(ms.toJS) : null,
  );
}

AppInfo createAppInfo() => FixedAppInfo.web(browserFacts());

/// The call with Danny: the ElevenLabs client at the old page's pinned version, by interop. With [stub],
/// the old page's `?callstub=1` instead (a scripted call, no network). [libraryUrl] is for tests and the
/// dev screen: the module to import in place of the pinned client. When [tokenSource] is given, the
/// session requests a short-lived [CallToken] and omits `agentId` and client `dynamicVariables`.
CallSession createCallSession({
  required AppInfo appInfo,
  CallStub? stub,
  String libraryUrl = elevenLabsClientUrl,
  CallTokenSource? tokenSource,
}) => ConvCallSession(
  library: stub ?? JsConvLibrary(libraryUrl),
  callsAllowed: appInfo.callsAllowed,
  beforeStart: _suspendSound,
  afterCall: _resumeSound,
  tokenSource: tokenSource,
);

// order 19b: when the call is over, the sound comes back (the old page reloaded instead)
void _resumeSound() {
  final g = webSoundCore.context;
  if (g is! WebAudioGraph) return;
  final c = g.ctx;
  if (c.isA<web.AudioContext>()) {
    unawaited(
      (c as web.AudioContext).resume().toDart.catchError((Object _) => null),
    );
  }
}

// llamada.js, inicia: `try{if(AC)AC.suspend();}catch(e){}`, before the microphone opens
void _suspendSound() {
  final g = webSoundCore.context;
  if (g is! WebAudioGraph) return;
  final c = g.ctx;
  if (c.isA<web.AudioContext>()) {
    unawaited(
      (c as web.AudioContext).suspend().toDart.catchError((Object _) => null),
    );
  }
}

/// The browser's `<input type="file">`, opened inside the learner's tap.
ImportFilePicker? createImportFilePicker() => WebImportFilePicker();

/// The book bodies of the web: IndexedDB (database `coqui_books`), a full quota reported as
/// `BookStorageFullException`.
BookFileStore createBookFileStore() => WebBookFileStore();

/// The [WebPageFetcher] of the web: browser `fetch` in CORS mode with a 20 MiB streaming body cap
/// and 20 s abort deadline, mapping CORS/network `TypeError` and opaque responses to
/// `WebPageBlockedException`.
WebPageFetcher createWebPageFetcher() => WebWebPageFetcher();

/// The browser's `speechSynthesis`, with offline voices only (`localService`), or null when the browser
/// has no speech synthesis.
PhoneVoice? createPhoneVoice() => WebPhoneVoice.create();

/// Opens an http or https link in a new tab, opened inside the learner's tap; false when blocked.
ExternalUrlOpener createExternalUrlOpener() => webExternalUrlOpener();

/// The learner's backup file as a browser download ("your downloads").
BackupFileSaver? createBackupFileSaver() => WebBackupFileSaver();
