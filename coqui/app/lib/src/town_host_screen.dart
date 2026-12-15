/// The Town host (`#/town`, home): the Town of the app's language, what the centre tab shows, with the home chips
/// over its top.
library;

import 'dart:async';

import 'package:app/src/home_chips.dart';
import 'package:app/src/home_speech.dart';
import 'package:app/src/loading.dart';
import 'package:app/src/platform.dart';
import 'package:app/src/shared_services.dart';
import 'package:app/src/scoped_clip_player.dart';
import 'package:app/src/switches.dart';
import 'package:app/src/town_runtime.dart';
import 'package:app/src/welcome_once.dart';
import 'package:app/src/wording.dart';
import 'package:coqui_content/coqui_content.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/coqui_progress.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_town/feature_town.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

/// Stable widget keys for the Town host.
abstract final class TownHostKeys {
  /// What the host shows once the Town is ready.
  static const ValueKey<String> screen = ValueKey<String>('town-host-screen');

  /// Shown over the Town while writes to `town_save` are failing.
  static const ValueKey<String> saveFailedBanner = ValueKey<String>(
    'town-save-failed-banner',
  );

  static ValueKey<String> entryKey(String packCode, int generation) =>
      ValueKey<String>('town-entry:$packCode:$generation');
}

enum _TownHostPhase { loading, failed, ready }

typedef _TownLoaded = ({
  String packCode,
  LoadedTownPack pack,
  PalabrasStore progress,
  ProgressStores stores,
  AppStorage storage,
  AppTownEngine engine,
  ClipPlayer clips,
});

/// Home. The Town of the app's language (`stores.currentLanguageCode`, the only record of it; Spanish for a language
/// with no pack), loaded without fetching anything under `historia/`. In every phase it fills the tab, behind the
/// floating bar, with [chips] over its top. While a Town room fills home (`Services.onTownRoomModeChanged`), the chips
/// and the clearances for them and for the bar are dropped.
class TownHostScreen extends StatefulWidget {
  const TownHostScreen({
    super.key,
    required this.platform,
    required this.switches,
    required this.nav,
    required this.rng,
    required this.welcome,
    required this.ensureStorageAndStores,
    required this.chips,
    this.loadPack,
    this.quietLoading = false,
    this.active = true,
    this.requestedPackCode,
    this.onPackRequestApplied,
    this.onActiveClipsChanged,
    this.onActiveEngineChanged,
    this.onRoomModeChanged,
    this.onCreatingCharacterChanged,
    this.saveDrains,
  });

  final AppPlatform platform;

  /// Where a retiring engine's save drain is recorded. Null: the host keeps its own.
  final TownSaveDrains? saveDrains;
  final AppSwitches switches;
  final AppNavigator nav;
  final Rng rng;
  final WelcomeOnce welcome;
  final Future<({AppStorage storage, ProgressStores stores})> Function()
  ensureStorageAndStores;

  /// Drawn over the top of the Town, in every phase, except while a room fills home.
  final Widget chips;

  /// Loads a Town pack by code; the app's one cache of them. Null: [AppPlatform.loadPack].
  final Future<LoadedTownPack> Function(String packCode)? loadPack;

  /// Whether the loading phase shows the ground alone, no dots and no line: the welcome is over the Town and would
  /// slice a line of its own at its top edge.
  final bool quietLoading;

  /// Whether the Town is what shows. It stays alive when it is not.
  final bool active;

  /// The address's `?pack=`: written as the app's language, once.
  final String? requestedPackCode;

  /// [requestedPackCode] has been written: the address can be the Town's again.
  final VoidCallback? onPackRequestApplied;
  final ValueChanged<ClipPlayer?>? onActiveClipsChanged;

  /// The engine of the Town that is loaded and ready, or null when there is none (torn down, reloading). Like
  /// [onActiveClipsChanged] it may report from initState, build or dispose, so it only keeps what it is given. The
  /// app's backup awaits its `flushWrites`.
  final ValueChanged<AppTownEngine?>? onActiveEngineChanged;

  /// Called when a Town room starts or stops filling home (the shell hides its bar then).
  final ValueChanged<bool>? onRoomModeChanged;

  /// Called when the first-run character creator starts or stops filling home: from the Town being ready with no
  /// character made until the learner's Start saves one. The shell hides its bar then.
  final ValueChanged<bool>? onCreatingCharacterChanged;

  /// Active [Services] wired into the mounted Town host, or `null` while loading/failed.
  @visibleForTesting
  static Services? debugServicesOf(BuildContext context) =>
      context.findAncestorStateOfType<_TownHostScreenState>()?._cachedServices;

  @override
  State<TownHostScreen> createState() => _TownHostScreenState();
}

class _TownHostScreenState extends State<TownHostScreen> {
  _TownHostPhase _phase = _TownHostPhase.loading;
  String _activePackCode = Language.spanish.code;
  String? _request;
  ProgressStores? _stores;
  late final HomeSpeech _speech = HomeSpeech(widget.platform.speech);
  StreamSubscription<void>? _storesChanges;
  int _generation = 0;
  int _loadTicket = 0;
  bool _createdShown = false;
  bool _reportedCreating = false;
  bool _inRoom = false;
  bool? _pendingRoomMode;
  // a load has been started in this host before the current one (even if that one is still in flight): a later load (a
  // language switch, a retry) shows the dots from its first frame, with no silent delay
  bool _loadStartedBefore = false;

  _TownLoaded? _loaded;
  late final TownSaveDrains _drains = widget.saveDrains ?? TownSaveDrains();
  Services? _cachedServices;
  TownModule? _cachedTownModule;
  bool? _cachedReduceMotion;

  // The Town's own voice: the platform's, silenced while the Town is not shown. None without a platform voice.
  _TownPhoneVoice? _townVoice;

  @override
  void initState() {
    super.initState();
    _speech.active = widget.active;
    final voice = widget.platform.phoneVoice;
    if (voice != null) _townVoice = _TownPhoneVoice(voice, widget.active);
    _request = tryNormalizeTownPackCode(widget.requestedPackCode);
    unawaited(_loadPack());
  }

  @override
  void didUpdateWidget(TownHostScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    _speech.active = widget.active;
    if (oldWidget.active && !widget.active) {
      final clips = _loaded?.clips;
      if (clips != null) unawaited(clips.stop());
      _townVoice?.deactivate();
    } else if (!oldWidget.active && widget.active) {
      _townVoice?.activate();
    }
    if (widget.requestedPackCode != oldWidget.requestedPackCode) {
      final requested = tryNormalizeTownPackCode(widget.requestedPackCode);
      if (requested != null) {
        _request = requested;
        // after this build: writing it reloads the Town
        scheduleMicrotask(_applyRequest);
      }
    }
  }

  @override
  void dispose() {
    unawaited(_storesChanges?.cancel());
    _teardownActiveRuntime();
    super.dispose();
  }

  void _teardownActiveRuntime() {
    _townVoice?.deactivate();
    final active = _loaded;
    if (active == null) return;
    _loaded = null;
    _cachedServices = null;
    _cachedReduceMotion = null;
    widget.onActiveClipsChanged?.call(null);
    widget.onActiveEngineChanged?.call(null);
    _speech.abort();
    unawaited(active.clips.stop());
    _drains.track(active.packCode, active.engine.dispose());
  }

  // The app's language as a pack: Spanish for one with no pack, and nothing is
  // written for it.
  String _packOf(ProgressStores stores) =>
      tryNormalizeTownPackCode(stores.currentLanguageCode) ??
      Language.spanish.code;

  void _applyRequest() {
    final stores = _stores;
    final request = _request;
    if (!mounted || stores == null || request == null) return;
    _request = null;
    // the Spanish it replaces was the language before: its finished welcome
    // goes with it, even when `?pack=` is what the app started on
    if (_packOf(stores) == Language.spanish.code) {
      widget.welcome.loaded(stores.forLanguage(Language.spanish));
    }
    stores.currentLanguageCode = request;
    widget.onPackRequestApplied?.call();
  }

  void _onStoresChanged(void _) {
    final stores = _stores;
    if (!mounted || stores == null) return;
    if (_packOf(stores) == _activePackCode) return;
    _activePackCode = _packOf(stores);
    _teardownActiveRuntime();
    _generation++;
    unawaited(_loadPack());
  }

  // The Town may report from initState, build or dispose: in a frame it waits
  // for the frame's end.
  void _reportRoomMode(bool inRoom) {
    final binding = SchedulerBinding.instance;
    if (binding.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      final waiting = _pendingRoomMode != null;
      _pendingRoomMode = inRoom;
      if (!waiting) binding.addPostFrameCallback((_) => _flushRoomMode());
    } else {
      _applyRoomMode(inRoom);
    }
  }

  void _flushRoomMode() {
    final pending = _pendingRoomMode;
    _pendingRoomMode = null;
    if (pending != null) _applyRoomMode(pending);
  }

  void _applyRoomMode(bool inRoom) {
    if (!mounted || inRoom == _inRoom) return;
    setState(() => _inRoom = inRoom);
    widget.onRoomModeChanged?.call(inRoom);
  }

  Future<void> _loadPack() async {
    final ticket = ++_loadTicket;
    if (ticket > 1) _loadStartedBefore = true;
    // a reload, retry or language switch never leaves a room open
    _reportRoomMode(false);
    if (_stores != null && mounted) {
      setState(() => _phase = _TownHostPhase.loading);
    } else {
      _phase = _TownHostPhase.loading;
    }

    try {
      final (:storage, :stores) = await widget.ensureStorageAndStores();
      if (!mounted || ticket != _loadTicket) return;
      _stores = stores;
      _applyRequest();
      _storesChanges ??= stores.changes.listen(_onStoresChanged);

      final packCode = _packOf(stores);
      setState(() {
        _activePackCode = packCode;
        _phase = _TownHostPhase.loading;
      });

      final pack = await (widget.loadPack ?? widget.platform.loadPack)(
        packCode,
      );
      if (!mounted || ticket != _loadTicket) return;

      final storeLang = storeLanguageForPack(packCode, pack.language);
      final progress = stores.forLanguage(storeLang);
      // old Town records saved under item ids become the word itself, before
      // the engine, the welcome or any tab reads this store
      mergeTownItemIdWords(pack, progress);
      // the old engine for this pack finishes its saves before a new one reads the store
      if (_loaded?.packCode == packCode) _teardownActiveRuntime();
      await _drains.forPack(packCode);
      if (!mounted || ticket != _loadTicket) return;
      final townStore = storage.space(townPackStorageSpace(packCode));
      final engine = AppTownEngine(
        pack: pack,
        progress: progress,
        clock: widget.platform.clock,
        rng: widget.rng,
        townStore: townStore,
      );
      final playerOf = widget.platform.townClipPlayer;
      // scoped: on the web every player shares one cache of sounds by clip id
      final clips = ScopedClipPlayer(
        scope: 'town-$packCode',
        clipInfo: townClipLookup(pack),
        create: (lookup) => playerOf == null
            ? widget.platform.clipPlayer(lookup)
            : playerOf(packCode, lookup),
      );

      _teardownActiveRuntime();
      // before the welcome looks at this language's store
      widget.welcome.loaded(progress);
      _loaded = (
        packCode: packCode,
        pack: pack,
        progress: progress,
        stores: stores,
        storage: storage,
        engine: engine,
        clips: clips,
      );
      _cachedServices = null;
      _cachedReduceMotion = null;
      if (widget.active) _townVoice?.activate();
      widget.onActiveClipsChanged?.call(clips);
      widget.onActiveEngineChanged?.call(engine);

      setState(() => _phase = _TownHostPhase.ready);
    } on Object {
      if (!mounted || ticket != _loadTicket) return;
      setState(() => _phase = _TownHostPhase.failed);
    }
  }

  // The creator saves the character through the Town's space: from then on the
  // phone's back may leave the app.
  void _onTownSaved() {
    final loaded = _loaded;
    if (mounted &&
        loaded != null &&
        loaded.engine.characterCreated != _createdShown) {
      setState(() {});
    }
  }

  Services _servicesFor(_TownLoaded loaded, bool reduceMotion) {
    final existing = _cachedServices;
    if (existing != null && _cachedReduceMotion == reduceMotion) {
      return existing;
    }
    final p = widget.platform;
    final services = appServices(
      platform: p,
      progress: loaded.progress,
      course: TownCourseCatalogAdapter(loaded.pack),
      clips: loaded.clips,
      speech: _speech,
      call: const TownNoOpCallSession(),
      nav: widget.nav,
      rng: widget.rng,
      storage: (space) => space == townPrefsStorageSpace
          ? _TownSpaceStore(
              loaded.storage.space(townPackStorageSpace(loaded.packCode)),
              loaded.engine,
              _onTownSaved,
            )
          : loaded.storage.space(space),
      reduceMotion: reduceMotion,
      progressStores: loaded.stores,
      townEngine: loaded.engine,
      townPack: loaded.pack,
      onTownRoomModeChanged: _reportRoomMode,
      phoneVoice: _townVoice,
    );
    _cachedServices = services;
    _cachedReduceMotion = reduceMotion;
    return services;
  }

  TownModule _townModule() => _cachedTownModule ??= const TownModule();

  Widget _buildPhase(BuildContext context) {
    switch (_phase) {
      case _TownHostPhase.loading:
        if (widget.quietLoading) {
          return const ColoredBox(color: NocheColors.ground);
        }
        return _loadStartedBefore
            ? const ShellLoading.part()
            : const ShellLoading();
      case _TownHostPhase.failed:
        return LoadFailed(onRetry: () => unawaited(_loadPack()));
      case _TownHostPhase.ready:
        final loaded = _loaded!;
        final reduce = MediaQuery.disableAnimationsOf(context);
        final services = _servicesFor(loaded, reduce);
        final townTab = _townModule().tab(services)!;
        return KeyedSubtree(
          key: TownHostKeys.screen,
          child: KeyedSubtree(
            key: TownHostKeys.entryKey(loaded.packCode, _generation),
            child: Builder(builder: townTab.builder),
          ),
        );
    }
  }

  // [surface] fills the tab and paints to its edges; the padding it is told of
  // keeps its controls clear of the chips over it and of the bar under it. While
  // a room fills home ([inRoom]) the chips and both clearances are dropped. While
  // the first-run character creator fills home ([creating]) the bar is hidden, so
  // only its bottom clearance is dropped; the chips and their clearance stay.
  Widget _frame(
    BuildContext context,
    Widget surface, {
    required bool inRoom,
    required bool creating,
  }) {
    final media = MediaQuery.of(context);
    final padding = inRoom
        ? media.padding
        : media.padding.copyWith(
            top: media.padding.top + homeChipsClearance,
            bottom: creating
                ? media.padding.bottom
                : media.padding.bottom + NocheSize.aboveTabBar,
          );
    final engine = _phase == _TownHostPhase.ready ? _loaded?.engine : null;
    return ColoredBox(
      color: NocheColors.ground,
      child: Stack(
        fit: StackFit.expand,
        children: [
          MediaQuery(
            data: media.copyWith(padding: padding),
            child: surface,
          ),
          if (!inRoom)
            PositionedDirectional(
              top: 0,
              start: 0,
              end: 0,
              child: SafeArea(bottom: false, child: widget.chips),
            ),
          if (engine != null)
            PositionedDirectional(
              top: 0,
              start: 0,
              end: 0,
              child: IgnorePointer(
                child: ValueListenableBuilder<bool>(
                  valueListenable: engine.saveFailed,
                  builder: (context, failed, _) {
                    if (!failed) return const SizedBox.shrink();
                    return SafeArea(
                      bottom: false,
                      child: Padding(
                        padding: EdgeInsetsDirectional.fromSTEB(
                          NocheSize.grid * 2,
                          inRoom ? NocheSize.grid : homeChipsClearance,
                          NocheSize.grid * 2,
                          0,
                        ),
                        child: Semantics(
                          liveRegion: true,
                          container: true,
                          child: NocheCard(
                            key: TownHostKeys.saveFailedBanner,
                            variant: NocheCardVariant.highlight,
                            padding: const EdgeInsetsDirectional.symmetric(
                              horizontal: NocheSize.grid * 2,
                              vertical: NocheSize.grid,
                            ),
                            child: Text(
                              townSaveFailedLine,
                              style: NocheType.bodySmall.copyWith(
                                color: NocheColors.text,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loaded = _loaded;
    _createdShown =
        _phase != _TownHostPhase.ready ||
        loaded == null ||
        loaded.engine.characterCreated;
    final creating = _phase == _TownHostPhase.ready && !_createdShown;
    if (creating != _reportedCreating) {
      _reportedCreating = creating;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _reportedCreating != creating) return;
        widget.onCreatingCharacterChanged?.call(creating);
      });
    }
    // On the first run the phone's back does not quit the app. No callback:
    // the Town answers its own steps back.
    return PopScope(
      canPop: !widget.active || _createdShown,
      child: _frame(
        context,
        _buildPhase(context),
        inRoom: _phase == _TownHostPhase.ready && _inRoom,
        creating: creating,
      ),
    );
  }
}

/// The Town's storage space: routes `town_save` writes through [AppTownEngine]
/// so unreadable saves are preserved and failed writes flip `saveFailed`, and
/// notifies the host after each write.
class _TownSpaceStore implements KeyValueStore {
  const _TownSpaceStore(this._inner, this._engine, this._written);

  final KeyValueStore _inner;
  final AppTownEngine _engine;
  final VoidCallback _written;

  @override
  String? read(String key) => _inner.read(key);

  @override
  Future<void> write(String key, String value) async {
    if (key == AppTownEngine.saveKey) {
      await _engine.writeExternalSave(value);
    } else {
      await _inner.write(key, value);
    }
    _written();
  }
}

/// The platform's [PhoneVoice] for the Town only: once the Town is not shown it
/// says nothing, and stops what it was saying, but never stops another
/// screen's speech.
class _TownPhoneVoice implements PhoneVoice {
  _TownPhoneVoice(this._inner, this._active);

  final PhoneVoice _inner;
  bool _active;
  int _inFlight = 0;

  @override
  bool canSpeak(String locale) => _inner.canSpeak(locale);

  @override
  Future<bool> speak(String text, {required String locale}) {
    if (!_active) return Future.value(false);
    _inFlight++;
    return _inner.speak(text, locale: locale).whenComplete(() => _inFlight--);
  }

  @override
  // only its own speech: the voice is shared, and another screen may be speaking
  Future<void> stop() => _inFlight > 0 ? _inner.stop() : Future<void>.value();

  void deactivate() {
    _active = false;
    if (_inFlight > 0) unawaited(_inner.stop());
  }

  void activate() => _active = true;
}
