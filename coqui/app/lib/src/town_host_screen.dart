/// The Town host (`#/town`, home): the Town bar over the Town of the app's language.
library;

import 'dart:async';

import 'package:app/src/home_speech.dart';
import 'package:app/src/loading.dart';
import 'package:app/src/modules.dart';
import 'package:app/src/platform.dart';
import 'package:app/src/scoped_clip_player.dart';
import 'package:app/src/shell_names.dart';
import 'package:app/src/switches.dart';
import 'package:app/src/town_bar.dart';
import 'package:app/src/town_runtime.dart';
import 'package:app/src/welcome_once.dart';
import 'package:coqui_content/coqui_content.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/coqui_progress.dart';
import 'package:coqui_scenes/coqui_scenes.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_profile/feature_profile.dart' show WelcomeGate;
import 'package:feature_town/feature_town.dart';
import 'package:material_ui/material_ui.dart';

export 'package:app/src/town_bar.dart' show TownHostKeys;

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
/// with no pack), loaded without fetching anything under `historia/`, with the Town bar over it in every phase and the
/// welcome over both on a first start.
class TownHostScreen extends StatefulWidget {
  const TownHostScreen({
    super.key,
    required this.platform,
    required this.switches,
    required this.nav,
    required this.rng,
    required this.welcome,
    required this.ensureStorageAndStores,
    this.active = true,
    this.requestedPackCode,
    this.onPackRequestApplied,
    this.onActiveClipsChanged,
  });

  final AppPlatform platform;
  final AppSwitches switches;
  final AppNavigator nav;
  final Rng rng;
  final WelcomeOnce welcome;
  final Future<({AppStorage storage, ProgressStores stores, ShellNames names})>
  Function()
  ensureStorageAndStores;

  /// Whether the Town is what shows. It stays alive when it is not.
  final bool active;

  /// The address's `?pack=`: written as the app's language, once.
  final String? requestedPackCode;

  /// [requestedPackCode] has been written: the address can be the Town's again.
  final VoidCallback? onPackRequestApplied;
  final ValueChanged<ClipPlayer?>? onActiveClipsChanged;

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
  ShellNames _names = ShellNames.none;
  late final HomeSpeech _speech = HomeSpeech(widget.platform.speech);
  StreamSubscription<void>? _storesChanges;
  int _generation = 0;
  int _loadTicket = 0;
  bool _createdShown = false;

  _TownLoaded? _loaded;
  Services? _cachedServices;
  TownModule? _cachedTownModule;
  bool? _cachedReduceMotion;

  @override
  void initState() {
    super.initState();
    _speech.active = widget.active;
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
    final active = _loaded;
    if (active == null) return;
    _loaded = null;
    _cachedServices = null;
    _cachedReduceMotion = null;
    widget.onActiveClipsChanged?.call(null);
    _speech.abort();
    unawaited(active.clips.stop());
    unawaited(active.engine.dispose());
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

  Future<void> _loadPack() async {
    final ticket = ++_loadTicket;
    if (_stores != null && mounted) {
      setState(() => _phase = _TownHostPhase.loading);
    } else {
      _phase = _TownHostPhase.loading;
    }

    try {
      final (:storage, :stores, :names) = await widget.ensureStorageAndStores();
      if (!mounted || ticket != _loadTicket) return;
      _stores = stores;
      _names = names;
      _applyRequest();
      _storesChanges ??= stores.changes.listen(_onStoresChanged);

      final packCode = _packOf(stores);
      // the bar shows, with its language, while the pack loads
      setState(() {
        _activePackCode = packCode;
        _phase = _TownHostPhase.loading;
      });

      final pack = await widget.platform.loadPack(packCode);
      if (!mounted || ticket != _loadTicket) return;

      final storeLang = storeLanguageForPack(packCode, pack.language);
      final progress = stores.forLanguage(storeLang);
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
      widget.onActiveClipsChanged?.call(clips);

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
    final services = Services(
      progress: loaded.progress,
      course: TownCourseCatalogAdapter(loaded.pack),
      clips: loaded.clips,
      speech: _speech,
      call: const TownNoOpCallSession(),
      nav: widget.nav,
      clock: p.clock,
      rng: widget.rng,
      haptics: p.haptics,
      info: p.info,
      pictures: ScenePictures(
        pairs: const {},
        bundle: p.bundle,
        still: reduceMotion,
      ),
      storage: (space) => space == townPrefsStorageSpace
          ? _NotifyingStore(
              loaded.storage.space(townPackStorageSpace(loaded.packCode)),
              _onTownSaved,
            )
          : loaded.storage.space(space),
      reduceMotion: reduceMotion,
      entitlements: p.entitlements,
      progressStores: loaded.stores,
      townEngine: loaded.engine,
      townPack: loaded.pack,
    );
    _cachedServices = services;
    _cachedReduceMotion = reduceMotion;
    return services;
  }

  TownModule _townModule() {
    final cached = _cachedTownModule;
    if (cached != null) return cached;
    final modules = coquiModules(
      switches: widget.switches,
      bookImageUrl: (_) => '',
      entitlements: widget.platform.entitlements,
    );
    return _cachedTownModule = modules.whereType<TownModule>().single;
  }

  // The bar over [surface].
  Widget _underBar(Widget surface) {
    final loaded = _loaded;
    return ColoredBox(
      color: NocheColors.ground,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TownBar(
            packCode: _activePackCode,
            language: loaded == null
                ? Language.spanish
                : storeLanguageForPack(loaded.packCode, loaded.pack.language),
            names: _names,
            onLanguage: (code) => _stores?.currentLanguageCode = code,
            onPart: (route) {
              widget.platform.haptics.tick();
              widget.nav.go(route);
            },
          ),
          Expanded(child: surface),
        ],
      ),
    );
  }

  Widget _buildPhase(BuildContext context) {
    switch (_phase) {
      case _TownHostPhase.loading:
        // until the storage is open the app's language is not known
        if (_stores == null) return const ShellLoading();
        return _underBar(const ShellLoading());
      case _TownHostPhase.failed:
        return _underBar(LoadFailed(onRetry: () => unawaited(_loadPack())));
      case _TownHostPhase.ready:
        final loaded = _loaded!;
        final reduce = MediaQuery.disableAnimationsOf(context);
        final services = _servicesFor(loaded, reduce);
        final townTab = _townModule().tab(services)!;
        return KeyedSubtree(
          key: TownHostKeys.screen,
          child: WelcomeGate(
            key: ValueKey('town-welcome:${loaded.packCode}:$_generation'),
            services: services,
            child: _underBar(
              KeyedSubtree(
                key: TownHostKeys.entryKey(loaded.packCode, _generation),
                child: Builder(builder: townTab.builder),
              ),
            ),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final loaded = _loaded;
    _createdShown =
        _phase != _TownHostPhase.ready ||
        loaded == null ||
        loaded.engine.characterCreated;
    // On the first run the phone's back does not quit the app. No callback:
    // the Town answers its own steps back.
    return PopScope(
      canPop: !widget.active || _createdShown,
      child: _buildPhase(context),
    );
  }
}

/// A [KeyValueStore] that says when it has been written.
class _NotifyingStore implements KeyValueStore {
  const _NotifyingStore(this._inner, this._written);

  final KeyValueStore _inner;
  final VoidCallback _written;

  @override
  String? read(String key) => _inner.read(key);

  @override
  Future<void> write(String key, String value) async {
    await _inner.write(key, value);
    _written();
  }
}
