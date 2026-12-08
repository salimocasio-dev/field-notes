/// What the shell is built on: the real platform (`real_platform.dart`) in the app, fakes in its tests.
library;

import 'package:app/src/content.dart' show townClipBaseOf;
import 'package:app/src/previa.dart';
import 'package:coqui_content/coqui_content.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_platform/coqui_platform.dart' show ClipLookup;
import 'package:flutter/services.dart' show AssetBundle;

/// The stored strings: the shared progress store's space, and a feature's own space by name.
class AppStorage {
  const AppStorage({required this.progress, required this.space});

  final KeyValueStore progress;
  final KeyValueStore Function(String name) space;
}

/// Everything the shell takes from the machine it runs on.
class AppPlatform {
  const AppPlatform({
    required this.fetch,
    required this.contentBase,
    required this.storage,
    required this.clipPlayer,
    required this.speech,
    required this.call,
    required this.haptics,
    required this.info,
    required this.entitlements,
    required this.clock,
    this.bundle,
    this.historyBack,
    this.previa,
    this.fetchSplit,
    this.loadCourse,
    this.townFetch,
    this.loadTownPack,
    this.townClipPlayer,
    this.filePicker,
    this.bookFiles,
    this.webPages,
    this.phoneVoice,
    this.dictionary,
    this.openExternalUrl,
  });

  /// A file under `historia/`, by its path, with the old pages' cache rules (`content.dart`).
  final FetchText fetch;

  /// The split content's fetch, a path under `content/` (`games/<id>.json`, `lines/<lang>/<id>.json`,
  /// `lines/<lang>/words.json`). Null: the Spanish catalog reads `historia/` only.
  final FetchText? fetchSplit;

  /// `historia/` on the site: where clips and book pictures are.
  final Uri contentBase;

  /// Opens the storage (once).
  final Future<AppStorage> Function() storage;

  /// The clip player, given the catalog's clip lookup.
  final ClipPlayer Function(ClipLookup clipInfo) clipPlayer;

  final SpeechListener speech;

  /// The call session, given what the app knows of its build.
  final Future<CallSession> Function(AppInfo info) call;
  final Haptics haptics;
  final AppInfo info;

  /// Explicit [Entitlements] supplied to services and modules (e.g. `ReleaseEntitlements.preBilling(...)` in release builds).
  final Entitlements entitlements;

  final Clock clock;

  /// Where the scenes' sheets and old pictures are read from (the root bundle when null).
  final AssetBundle? bundle;

  /// The browser's back, where there is a browser history.
  final void Function()? historyBack;

  /// The preview content bundled in the app (`previa.dart`: in the app, [bundledPrevia] of the root bundle). Null: none,
  /// every file is the site's.
  final PreviaRead? previa;

  /// Loads the course catalog for [languageCode] (e.g. `'es'`, `'ar'`). When
  /// null, the shell loads the default Spanish [ContentCatalog] from [fetch]
  /// and [previa].
  final Future<CourseCatalog> Function(String languageCode)? loadCourse;

  /// Fetches files relative to `content/town/` (e.g. `es/manifest.json`).
  final FetchText? townFetch;

  /// Optional override for loading a Town pack by [packCode] in tests.
  /// When null, `TownPackLoader(townFetch)` loads the pack.
  final Future<LoadedTownPack> Function(String packCode)? loadTownPack;

  /// The Town's clip player for the pack [packCode], whose recordings are under that pack (`content.dart`,
  /// [townClipBaseOf]), not under `historia/`. When null (tests), [clipPlayer].
  final ClipPlayer Function(String packCode, ClipLookup clipInfo)?
  townClipPlayer;

  /// Loads the Town pack [packCode]: [loadTownPack], else [TownPackLoader] on [townFetch].
  Future<LoadedTownPack> loadPack(String packCode) async {
    final load = loadTownPack;
    if (load != null) return load(packCode);
    final fetch = townFetch;
    if (fetch == null) {
      throw StateError('No townFetch configured on AppPlatform.');
    }
    return TownPackLoader(fetch).load(packCode);
  }

  /// File picker for importing books into Biblioteca (`createImportFilePicker()` in the real app; null on platforms with no native picker yet).
  final ImportFilePicker? filePicker;

  /// Storage for imported book bodies (`createBookFileStore()` in the real app).
  final BookFileStore? bookFiles;

  /// Web page fetcher for importing web articles into Biblioteca (`createWebPageFetcher()` in the real app).
  final WebPageFetcher? webPages;

  /// The phone's own offline voice (`createPhoneVoice()` in the real app; null where the platform has none). One for
  /// the app's life: `Services.phoneVoice` and Repaso share it, so one text is said at a time.
  final PhoneVoice? phoneVoice;

  /// The offline word dictionary (`bundledDictionary(rootBundle)` in the real app; null in tests and on the fakes). The
  /// shell warms it after the first frame and passes it as `Services.dictionary`.
  final WordDictionary? dictionary;

  /// Opens an http/https link outside Coquí (`createExternalUrlOpener()` in the real app; null in tests and on the
  /// fakes). The shell passes it as `Services.openExternalUrl`.
  final ExternalUrlOpener? openExternalUrl;
}

/// The time now, from the system.
class SystemClock implements Clock {
  const SystemClock();

  @override
  int nowMs() => DateTime.now().millisecondsSinceEpoch;
}
