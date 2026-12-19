import 'dart:io';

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
import 'package:coqui_platform/src/audio/pcm_graph.dart';
import 'package:coqui_platform/src/audio/sound_core.dart';
import 'package:coqui_platform/src/call/call_session.dart';
import 'package:coqui_platform/src/call/call_stub.dart';
import 'package:coqui_platform/src/call/call_token.dart';
import 'package:coqui_platform/src/info/app_info.dart';
import 'package:coqui_platform/src/io/channel_external_url_opener.dart';
import 'package:coqui_platform/src/io/channel_synthesizer.dart';
import 'package:coqui_platform/src/io/io_backup_file_saver.dart';
import 'package:coqui_platform/src/io/io_book_file_store.dart';
import 'package:coqui_platform/src/io/io_quest_media_cache.dart';
import 'package:coqui_platform/src/io/io_import_file_picker.dart';
import 'package:coqui_platform/src/io/io_web_page_fetcher.dart';
import 'package:coqui_platform/src/io/just_audio_sink.dart';
import 'package:coqui_platform/src/io/phone_clip_player.dart';
import 'package:coqui_platform/src/io/phone_speech.dart';
import 'package:coqui_platform/src/media/quest_media_cache.dart';
import 'package:coqui_platform/src/speech/phone_voice.dart';
import 'package:coqui_platform/src/storage/spaces.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

// The phone builds (Android, iOS): the plugins. Nothing here is loaded on the web.

/// The [ClipPlayer] of a phone build: clips through just_audio, the made sounds rendered once by the
/// Web Audio formulas and played through it too. A clip's file is `base.resolve(clipInfo(id).url)`.
///
/// [dynamicClips] (null by default) is where a clip the catalog does not know is looked up, e.g. the
/// [createQuestMediaCache] store.
ClipPlayer createClipPlayer({
  required ClipLookup clipInfo,
  required Uri base,
  DynamicClipSource? dynamicClips,
}) => PhoneClipPlayer(
  effects: SoundCore(() => PcmGraph(JustAudioSink())),
  clipInfo: clipInfo,
  base: base,
  dynamicClips: dynamicClips,
);

QuestMediaCache? _questMedia;

/// The process's one [QuestMediaCache] of a phone build: files and an index in `coqui_quest_media`
/// inside path_provider's application support folder (looked up at the first use), 50 MiB, least
/// recently used clips evicted first.
QuestMediaCache createQuestMediaCache() =>
    _questMedia ??= IoQuestMediaCache.resolving(defaultQuestMediaDirectory);

PhoneSpeech? _speech;

/// The [SpeechListener] of a phone build: the app's own `dev.salimocasio.coqui/speech` channel, with
/// the web's turn timing.
SpeechListener createSpeechListener() => (_speech ??= PhoneSpeech()).listener();

class _Prefs implements StringBackend {
  _Prefs(this.p);
  final SharedPreferencesWithCache p;

  @override
  String? read(String key) => p.getString(key);

  @override
  Future<void> write(String key, String value) => p.setString(key, value);

  @override
  Future<void> delete(String key) => p.remove(key);

  @override
  Iterable<String> keys() => p.keys.toList();
}

/// shared_preferences, loaded once (reads are then synchronous).
Future<CoquiStorage> openStorage() async => CoquiStorage(
  _Prefs(
    await SharedPreferencesWithCache.create(
      cacheOptions: const SharedPreferencesWithCacheOptions(),
    ),
  ),
);

class _PhoneHaptics implements Haptics {
  @override
  void tick() => HapticFeedback.lightImpact();

  @override
  void unlock() {}
}

/// The platform's light haptic on a tap.
Haptics createHaptics() => _PhoneHaptics();

/// A phone build is an installed app. [AppInfo.callsAllowed] is false whatever COQUI_CALLS says: it
/// matches [createCallSession], which has no calls in a phone build until there is a token server.
AppInfo createAppInfo() => FixedAppInfo(
  isWeb: false,
  isIos: Platform.isIOS,
  isAndroid: Platform.isAndroid,
  installed: true,
  callsAllowed: false,
);

/// No calls in a phone build until there is a token server (page 11, "Phones"): [CallSession.available]
/// is false and [CallSession.start] throws. [stub], [libraryUrl], and [tokenSource] are accepted for
/// API parity with the web build and are not used until phone calls are enabled.
CallSession createCallSession({
  required AppInfo appInfo,
  CallStub? stub,
  String libraryUrl = elevenLabsClientUrl,
  CallTokenSource? tokenSource,
}) => ConvCallSession(
  library: null,
  callsAllowed: false,
  tokenSource: tokenSource,
);

/// The system document picker (file_selector) on Android and iOS; null on any other host, where
/// `feature_library` shows its "picker unavailable" card.
ImportFilePicker? createImportFilePicker() =>
    importFilePickerFor(isAndroid: Platform.isAndroid, isIos: Platform.isIOS);

/// The book bodies of a phone build: app-private files in the `coqui_books` folder of path_provider's
/// application support folder (looked up at the first use), each written to a temporary file and
/// renamed, a full disk reported as `BookStorageFullException`.
BookFileStore createBookFileStore() =>
    IoBookFileStore.resolving(defaultBookDirectory);

/// The [WebPageFetcher] of a phone or desktop build: `dart:io` [HttpClient] with a 20 MiB streaming
/// body cap, 20 s deadline, and up to 5 redirects.
WebPageFetcher createWebPageFetcher() => IoWebPageFetcher();

/// The phone's own offline text-to-speech (AVSpeechSynthesizer on iOS, android.speech.tts.TextToSpeech on
/// Android) over the app's native method channel; offline voices only. Null on any other host, so screens hide
/// the speaker.
PhoneVoice? createPhoneVoice() {
  try {
    if (Platform.isAndroid || Platform.isIOS) {
      return SynthesisPhoneVoice(ChannelSynthesizer());
    }
  } catch (_) {}
  return null;
}

/// Opens an http or https link through the method channel `coqui/external_url`; false when no native side answers.
ExternalUrlOpener createExternalUrlOpener() => channelExternalUrlOpener();

/// The learner's backup file: the system save screen on Android, the app's Documents folder (shown in Files) on
/// iOS; null on any other host.
BackupFileSaver? createBackupFileSaver() =>
    backupFileSaverFor(isAndroid: Platform.isAndroid, isIos: Platform.isIOS);
