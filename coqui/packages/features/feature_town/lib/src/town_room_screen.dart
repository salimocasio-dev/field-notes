import 'dart:async';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart' show TownPointPack;
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/motion.dart';
import 'package:feature_town/src/play/room_script_host.dart';
import 'package:feature_town/src/quests/town_quest_sheet.dart';
import 'package:feature_town/src/room/room_screen_host_adapter.dart';
import 'package:feature_town/src/room/room_screen_parts.dart';
import 'package:feature_town/src/room/room_screen_view.dart';
import 'package:feature_town/src/town_a1_line_deck.dart';
import 'package:feature_town/src/town_a1_teacher.dart';
import 'package:feature_town/src/town_angled_prop_pack.dart';
import 'package:feature_town/src/town_entry_screen.dart';
import 'package:feature_town/src/town_play_time.dart';
import 'package:feature_town/src/town_room_visual_cache.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:feature_town/src/wording.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:material_ui/material_ui.dart';

export 'package:feature_town/src/room/room_screen_probe.dart';

const _defaultSpeechTimeout = Duration(milliseconds: 6000); // non-motion: ASR

/// Playable pixel-art room screen for Town buildings (Home, El colmado, and
/// any data-driven [TownRoomLayout] / [TownPack] room).
class TownRoomScreen extends StatefulWidget {
  const TownRoomScreen({
    super.key,
    required this.services,
    this.spritePack,
    this.angledSpritePack,
    this.worldSprites,
    this.pointPack,
    this.angledPropPack,
    this.roomCache,
    this.onOpenCloset,
    this.onOpenMap,
    this.initialArrivalPlan,
    this.onArrivalPlanHandled,
    this.onFrameRendered,
    this.speechTimeout = _defaultSpeechTimeout,
    this.idleNudgeDelay = TownMotion.idleNudgeDelay,
    this.lifeStage,
    this.onRequestGrowUp,
  });

  final Services services;
  final CreatorSpritePack? spritePack;
  final CreatorSpritePack? angledSpritePack;

  /// The Meshy world sprites; loaded by the screen when null. Until they are there the room shows its 3D shell only.
  final TownWorldSpritePack? worldSprites;

  /// Packed 3D point props (`assets/town_props.tpp`); loaded by the screen when null.
  final TownPointPack? pointPack;

  /// Packed 4-corner 30°-pitched high-res props; loaded by the screen when null.
  final TownAngledPropPack? angledPropPack;
  final TownRoomVisualCache? roomCache;
  final VoidCallback? onOpenCloset;
  final VoidCallback? onOpenMap;
  final TownPlan? initialArrivalPlan;
  final VoidCallback? onArrivalPlanHandled;
  final ValueChanged<Uint32List>? onFrameRendered;
  final Duration speechTimeout;
  final Duration idleNudgeDelay;
  final String? lifeStage;
  final VoidCallback? onRequestGrowUp;

  @override
  State<TownRoomScreen> createState() => TownRoomScreenState();
}

class TownRoomScreenState extends State<TownRoomScreen>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  late final TownPlayTimeTracker _playTime;
  bool _tickerEnabled = true;
  late final RoomScreenParts _parts = _createParts();

  /// What the screen is made of. For the probe in `room_screen_probe.dart`.
  RoomScreenParts get parts => _parts;

  /// Target IDs currently showing the calm soft destination outline.
  Set<String> get activeSoftOutlineTargetIds =>
      _parts.renderer.activeSoftOutlineTargetIds;

  void _syncPlayTimeVisibility() {
    final playable =
        _parts.visit.snapshot != null &&
        widget.services.townPack != null &&
        _parts.loader.bundle != null;
    _playTime.setScreenVisible(playable && _tickerEnabled);
  }

  RoomScreenParts _createParts() {
    final host = RoomScreenHostAdapter(
      servicesOf: () => widget.services,
      isMounted: () => mounted,
      rebuild: (change) => setState(change),
      speechTimeoutOf: () => widget.speechTimeout,
      idleNudgeDelayOf: () => widget.idleNudgeDelay,
      onOpenMapOf: () => widget.onOpenMap,
      onOpenClosetOf: () => widget.onOpenCloset,
      openQuestSheet: _showQuestSheet,
      onRecordPlayActivity: () => _playTime.recordActivity(),
      onFlushPlayTime: () => _playTime.flush(),
      onSyncPlayTimeVisibility: _syncPlayTimeVisibility,
    );
    final parts = RoomScreenParts(
      host: host,
      lifeStage: () => widget.lifeStage,
      roomCache: () => widget.roomCache,
      onFrameRendered: () => widget.onFrameRendered,
    );
    host.parts = parts;
    return parts;
  }

  Future<void> _showQuestSheet(RoomScriptHost roomHost, TownPack pack) {
    _playTime.recordActivity();
    List<TownQuestCardItem> items() => TownQuestCardItem.fromCards(
      roomHost.script.quests,
      pack,
      learnerSex: roomHost.learnerSex,
    );
    return showTownQuestSheet(
      context,
      items: items(),
      tips: _parts.session.tips,
      script: pack.language.script,
      dir: pack.language.uiTextDirection,
      locale: Locale(pack.language.code),
      onTapWord: (word, {String? fullSubtitle, int? wordIndex}) {
        _playTime.recordActivity();
        _parts.wordMeaning.handleTapSubtitleWord(
          word,
          fullSubtitle: fullSubtitle,
          wordIndex: wordIndex,
        );
      },
      itemIcons: _parts.loader.bundle?.itemSprites,
      itemLabel: (id) => pack.items[id]?.lemma ?? id,
      onTapPicture: (id) {
        if (!_parts.session.hasActiveScript) return;
        _playTime.recordActivity();
        _parts.bridge.actInRoom((h) => h.pointAt(id), sparkle: true);
      },
      onTapCard: (id) {
        _playTime.recordActivity();
        unawaited(_parts.bridge.handleTapQuestCard(id));
      },
      selectedWordMeaningListenable:
          _parts.wordMeaning.selectedWordMeaningNotifier,
      itemsListenable: roomHost,
      itemsBuilder: items,
    );
  }

  @override
  void initState() {
    super.initState();
    _playTime = TownPlayTimeTracker(
      progress: widget.services.progress,
      clock: widget.services.clock,
    );
    final p = _parts;
    p.voice.audio = p.voice.createAudioChannel();
    p.loader.loadPacks(
      givenSprites: widget.spritePack,
      givenAngledSprites: widget.angledSpritePack,
      givenWorldSprites: widget.worldSprites,
      givenPointPack: widget.pointPack,
      givenAngledPropPack: widget.angledPropPack,
    );

    p.prompts.lineDeck = TownA1LineDeck(rng: widget.services.rng);
    _ticker = createTicker(p.renderer.onTick);
    p.visit.refreshCachedSave();
    p.visit.bindEngine(widget.services.townEngine);
    p.visit.bindProgress(widget.services.progress);
    final initialPack = widget.services.townPack;
    if (initialPack != null) {
      p.prompts.unrecordedClipIds.addAll(
        TownA1Teacher.unrecordedManifestClipIds(initialPack),
      );
    }
    final persistedQuiet = TownSaveStore.readQuietMode(
      widget.services.storage(TownSaveStore.storageSpace),
    );
    p.session.quietMode =
        persistedQuiet ?? p.visit.snapshot?.quietMode ?? false;
    p.visit.syncRoomAndRender(notifyPaint: false, deferFrameCallback: true);
    _syncPlayTimeVisibility();
    p.visit.applyArrivalPlan(
      widget.initialArrivalPlan,
      widget.onArrivalPlanHandled,
    );
    p.guidance.maybeTriggerA1RoomEntryGuidance(canSetState: false);
    p.idleNudge.reset();
    if (!widget.services.reduceMotion) {
      _ticker.start();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    _syncPlayTimeVisibility();
  }

  @override
  void didUpdateWidget(TownRoomScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    _playTime.updateServices(
      progress: widget.services.progress,
      clock: widget.services.clock,
    );
    final p = _parts;
    if (!identical(oldWidget.services.clips, widget.services.clips) ||
        !identical(oldWidget.services.phoneVoice, widget.services.phoneVoice)) {
      p.voice.audio.dispose();
      p.voice.audio = p.voice.createAudioChannel();
    }
    if (!identical(oldWidget.services.dictionary, widget.services.dictionary)) {
      p.wordMeaning.wordLookupGeneration++;
    }
    if (!identical(oldWidget.spritePack, widget.spritePack) &&
        widget.spritePack != null) {
      p.loader.spritePack = widget.spritePack;
    }
    if (!identical(oldWidget.angledSpritePack, widget.angledSpritePack) &&
        widget.angledSpritePack != null) {
      p.loader.angledSpritePack = widget.angledSpritePack;
    }
    if (!identical(oldWidget.worldSprites, widget.worldSprites) &&
        widget.worldSprites != null) {
      p.loader.worldSprites = widget.worldSprites;
      p.visit.reloadBundleKeepingPlayer();
    }
    if (!identical(oldWidget.pointPack, widget.pointPack) &&
        widget.pointPack != null) {
      p.loader.pointPack = widget.pointPack;
      p.visit.reloadBundleKeepingPlayer();
    }
    if (!identical(oldWidget.angledPropPack, widget.angledPropPack) &&
        widget.angledPropPack != null) {
      p.loader.angledPropPack = widget.angledPropPack;
      p.visit.reloadBundleKeepingPlayer();
    }
    if (!identical(oldWidget.services.townEngine, widget.services.townEngine)) {
      p.visit.rebindEngine(widget.services.townEngine);
    }
    if (!identical(oldWidget.services.progress, widget.services.progress)) {
      p.visit.rebindProgress(widget.services.progress);
    }
    if (oldWidget.lifeStage != widget.lifeStage) {
      p.visit.refreshCachedSave();
    }
    if (!identical(oldWidget.services.townPack, widget.services.townPack) ||
        !identical(oldWidget.services.townEngine, widget.services.townEngine)) {
      p.loader.loadedRoomKey = null;
      p.loader.currentRoomId = null;
      p.actors.clearDoorwayState();
      p.voice.lastPreloadedAudioKey = null;
      p.prompts.lastAutoGreetedRoomKey = null;
      p.prompts.guidanceBeat = null;
      p.session.lastTappedClosetProp = false;
      p.session.lastTappedBedTouchAreaId = null;
      p.wordMeaning.clearSelectedWordMeaning();
      p.session.dialogueText = null;
      p.session.speechFeedbackText = null;
      p.prompts.unrecordedClipIds.clear();
      final nextPack = widget.services.townPack;
      if (nextPack != null) {
        p.prompts.unrecordedClipIds.addAll(
          TownA1Teacher.unrecordedManifestClipIds(nextPack),
        );
      }
      p.session.roomHost?.dispose();
      p.session.roomHost = null;
      p.session.tips = null;
      p.prompts.beckoningActive = false;
      p.prompts.comeCueIntroduced = false;
      p.prompts.metPropsSinceLastAsk = 0;
      p.prompts.guidedFaceItemId = null;
      p.visit.syncRoomAndRender(notifyPaint: true);
      p.guidance.maybeTriggerA1RoomEntryGuidance(canSetState: false);
      p.idleNudge.reset();
    } else if (!identical(
          oldWidget.services.progress,
          widget.services.progress,
        ) ||
        oldWidget.spritePack != widget.spritePack ||
        oldWidget.angledSpritePack != widget.angledSpritePack ||
        oldWidget.lifeStage != widget.lifeStage) {
      p.companion.syncCompanionInRoom();
      p.visit.refreshA1UnlockCache();
      p.renderer.render(notifyPaint: true);
    }

    p.visit.applyArrivalPlan(
      widget.initialArrivalPlan,
      widget.onArrivalPlanHandled,
    );

    if (oldWidget.services.reduceMotion != widget.services.reduceMotion) {
      if (widget.services.reduceMotion) {
        if (_ticker.isActive) _ticker.stop();
        p.actors.snapToTarget();
        p.npc.snapToTarget();
        p.session.sparkleTicks = 0;
        p.session.companionWarmTicks = 0;
        p.renderer.render(notifyPaint: true);
      } else {
        if (!_ticker.isActive) _ticker.start();
      }
    }
    _syncPlayTimeVisibility();
  }

  @override
  void dispose() {
    _parts.dispose(disposeTicker: _ticker.dispose);
    _playTime.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = _parts.visit.snapshot;
    final pack = widget.services.townPack;
    final bundle = _parts.loader.bundle;

    if (snapshot == null || pack == null || bundle == null) {
      return ColoredBox(
        color: NocheColors.ground,
        child: SafeArea(
          child: Center(
            child: Text(
              TownWording.noRoomAvailable,
              style: NocheType.bodyLarge.copyWith(color: NocheColors.label),
            ),
          ),
        ),
      );
    }

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _playTime.recordActivity(),
      onPointerMove: (_) => _playTime.recordActivity(),
      onPointerUp: (_) => _playTime.recordActivity(),
      child: RoomScreenView(
        parts: _parts,
        services: widget.services,
        snapshot: snapshot,
        pack: pack,
        bundle: bundle,
        onOpenMap: widget.onOpenMap,
        onOpenCloset: widget.onOpenCloset,
        onRequestGrowUp: widget.onRequestGrowUp,
        closetActionOuterKey: TownEntryScreen.closetButtonKey,
      ),
    );
  }
}
