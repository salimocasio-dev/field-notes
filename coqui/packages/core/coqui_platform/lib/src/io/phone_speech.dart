import 'dart:async';
import 'dart:io';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_platform/src/audio/sound_core.dart';
import 'package:coqui_platform/src/speech/plugin_errors.dart';
import 'package:coqui_platform/src/speech/recognition.dart';
import 'package:flutter/services.dart';

/// The method channel of the phone's speech recogniser. Its native side is in the app.
const speechChannelName = 'dev.salimocasio.coqui/speech';

/// The phone's speech recogniser, as [PhoneSpeech] uses it. [ChannelSpeechPlugin] is the real one;
/// tests inject a fake.
abstract interface class SpeechPlugin {
  /// Microphone and speech recognition already granted (nothing is asked).
  Future<bool> get hasPermission;

  /// Asks for the permissions not yet decided; true when granted and a recogniser exists. The
  /// callbacks stay for the plugin's life, one of each kind, and every event carries the id of the
  /// session that produced it.
  Future<bool> initialize({
    required void Function(int sessionId, String status) onStatus,
    required void Function(
      int sessionId,
      List<String> alternates,
      double? confidence,
      bool hasConfidenceRating,
      bool isFinal,
    )
    onResult,
    required void Function(int sessionId, {String? error, String status})
    onOutcome,
  });

  /// Starts session [sessionId]; throws when it cannot start. On iOS that includes `onDevice` without
  /// on-device recognition for [localeId]; Android then uses the default service with the offline
  /// preference, and a failure comes back as the session's outcome.
  Future<void> listen({
    required int sessionId,
    required String localeId,
    required bool onDevice,
  });

  /// Asks the current session to finish its audio; its result and outcome follow. With a
  /// [sessionId] the call acts only if that session is the current one; without, on the current one.
  Future<void> stop({int? sessionId});

  /// Cancels the current session; its later events keep its old id. With a [sessionId] the call
  /// acts only if that session is the current one; without, on the current one.
  Future<void> cancel({int? sessionId});
}

/// The phone's speech recogniser over a [MethodChannel] ([speechChannelName]).
///
/// Dart to native: `hasPermission` (bool: microphone and speech recognition granted, nothing asked),
/// `initialize` (bool: asks for what is undecided; true when granted and a recogniser exists),
/// `listen` (`{sessionId, localeId, onDevice}`, true when the session started; a PlatformException
/// whose code is a speech_to_text error name when it cannot: on iOS that includes `onDevice: true`
/// where there is no on-device recognition, while Android falls back to the default service with the
/// offline preference), `stop` and `cancel` (each with an optional `{sessionId}`: the native
/// side acts only when none is given or it is the current session's, otherwise it does nothing). `listen` sends no pause or length: the native
/// side has no timer of its own, every stop comes from the turn's timers in `recognition.dart`.
///
/// Native to Dart, on the main thread, every message tagged with the `sessionId` of the session
/// that produced it: `status` (`{sessionId, status}`, `listening` when audio capture is ready (iOS:
/// after the audio engine starts, before `listen` answers; Android: at `onReadyForSpeech`, which may
/// come after `listen` answers), or `notListening`), `result` (`{sessionId, alternates, confidence}`
/// with -1 for none, `hasConfidenceRating`, `final`) and `outcome` (`{sessionId, error}`): exactly
/// one per session, its terminal, with the error in it when the session failed (the error is never a
/// separate message after the terminal). Error names are speech_to_text 7.5.0's (`error_no_match`,
/// `error_network`, `error_permission`, `error_assets_not_installed`, ...), which [webSpeechError]
/// maps.
class ChannelSpeechPlugin implements SpeechPlugin {
  ChannelSpeechPlugin([MethodChannel? channel])
    : _channel = channel ?? const MethodChannel(speechChannelName);

  final MethodChannel _channel;
  void Function(int, String)? _onStatus;
  void Function(int, List<String>, double?, bool, bool)? _onResult;
  void Function(int, {String? error, String status})? _onOutcome;

  @override
  Future<bool> get hasPermission async {
    try {
      return await _channel.invokeMethod<bool>('hasPermission') ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> initialize({
    required void Function(int sessionId, String status) onStatus,
    required void Function(
      int sessionId,
      List<String> alternates,
      double? confidence,
      bool hasConfidenceRating,
      bool isFinal,
    )
    onResult,
    required void Function(int sessionId, {String? error, String status})
    onOutcome,
  }) async {
    _onStatus = onStatus;
    _onResult = onResult;
    _onOutcome = onOutcome;
    _channel.setMethodCallHandler(_onCall);
    return await _channel.invokeMethod<bool>('initialize') ?? false;
  }

  Future<dynamic> _onCall(MethodCall call) async {
    final args = call.arguments;
    if (args is! Map) return null;
    final id = args['sessionId'];
    if (id is! int) return null;
    switch (call.method) {
      case 'status':
        final status = args['status'];
        if (status is String) _onStatus?.call(id, status);
      case 'result':
        final raw = args['alternates'];
        if (raw is! List) return null;
        final alts = [
          for (final a in raw)
            if (a is String) a,
        ];
        final c = args['confidence'];
        _onResult?.call(
          id,
          alts,
          c is num ? c.toDouble() : null,
          args['hasConfidenceRating'] == true,
          args['final'] == true,
        );
      case 'outcome':
        final e = args['error'];
        _onOutcome?.call(id, error: e is String ? e : null, status: 'done');
    }
    return null;
  }

  @override
  Future<void> listen({
    required int sessionId,
    required String localeId,
    required bool onDevice,
  }) async {
    final ok = await _channel.invokeMethod<bool>('listen', {
      'sessionId': sessionId,
      'localeId': localeId,
      'onDevice': onDevice,
    });
    if (ok != true) throw PlatformException(code: 'error_listen_failed');
  }

  @override
  Future<void> stop({int? sessionId}) => _channel.invokeMethod<void>(
    'stop',
    sessionId == null ? null : {'sessionId': sessionId},
  );

  @override
  Future<void> cancel({int? sessionId}) => _channel.invokeMethod<void>(
    'cancel',
    sessionId == null ? null : {'sessionId': sessionId},
  );
}

/// The phone's recogniser (the app's own [speechChannelName] channel), made to look like the browser's
/// to the turn code ([RecognizerSpeechListener]), so the turn's timing and its results are the web's:
/// `stop()` at the limit (counted from the session's `listening`), `abort()` 2.5 s later, the same
/// error names ([webSpeechError]).
///
/// Prefers on-device recognition (`onDevice: true`) when supported so offline speech works without
/// a network lookup; falls back to network recognition when on-device recognition is unsupported.
///
/// What the plugin does not give: the moment speech starts (so `msToSound` is null), and how many
/// alternatives it is asked for (Android asks for 10; the first ones asked for are kept).
class PhoneSpeech {
  PhoneSpeech({
    this.networkProbeHost,
    Future<bool> Function(String host)? lookupHost,
    this.onDeviceSupported,
    SpeechPlugin? plugin,
    this.startTimer,
    this.nowMs,
  }) : _lookupHost = lookupHost ?? _defaultLookupHost,
       _stt = plugin ?? ChannelSpeechPlugin();

  /// Optional host looked up when on-device recognition is unavailable. Null by default:
  /// no external DNS probe is performed before listening.
  final String? networkProbeHost;

  final Future<bool> Function(String host) _lookupHost;
  final Future<bool> Function({String? localeId})? onDeviceSupported;
  final SpeechPlugin _stt;

  /// Replaces the turn's timers (a fake clock in tests); null: real timers.
  final StartTimer? startTimer;

  /// Replaces the clock the turn reads (`performance.now()` in ms); null: the wall clock.
  final double Function()? nowMs;
  bool _ready = false;
  bool _deviceLacksOnDevice = false;
  final Set<String> _unsupportedOnDeviceLocales = {};
  _PluginRecognizer? _current;

  // The session ids: one number per attempt (the first, and every retry). `_listeningSeenForAttempt`
  // is the attempt whose `listening` was taken, so its audio start fires once.
  int _attempt = 0;
  int _listeningSeenForAttempt = 0;

  static Future<bool> _defaultLookupHost(String host) async {
    try {
      final a = await InternetAddress.lookup(host)
          .timeout(const Duration(seconds: 3));
      return a.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  // The one initialize in flight: concurrent callers wait for the same answer. A false answer or a
  // throw clears it, so a later turn may try again.
  Future<bool>? _initFuture;

  Future<bool> _init() {
    if (_ready) return Future.value(true);
    return _initFuture ??= _initOnce();
  }

  Future<bool> _initOnce() async {
    try {
      _ready = await _stt.initialize(
        onStatus: (id, s) => _current?._status(id, s),
        onResult: (id, alts, conf, rating, isFinal) =>
            _current?._onResult(id, alts, conf, rating, isFinal),
        onOutcome: (id, {error, status = 'done'}) =>
            _current?._outcome(id, error),
      );
    } catch (_) {
      _ready = false;
    }
    if (!_ready) _initFuture = null;
    return _ready;
  }

  /// Whether on-device recognition should be attempted for [localeId].
  Future<bool> supportsOnDevice({String? localeId}) async {
    if (_deviceLacksOnDevice) return false;
    if (localeId != null &&
        localeId.isNotEmpty &&
        _unsupportedOnDeviceLocales.contains(localeId)) {
      return false;
    }
    final check = onDeviceSupported;
    if (check != null) {
      try {
        return await check(localeId: localeId);
      } catch (_) {
        return false;
      }
    }
    return true;
  }

  void _markOnDeviceUnsupported(String localeId) {
    if (localeId.isEmpty) {
      _deviceLacksOnDevice = true;
    } else {
      _unsupportedOnDeviceLocales.add(localeId);
    }
  }

  Future<bool> online() async {
    if (await supportsOnDevice()) return true;
    final host = networkProbeHost;
    if (host == null || host.isEmpty) return true;
    try {
      return await _lookupHost(host);
    } catch (_) {
      return false;
    }
  }

  /// "Denied": the permission was asked for and refused, or there is no recogniser. Before it was
  /// ever asked for, it is not denied: the first listen asks (as the browser asks at the first turn).
  Future<bool> micDenied() async {
    if (_ready) return false;
    if (_asked && !await _stt.hasPermission) return true;
    if (await _stt.hasPermission) return !await _init();
    return false;
  }

  bool _asked = false;

  /// The session latch (juego.js: HAB.nd): speaking cannot work here, with why.
  final SpeechLatch latch = MemorySpeechLatch();

  /// The re-probe: microphone and speech recognition are granted now and the recogniser is ready.
  Future<bool> micGranted() async {
    if (!await _stt.hasPermission) return false;
    return _init();
  }

  /// One recogniser, as the listener makes them for its turns. The turn code is its only user; the
  /// tests drive one directly to see each callback.
  Recognizer recognizer() => _PluginRecognizer(this);

  SpeechListener listener() => RecognizerSpeechListener(
    makeRecognizer: recognizer,
    online: online,
    micDenied: micDenied,
    micGranted: micGranted,
    latch: latch,
    afterRecognition: () {},
    nowMs: nowMs ?? () => DateTime.now().microsecondsSinceEpoch / 1000,
    startTimer: startTimer,
  );
}

class _PluginRecognizer implements Recognizer {
  _PluginRecognizer(this.o);
  final PhoneSpeech o;

  String _lang = '';
  int _max = 5;
  void Function()? _speechEnd, _audioEnd, _audioStart, _attemptStart, _end;
  void Function(List<String> alternatives, double? confidence)? _result;
  void Function(String?)? _err;
  bool _ended = false;
  bool _usedOnDevice = false;
  bool _retriedWithoutOnDevice = false;
  int _myAttempt = 0;

  // The live attempt's audio is over: the turn called stop(), or the attempt's notListening came.
  bool _audioOverForAttempt = false;

  static const _onDeviceErrors = {
    'onDeviceError',
    'error_language_unavailable',
    'error_language_not_supported',
    'error_assets_not_installed',
    'error_listen_failed',
  };

  @override
  set lang(String v) => _lang = v;

  @override
  set interimResults(bool v) {}

  @override
  set maxAlternatives(int v) => _max = v < 1 ? 1 : v;

  @override
  set continuous(bool v) {}

  @override
  set onspeechstart(void Function()? f) {}

  @override
  set onspeechend(void Function()? f) => _speechEnd = f;

  @override
  set onaudioend(void Function()? f) => _audioEnd = f;

  @override
  set onaudiostart(void Function()? f) => _audioStart = f;

  @override
  set onattemptstart(void Function()? f) => _attemptStart = f;

  @override
  set onresult(
    void Function(List<String> alternatives, double? confidence)? f,
  ) => _result = f;

  @override
  set onerror(void Function(String?)? f) => _err = f;

  @override
  set onend(void Function()? f) => _end = f;

  // The session is the owner's current attempt, this recogniser's, and not over.
  bool _live(int id) => id == o._attempt && id == _myAttempt && !_ended;

  // Only the owner of the phone's one recogniser changes the owner's counters or calls native.
  bool get _owns => identical(o._current, this);

  void _finish() {
    if (_ended) return;
    _ended = true;
    if (_owns) {
      o._attempt++;
      o._listeningSeenForAttempt = 0;
      o._current = null;
    }
    _end?.call();
  }

  // A newer recogniser took over: this one ends at once, touching neither the counters nor native
  // (the newer one's own attempt bumps and cancels next).
  void _superseded() {
    if (_ended) return;
    _err?.call('aborted');
    _finish();
  }

  void _status(int id, String s) {
    if (!_live(id)) return;
    if (s == 'listening') {
      if (o._listeningSeenForAttempt != _myAttempt) {
        o._listeningSeenForAttempt = _myAttempt;
        _audioStart?.call();
      }
    } else if (s == 'notListening') {
      if (o._listeningSeenForAttempt == _myAttempt) {
        _audioOverForAttempt = true;
        _speechEnd?.call();
        _audioEnd?.call();
      }
    } else if (s == 'done') {
      _outcome(id, null);
    }
  }

  // The session's one terminal, with its error first. An outcome of a session that is no longer the
  // current one is dropped whole.
  void _outcome(int id, String? error) {
    if (!_live(id)) return;
    if (error != null) {
      if (_usedOnDevice &&
          !_retriedWithoutOnDevice &&
          _onDeviceErrors.contains(error)) {
        if (_audioOverForAttempt) {
          // The turn has stopped listening: a retry would open the mic behind its "thinking" screen.
          // The next turn goes straight to the network recogniser.
          o._markOnDeviceUnsupported(_lang);
          _err?.call('no-speech');
          _finish();
          return;
        }
        _retriedWithoutOnDevice = true;
        _usedOnDevice = false;
        o._markOnDeviceUnsupported(_lang);
        unawaited(_beginAttempt(onDevice: false, retry: true));
        return;
      }
      _err?.call(webSpeechError(error));
      _finish();
      return;
    }
    // A terminal of a session that never listened is left to the audio-start watchdog.
    if (o._listeningSeenForAttempt == _myAttempt) _finish();
  }

  void _onResult(
    int id,
    List<String> alternates,
    double? confidence,
    bool hasRating,
    bool isFinal,
  ) {
    if (!_live(id)) return;
    final alts = alternates.take(_max).toList();
    final c = alts.isEmpty
        ? null
        : SpeechResult.normalizeConfidence(confidence, hasRating: hasRating);
    _result?.call(alts, c);
  }

  @override
  void start() {
    // Ownership is taken here, before anything yields: the previous recogniser's live session is
    // sealed and its native session released (the cancel is queued ahead of this one's listen).
    final prev = o._current;
    o._current = this;
    o._attempt++;
    o._listeningSeenForAttempt = 0;
    unawaited(o._stt.cancel().catchError((Object _) {}));
    if (prev != null && !identical(prev, this)) prev._superseded();
    unawaited(_go());
  }

  // Ended, or a newer recogniser owns the phone's recogniser: nothing more happens here.
  bool get _stale => _ended || !_owns;

  Future<void> _go() async {
    o._asked = true;
    if (!await o._init()) {
      final permitted = await o._stt.hasPermission;
      if (_stale) return;
      _err?.call(permitted ? 'service-not-allowed' : 'not-allowed');
      _finish();
      return;
    }
    if (_stale) return;
    final useOnDevice = await o.supportsOnDevice(
      localeId: _lang.isEmpty ? null : _lang,
    );
    if (_stale) return;
    _usedOnDevice = useOnDevice;
    await _beginAttempt(onDevice: useOnDevice, retry: false);
  }

  Future<void> _beginAttempt({
    required bool onDevice,
    required bool retry,
  }) async {
    final my = ++o._attempt;
    o._listeningSeenForAttempt = 0;
    _audioOverForAttempt = false;
    if (retry) _attemptStart?.call();
    try {
      await o._stt.cancel();
    } catch (_) {}
    if (_stale || o._attempt != my) return;
    _myAttempt = my;
    try {
      await o._stt.listen(sessionId: my, localeId: _lang, onDevice: onDevice);
      if (_ended) {
        unawaited(o._stt.cancel(sessionId: my).catchError((Object _) {}));
      }
    } catch (e) {
      final code = e is PlatformException ? e.code : null;
      if (onDevice &&
          !_retriedWithoutOnDevice &&
          !_stale &&
          o._attempt == my &&
          (code == null || _onDeviceErrors.contains(code))) {
        _retriedWithoutOnDevice = true;
        _usedOnDevice = false;
        o._markOnDeviceUnsupported(_lang);
        await _beginAttempt(onDevice: false, retry: true);
        return;
      }
      if (_stale || o._attempt != my) return;
      _err?.call(code != null ? webSpeechError(code) : 'service-not-allowed');
      _finish();
    }
  }

  @override
  void stop() {
    if (_myAttempt != 0) _audioOverForAttempt = true;
    unawaited(
      o._stt
          .stop(sessionId: _myAttempt == 0 ? null : _myAttempt)
          .catchError((Object _) {}),
    );
  }

  @override
  void abort() {
    if (_owns) {
      o._attempt++;
      o._listeningSeenForAttempt = 0;
      unawaited(o._stt.cancel().catchError((Object _) {}));
    }
    scheduleMicrotask(
      _finish,
    ); // the browser's "end" comes after abort() returns
  }
}
