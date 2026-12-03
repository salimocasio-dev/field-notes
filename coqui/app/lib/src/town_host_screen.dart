/// Primary A1-first Town host screen (`/town`, with optional `?pack=es|fr|ar`)
/// and language pack switcher chrome (`ES` / `FR` / `AR`, `Classic`, `Bench`).
library;

import 'dart:async';

import 'package:app/src/loading.dart';
import 'package:app/src/modules.dart';
import 'package:app/src/platform.dart';
import 'package:app/src/switches.dart';
import 'package:app/src/town_runtime.dart';
import 'package:coqui_content/coqui_content.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/coqui_progress.dart';
import 'package:coqui_scenes/coqui_scenes.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_town/feature_town.dart';
import 'package:material_ui/material_ui.dart';

/// Stable widget keys for [TownHostScreen] and its pack switcher bar.
abstract final class TownHostKeys {
  static const ValueKey<String> screen = ValueKey<String>('town-host-screen');
  static const ValueKey<String> switcherBar = ValueKey<String>(
    'town-pack-switcher',
  );
  static const ValueKey<String> legacyButton = ValueKey<String>(
    'town-open-legacy',
  );
  static const ValueKey<String> benchButton = ValueKey<String>(
    'town-open-bench',
  );

  static ValueKey<String> packButton(String code) =>
      ValueKey<String>('town-pack-$code');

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

/// Primary host surface for Town, loading the active pack (`es`, `fr`, `ar`)
/// directly without fetching legacy `historia/` files.
class TownHostScreen extends StatefulWidget {
  const TownHostScreen({
    super.key,
    required this.platform,
    required this.switches,
    required this.nav,
    required this.rng,
    required this.ensureStorageAndStores,
    this.requestedPackCode,
    this.onOpenLegacyApp,
    this.onOpenBench,
    this.onActiveClipsChanged,
  });

  final AppPlatform platform;
  final AppSwitches switches;
  final AppNavigator nav;
  final Rng rng;
  final Future<({AppStorage storage, ProgressStores stores})> Function()
  ensureStorageAndStores;
  final String? requestedPackCode;
  final VoidCallback? onOpenLegacyApp;
  final VoidCallback? onOpenBench;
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
  String _activePackCode = 'es';
  String? _lastRequestedPackCode;
  bool _lastPersistChoice = false;
  int _generation = 0;
  int _loadTicket = 0;

  _TownLoaded? _loaded;
  Services? _cachedServices;
  TownModule? _cachedTownModule;
  bool? _cachedReduceMotion;

  @override
  void initState() {
    super.initState();
    final initialExplicit = tryNormalizeTownPackCode(widget.requestedPackCode);
    unawaited(
      _loadPack(
        explicitPackCode: initialExplicit,
        persistChoice: initialExplicit != null,
      ),
    );
  }

  @override
  void didUpdateWidget(TownHostScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.requestedPackCode != oldWidget.requestedPackCode) {
      final requested = tryNormalizeTownPackCode(widget.requestedPackCode);
      if (requested != null && requested != _activePackCode) {
        unawaited(_switchToPack(requested));
      }
    }
  }

  @override
  void dispose() {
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
    unawaited(active.clips.stop());
    unawaited(active.engine.dispose());
  }

  Future<void> _switchToPack(String packCode) async {
    if (_phase == _TownHostPhase.ready && _loaded?.packCode == packCode) {
      return;
    }
    _activePackCode = packCode;
    _teardownActiveRuntime();
    _generation++;
    await _loadPack(explicitPackCode: packCode, persistChoice: true);
  }

  Future<void> _loadPack({
    String? explicitPackCode,
    bool persistChoice = false,
  }) async {
    final ticket = ++_loadTicket;
    _lastRequestedPackCode = explicitPackCode;
    _lastPersistChoice = persistChoice;
    if (_phase != _TownHostPhase.loading && mounted) {
      setState(() {
        _phase = _TownHostPhase.loading;
      });
    }

    try {
      final (:storage, :stores) = await widget.ensureStorageAndStores();
      if (!mounted || ticket != _loadTicket) return;

      final explicitNormalized = tryNormalizeTownPackCode(explicitPackCode);
      final prefsStore = storage.space(townPrefsStorageSpace);
      final storedPack = tryNormalizeTownPackCode(
        prefsStore.read(townActivePackKey),
      );
      final storeHint = tryNormalizeTownPackCode(stores.currentLanguageCode);
      final packCode = explicitNormalized ?? storedPack ?? storeHint ?? 'es';
      _activePackCode = packCode;

      if (persistChoice && explicitNormalized != null) {
        try {
          await prefsStore.write(townActivePackKey, packCode);
        } on Object {
          // Best-effort persistence; active pack remains authoritative in memory.
        }
        if (!mounted || ticket != _loadTicket) return;
      }

      final LoadedTownPack pack;
      final customLoader = widget.platform.loadTownPack;
      if (customLoader != null) {
        pack = await customLoader(packCode);
      } else {
        final fetch = widget.platform.townFetch;
        if (fetch == null) {
          throw StateError('No townFetch configured on AppPlatform.');
        }
        pack = await TownPackLoader(fetch).load(packCode);
      }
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
      final clips = widget.platform.clipPlayer(townClipLookup(pack));
      if (!mounted || ticket != _loadTicket) {
        unawaited(clips.stop());
        unawaited(engine.dispose());
        return;
      }

      _teardownActiveRuntime();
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

      setState(() {
        _phase = _TownHostPhase.ready;
      });
    } on Object {
      if (!mounted || ticket != _loadTicket) return;
      setState(() {
        _phase = _TownHostPhase.failed;
      });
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
      speech: p.speech,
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
          ? loaded.storage.space(townPackStorageSpace(loaded.packCode))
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

  Widget _buildSwitcherBar(_TownLoaded loaded) => DecoratedBox(
    key: TownHostKeys.switcherBar,
    decoration: const BoxDecoration(
      color: NocheColors.ground,
      border: Border(bottom: BorderSide(color: NocheColors.line, width: 1)),
    ),
    child: Padding(
      padding: const EdgeInsetsDirectional.symmetric(
        horizontal: NocheSize.grid * 1.5,
        vertical: NocheSize.grid,
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (var i = 0; i < townPackOptions.length; i++) ...[
              if (i > 0) const SizedBox(width: NocheSize.grid),
              () {
                final opt = townPackOptions[i];
                final selected = opt.code == loaded.packCode;
                final semantic = 'Switch Town pack to ${opt.englishName}';
                void onTap() {
                  if (selected) return;
                  unawaited(_switchToPack(opt.code));
                }

                return selected
                    ? NochePill.selected(
                        key: TownHostKeys.packButton(opt.code),
                        label: opt.shortLabel,
                        semanticLabel: semantic,
                        onPressed: onTap,
                      )
                    : NochePill.outline(
                        key: TownHostKeys.packButton(opt.code),
                        label: opt.shortLabel,
                        semanticLabel: semantic,
                        onPressed: onTap,
                      );
              }(),
            ],
            if (widget.onOpenLegacyApp != null) ...[
              const SizedBox(width: NocheSize.grid),
              NochePill.outline(
                key: TownHostKeys.legacyButton,
                label: 'Classic',
                semanticLabel: 'Open Classic app',
                onPressed: widget.onOpenLegacyApp,
              ),
            ],
            if (widget.onOpenBench != null) ...[
              const SizedBox(width: NocheSize.grid),
              NochePill.outline(
                key: TownHostKeys.benchButton,
                label: 'Bench',
                semanticLabel: 'Open Town speed bench',
                onPressed: widget.onOpenBench,
              ),
            ],
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => switch (_phase) {
    _TownHostPhase.loading => const ShellLoading(),
    _TownHostPhase.failed => LoadFailed(
      onRetry: () => unawaited(
        _loadPack(
          explicitPackCode: _lastRequestedPackCode,
          persistChoice: _lastPersistChoice,
        ),
      ),
    ),
    _TownHostPhase.ready => () {
      final loaded = _loaded!;
      final reduce = MediaQuery.disableAnimationsOf(context);
      final services = _servicesFor(loaded, reduce);
      final townTab = _townModule().tab(services)!;
      return ColoredBox(
        key: TownHostKeys.screen,
        color: NocheColors.ground,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Directionality(
              textDirection: TextDirection.ltr,
              child: _buildSwitcherBar(loaded),
            ),
            Expanded(
              child: KeyedSubtree(
                key: TownHostKeys.entryKey(loaded.packCode, _generation),
                child: Builder(builder: townTab.builder),
              ),
            ),
          ],
        ),
      );
    }(),
  };
}
