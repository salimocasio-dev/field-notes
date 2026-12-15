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

typedef _Adopted = ({
  TownSave record,
  bool engineChanged,
  Map<String, Object?> feature,
});

/// Shell [TownEngine] wrapper over [TownWorldEngine] that resolves the A1
/// family house vs. A2 home building and persists the Town save.
///
/// This engine is the one record of the Town save; the store only keeps it.
/// Every key has one owner ([isEngineOwnedFlag]): the world engine owns its
/// own state and `world.*`, `lifeStage`, `movedOut`, `a1Stage`; the feature
/// (through [writeExternalSave]) owns every other world flag. Nothing is
/// merged back from the store after start.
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
    if (saved != null) {
      _featureFlags = _featureFlagsOf(saved);
    }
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

  /// The world flag the character creator sets once the character is made.
  static const String _characterCreatedFlag = 'characterCreated';

  /// Whether the world engine owns the world flag [key]: every `world.*` key
  /// and the life-stage, moved-out and A1-stage flags. Every other key is
  /// owned by the feature that wrote it and kept in [_featureFlags].
  static bool isEngineOwnedFlag(String key) =>
      key.startsWith('world.') ||
      key == kTownLifeStageFlag ||
      key == kTownMovedOutFlag ||
      key == kTownA1StageFlag;

  static Map<String, Object?> _featureFlagsOf(TownSave save) => {
    for (final e in save.worldFlags.entries)
      if (!isEngineOwnedFlag(e.key)) e.key: e.value,
  };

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
  Map<String, Object?> _featureFlags = const {};
  String? _lastRawSave;
  bool _lastRawReadable = false;
  bool _retryPending = false;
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

  /// Waits until no Town save write is queued or running, including writes
  /// queued while it waits. The app's backup awaits it, so no queued write
  /// lands after a backup is made or progress erased.
  Future<void> flushWrites() async {
    Future<void> seen;
    do {
      seen = _writeQueue;
      await seen;
    } while (!identical(seen, _writeQueue) || _pendingWrites > 0);
  }

  /// Whether the Town says the character has been made.
  bool get characterCreated => _featureFlags[_characterCreatedFlag] == true;

  @override
  TownSnapshot get state => _inner.state;

  @override
  Stream<TownSnapshot> get changes => _changes.stream;

  /// The one record: the world engine's own state and engine-owned flags,
  /// plus the feature-owned flags.
  @override
  TownSave exportSave() {
    final inner = _inner.exportSave();
    return TownSave(
      schemaVersion: inner.schemaVersion,
      townDay: inner.townDay,
      timeBlock: inner.timeBlock,
      currentBuildingId: inner.currentBuildingId,
      currentRoomId: inner.currentRoomId,
      money: inner.money,
      slumpLevel: inner.slumpLevel,
      ownedHomeItems: inner.ownedHomeItems,
      activePlans: inner.activePlans,
      appearance: inner.appearance,
      dialogueCooldowns: inner.dialogueCooldowns,
      worldFlags: {
        for (final e in inner.worldFlags.entries)
          if (isEngineOwnedFlag(e.key)) e.key: e.value,
        ..._featureFlags,
      },
      normalDailyNeedTarget: inner.normalDailyNeedTarget,
      lastRealDayUtc: inner.lastRealDayUtc,
    );
  }

  @override
  void loadSave(TownSave save) {
    _featureFlags = _featureFlagsOf(save);
    final desiredHomeId = resolveHomeBuildingId(_pack, _progress, save);
    if (desiredHomeId != _inner.homeBuildingId) {
      _swapInner(desiredHomeId, save);
      return;
    }
    _inner.loadSave(save);
  }

  /// Takes an externally-encoded `town_save` value (for example from the
  /// character creator or world-flag sync) into the one record, then writes
  /// the record, preserving any unreadable save first, verifying read-back,
  /// and updating [saveFailed].
  ///
  /// From a readable value this takes the feature-owned flags (the whole set,
  /// so removals stick) and the values an outside writer may change
  /// (appearance, life stage, moved-out, A1 stage, current building and room).
  /// Every other value is the engine's and is ignored. A value that is not a
  /// readable save is written verbatim.
  ///
  /// A write that moves the learner between life stages is applied only once
  /// its own save is written; if that write throws, the learner stays where
  /// they were.
  ///
  /// Once the character is made, an outside write never changes the A1 stage
  /// (the engine alone computes it), and once it has also moved out, an outside
  /// write cannot change life stage or moved-out back.
  ///
  /// Rethrows if the underlying store throws so callers with their own
  /// error UI keep working.
  Future<void> writeExternalSave(String value) {
    final parsed = _tryDecodeSave(value);
    if (parsed == null) {
      return _enqueueWrite(() => _writeRaw(() => value, rethrowOnError: true));
    }
    final now = _adoptedRecord(parsed, wasCreated: characterCreated);
    if (_isMove(now.record)) {
      // memory takes the move only after its own write; until then it lives in the write
      late TownSave base;
      late _Adopted staged;
      return _enqueueWrite(
        () => _writeRaw(
          () {
            base = exportSave();
            staged = _adoptedRecord(parsed, wasCreated: characterCreated);
            return jsonEncode(staged.record.toJson());
          },
          rethrowOnError: true,
          onWritten: () {
            // what changed while the write was out stays; only the move itself is added
            final current = exportSave();
            final merged = _applyMoveDelta(base, staged.record, current);
            _applyRecord((
              record: merged,
              engineChanged: _engineValuesDiffer(merged, current),
              feature: _featureFlagsOf(merged),
            ));
            if (jsonEncode(current.toJson()) != jsonEncode(base.toJson())) {
              unawaited(_persist(rethrowOnError: false));
            }
          },
        ),
      );
    }
    _applyRecord(now);
    return _persist(rethrowOnError: true);
  }

  // Whether the values an outside writer may change differ between [a] and [b].
  static bool _engineValuesDiffer(TownSave a, TownSave b) =>
      jsonEncode(a.appearance.toJson()) != jsonEncode(b.appearance.toJson()) ||
      a.currentBuildingId != b.currentBuildingId ||
      a.currentRoomId != b.currentRoomId ||
      _stageKeys.any(
        (k) =>
            a.worldFlags.containsKey(k) != b.worldFlags.containsKey(k) ||
            a.worldFlags[k] != b.worldFlags[k],
      );

  static const List<String> _stageKeys = [
    kTownLifeStageFlag,
    kTownMovedOutFlag,
    kTownA1StageFlag,
  ];

  /// [current] with only what the move changed between [base] and [staged]:
  /// life stage, moved-out, A1 stage, appearance, building and room, and the
  /// feature flags it set or removed. Everything else, and every later edit,
  /// stays as [current] has it.
  static TownSave _applyMoveDelta(
    TownSave base,
    TownSave staged,
    TownSave current,
  ) {
    final flags = {...current.worldFlags};
    void follow(String key) {
      final had = base.worldFlags.containsKey(key);
      final has = staged.worldFlags.containsKey(key);
      if (had == has && base.worldFlags[key] == staged.worldFlags[key]) return;
      if (has) {
        flags[key] = staged.worldFlags[key];
      } else {
        flags.remove(key);
      }
    }

    _stageKeys.forEach(follow);
    final feature = {
      ..._featureFlagsOf(base).keys,
      ..._featureFlagsOf(staged).keys,
    };
    feature.forEach(follow);
    final appearanceMoved =
        jsonEncode(base.appearance.toJson()) !=
        jsonEncode(staged.appearance.toJson());
    return TownSave(
      schemaVersion: current.schemaVersion,
      townDay: current.townDay,
      timeBlock: current.timeBlock,
      currentBuildingId: staged.currentBuildingId != base.currentBuildingId
          ? staged.currentBuildingId
          : current.currentBuildingId,
      currentRoomId: staged.currentRoomId != base.currentRoomId
          ? staged.currentRoomId
          : current.currentRoomId,
      money: current.money,
      slumpLevel: current.slumpLevel,
      ownedHomeItems: current.ownedHomeItems,
      activePlans: current.activePlans,
      appearance: appearanceMoved ? staged.appearance : current.appearance,
      dialogueCooldowns: current.dialogueCooldowns,
      worldFlags: flags,
      normalDailyNeedTarget: current.normalDailyNeedTarget,
      lastRealDayUtc: current.lastRealDayUtc,
    );
  }

  // whether [record] moves the learner between life stages
  bool _isMove(TownSave record) {
    final current = _inner.exportSave().worldFlags;
    return record.worldFlags[kTownLifeStageFlag] !=
            current[kTownLifeStageFlag] ||
        record.worldFlags[kTownMovedOutFlag] != current[kTownMovedOutFlag];
  }

  /// The record adopting [parsed] would produce: the current one with the
  /// feature flags of [parsed] and the values an outside writer may change.
  /// Pure; [_applyRecord] applies it.
  _Adopted _adoptedRecord(TownSave parsed, {required bool wasCreated}) {
    final current = exportSave();
    // the engine alone computes a1Stage once the character exists; grow-up is one-way,
    // so a late room save built on an older snapshot must not undo it
    final movedOut =
        current.worldFlags[kTownMovedOutFlag] == true ||
        current.worldFlags[kTownLifeStageFlag] == kTownLifeStageAdult;
    final stageKeys = [
      if (!(wasCreated && movedOut)) ...[kTownLifeStageFlag, kTownMovedOutFlag],
      if (!wasCreated) kTownA1StageFlag,
    ];
    final engineChanged =
        jsonEncode(parsed.appearance.toJson()) !=
            jsonEncode(current.appearance.toJson()) ||
        stageKeys.any((k) => parsed.worldFlags[k] != current.worldFlags[k]) ||
        parsed.currentBuildingId != current.currentBuildingId ||
        parsed.currentRoomId != current.currentRoomId;
    final flags = {...current.worldFlags};
    for (final key in stageKeys) {
      if (parsed.worldFlags.containsKey(key)) {
        flags[key] = parsed.worldFlags[key];
      } else {
        flags.remove(key);
      }
    }
    final feature = _featureFlagsOf(parsed);
    flags.removeWhere((k, _) => !isEngineOwnedFlag(k));
    flags.addAll(feature);
    final record = TownSave(
      schemaVersion: current.schemaVersion,
      townDay: current.townDay,
      timeBlock: current.timeBlock,
      currentBuildingId: parsed.currentBuildingId,
      currentRoomId: parsed.currentRoomId,
      money: current.money,
      slumpLevel: current.slumpLevel,
      ownedHomeItems: current.ownedHomeItems,
      activePlans: current.activePlans,
      appearance: parsed.appearance,
      dialogueCooldowns: current.dialogueCooldowns,
      worldFlags: flags,
      normalDailyNeedTarget: current.normalDailyNeedTarget,
      lastRealDayUtc: current.lastRealDayUtc,
    );
    return (record: record, engineChanged: engineChanged, feature: feature);
  }

  // Takes an adopted record into memory. A change of feature flags alone never reloads the world engine.
  void _applyRecord(_Adopted adopted) {
    _featureFlags = adopted.feature;
    if (!adopted.engineChanged) return;
    final desiredHomeId = resolveHomeBuildingId(
      _pack,
      _progress,
      adopted.record,
    );
    if (desiredHomeId != _inner.homeBuildingId) {
      _swapInner(desiredHomeId, adopted.record);
    } else {
      _inner.loadSave(adopted.record);
    }
  }

  @override
  TownEvent dispatch(TownCommand cmd) {
    final event = _inner.dispatch(cmd);
    final record = exportSave();
    final desiredHomeId = resolveHomeBuildingId(_pack, _progress, record);
    if (_inner.homeBuildingId != desiredHomeId) {
      _swapInner(desiredHomeId, record);
    }
    if (cmd is! UpdateAppearance && (characterCreated || _retryPending)) {
      unawaited(_persist(rethrowOnError: false));
    }
    return event;
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _innerSub?.cancel();
    _innerSub = null;
    await flushWrites();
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

  /// Replaces the world engine with one for [homeId] that starts from [save],
  /// which callers pass as the full record (engine and feature flags).
  void _swapInner(String homeId, TownSave save) {
    final oldInner = _inner;
    final oldSub = _innerSub;
    final nextInner = TownWorldEngine(
      pack: _pack,
      progress: _progress,
      clock: _clock,
      rng: _rng,
      homeBuildingId: homeId,
      initialSave: save,
    );
    _inner = nextInner;
    _innerSub = nextInner.changes.listen(_onInnerChanged);
    unawaited(oldSub?.cancel());
    unawaited(oldInner.dispose());
    if (!_disposed && !_changes.isClosed) {
      _changes.add(nextInner.state);
    }
  }

  TownSave? _readSaved() {
    final raw = _safeRead(saveKey);
    if (raw == null || raw.isEmpty) {
      _lastRawSave = raw;
      _lastRawReadable = false;
      return null;
    }
    final parsed = _tryDecodeSave(raw);
    _lastRawSave = raw;
    _lastRawReadable = parsed != null;
    if (parsed == null) {
      unawaited(_enqueueWrite(() => _writeUnreadableBackupIfAbsent(raw)));
    }
    return parsed;
  }

  /// Queues a write of the record as it is when the write runs.
  Future<void> _persist({required bool rethrowOnError}) => _enqueueWrite(
    () => _writeRaw(
      () => jsonEncode(exportSave().toJson()),
      rethrowOnError: rethrowOnError,
    ),
  );

  // [onWritten] runs once the store took the write without throwing (it stuck or was silently dropped).
  Future<void> _writeRaw(
    String Function() valueOf, {
    required bool rethrowOnError,
    void Function()? onWritten,
  }) async {
    final encoded = valueOf();
    final unreadable = _unreadableSaveToBackup();
    if (unreadable != null) {
      await _writeUnreadableBackupIfAbsent(unreadable);
    }
    try {
      await _townStore.write(saveKey, encoded);
    } on Object {
      _retryPending = true;
      _setSaveFailed(true);
      if (rethrowOnError) rethrow;
      return;
    }
    onWritten?.call();
    if (_safeRead(saveKey) == encoded) {
      _lastRawSave = encoded;
      _lastRawReadable = _tryDecodeSave(encoded) != null;
      _retryPending = false;
      _setSaveFailed(false);
    } else {
      _retryPending = true;
      _setSaveFailed(true);
    }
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
    if (currentRaw == _lastRawSave && _lastRawReadable) return null;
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

  void _setSaveFailed(bool value) {
    if (_disposed || _saveFailed.value == value) return;
    _saveFailed.value = value;
  }
}
