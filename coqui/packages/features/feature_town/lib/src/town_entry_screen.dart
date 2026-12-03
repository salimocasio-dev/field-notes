import 'dart:async';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_town/src/character_creator_screen.dart';
import 'package:feature_town/src/character_preview_stage.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/town_a1_layer.dart';
import 'package:feature_town/src/town_map_screen.dart';
import 'package:feature_town/src/town_room_screen.dart';
import 'package:feature_town/src/town_room_visual_cache.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/wording.dart';
import 'package:material_ui/material_ui.dart';

enum _TownEntryMode {
  firstCreator,
  room,
  map,
  editCreator,
  growUpSendOff,
  growUpCreator,
}

/// Entry screen for the Town tab: launches the Character Creator on first
/// entry, orchestrates the A1 Kid -> A2 Adult Grow-Up sequence, and shows the
/// playable room / map views once saved.
class TownEntryScreen extends StatefulWidget {
  const TownEntryScreen({
    super.key,
    required this.services,
    this.spritePack,
    this.roomCache,
    this.onFrameRendered,
  });

  static const Key homeScreenKey = ValueKey<String>('town_home_entry_screen');
  static const Key closetButtonKey = ValueKey<String>(
    'town_mirror_closet_button',
  );
  static const Key growUpSendOffKey = ValueKey<String>('town_grow_up_send_off');
  static const Key growUpContinueKey = ValueKey<String>(
    'town_grow_up_continue',
  );

  final Services services;
  final CreatorSpritePack? spritePack;
  final TownRoomVisualCache? roomCache;
  final ValueChanged<Uint32List>? onFrameRendered;

  @override
  State<TownEntryScreen> createState() => _TownEntryScreenState();
}

class _TownEntryScreenState extends State<TownEntryScreen> {
  late _TownEntryMode _mode;
  late CharacterAppearance _appearance;
  TownSave? _latestSave;
  late String _lifeStage;
  bool _growUpHandledInSession = false;
  StreamSubscription<TownSnapshot>? _engineSub;
  CreatorSpritePack? _spritePack;
  bool? _quietModeOverride;
  late final TownRoomVisualCache _ownedRoomCache = TownRoomVisualCache();
  TownPlan? _pendingArrivalPlan;

  TownRoomVisualCache get _effectiveRoomCache =>
      widget.roomCache ?? _ownedRoomCache;

  @override
  void initState() {
    super.initState();
    final store = widget.services.storage(TownSaveStore.storageSpace);
    final saved = TownSaveStore.read(store);
    _latestSave = saved;
    final engine = widget.services.townEngine;
    final initialLevel = engine?.state.learnerLevel ?? CefrLevel.a1;
    _lifeStage = TownSaveStore.lifeStageOf(saved, fallbackLevel: initialLevel);

    if (saved != null) {
      engine?.loadSave(saved);
      _appearance = CreatorCatalog.normalizeAppearance(saved.appearance);
    } else {
      _appearance = CreatorCatalog.normalizeAppearance(
        engine?.state.appearance ??
            CreatorCatalog.defaultAppearanceForLevel(initialLevel),
      );
    }

    if (!TownSaveStore.hasCreatedCharacter(saved)) {
      _mode = _TownEntryMode.firstCreator;
    } else if (engine != null &&
        TownA1Layer.shouldTriggerGrowUp(
          snapshot: engine.state,
          progress: widget.services.progress,
          save: saved,
          alreadyHandledInSession: _growUpHandledInSession,
        )) {
      _mode = _TownEntryMode.growUpSendOff;
    } else {
      _mode = _TownEntryMode.room;
    }

    _engineSub = engine?.changes.listen(_handleEngineSnapshot);

    _spritePack = widget.spritePack;
    if (_spritePack == null) {
      CreatorSpritePack.load().then((pack) {
        if (!mounted || _spritePack != null) return;
        setState(() => _spritePack = pack);
      });
    }
  }

  @override
  void didUpdateWidget(TownEntryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.services.townEngine, widget.services.townEngine)) {
      _engineSub?.cancel();
      _engineSub = widget.services.townEngine?.changes.listen(
        _handleEngineSnapshot,
      );
    }
    if (!identical(oldWidget.spritePack, widget.spritePack) &&
        widget.spritePack != null) {
      _spritePack = widget.spritePack;
    }
  }

  @override
  void dispose() {
    _engineSub?.cancel();
    super.dispose();
  }

  void _handleEngineSnapshot(TownSnapshot next) {
    if (!mounted) return;
    if ((_mode == _TownEntryMode.room || _mode == _TownEntryMode.map) &&
        TownA1Layer.shouldTriggerGrowUp(
          snapshot: next,
          progress: widget.services.progress,
          save: _latestSave,
          alreadyHandledInSession: _growUpHandledInSession,
        )) {
      setState(() {
        _mode = _TownEntryMode.growUpSendOff;
      });
    }
  }

  void _handleCreatorSaved(CharacterAppearance savedAppearance) {
    final saved = TownSaveStore.read(
      widget.services.storage(TownSaveStore.storageSpace),
    );
    final level =
        widget.services.townEngine?.state.learnerLevel ?? CefrLevel.a1;
    setState(() {
      _latestSave = saved;
      _lifeStage = TownSaveStore.lifeStageOf(saved, fallbackLevel: level);
      _appearance = savedAppearance;
      _mode = _TownEntryMode.room;
    });
  }

  Future<void> _handleGrowUpSaved(
    CharacterAppearance savedAdultAppearance,
  ) async {
    final engine = widget.services.townEngine;
    final pack = widget.services.townPack;
    final store = widget.services.storage(TownSaveStore.storageSpace);

    var resolvedBuildingId = engine?.state.currentBuildingId;
    var resolvedRoomId = engine?.state.currentRoomId;

    if (pack != null &&
        pack.layout.buildingById('home') != null &&
        engine != null &&
        engine.state.currentBuildingId != 'home') {
      final homeLayout = TownRoomVisualCache.resolveRoomLayout(pack, 'home');
      if (homeLayout != null) {
        _effectiveRoomCache.prebake(
          layout: homeLayout,
          pack: pack,
          isHomeBuilding: true,
        );
      }
      final event = engine.dispatch(const TravelTo('home'));
      if (event is TownTravelledEvent) {
        resolvedBuildingId = event.toBuildingId;
        if (event.roomId.isNotEmpty) {
          resolvedRoomId = event.roomId;
        }
      } else {
        resolvedBuildingId = engine.state.currentBuildingId;
        resolvedRoomId = engine.state.currentRoomId;
      }
    }

    final persisted = await TownSaveStore.persistAppearance(
      store: store,
      appearance: savedAdultAppearance,
      engine: engine,
      clock: widget.services.clock,
      lifeStage: TownSaveStore.lifeStageAdult,
      movedOut: true,
      currentBuildingId: resolvedBuildingId,
      currentRoomId: resolvedRoomId,
    );
    if (!mounted) return;
    setState(() {
      _latestSave = persisted;
      _appearance = savedAdultAppearance;
      _lifeStage = TownSaveStore.lifeStageAdult;
      _growUpHandledInSession = true;
      _mode = _TownEntryMode.room;
    });
  }

  Widget _buildGrowUpSendOffScreen() {
    final pack = widget.services.townPack;
    final engine = widget.services.townEngine;
    final currentBuildingId = engine?.state.currentBuildingId;
    final gatheredNpcs = <TownNpc>[
      if (pack != null) ...[
        for (final npc in pack.npcs.values)
          if (npc.homeBuildingId == currentBuildingId ||
              npc.id == TownA1Layer.findCompanionNpc(pack)?.id)
            npc,
      ],
    ]..sort((a, b) => a.id.compareTo(b.id));

    String? sendOffLine;
    if (pack != null) {
      for (final rule in pack.dialogueRules) {
        if (rule.criteria['event'] == 'grow_up_sendoff') {
          sendOffLine = rule.template;
          break;
        }
      }
    }

    final dir = pack?.language.direction.textDirection ?? TextDirection.ltr;
    final script = pack?.language.script ?? 'Latn';
    final locale = pack != null ? Locale(pack.language.code) : null;

    return ColoredBox(
      key: TownEntryScreen.growUpSendOffKey,
      color: NocheColors.ground,
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 20, 16, 24),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: (constraints.maxHeight - 44).clamp(0.0, 2000.0),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        TownWording.growUpTitle,
                        style: NocheType.pageTitle.copyWith(
                          color: NocheColors.text,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        TownWording.growUpSubtitle,
                        style: NocheType.bodySmall.copyWith(
                          color: NocheColors.label,
                        ),
                      ),
                      const SizedBox(height: 16),
                      CharacterPreviewStage(
                        appearance: _appearance,
                        direction: CreatorDirection.front,
                        pose: CreatorPose.idle,
                        spritePack: _spritePack,
                        showControls: false,
                        reduceMotion: widget.services.reduceMotion,
                        onFrameRendered: widget.onFrameRendered,
                      ),
                      if (gatheredNpcs.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final npc in gatheredNpcs)
                              Container(
                                padding: const EdgeInsetsDirectional.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: NocheColors.panel,
                                  borderRadius: BorderRadius.circular(
                                    NocheSize.chipRadius,
                                  ),
                                  border: Border.all(
                                    color: NocheColors.line,
                                    width: 1,
                                  ),
                                ),
                                child: Text(
                                  npc.name,
                                  textDirection: dir,
                                  locale: locale,
                                  style: NocheType.forScript(
                                    NocheType.labelStrong,
                                    script,
                                  ).copyWith(color: NocheColors.text),
                                ),
                              ),
                          ],
                        ),
                      ],
                      if (sendOffLine != null && sendOffLine.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        LessonSpeechBubble(
                          text: sendOffLine,
                          textDirection: dir,
                          script: script,
                          locale: locale,
                          tailSide: BubbleTailSide.none,
                          dark: true,
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 20),
                  NochePrimaryButton(
                    key: TownEntryScreen.growUpContinueKey,
                    label: TownWording.growUpChooseOutfitButton,
                    onPressed: () =>
                        setState(() => _mode = _TownEntryMode.growUpCreator),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final engine = widget.services.townEngine;
    switch (_mode) {
      case _TownEntryMode.firstCreator:
        return CharacterCreatorScreen(
          services: widget.services,
          initialAppearance: _appearance,
          isEditMode: false,
          spritePack: _spritePack,
          onSaved: _handleCreatorSaved,
          onFrameRendered: widget.onFrameRendered,
        );
      case _TownEntryMode.editCreator:
        return CharacterCreatorScreen(
          services: widget.services,
          learnerLevel:
              engine?.state.learnerLevel ??
              (_lifeStage == TownSaveStore.lifeStageAdult
                  ? CefrLevel.a2
                  : CefrLevel.a1),
          initialAppearance: _appearance,
          isEditMode: true,
          spritePack: _spritePack,
          onSaved: _handleCreatorSaved,
          onBack: () => setState(() => _mode = _TownEntryMode.room),
          onFrameRendered: widget.onFrameRendered,
        );
      case _TownEntryMode.growUpSendOff:
        return _buildGrowUpSendOffScreen();
      case _TownEntryMode.growUpCreator:
        final engineLevel = engine?.state.learnerLevel ?? CefrLevel.a2;
        final adultLevel = engineLevel.index >= CefrLevel.a2.index
            ? engineLevel
            : CefrLevel.a2;
        return CharacterCreatorScreen(
          services: widget.services,
          learnerLevel: adultLevel,
          initialAppearance: CreatorCatalog.transitionKidToAdultAppearance(
            _appearance,
          ),
          isEditMode: false,
          isGrowUpTransition: true,
          persistOnConfirm: false,
          confirmButtonLabel: TownWording.growUpMoveOutButton,
          spritePack: _spritePack,
          onSaved: _handleGrowUpSaved,
          onBack: () => setState(() => _mode = _TownEntryMode.growUpSendOff),
          onFrameRendered: widget.onFrameRendered,
        );
      case _TownEntryMode.map:
        return TownMapScreen(
          services: widget.services,
          spritePack: _spritePack,
          roomCache: _effectiveRoomCache,
          lifeStage: _lifeStage,
          onBackToRoom: () => setState(() => _mode = _TownEntryMode.room),
          onTravelCompleted: (buildingId, resolvedPlan) => setState(() {
            _pendingArrivalPlan = resolvedPlan;
            _mode = _TownEntryMode.room;
          }),
          onFrameRendered: widget.onFrameRendered,
        );
      case _TownEntryMode.room:
        if (engine != null && widget.services.townPack != null) {
          return TownRoomScreen(
            key: TownEntryScreen.homeScreenKey,
            services: widget.services,
            spritePack: _spritePack,
            roomCache: _effectiveRoomCache,
            lifeStage: _lifeStage,
            initialQuietMode: _quietModeOverride,
            onQuietModeChanged: (enabled) => _quietModeOverride = enabled,
            onOpenCloset: () =>
                setState(() => _mode = _TownEntryMode.editCreator),
            onOpenMap: () => setState(() => _mode = _TownEntryMode.map),
            onRequestGrowUp: () =>
                setState(() => _mode = _TownEntryMode.growUpSendOff),
            initialArrivalPlan: _pendingArrivalPlan,
            onArrivalPlanHandled: () => _pendingArrivalPlan = null,
            onFrameRendered: widget.onFrameRendered,
          );
        }
        return ColoredBox(
          key: TownEntryScreen.homeScreenKey,
          color: NocheColors.ground,
          child: SafeArea(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    height: 64,
                    child: Padding(
                      padding: const EdgeInsetsDirectional.symmetric(
                        horizontal: 16,
                      ),
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                          TownWording.homeTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NocheType.pageTitle.copyWith(
                            color: NocheColors.text,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(
                      16,
                      0,
                      16,
                      16,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        CharacterPreviewStage(
                          appearance: _appearance,
                          direction: CreatorDirection.front,
                          pose: CreatorPose.idle,
                          spritePack: _spritePack,
                          showControls: false,
                          reduceMotion: widget.services.reduceMotion,
                          onFrameRendered: widget.onFrameRendered,
                        ),
                        const SizedBox(height: 16),
                        NocheCard(
                          key: TownEntryScreen.closetButtonKey,
                          semanticLabel:
                              '${TownWording.closetButton}. ${TownWording.closetSubtitle}',
                          onPressed: () => setState(
                            () => _mode = _TownEntryMode.editCreator,
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: NocheSize.touch,
                                height: NocheSize.touch,
                                alignment: AlignmentDirectional.center,
                                decoration: const BoxDecoration(
                                  color: NocheColors.chip,
                                  shape: BoxShape.circle,
                                ),
                                child: const NocheIcon(
                                  TownIcons.body,
                                  size: 22,
                                  color: NocheColors.text,
                                ),
                              ),
                              const SizedBox(width: 16),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      TownWording.closetButton,
                                      style: NocheType.rowTitle.copyWith(
                                        color: NocheColors.text,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      TownWording.closetSubtitle,
                                      style: NocheType.bodySmall.copyWith(
                                        color: NocheColors.label,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
    }
  }
}
