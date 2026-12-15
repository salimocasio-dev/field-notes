/// Concrete Town runtime wiring for the shell: supported packs, audio lookup,
/// read-only [CourseCatalog]s with no course content, the players that do
/// nothing, and the [AppTownEngine] persistence wrapper.
library;

import 'dart:async';
import 'dart:convert';

import 'package:coqui_content/coqui_content.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_platform/coqui_platform.dart' show ClipLookup;
import 'package:coqui_world/coqui_world.dart';
import 'package:flutter/foundation.dart';

/// Metadata for one selectable Town language pack in the shell switcher.
class TownPackOption {
  const TownPackOption({
    required this.code,
    required this.shortLabel,
    required this.englishName,
  });

  final String code;
  final String shortLabel;
  final String englishName;
}

/// Supported Town packs, in switcher display order.
const List<TownPackOption> townPackOptions = [
  TownPackOption(code: 'es', shortLabel: 'ES', englishName: 'Spanish'),
  TownPackOption(code: 'fr', shortLabel: 'FR', englishName: 'French'),
  TownPackOption(code: 'ar', shortLabel: 'AR', englishName: 'Arabic'),
];

/// Normalizes [raw] (`'es'`, `'es-PR'`, `'fr'`, `'fr-FR'`, `'ar'`, `'ar-XA'`, etc.)
/// to a supported pack code (`'es'`, `'fr'`, or `'ar'`), or `null` if empty or unrecognized.
String? tryNormalizeTownPackCode(String? raw) {
  if (raw == null) return null;
  final normalized = raw.trim().toLowerCase();
  if (normalized.isEmpty) return null;
  if (normalized == 'es' || normalized.startsWith('es-')) return 'es';
  if (normalized == 'fr' || normalized.startsWith('fr-')) return 'fr';
  if (normalized == 'ar' || normalized.startsWith('ar-')) return 'ar';
  return null;
}

/// The storage space feature_town asks for by name; the host gives it the active pack's own space
/// ([townPackStorageSpace]).
const String townPrefsStorageSpace = 'town';

/// Valid `CoquiStorage` space name (`^[A-Za-z0-9_-]+$`) for [packCode]'s
/// isolated Town save (`town_es`, `town_fr`, `town_ar`).
String townPackStorageSpace(String packCode) =>
    'town_${normalizeTownPackCode(packCode)}';

/// Lightweight no-op [CallSession] for Town boot so Town never blocks on
/// initializing the legacy voice call session.
class TownNoOpCallSession implements CallSession {
  const TownNoOpCallSession();

  @override
  bool get available => false;

  @override
  Stream<CallEvent> get events => const Stream<CallEvent>.empty();

  @override
  Future<void> start(CallBrief brief, Map<String, String> variables) =>
      Future<void>.value();

  @override
  void send(String text) {}

  @override
  void setVolume(double v) {}

  @override
  double inputVolume() => 0.0;

  @override
  double outputVolume() => 0.0;

  @override
  Future<void> end() => Future<void>.value();
}

/// A [ClipPlayer] that plays nothing, for services whose screens have no sound.
/// No platform player is made for them.
class NoOpClipPlayer implements ClipPlayer {
  NoOpClipPlayer();

  @override
  bool muted = false;

  @override
  Future<void> unlock() => Future<void>.value();

  @override
  Future<List<String>> preload(Iterable<String> clipIds) async =>
      clipIds.toSet().toList();

  @override
  Future<bool> play(String clipId, {Duration? limit}) async => false;

  @override
  void tone(
    double hz, {
    double at = 0,
    double dur = .1,
    String wave = 'square',
    double vol = .05,
    double? toHz,
  }) {}

  @override
  void noiseBurst({double vol = 1}) {}

  @override
  void loop(String name, bool on) {}

  @override
  Future<void> stop() => Future<void>.value();
}

/// Moves every record [progress] keeps under an item id of [pack] onto that
/// item's saved name (`item.progressKey`): old Town progress saved as
/// `item_bed` becomes `cama` (docs/proyecto/40-word-names-and-backup.md,
/// part 1). Runs on every Town start with no flag; once no id records are left
/// it does nothing. A store that does not implement [WordKeyMergeStore] is left
/// alone. Returns how many records were moved.
int mergeTownItemIdWords(TownPack pack, ProgressStore progress) {
  if (!progress.supportsWordKeyMerge) return 0;
  final items = pack.items.values.toList()
    ..sort((a, b) => a.id.compareTo(b.id));
  var moved = 0;
  for (final item in items) {
    final key = item.progressKey;
    if (key.isEmpty || key == item.id) continue;
    if (progress.word(item.id) == null) continue;
    try {
      if (progress.mergeWordKey(item.id, key)) moved++;
    } on Object catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'app',
          context: ErrorDescription(
            'while merging Town word ${item.id} into $key',
          ),
        ),
      );
    }
  }
  return moved;
}

/// Normalizes [raw] to a supported Town pack code, defaulting to `'es'`.
String normalizeTownPackCode(String? raw) =>
    tryNormalizeTownPackCode(raw) ?? 'es';

/// Returns a [Language] identical to [packLanguage] except `code: packCode`
/// (`'es'`, `'fr'`, or `'ar'`) so `ProgressStores.forLanguage(...)` uses the
/// canonical `coqui.<packCode>.palabras.v1` storage keys.
Language storeLanguageForPack(String packCode, Language packLanguage) =>
    Language(
      code: packCode,
      englishName: packLanguage.englishName,
      nativeName: packLanguage.nativeName,
      recognitionLocale: packLanguage.recognitionLocale,
      direction: packLanguage.direction,
      script: packLanguage.script,
      partnerName: packLanguage.partnerName,
      callAgentId: packLanguage.callAgentId,
      micWords: packLanguage.micWords,
      tabNames: packLanguage.tabNames,
      a11yWords: packLanguage.a11yWords,
    );

/// Resolves recorded Town audio clips from [pack.audioManifest].
///
/// Only entries with `metadata['recorded'] == true` return a [ClipInfo] so
/// unrecorded manifest entries do not trigger browser 404 requests.
ClipLookup townClipLookup(LoadedTownPack pack) => (clipId) {
  final entry = pack.audioManifest[clipId];
  if (entry == null || entry.metadata['recorded'] != true) return null;
  return ClipInfo(
    id: entry.clipId,
    who: entry.speakerId ?? '',
    text: entry.text ?? '',
    startMs: 0,
    endMs: 0,
    url: entry.path,
  );
};

/// A [CourseCatalog] with a [Language] and nothing else: what the screens that
/// only need to know the language are given, before or without a course.
class LanguageOnlyCatalog implements CourseCatalog, LanguageCatalog {
  const LanguageOnlyCatalog(this.language);

  @override
  final Language language;

  @override
  Future<void> load() async {}

  @override
  List<Place> get places => const [];

  @override
  StoryMeta? meta(String id) => null;

  @override
  Future<Map<String, dynamic>> story(String id) async => const {};

  @override
  Future<Book?> book(String id) async => null;

  @override
  List<ReviewPair> get pairs => const [];

  @override
  ReviewPair? pairFor(String word) => null;

  @override
  List<LevelItem> get levelItems => const [];

  @override
  CallBrief? callFor(String placeId) => null;

  @override
  ClipInfo? clip(String id) => null;

  @override
  String fixedClip(String role) => '';

  @override
  List<String> get goodbyeWords => const [];

  @override
  Future<List<HeardLine>> linesWith(
    String word,
    Iterable<String> storyIds, {
    int max = 5,
  }) async => const [];
}

/// The [LanguageOnlyCatalog] of a [LoadedTownPack], so `/town` boots
/// independently of `historia/`.
class TownCourseCatalogAdapter extends LanguageOnlyCatalog {
  TownCourseCatalogAdapter(this.pack)
    : super(storeLanguageForPack(pack.packCode, pack.language));

  final LoadedTownPack pack;
}

/// Shell [TownEngine] wrapper over [TownWorldEngine] that resolves the A1
/// family house vs. A2 home building and persists world commands into `townStore`.
class AppTownEngine implements TownEngine {
  AppTownEngine({
    required LoadedTownPack pack,
    required ProgressStore progress,
    required Clock clock,
    required Rng rng,
    required this._townStore,
  }) : _pack = pack,
       _progress = progress,
       _clock = clock,
       _rng = rng {
    final saved = _readSaved();
    final homeId = resolveHomeBuildingId(pack, progress, saved);
    _inner = TownWorldEngine(
      pack: pack,
      progress: progress,
      clock: clock,
      rng: rng,
      homeBuildingId: homeId,
      initialSave: saved,
    );
    _innerSub = _inner.changes.listen(_onInnerChanged);
  }

  /// Storage key for the active Town save in the pack's town space.
  static const String saveKey = 'town_save';

  /// Backup key where a non-empty unreadable `town_save` is copied untouched.
  static const String unreadableSaveKey = 'town_save_unreadable';

  final LoadedTownPack _pack;

  /// The pack this engine runs on.
  LoadedTownPack get pack => _pack;

  final ProgressStore _progress;
  final Clock _clock;
  final Rng _rng;
  final KeyValueStore _townStore;

  final StreamController<TownSnapshot> _changes =
      StreamController<TownSnapshot>.broadcast();
  final ValueNotifier<bool> _saveFailed = ValueNotifier<bool>(false);
  late TownWorldEngine _inner;
  StreamSubscription<TownSnapshot>? _innerSub;
  bool _disposed = false;
  String? _lastRawSave;
  TownSave? _cachedSaved;
  TownSave? _failedWriteSave;
  String? _rawAtFailure;
  TownSave? _pendingExternalSave;
  int _pendingExternalWrites = 0;
  int _pendingWrites = 0;
  Future<void> _writeQueue = Future<void>.value();

  /// Resolves `'family_house'` for A1 learners when present and not yet moved
  /// out, `'home'` for A2+ or packs without an A1 family house, or the first
  /// building in [pack.layout].
  static String resolveHomeBuildingId(
    TownPack pack,
    ProgressStore progress,
    TownSave? saved,
  ) {
    final movedOut =
        saved?.worldFlags['movedOut'] == true ||
        saved?.worldFlags['lifeStage'] == 'a2_adult' ||
        progress.a1Done;
    final hasA1FamilyHouse =
        pack.layout.buildingById('family_house')?.lockedUntilLevel ==
        CefrLevel.a1;
    if (!movedOut && hasA1FamilyHouse) {
      return 'family_house';
    }
    if (pack.layout.buildingById('home') != null) {
      return 'home';
    }
    return pack.layout.buildings.isNotEmpty
        ? pack.layout.buildings.first.id
        : 'home';
  }

  String get homeBuildingId => _inner.homeBuildingId;

  /// Whether the most recent write to [saveKey] failed (threw or did not
  /// stick when read back). Turns `false` again as soon as a write succeeds.
  ValueListenable<bool> get saveFailed => _saveFailed;

  /// Waits for every queued Town save write to finish. The app's backup awaits
  /// it, so no queued write lands after a backup is made or progress erased.
  Future<void> flushWrites() => _writeQueue;

  /// Whether the saved Town says the character has been made.
  bool get characterCreated =>
      _latestSaved()?.worldFlags['characterCreated'] == true;

  @override
  TownSnapshot get state => _inner.state;

  @override
  Stream<TownSnapshot> get changes => _changes.stream;

  @override
  TownSave exportSave() => _inner.exportSave();

  @override
  void loadSave(TownSave save) {
    final desiredHomeId = resolveHomeBuildingId(_pack, _progress, save);
    if (desiredHomeId != _inner.homeBuildingId) {
      _swapInner(desiredHomeId, save);
      return;
    }
    _inner.loadSave(save);
  }

  /// Writes an externally-encoded `town_save` value (for example from the
  /// character creator or world-flag sync), preserving any unreadable save
  /// first, verifying read-back, and updating [saveFailed].
  ///
  /// Rethrows if the underlying store throws so callers with their own
  /// error UI keep working.
  Future<void> writeExternalSave(String value) {
    final parsed = _tryDecodeSave(value);
    if (parsed != null) {
      _pendingExternalSave = parsed;
    }
    _pendingExternalWrites++;
    return _enqueueWrite(() async {
      try {
        final unreadable = _unreadableSaveToBackup();
        if (unreadable != null) {
          await _writeUnreadableBackupIfAbsent(unreadable);
        }
        try {
          await _townStore.write(saveKey, value);
        } on Object {
          _recordFailedWrite(value);
          rethrow;
        }
        final stored = _safeRead(saveKey);
        if (stored == value) {
          _lastRawSave = value;
          _cachedSaved = parsed;
          _failedWriteSave = null;
          _rawAtFailure = null;
          _setSaveFailed(false);
        } else {
          _recordFailedWrite(value);
        }
      } finally {
        _pendingExternalWrites--;
        if (_pendingExternalWrites == 0) {
          _pendingExternalSave = null;
        }
      }
    });
  }

  @override
  TownEvent dispatch(TownCommand cmd) {
    final event = _inner.dispatch(cmd);
    final saved = _latestSaved();
    if (saved != null) {
      final desiredHomeId = resolveHomeBuildingId(_pack, _progress, saved);
      if (_inner.homeBuildingId != desiredHomeId) {
        final merged = _mergeExternalFlags(_inner.exportSave(), saved);
        _swapInner(desiredHomeId, merged);
      }
    }
    if (cmd is! UpdateAppearance &&
        (saved?.worldFlags['characterCreated'] == true ||
            _failedWriteSave != null)) {
      unawaited(_persistSave(_inner.exportSave(), fallbackSaved: saved));
    }
    return event;
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _innerSub?.cancel();
    _innerSub = null;
    await _writeQueue;
    _saveFailed.dispose();
    if (!_changes.isClosed) {
      await _changes.close();
    }
    await _inner.dispose();
  }

  void _onInnerChanged(TownSnapshot snapshot) {
    if (!_disposed && !_changes.isClosed) {
      _changes.add(snapshot);
    }
  }

  void _swapInner(String homeId, TownSave initialSave) {
    final oldInner = _inner;
    final oldSub = _innerSub;
    final nextInner = TownWorldEngine(
      pack: _pack,
      progress: _progress,
      clock: _clock,
      rng: _rng,
      homeBuildingId: homeId,
      initialSave: initialSave,
    );
    _inner = nextInner;
    _innerSub = nextInner.changes.listen(_onInnerChanged);
    unawaited(oldSub?.cancel());
    unawaited(oldInner.dispose());
    if (!_disposed && !_changes.isClosed) {
      _changes.add(nextInner.state);
    }
  }

  TownSave? _latestSaved() {
    if (_pendingExternalSave != null) return _pendingExternalSave;
    final storeSaved = _readSaved();
    final rawNow = _safeRead(saveKey);
    if (_failedWriteSave != null && rawNow == _rawAtFailure) {
      return _failedWriteSave;
    }
    return storeSaved;
  }

  TownSave? _readSaved() {
    final raw = _safeRead(saveKey);
    if (raw == _lastRawSave) return _cachedSaved;
    if (raw == null || raw.isEmpty) {
      _lastRawSave = raw;
      _cachedSaved = null;
      return null;
    }
    final parsed = _tryDecodeSave(raw);
    _lastRawSave = raw;
    _cachedSaved = parsed;
    if (parsed == null) {
      unawaited(_enqueueWrite(() => _writeUnreadableBackupIfAbsent(raw)));
    }
    return parsed;
  }

  TownSave _mergeExternalFlags(TownSave current, TownSave saved) {
    final mergedFlags = <String, Object?>{
      ...current.worldFlags,
      for (final entry in saved.worldFlags.entries)
        if (!entry.key.startsWith('world.')) entry.key: entry.value,
    };
    return TownSave(
      schemaVersion: current.schemaVersion,
      townDay: current.townDay,
      timeBlock: current.timeBlock,
      currentBuildingId: current.currentBuildingId,
      currentRoomId: current.currentRoomId,
      money: current.money,
      slumpLevel: current.slumpLevel,
      ownedHomeItems: current.ownedHomeItems,
      activePlans: current.activePlans,
      appearance: current.appearance,
      dialogueCooldowns: current.dialogueCooldowns,
      worldFlags: mergedFlags,
      normalDailyNeedTarget: current.normalDailyNeedTarget,
      lastRealDayUtc: current.lastRealDayUtc,
    );
  }

  Future<void> _persistSave(TownSave snapshot, {TownSave? fallbackSaved}) {
    return _enqueueWrite(() async {
      final latest = _latestSaved() ?? fallbackSaved;
      final toWrite = latest != null
          ? _mergeExternalFlags(snapshot, latest)
          : snapshot;
      final encoded = jsonEncode(toWrite.toJson());
      final unreadable = _unreadableSaveToBackup();
      if (unreadable != null) {
        await _writeUnreadableBackupIfAbsent(unreadable);
      }
      var ok = false;
      try {
        await _townStore.write(saveKey, encoded);
        ok = _townStore.read(saveKey) == encoded;
      } on Object {
        ok = false;
      }
      if (ok) {
        _lastRawSave = encoded;
        _cachedSaved = toWrite;
        _failedWriteSave = null;
        _rawAtFailure = null;
        _setSaveFailed(false);
      } else {
        _failedWriteSave = toWrite;
        _rawAtFailure = _safeRead(saveKey);
        _setSaveFailed(true);
      }
    });
  }

  Future<T> _enqueueWrite<T>(Future<T> Function() task) {
    final Future<T> next;
    if (_pendingWrites == 0) {
      next = Future<T>.sync(task);
    } else {
      next = _writeQueue.then((_) => task());
    }
    _pendingWrites++;
    final done = next.whenComplete(() {
      _pendingWrites--;
    });
    _writeQueue = done.then<void>((_) {}, onError: (Object _) {});
    return done;
  }

  String? _safeRead(String key) {
    try {
      return _townStore.read(key);
    } on Object {
      return null;
    }
  }

  TownSave? _tryDecodeSave(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      return TownSave.fromJson(decoded);
    } on Object {
      return null;
    }
  }

  String? _unreadableSaveToBackup() {
    final currentRaw = _safeRead(saveKey);
    if (currentRaw == null || currentRaw.isEmpty) return null;
    if (currentRaw == _lastRawSave && _cachedSaved != null) return null;
    if (_tryDecodeSave(currentRaw) != null) return null;
    final existing = _safeRead(unreadableSaveKey);
    if (existing != null && existing.isNotEmpty) return null;
    return currentRaw;
  }

  Future<void> _writeUnreadableBackupIfAbsent(String raw) async {
    if (raw.isEmpty) return;
    final existing = _safeRead(unreadableSaveKey);
    if (existing != null && existing.isNotEmpty) return;
    try {
      await _townStore.write(unreadableSaveKey, raw);
    } on Object {
      // Best-effort backup; never crash read or write path.
    }
  }

  void _recordFailedWrite(String value) {
    final parsed = _tryDecodeSave(value);
    if (parsed != null) {
      _failedWriteSave = parsed;
      _rawAtFailure = _safeRead(saveKey);
    }
    _setSaveFailed(true);
  }

  void _setSaveFailed(bool value) {
    if (_disposed || _saveFailed.value == value) return;
    _saveFailed.value = value;
  }
}
