import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/motion.dart';
import 'package:feature_town/src/quests/town_porch_script.dart';
import 'package:feature_town/src/quests/town_quest_sheet.dart';
import 'package:feature_town/src/quests/town_room_play_controller.dart';
import 'package:feature_town/src/quests/town_room_quest.dart';
import 'package:feature_town/src/rooms/town_front_3d.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_a1_layer.dart';
import 'package:feature_town/src/town_a1_line_deck.dart';
import 'package:feature_town/src/town_a1_teacher.dart';
import 'package:feature_town/src/town_angled_prop_pack.dart';
import 'package:feature_town/src/town_entry_screen.dart';
import 'package:feature_town/src/town_point_pack_loader.dart';
import 'package:feature_town/src/town_room_art.dart';
import 'package:feature_town/src/town_room_audio_preload.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/town_room_visual_cache.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/town_word_lookup.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:feature_town/src/wording.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:material_ui/material_ui.dart';

const _defaultSpeechTimeout = Duration(milliseconds: 6000); // non-motion: ASR

class _RoomFrameNotifier extends ChangeNotifier {
  void notify() => notifyListeners();
}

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

  static const Key stagePixelViewKey = TownRoomKeys.stagePixelViewKey;
  static const Key signOverlayKey = TownRoomKeys.signOverlayKey;
  static const Key quietToggleKey = TownRoomKeys.quietToggleKey;
  static const Key repeatButtonKey = TownRoomKeys.repeatButtonKey;
  static const Key walkAwayButtonKey = TownRoomKeys.walkAwayButtonKey;
  static const Key micButtonKey = TownRoomKeys.micButtonKey;
  static const Key dialogueBubbleKey = TownRoomKeys.dialogueBubbleKey;
  static const Key quietBubblesKey = TownRoomKeys.quietBubblesKey;
  static const Key itemsDrawerToggleKey = TownRoomKeys.itemsDrawerToggleKey;
  static const Key freeTapEchoKey = TownRoomKeys.freeTapEchoKey;
  static const Key mapButtonKey = TownRoomKeys.mapButtonKey;
  static const Key sleepButtonKey = TownRoomKeys.sleepButtonKey;
  static const Key sleepTransitionKey = TownRoomKeys.sleepTransitionKey;
  static const Key timeBlockIndicatorKey = TownRoomKeys.timeBlockIndicatorKey;
  static const Key planEncounterBannerKey = TownRoomKeys.planEncounterBannerKey;
  static const Key a1DueReviewButtonKey = TownRoomKeys.a1DueReviewButtonKey;
  static const Key a1ExtraIntroButtonKey = TownRoomKeys.a1ExtraIntroButtonKey;
  static const Key a1GrowUpButtonKey = TownRoomKeys.a1GrowUpButtonKey;
  static const Key companionWarmBannerKey = TownRoomKeys.companionWarmBannerKey;
  static const Key lockedInteractionHintKey =
      TownRoomKeys.lockedInteractionHintKey;
  static const Key shopFeedbackKey = TownRoomKeys.shopFeedbackKey;
  static const Key wordMeaningChipKey = TownRoomKeys.wordMeaningChipKey;
  static const Key closetActionButtonKey = TownRoomKeys.closetActionButtonKey;
  static const Key returnDoorwayButtonKey = TownRoomKeys.returnDoorwayButtonKey;
  static const Key roomTitlePlateKey = TownRoomKeys.roomTitlePlateKey;
  static const Key cameraOrbitButtonKey = TownRoomKeys.cameraOrbitButtonKey;
  static const Key cameraZoomButtonKey = TownRoomKeys.cameraZoomButtonKey;

  static Key needBadgeKey(NeedArea area) => TownRoomKeys.needBadgeKey(area);
  static Key buildingTabKey(String id) => TownRoomKeys.buildingTabKey(id);
  static Key npcKey(String id) => TownRoomKeys.npcKey(id);
  static Key listeningOptionKey(String id) =>
      TownRoomKeys.listeningOptionKey(id);
  static Key wrongItemOptionKey(String id) =>
      TownRoomKeys.wrongItemOptionKey(id);
  static Key buyItemKey(String id) => TownRoomKeys.buyItemKey(id);
  static Key placeItemKey(String id) => TownRoomKeys.placeItemKey(id);
  static Key useHomeItemKey(String id) => TownRoomKeys.useHomeItemKey(id);
  static Key doorwaySignKey(String doorwayId) =>
      TownRoomKeys.doorwaySignKey(doorwayId);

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
  static const int _frameIntervalMicros = 1000000 ~/ 14;
  static const int _spritePixelCount = 48 * 64;

  final _RoomFrameNotifier _repaint = _RoomFrameNotifier();
  Uint32List _playerPixels = Uint32List(_spritePixelCount);
  final Set<String> _activeHomeItemToggles = <String>{};

  late final Ticker _ticker;
  StreamSubscription<TownSnapshot>? _snapshotSub;
  StreamSubscription<void>? _progressSub;

  TownSnapshot? _snapshot;
  TownSave? _cachedSave;
  CreatorSpritePack? _spritePack;
  CreatorSpritePack? _angledSpritePack;
  TownWorldSpritePack? _worldSprites;
  TownPointPack? _pointPack;
  TownAngledPropPack? _angledPropPack;
  TownRoomVisualBundle? _bundle;
  PpEngine? _ppEngine;
  String? _loadedRoomKey;
  String? _lastPreloadedAudioKey;

  TownRoomCorner _activeCorner = TownRoomCorner.se;
  int _cameraZoom = 1;
  bool _cornerPinnedByUser = false;
  bool _zoomPinnedByUser = false;
  bool _allowGuidanceAutoZoom = false;
  String? _focusedPropTouchAreaId;
  String? _focusedPropItemId;
  double _cornerFadeOpacity = 1.0;
  bool _isCornerTransitioning = false;
  Timer? _cornerFadeTimer;
  double _lastAvailW = 390.0;
  double _lastAvailH = 844.0;
  double _lastDpr = 1.0;
  double _playerWorldYaw = 0.0;
  double? _companionWorldYaw;
  double? _cam3dFocusX;
  double? _cam3dFocusY;
  Offset? _pendingNpcOverlayTap;

  StoryFrame _frame = const StoryFrame(frameMaxW, frameMaxH, 1);
  Uint32List _displayPixels = Uint32List(frameMaxW * frameMaxH);
  List<int> _cam = const [0, 0, frameMaxW, frameMaxH];

  Map<String, TownPicRect> _npcHitRects = const {};
  final Map<String, TownDrawnFigure> _npcDrawn = {};

  /// The people as drawn last frame.
  Map<String, TownDrawnFigure> get npcDrawn => _npcDrawn;

  /// Where the people of the room can be tapped, in picture px.
  Map<String, TownPicRect> get npcHitRects => _npcHitRects;
  Set<String> _activeVisualFlags = const {};
  NeedArea? _displayedTopNeed;

  double _playerX = 108;
  double _playerY = 260;
  double _manualPanX = 0.0;
  bool _hasManualPan = false;
  TownPoint? _walkTarget;
  CreatorDirection _playerDirection = CreatorDirection.front;
  CreatorPose _playerPose = CreatorPose.idle;
  TownRoomDoorway? _pendingDoorway;
  final Set<String> _disarmedDoorwayIds = <String>{};
  String? _walkSuppressDoorwayId;
  String? _currentRoomId;

  /// Pending doorway the player is currently walking toward before entering.
  TownRoomDoorway? get pendingDoorway => _pendingDoorway;

  /// Doorway IDs temporarily disarmed until the player leaves their threshold.
  Set<String> get disarmedDoorwayIds => Set.unmodifiable(_disarmedDoorwayIds);

  double? _companionX;
  double? _companionY;
  TownPoint? _companionTarget;
  CreatorDirection _companionDirection = CreatorDirection.front;
  int _companionWarmTicks = 0;
  bool _companionWarmActive = false;
  String? _companionPokeText;
  int _companionPokeCycle = 0;

  int _animTick = 0;
  int _lastTickBucket = -1;
  int _sparkleTicks = 0;
  String? _lastReactedTouchAreaId;
  String? _freeTapLabel;
  String? _dialogueText;
  String? _speechFeedbackText;
  String? _heldCorrectionItemId;
  String? _counterPlacedItemId;
  String? _previewedQuietOptionId;
  String? _lockedInteractionHint;
  String? _shopFeedbackText;
  String? _lastDialogueSpeakerId;
  String? _lastSpokenClipId;
  String? _selectedWordMeaning;
  final ValueNotifier<String?> _selectedWordMeaningNotifier =
      ValueNotifier<String?>(null);
  bool _lastTappedClosetProp = false;
  String? _lastTappedBedTouchAreaId;

  TownRoomPlayController? _roomPlayController;

  /// Active room-play controller when the current room has a declarative
  /// play script (e.g., Room 1 Porch in A1 Kid mode), else `null`.
  TownRoomPlayController? get roomPlayController => _roomPlayController;

  TownActivePrompt? _localA1Prompt;
  TownActivePrompt? _localA1SpeakingPrompt;
  String? _a1LocalProgressKey;
  final Set<String> _sessionRecheckIds = <String>{};
  bool _localPromptIsIntro = false;
  bool _localPromptFromTeacher = false;
  bool _a1LocalFirstPickGraded = false;
  bool _a1LocalFirstPickMissed = false;
  Set<String> _unlockedStages = const <String>{};
  Set<String> _lockedTouchAreaIds = const <String>{};
  TownA1GuidanceBeat? _activeGuidanceBeat;
  final Set<String> _introducedItemIds = <String>{};
  String? _lastAutoGreetedRoomKey;
  final Set<String> _unrecordedClipIds = <String>{};
  late final TownA1LineDeck _lineDeck;
  bool _beckoningActive = false;
  bool _comeCueIntroduced = false;
  int _metPropsSinceLastAsk = 0;
  String? _guidedFaceItemId;
  Timer? _idleNudgeTimer;

  String? _roomTitleText;
  bool _roomTitleVisible = false;
  bool _roomTitleMounted = false;
  Timer? _roomTitleTimer;

  bool _captionVisible = true;
  bool _captionMounted = true;
  Timer? _captionFadeTimer;

  bool _quietMode = false;
  bool _itemsDrawerOpen = false;
  bool _frameCallbackScheduled = false;
  bool _sleepTransitionActive = false;
  Timer? _sleepTransitionTimer;
  TownPlan? _activeArrivalPlan;
  String? _handledArrivalPlanId;
  NocheMicState _micState = NocheMicState.ready;
  SpeechTurn? _activeSpeechTurn;
  int _speechGeneration = 0;
  int _clipChainGeneration = 0;

  /// Whether A1 Kid + Companion mode is currently active.
  bool get isA1KidMode {
    final snapshot = _snapshot;
    final pack = widget.services.townPack;
    if (snapshot == null || pack == null) return false;
    if (snapshot.learnerLevel.index >= CefrLevel.a2.index) return false;
    if (widget.lifeStage == TownSaveStore.lifeStageAdult) return false;
    if (widget.lifeStage == TownSaveStore.lifeStageKid) return true;
    return TownA1Layer.isA1KidMode(
      snapshot: snapshot,
      pack: pack,
      save: _cachedSave,
    );
  }

  /// Active A1 companion NPC ID when [isA1KidMode] is true, else `null`.
  String? get activeCompanionId {
    final pack = widget.services.townPack;
    if (!isA1KidMode || pack == null) return null;
    return _activeCompanionNpc(pack)?.id;
  }

  TownLifeStage _resolvedLifeStage() {
    if (widget.lifeStage == TownSaveStore.lifeStageAdult) {
      return TownLifeStage.a2Adult;
    }
    if (widget.lifeStage == TownSaveStore.lifeStageKid) {
      return TownLifeStage.a1Kid;
    }
    final snapshot = _snapshot;
    final flags = _cachedSave?.worldFlags ?? const <String, Object?>{};
    if ((snapshot != null &&
            snapshot.learnerLevel.index >= CefrLevel.a2.index) ||
        flags[TownA1Layer.lifeStageFlag] == TownA1Layer.lifeStageAdult ||
        flags[TownA1Layer.movedOutFlag] == true) {
      return TownLifeStage.a2Adult;
    }
    return TownLifeStage.a1Kid;
  }

  /// Current picture-space position of the active A1 companion, if present.
  TownPoint? get companionPosition =>
      (_companionX != null && _companionY != null)
      ? (x: _companionX!, y: _companionY!)
      : null;

  /// Current walk target for the active A1 companion, if moving.
  TownPoint? get companionTarget => _companionTarget;

  /// Shuffled-deck dialogue memory used by the A1 companion teacher.
  TownA1LineDeck get a1LineDeck => _lineDeck;

  /// Current pose of the active A1 companion.
  TownNpcPose get companionPose {
    final companionId = activeCompanionId;
    if (companionId == null) return TownNpcPose.idle;
    if (_companionTarget != null) return TownNpcPose.walk;
    final roomPlay = _roomPlayController;
    if (roomPlay != null) {
      return switch (roomPlay.snapshot.mama.pose) {
        'kneeling_point' => TownNpcPose.kneeling,
        'laughing' => TownNpcPose.waving,
        _ => TownNpcPose.idle,
      };
    }
    if (_heldCorrectionItemId != null) return TownNpcPose.kneeling;
    final prompt = effectiveActivePrompt;
    if (prompt != null &&
        (prompt.speakerId == companionId || _localA1Prompt != null)) {
      return TownNpcPose.kneeling;
    }
    if (_companionWarmActive || _activeGuidanceBeat != null) {
      return TownNpcPose.kneeling;
    }
    return TownNpcPose.idle;
  }

  /// Active non-blocking A1 teacher beat, if any.
  TownA1GuidanceBeat? get activeGuidanceBeat => _activeGuidanceBeat;

  String? get _guidedTargetItemId {
    if (_roomPlayController != null) {
      return _roomPlayController!.activeHighlightTargetId;
    }
    final prompt = effectiveActivePrompt;
    if (prompt?.kind == TownPromptKind.speaking) {
      return prompt!.dueWordId;
    }
    if (prompt == null) {
      return _activeGuidanceBeat?.targetItemId;
    }
    return null;
  }

  String? get _guidedDoorwayId => _roomPlayController != null
      ? null
      : (effectiveActivePrompt == null
            ? _activeGuidanceBeat?.targetDoorwayId
            : null);

  /// Whether the companion is currently displaying a warm poke reaction.
  bool get isCompanionWarmReactionActive => _roomPlayController != null
      ? (_companionWarmActive ||
            _roomPlayController!.snapshot.mama.pose == 'laughing')
      : _companionWarmActive;

  /// Current warm poke line shown for the companion, if any.
  String? get companionPokeText => _companionPokeText;

  /// Currently active prompt (engine-owned or local A1 rhythm prompt).
  TownActivePrompt? get effectiveActivePrompt => _roomPlayController != null
      ? null
      : (_snapshot?.activePrompt ?? _localA1Prompt);

  /// Touch area IDs in the current room locked above the learner's current
  /// CEFR level or A1 stage.
  Set<String> get lockedTouchAreaIds => _lockedTouchAreaIds;

  /// Active visual bundle for the current room, if loaded.
  TownRoomVisualBundle? get currentVisualBundle => _bundle;

  /// Whether the calm sleep transition overlay is currently visible.
  bool get isSleepTransitionActive => _sleepTransitionActive;

  /// Scheduled visit plan that triggered an arrival encounter in this room.
  TownPlan? get activeArrivalPlan => _activeArrivalPlan;

  /// Current `frame: 2` rendered display pixel buffer (`0xAABBGGRR`).
  Uint32List get currentPixels => _displayPixels;

  /// Current 48 × 64 composited player sprite buffer (`0xAABBGGRR`).
  Uint32List get currentPlayerPixels => _playerPixels;

  /// Current [StoryFrame] dimensions and scale.
  StoryFrame get currentFrame => _frame;

  /// Current camera view `[x, y, w, h]` in picture coordinates.
  List<int> get currentCamera => List.unmodifiable(_cam);

  /// Active visual overlay flags applied in the last rendered frame.
  Set<String> get activeVisualFlags => Set.unmodifiable(_activeVisualFlags);

  /// Clip IDs detected as unrecorded or failing to play in the active pack.
  Set<String> get unrecordedClipIds => Set.unmodifiable(_unrecordedClipIds);

  /// Top active need icon displayed over the player, or `null` if none.
  NeedArea? get displayedTopNeed => _displayedTopNeed;

  /// Player slump tier currently displayed.
  SlumpTier get displayedSlumpTier => _snapshot?.slumpTier ?? SlumpTier.none;

  /// Whether Quiet mode is currently active.
  bool get isQuietMode => _quietMode;

  /// Current Noche mic state for speaking turns.
  NocheMicState get micState => _micState;

  /// Item ID held up by the NPC during a listening wrong-tap correction.
  String? get heldCorrectionItemId => _heldCorrectionItemId;

  /// Item ID placed on the counter during a speaking wrong-valid-item turn.
  String? get counterPlacedItemId => _counterPlacedItemId;

  /// Most recent touch area or item ID reacted to by a free tap.
  String? get lastReactedTouchAreaId => _lastReactedTouchAreaId;

  /// Set of currently toggled active home item IDs.
  Set<String> get activeHomeItemToggles =>
      Set.unmodifiable(_activeHomeItemToggles);

  /// Current player position in picture coordinates.
  TownPoint get playerPosition => (x: _playerX, y: _playerY);

  /// Remaining sparkle reaction animation ticks.
  int get sparkleTicksRemaining => _sparkleTicks;

  /// Active 3D diorama camera corner (`se`, `sw`, `nw`, `ne`).
  TownRoomCorner get activeRoomCorner => _activeCorner;

  /// Active whole-number camera zoom multiplier (`1` or `2`).
  String? get focusedPropTouchAreaId => _focusedPropTouchAreaId;
  bool get allowGuidanceAutoZoom => _allowGuidanceAutoZoom;
  bool get zoomPinnedByUser => _zoomPinnedByUser;
  int get cameraZoom => _cameraZoom;

  /// Whether a short corner-switch fade transition is currently in flight.
  bool get isCornerTransitioning => _isCornerTransitioning;

  /// Switches the active 3D room corner view (pinning it by default so auto-orbit stops overriding).
  void setRoomCorner(TownRoomCorner corner, {bool pin = true}) {
    _cornerPinnedByUser = pin;
    if (corner == _activeCorner) return;
    _triggerCornerSwitch(corner);
  }

  /// Cycles the active 3D room corner view by [step] quarter-turns.
  void cycleRoomCorner({int step = 1}) {
    setRoomCorner(_activeCorner.rotated(step), pin: true);
  }

  void _sync3dFrameForZoom(int zoom) {
    final bundle = _bundle;
    if (bundle == null || !bundle.is3dRoom) return;
    final nextFrame = Town3dRoomScene.stageFrameForViewport(
      availW: _lastAvailW,
      availH: _lastAvailH,
      dpr: _lastDpr,
      pictureW: bundle.pictureW,
      pictureH: bundle.pictureH,
      cameraZoom: zoom,
    );
    if (nextFrame != _frame) {
      _frame = nextFrame;
      _displayPixels = Uint32List(nextFrame.w * nextFrame.h);
    }
  }

  /// Sets the whole-number 3D room zoom (`1` or `2`).
  void setCameraZoom(int zoom, {bool pin = true}) {
    final targetZoom = zoom <= 1 ? 1 : 2;
    _zoomPinnedByUser = pin;
    if (targetZoom == _cameraZoom) return;
    setState(() {
      _cameraZoom = targetZoom;
      _sync3dFrameForZoom(targetZoom);
      _renderCurrentFrame(notifyPaint: true);
    });
  }

  /// Toggles the 3D room camera zoom between `1×` and `2×`.
  void toggleCameraZoom() {
    setCameraZoom(_cameraZoom == 1 ? 2 : 1, pin: true);
  }

  void _triggerCornerSwitch(TownRoomCorner nextCorner) {
    if (nextCorner == _activeCorner) return;
    _cornerFadeTimer?.cancel();
    _cam3dFocusX = null;
    _cam3dFocusY = null;
    if (widget.services.reduceMotion) {
      setState(() {
        _activeCorner = nextCorner;
        _cornerFadeOpacity = 1.0;
        _isCornerTransitioning = false;
        _renderCurrentFrame(notifyPaint: true);
      });
      return;
    }
    setState(() {
      _activeCorner = nextCorner;
      _cornerFadeOpacity = 0.72;
      _isCornerTransitioning = true;
      _renderCurrentFrame(notifyPaint: true);
    });
    _cornerFadeTimer = Timer(TownMotion.cornerSwitchFade, () {
      if (!mounted) return;
      setState(() {
        _cornerFadeOpacity = 1.0;
        _isCornerTransitioning = false;
      });
    });
  }

  @override
  void initState() {
    super.initState();
    _spritePack = widget.spritePack;
    if (_spritePack == null) {
      CreatorSpritePack.load().then((pack) {
        if (!mounted || _spritePack != null) return;
        setState(() {
          _spritePack = pack;
          _renderCurrentFrame(notifyPaint: true);
        });
      });
    }

    _angledSpritePack =
        widget.angledSpritePack ?? CreatorSpritePack.loadedAngledOrNull;
    if (_angledSpritePack == null) {
      CreatorSpritePack.loadAngled()
          .then((pack) {
            if (!mounted || _angledSpritePack != null) return;
            setState(() {
              _angledSpritePack = pack;
              _renderCurrentFrame(notifyPaint: true);
            });
          })
          .catchError((Object _) {});
    }

    _worldSprites = widget.worldSprites ?? TownWorldSpritePack.loadedOrNull;
    if (_worldSprites == null) {
      TownWorldSpritePack.load()
          .then((pack) {
            if (!mounted || _worldSprites != null) return;
            setState(() {
              _worldSprites = pack;
              _reloadBundleKeepingPlayer();
            });
          })
          .catchError((Object _) {});
    }

    _pointPack = widget.pointPack ?? TownPointPackLoader.loadedOrNull;
    if (_pointPack == null) {
      TownPointPackLoader.load()
          .then((pack) {
            if (!mounted || _pointPack != null) return;
            setState(() {
              _pointPack = pack;
              _reloadBundleKeepingPlayer();
            });
          })
          .catchError((Object _) {});
    }

    _angledPropPack = widget.angledPropPack ?? TownAngledPropPack.loadedOrNull;
    if (_angledPropPack == null) {
      TownAngledPropPack.load()
          .then((pack) {
            if (!mounted || _angledPropPack != null) return;
            setState(() {
              _angledPropPack = pack;
              _reloadBundleKeepingPlayer();
            });
          })
          .catchError((Object _) {});
    }

    _lineDeck = TownA1LineDeck(rng: widget.services.rng);
    _ticker = createTicker(_onTick);
    _refreshCachedSave();
    _bindEngine(widget.services.townEngine);
    _bindProgress(widget.services.progress);
    final initialPack = widget.services.townPack;
    if (initialPack != null) {
      _unrecordedClipIds.addAll(
        TownA1Teacher.unrecordedManifestClipIds(initialPack),
      );
    }
    _quietMode = _snapshot?.quietMode ?? false;
    _syncRoomAndRender(notifyPaint: false, deferFrameCallback: true);
    if (widget.initialArrivalPlan != null &&
        widget.initialArrivalPlan!.id != _handledArrivalPlanId) {
      _handledArrivalPlanId = widget.initialArrivalPlan!.id;
      _applyPlanArrivalEncounter(
        widget.initialArrivalPlan!,
        canSetState: false,
      );
      widget.onArrivalPlanHandled?.call();
    }
    _maybeTriggerA1RoomEntryGuidance(canSetState: false);
    _resetIdleNudgeTimer();
    if (!widget.services.reduceMotion) {
      _ticker.start();
    }
  }

  @override
  void didUpdateWidget(TownRoomScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.spritePack, widget.spritePack) &&
        widget.spritePack != null) {
      _spritePack = widget.spritePack;
    }
    if (!identical(oldWidget.angledSpritePack, widget.angledSpritePack) &&
        widget.angledSpritePack != null) {
      _angledSpritePack = widget.angledSpritePack;
    }
    if (!identical(oldWidget.worldSprites, widget.worldSprites) &&
        widget.worldSprites != null) {
      _worldSprites = widget.worldSprites;
      _reloadBundleKeepingPlayer();
    }
    if (!identical(oldWidget.pointPack, widget.pointPack) &&
        widget.pointPack != null) {
      _pointPack = widget.pointPack;
      _reloadBundleKeepingPlayer();
    }
    if (!identical(oldWidget.angledPropPack, widget.angledPropPack) &&
        widget.angledPropPack != null) {
      _angledPropPack = widget.angledPropPack;
      _reloadBundleKeepingPlayer();
    }
    if (!identical(oldWidget.services.townEngine, widget.services.townEngine)) {
      _snapshotSub?.cancel();
      _bindEngine(widget.services.townEngine);
    }
    if (!identical(oldWidget.services.progress, widget.services.progress)) {
      _progressSub?.cancel();
      _bindProgress(widget.services.progress);
    }
    if (oldWidget.lifeStage != widget.lifeStage) {
      _refreshCachedSave();
    }
    if (!identical(oldWidget.services.townPack, widget.services.townPack) ||
        !identical(oldWidget.services.townEngine, widget.services.townEngine)) {
      _loadedRoomKey = null;
      _currentRoomId = null;
      _pendingDoorway = null;
      _walkSuppressDoorwayId = null;
      _disarmedDoorwayIds.clear();
      _lastPreloadedAudioKey = null;
      _lastAutoGreetedRoomKey = null;
      _activeGuidanceBeat = null;
      _lastTappedClosetProp = false;
      _lastTappedBedTouchAreaId = null;
      _selectedWordMeaning = null;
      _selectedWordMeaningNotifier.value = null;
      _dialogueText = null;
      _speechFeedbackText = null;
      _unrecordedClipIds.clear();
      final nextPack = widget.services.townPack;
      if (nextPack != null) {
        _unrecordedClipIds.addAll(
          TownA1Teacher.unrecordedManifestClipIds(nextPack),
        );
      }
      _roomPlayController?.dispose();
      _roomPlayController = null;
      _beckoningActive = false;
      _comeCueIntroduced = false;
      _metPropsSinceLastAsk = 0;
      _guidedFaceItemId = null;
      _syncRoomAndRender(notifyPaint: true);
      _maybeTriggerA1RoomEntryGuidance(canSetState: false);
      _resetIdleNudgeTimer();
    } else if (!identical(
          oldWidget.services.progress,
          widget.services.progress,
        ) ||
        oldWidget.spritePack != widget.spritePack ||
        oldWidget.angledSpritePack != widget.angledSpritePack ||
        oldWidget.lifeStage != widget.lifeStage) {
      _syncCompanionInRoom();
      _refreshA1UnlockCache();
      _renderCurrentFrame(notifyPaint: true);
    }

    if (widget.initialArrivalPlan != null &&
        widget.initialArrivalPlan!.id != _handledArrivalPlanId) {
      _handledArrivalPlanId = widget.initialArrivalPlan!.id;
      _applyPlanArrivalEncounter(
        widget.initialArrivalPlan!,
        canSetState: false,
      );
      widget.onArrivalPlanHandled?.call();
    }

    if (oldWidget.services.reduceMotion != widget.services.reduceMotion) {
      if (widget.services.reduceMotion) {
        if (_ticker.isActive) _ticker.stop();
        if (_walkTarget != null) {
          _playerX = _walkTarget!.x;
          _playerY = _walkTarget!.y;
          _walkTarget = null;
          _playerPose = CreatorPose.idle;
        }
        if (_companionTarget != null) {
          _companionX = _companionTarget!.x;
          _companionY = _companionTarget!.y;
          _companionTarget = null;
        }
        _sparkleTicks = 0;
        _companionWarmTicks = 0;
        _renderCurrentFrame(notifyPaint: true);
      } else {
        if (!_ticker.isActive) _ticker.start();
      }
    }
  }

  @override
  void dispose() {
    _clipChainGeneration++;
    _idleNudgeTimer?.cancel();
    _sleepTransitionTimer?.cancel();
    _roomTitleTimer?.cancel();
    _captionFadeTimer?.cancel();
    _cornerFadeTimer?.cancel();
    _cancelSpeechTurn();
    _snapshotSub?.cancel();
    _progressSub?.cancel();
    _roomPlayController?.dispose();
    _selectedWordMeaningNotifier.dispose();
    _ticker.dispose();
    _repaint.dispose();
    super.dispose();
  }

  void _refreshCachedSave() {
    _cachedSave = TownSaveStore.read(
      widget.services.storage(TownSaveStore.storageSpace),
    );
  }

  void _bindProgress(ProgressStore progress) {
    _progressSub = progress.changes.listen((_) {
      if (!mounted) return;
      setState(() {
        _refreshA1UnlockCache();
        _renderCurrentFrame(notifyPaint: true);
      });
    });
  }

  void _refreshA1UnlockCache() {
    final snapshot = _snapshot;
    final pack = widget.services.townPack;
    if (snapshot == null || pack == null) {
      _unlockedStages = const <String>{};
      _lockedTouchAreaIds = const <String>{};
      return;
    }
    _unlockedStages = snapshot.learnerLevel == CefrLevel.a1
        ? TownA1Layer.computeUnlockedA1Stages(
            pack: pack,
            progress: widget.services.progress,
          )
        : const <String>{};
    // Open-room props are never locked inside an open room (Fix 3).
    _lockedTouchAreaIds = const <String>{};
  }

  void _bindEngine(TownEngine? engine) {
    if (engine == null) {
      _snapshot = null;
      return;
    }
    _snapshot = engine.state;
    _quietMode = engine.state.quietMode;
    _snapshotSub = engine.changes.listen(_handleSnapshot);
  }

  void _handleSnapshot(TownSnapshot next) {
    if (!mounted) return;
    final prev = _snapshot;
    _snapshot = next;

    if (prev == null || prev.quietMode != next.quietMode) {
      _quietMode = next.quietMode;
      if (_quietMode) {
        _cancelSpeechTurn();
        _micState = NocheMicState.ready;
      }
    }

    final roomChanged =
        prev == null ||
        prev.currentBuildingId != next.currentBuildingId ||
        prev.currentRoomId != next.currentRoomId;
    if (prev == null || prev.learnerLevel != next.learnerLevel) {
      _refreshCachedSave();
    }
    if (roomChanged) {
      _clipChainGeneration++;
      _walkTarget = null;
      _pendingDoorway = null;
      _walkSuppressDoorwayId = null;
      _disarmedDoorwayIds.clear();
      _manualPanX = 0.0;
      _hasManualPan = false;
      _playerDirection = CreatorDirection.front;
      _playerPose = CreatorPose.idle;
      _playerWorldYaw = 0.0;
      _companionTarget = null;
      _companionDirection = CreatorDirection.front;
      _companionWorldYaw = null;
      _cam3dFocusX = null;
      _cam3dFocusY = null;
      _companionWarmTicks = 0;
      _companionWarmActive = false;
      _companionPokeText = null;
      _activeGuidanceBeat = null;
      _lastAutoGreetedRoomKey = null;
      _lockedInteractionHint = null;
      _shopFeedbackText = null;
      _itemsDrawerOpen = false;
      _lastDialogueSpeakerId = null;
      _lastSpokenClipId = null;
      _selectedWordMeaning = null;
      _selectedWordMeaningNotifier.value = null;
      _lastTappedClosetProp = false;
      _lastTappedBedTouchAreaId = null;
      _clearLocalA1PromptState();
      _freeTapLabel = null;
      _speechFeedbackText = null;
      _heldCorrectionItemId = null;
      _counterPlacedItemId = null;
      _previewedQuietOptionId = null;
      _sparkleTicks = 0;
      _beckoningActive = false;
      _comeCueIntroduced = false;
      _metPropsSinceLastAsk = 0;
      _guidedFaceItemId = null;
      _idleNudgeTimer?.cancel();
      if (_activeArrivalPlan?.buildingId != next.currentBuildingId) {
        _activeArrivalPlan = null;
        _dialogueText = null;
      }
    }

    if (next.activePrompt != null) {
      _activeGuidanceBeat = null;
      _comeCueIntroduced = false;
      _clearLocalA1PromptState();
    }

    if (next.activePrompt == null && _localA1Prompt == null) {
      _heldCorrectionItemId = null;
      _counterPlacedItemId = null;
      _previewedQuietOptionId = null;
      if (_micState != NocheMicState.right) {
        _micState = NocheMicState.ready;
      }
    } else if (next.activePrompt != null) {
      if (next.activePrompt!.kind != TownPromptKind.listening) {
        _heldCorrectionItemId = null;
      }
      if (next.activePrompt!.kind != TownPromptKind.wrongItemConfirm) {
        _counterPlacedItemId = null;
      }
      if (prev?.activePrompt != next.activePrompt) {
        _speechFeedbackText = null;
        _selectedWordMeaning = null;
        _lastTappedClosetProp = false;
        _previewedQuietOptionId = null;
        _companionWarmActive = false;
        _companionPokeText = null;
        _showCaption(
          scheduleFadeNow:
              next.activePrompt!.clipId == null ||
              next.activePrompt!.clipId!.isEmpty,
        );
        if (_activeSpeechTurn != null) {
          _cancelSpeechTurn();
        }
        if (next.activePrompt!.kind == TownPromptKind.speaking) {
          _micState = NocheMicState.ready;
        }
      }
    }

    setState(() {
      _syncRoomAndRender(notifyPaint: true);
      if (roomChanged) {
        _maybeTriggerA1RoomEntryGuidance(canSetState: false, roomChanged: true);
        _resetIdleNudgeTimer();
      }
    });
  }

  TownRoomLayout? _resolveRoomLayout(TownSnapshot? snapshot, TownPack? pack) {
    if (snapshot == null || pack == null) return null;
    return TownRoomVisualCache.resolveRoomLayout(
      pack,
      snapshot.currentBuildingId,
      roomId: snapshot.currentRoomId,
    );
  }

  bool _isHomeBuilding(TownSnapshot snapshot, TownPack pack) =>
      TownRoomVisualCache.isHomeBuildingFor(pack, snapshot.currentBuildingId);

  String _resolveRoomTitle(
    TownRoomLayout layout,
    TownPack pack,
    TownSnapshot snapshot,
  ) {
    for (final anchor in layout.signAnchors) {
      final raw = pack.signs[anchor.textKey]?.trim();
      if (raw != null && raw.isNotEmpty) {
        final concise = raw.split(' — ').first.trim();
        if (concise.isNotEmpty) return concise;
      }
    }
    final building = pack.layout.buildingById(snapshot.currentBuildingId);
    if (building != null) {
      final label = TownRoomTopBar.buildingLabel(
        building,
        pack,
      ).split(' — ').first.trim();
      if (label.isNotEmpty) return label;
    }
    return TownWording.roomFallbackLabel(layout.id);
  }

  void _showRoomTitle(
    TownRoomLayout layout,
    TownPack pack,
    TownSnapshot snapshot,
  ) {
    _roomTitleTimer?.cancel();
    final title = _resolveRoomTitle(layout, pack, snapshot);
    _roomTitleText = title;
    _roomTitleVisible = title.isNotEmpty;
    _roomTitleMounted = title.isNotEmpty;
    if (!_roomTitleMounted) return;
    _roomTitleTimer = Timer(TownMotion.roomTitleDisplay, () {
      if (!mounted) return;
      setState(() {
        _roomTitleVisible = false;
        if (widget.services.reduceMotion) {
          _roomTitleMounted = false;
        }
      });
    });
  }

  void _showCaption({bool scheduleFadeNow = false}) {
    _captionFadeTimer?.cancel();
    _captionVisible = true;
    _captionMounted = true;
    if (scheduleFadeNow) {
      _scheduleCaptionAutoFade();
    }
  }

  void _scheduleCaptionAutoFade() {
    _captionFadeTimer?.cancel();
    _captionFadeTimer = Timer(TownMotion.captionAutoFadeDelay, () {
      if (!mounted) return;
      setState(() {
        _captionVisible = false;
        if (widget.services.reduceMotion) {
          _captionMounted = false;
        }
      });
    });
  }

  /// Builds the room again (the world sprites have just arrived) and puts the player back where they were.
  void _reloadBundleKeepingPlayer() {
    _loadedRoomKey = null;
    _syncRoomAndRender(notifyPaint: true, keepScene: true);
  }

  void _syncRoomAndRender({
    required bool notifyPaint,
    bool deferFrameCallback = false,
    bool keepScene = false,
  }) {
    final snapshot = _snapshot;
    final pack = widget.services.townPack;
    final layout = _resolveRoomLayout(snapshot, pack);
    if (snapshot == null || pack == null || layout == null) {
      _roomPlayController?.dispose();
      _roomPlayController = null;
      _bundle = null;
      _ppEngine = null;
      _loadedRoomKey = null;
      _currentRoomId = null;
      _pendingDoorway = null;
      _walkSuppressDoorwayId = null;
      _disarmedDoorwayIds.clear();
      _lastPreloadedAudioKey = null;
      _unlockedStages = const <String>{};
      _lockedTouchAreaIds = const <String>{};
      return;
    }

    final nextScript = TownPorchScript.roomPlayScriptFor(
      layout.id,
      pack,
      isA1KidMode: isA1KidMode,
    );
    var enteredRoomPlay = false;
    if (nextScript == null) {
      if (_roomPlayController != null) {
        _roomPlayController!.dispose();
        _roomPlayController = null;
      }
    } else if (_roomPlayController == null ||
        _roomPlayController!.script.roomId != nextScript.roomId) {
      _roomPlayController?.dispose();
      _roomPlayController = TownRoomPlayController(
        script: nextScript,
        pack: pack,
        lineDeck: _lineDeck,
        progress: widget.services.progress,
        clock: widget.services.clock,
        initialWorldFlags: _cachedSave?.worldFlags,
        onSpeak: _handleRoomPlaySpeak,
      );
      enteredRoomPlay = true;
    }

    final roomKey = '${snapshot.currentBuildingId}:${layout.id}';
    if (_loadedRoomKey != roomKey) {
      _loadedRoomKey = roomKey;
      final isHome = _isHomeBuilding(snapshot, pack);
      final cache = widget.roomCache;
      _bundle = cache != null
          ? cache.getOrBuild(
              layout: layout,
              pack: pack,
              isHomeBuilding: isHome,
              worldSprites: _worldSprites,
              pointPack: _pointPack,
              angledPropPack: _angledPropPack,
              block: snapshot.timeBlock,
            )
          : TownRoomVisualBundle.build(
              layout: layout,
              pack: pack,
              isHomeBuilding: isHome,
              worldSprites: _worldSprites,
              pointPack: _pointPack,
              angledPropPack: _angledPropPack,
              initialBlock: snapshot.timeBlock,
            );
      _ppEngine = PpEngine(w: layout.sizeW, h: layout.sizeH, s: 26);
      final spawn = layout.spots['spawn'];
      // the same room built again (the sprites arrived): the player and the companion stay where they were, before
      // the first picture of the new bundle is drawn
      if (!keepScene) {
        final fromRoomId = _currentRoomId;
        _currentRoomId = layout.id;
        _pendingDoorway = null;
        _walkSuppressDoorwayId = null;
        _walkTarget = null;
        _disarmedDoorwayIds.clear();
        _cornerFadeTimer?.cancel();
        _activeCorner = TownRoomCorner.se;
        _cornerPinnedByUser = false;
        _cameraZoom = _bundle!.is3dRoom ? 2 : 1;
        _zoomPinnedByUser = false;
        _allowGuidanceAutoZoom = false;
        _focusedPropTouchAreaId = null;
        _focusedPropItemId = null;
        _cornerFadeOpacity = 1.0;
        _isCornerTransitioning = false;
        _playerWorldYaw = 0.0;
        _companionWorldYaw = null;
        _cam3dFocusX = null;
        _cam3dFocusY = null;

        TownRoomDoorway? matchingReturn;
        if (fromRoomId != null && fromRoomId != layout.id) {
          for (final d in _bundle!.layout.doorways) {
            if (d.targetKind == TownDoorwayTargetKind.room &&
                d.targetRoomId == fromRoomId) {
              matchingReturn = d;
              break;
            }
          }
        }
        if (matchingReturn != null) {
          final arrival = _bundle!.doorwayArrivalSpot(matchingReturn);
          _playerX = arrival.x;
          _playerY = arrival.y;
          _disarmedDoorwayIds.add(matchingReturn.id);
        } else {
          _playerX = spawn?.x ?? (layout.sizeW / 2);
          _playerY = spawn?.y ?? (layout.sizeH * 0.7);
        }
        _showRoomTitle(layout, pack, snapshot);
      }
      final clamped = _bundle!.runtime.clampToWalkable(_playerX, _playerY);
      _playerX = clamped.x;
      _playerY = clamped.y;
      if (!keepScene) {
        for (final d in _bundle!.layout.doorways) {
          if (_bundle!.isInDoorwayTriggerZone(
            (x: _playerX, y: _playerY),
            d,
            margin: 8.0,
          )) {
            _disarmedDoorwayIds.add(d.id);
          }
        }
      }

      if (_bundle!.is3dRoom) {
        _sync3dFrameForZoom(_cameraZoom);
      } else {
        final maxLayW = layout.sizeW >= 6
            ? layout.sizeW - (layout.sizeW % 6)
            : layout.sizeW;
        final maxLayH = layout.sizeH >= 6
            ? layout.sizeH - (layout.sizeH % 6)
            : layout.sizeH;
        final initW = (layout.sizeW <= frameMaxW && layout.sizeH <= frameMaxH)
            ? maxLayW
            : math.min(_frame.w, maxLayW);
        final initH = (layout.sizeH <= frameMaxH && layout.sizeW <= frameMaxW)
            ? maxLayH
            : math.min(_frame.h, maxLayH);
        if (initW > 0 &&
            initH > 0 &&
            (initW != _frame.w || initH != _frame.h)) {
          _frame = StoryFrame(initW, initH, 1);
          _displayPixels = Uint32List(initW * initH);
        }
      }
      if (enteredRoomPlay && _roomPlayController != null) {
        _roomPlayController!.enterRoom();
        _persistRoomPlayState();
      }
      _syncCompanionInRoom(preserveExisting: keepScene);
    } else {
      if (enteredRoomPlay && _roomPlayController != null) {
        _roomPlayController!.enterRoom();
        _persistRoomPlayState();
      }
      _syncCompanionInRoom(preserveExisting: true);
    }

    final presentNpcs = TownA1Layer.npcsForRoom(
      pack: pack,
      snapshot: snapshot,
      layout: layout,
      isA1KidMode: isA1KidMode,
      lifeStage: _resolvedLifeStage(),
      worldFlags: _cachedSave?.worldFlags ?? const {},
    );
    final guestIds =
        _roomPlayController?.snapshot.guests.values
            .where((g) => g.visible)
            .map((g) => g.npcId)
            .toList(growable: false) ??
        const <String>[];
    final activeCompanion = _activeCompanionNpc(pack);
    final preloadKey =
        '${snapshot.currentBuildingId}:${layout.id}:${snapshot.timeBlock.name}:${snapshot.learnerLevel.name}:${presentNpcs.map((n) => n.id).join(',')}:${guestIds.join(',')}';
    if (_lastPreloadedAudioKey != preloadKey) {
      _lastPreloadedAudioKey = preloadKey;
      _preloadRoomClips(
        pack: pack,
        layout: layout,
        snapshot: snapshot,
        presentNpcs: presentNpcs,
        activeCompanion: activeCompanion,
      );
    }

    _refreshA1UnlockCache();
    _renderCurrentFrame(
      notifyPaint: notifyPaint,
      deferFrameCallback: deferFrameCallback,
    );
  }

  TownNpc? _activeCompanionNpc(TownPack pack) {
    final snapshot = _snapshot;
    final layout = _bundle?.layout;
    if (!isA1KidMode || snapshot == null || layout == null) return null;
    return TownA1Layer.activeCompanionForRoom(
      pack: pack,
      snapshot: snapshot,
      layout: layout,
      isA1KidMode: true,
      lifeStage: _resolvedLifeStage(),
      worldFlags: _cachedSave?.worldFlags ?? const {},
    );
  }

  void _syncCompanionInRoom({bool preserveExisting = false}) {
    final pack = widget.services.townPack;
    final bundle = _bundle;
    if (pack == null || bundle == null) {
      _companionX = null;
      _companionY = null;
      _companionTarget = null;
      return;
    }
    final companion = _activeCompanionNpc(pack);
    if (companion == null) {
      _companionX = null;
      _companionY = null;
      _companionTarget = null;
      return;
    }
    if (_roomPlayController != null) {
      _syncCompanionToRoomPlay(
        bundle,
        snap: !preserveExisting || widget.services.reduceMotion,
      );
      return;
    }
    if (preserveExisting && _companionX != null && _companionY != null) {
      return;
    }
    final homeSpot = TownA1Layer.companionHomeSpot(bundle.layout, companion, (
      x: _playerX,
      y: _playerY,
    ));
    final targetY = bundle.is3dRoom
        ? homeSpot.y
        : math.min(homeSpot.y, bundle.layout.sizeH * 0.66);
    final clamped = bundle.runtime.clampToWalkable(homeSpot.x, targetY);
    _companionX = clamped.x;
    _companionY = clamped.y;
    _companionTarget = null;
    _companionDirection = CreatorDirection.front;
  }

  void _renderCurrentFrame({
    required bool notifyPaint,
    bool deferFrameCallback = false,
  }) {
    final snapshot = _snapshot;
    final pack = widget.services.townPack;
    final bundle = _bundle;
    final ppEngine = _ppEngine;
    if (snapshot == null ||
        pack == null ||
        bundle == null ||
        ppEngine == null) {
      return;
    }

    final isHome = _isHomeBuilding(snapshot, pack);
    final kidMode = isA1KidMode;
    final flags = TownVisualFlags.computeFlags(
      layout: bundle.layout,
      snapshot: snapshot,
      isHomeBuilding: isHome,
      activeHomeItemToggles: _activeHomeItemToggles,
      suppressBillsNeed: kidMode,
    );
    _activeVisualFlags = flags;
    _displayedTopNeed = TownVisualFlags.topNeedFor(
      snapshot.areaNeeds,
      suppressBillsNeed: kidMode,
    );

    if (bundle.is3dRoom) {
      final prompt = effectiveActivePrompt;
      final isListening = prompt?.kind == TownPromptKind.listening;
      final companionShowingProp =
          !isListening &&
          kidMode &&
          companionPose == TownNpcPose.kneeling &&
          ((_allowGuidanceAutoZoom &&
                  _activeGuidanceBeat?.targetItemId != null &&
                  !_activeGuidanceBeat!.isRoomGreeting &&
                  _guidedFaceItemId == _activeGuidanceBeat!.targetItemId) ||
              _heldCorrectionItemId != null ||
              prompt?.kind == TownPromptKind.speaking);
      final effectiveZoom = _zoomPinnedByUser
          ? _cameraZoom
          : (isListening ? 1 : 2);
      if (!_zoomPinnedByUser) {
        _cameraZoom = effectiveZoom;
      }
      _sync3dFrameForZoom(effectiveZoom);

      final double focusX;
      final double focusY;
      if (effectiveZoom <= 1) {
        focusX = bundle.pictureW * 0.5;
        focusY = bundle.pictureH * 0.5;
        _cam3dFocusX = focusX;
        _cam3dFocusY = focusY;
      } else {
        final playerProj = bundle.projectFloorPoint(
          _playerX,
          _playerY,
          corner: _activeCorner,
          block: snapshot.timeBlock,
        );
        var targetX = playerProj.x;
        var targetY = playerProj.y - 66.0;
        final activePropKey =
            _focusedPropTouchAreaId ??
            _focusedPropItemId ??
            _activeGuidanceBeat?.targetItemId ??
            _heldCorrectionItemId ??
            prompt?.dueWordId;
        final inspectingProp =
            ((_focusedPropTouchAreaId != null && _walkTarget == null) ||
                companionShowingProp) &&
            activePropKey != null;
        var blendedProp = false;
        if (inspectingProp) {
          final propRect = bundle.projectedRectForItemOrTouchArea(
            activePropKey,
            corner: _activeCorner,
            block: snapshot.timeBlock,
          );
          if (propRect != null) {
            final px = propRect.x + propRect.w * 0.5;
            final py = propRect.y + propRect.h * 0.5;
            final compPos = companionPosition;
            if (companionShowingProp && compPos != null) {
              final compProj = bundle.projectFloorPoint(
                compPos.x,
                compPos.y,
                corner: _activeCorner,
                block: snapshot.timeBlock,
              );
              targetX = (compProj.x + px) * 0.5;
              targetY = ((compProj.y - 66.0) + py) * 0.5;
            } else {
              targetX = (playerProj.x + px) * 0.5;
              targetY = ((playerProj.y - 66.0) + py) * 0.5;
            }
            blendedProp = true;
          }
        }
        if (!blendedProp) {
          targetX = targetX * 0.65 + (bundle.pictureW * 0.5) * 0.35;
          targetY = targetY * 0.65 + (bundle.pictureH * 0.5) * 0.35;
        }
        if (!widget.services.reduceMotion &&
            _cam3dFocusX != null &&
            _cam3dFocusY != null) {
          final dxCam = targetX - _cam3dFocusX!;
          final dyCam = targetY - _cam3dFocusY!;
          if (dxCam.abs() < 0.5 && dyCam.abs() < 0.5) {
            _cam3dFocusX = targetX;
            _cam3dFocusY = targetY;
          } else {
            _cam3dFocusX = _cam3dFocusX! + dxCam * 0.30;
            _cam3dFocusY = _cam3dFocusY! + dyCam * 0.30;
          }
        } else {
          _cam3dFocusX = targetX;
          _cam3dFocusY = targetY;
        }
        focusX = _cam3dFocusX!;
        focusY = _cam3dFocusY!;
      }
      _cam = bundle.cameraAt(
        _playerX,
        _playerY,
        zoom: 1,
        frame: _frame,
        corner: _activeCorner,
        focusPicX: focusX,
        focusPicY: focusY,
        block: snapshot.timeBlock,
        overview: effectiveZoom <= 1,
      );
    } else {
      _cam = bundle.runtime.cameraAt(
        _playerX,
        _playerY,
        zoom: 1,
        frame: _frame,
      );
    }

    final expectedLen =
        (bundle.is3dRoom &&
            _angledSpritePack != null &&
            _angledSpritePack!.isAngled)
        ? _angledSpritePack!.cellWidth * _angledSpritePack!.cellHeight
        : 48 * 64;
    if (_playerPixels.length != expectedLen) {
      _playerPixels = Uint32List(expectedLen);
    }

    final prompt = effectiveActivePrompt;
    final listeningIds =
        prompt != null && prompt.kind == TownPromptKind.listening
        ? [
            for (final opt in prompt.options)
              if ((opt.itemId ?? opt.id).isNotEmpty) (opt.itemId ?? opt.id),
          ]
        : const <String>[];

    _npcDrawn.clear();
    _npcHitRects = bundle.renderFrame(
      npcDrawnOut: _npcDrawn,
      engine: ppEngine,
      display: _displayPixels,
      frame: _frame,
      cam: _cam,
      snapshot: snapshot,
      pack: pack,
      isHomeBuilding: isHome,
      activeFlags: flags,
      activeHomeItemToggles: _activeHomeItemToggles,
      playerX: _playerX,
      playerY: _playerY,
      playerDirection: _playerDirection,
      playerPose: _playerPose,
      animTick: _animTick,
      spritePack: _spritePack,
      angledSpritePack: _angledSpritePack,
      playerSpriteOut: _playerPixels,
      highlightTouchAreaId: _lastReactedTouchAreaId,
      sparkleTicks: _sparkleTicks,
      listeningOptionItemIds: listeningIds,
      heldCorrectionItemId: _heldCorrectionItemId,
      counterPlacedItemId: _counterPlacedItemId,
      companionNpcId: activeCompanionId,
      companionPosition: companionPosition,
      companionDirection: _companionDirection,
      companionPose: companionPose,
      companionWarmReaction: isCompanionWarmReactionActive,
      playerWorldYaw: _playerWorldYaw,
      companionWorldYaw: _companionWorldYaw,
      suppressBillsNeed: kidMode,
      lockedTouchAreaIds: lockedTouchAreaIds,
      guidedTargetItemId: _guidedTargetItemId,
      guidedDoorwayId: _guidedDoorwayId,
      isA1KidMode: kidMode,
      lifeStage: _resolvedLifeStage(),
      worldFlags: _cachedSave?.worldFlags ?? const {},
      corner: _activeCorner,
      roomPlaySnapshot: _roomPlayController?.snapshot,
    );

    if (notifyPaint) {
      _repaint.notify();
    }
    final onFrameRendered = widget.onFrameRendered;
    if (onFrameRendered != null) {
      if (deferFrameCallback) {
        if (!_frameCallbackScheduled) {
          _frameCallbackScheduled = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _frameCallbackScheduled = false;
            if (!mounted) return;
            widget.onFrameRendered?.call(_displayPixels);
          });
        }
      } else {
        onFrameRendered(_displayPixels);
      }
    }
  }

  void _onTick(Duration elapsed) {
    if (!mounted || widget.services.reduceMotion) return;
    final bucket = elapsed.inMicroseconds ~/ _frameIntervalMicros;
    if (bucket == _lastTickBucket) return;
    _lastTickBucket = bucket;
    _animTick = bucket;

    final bundle = _bundle;
    final prevX = _playerX;
    final prevY = _playerY;
    if (bundle != null && _walkTarget != null) {
      final target = _walkTarget!;
      final dx = target.x - _playerX;
      final dy = target.y - _playerY;
      final dist = math.sqrt(dx * dx + dy * dy);
      if (dist <= 2.5) {
        final clamped = bundle.runtime.clampToWalkable(target.x, target.y);
        _playerX = clamped.x;
        _playerY = clamped.y;
        _walkTarget = null;
        _playerPose = CreatorPose.idle;
        _playerDirection = CreatorDirection.front;
        _aimPlayerTowardFocusedProp(bundle);
        if (_walkSuppressDoorwayId != null) {
          _disarmedDoorwayIds.add(_walkSuppressDoorwayId!);
          _walkSuppressDoorwayId = null;
        }
      } else {
        final stepFromX = _playerX;
        final stepFromY = _playerY;
        final next = bundle.runtime.moveTowards(
          (x: _playerX, y: _playerY),
          target,
          4.5,
        );
        _playerX = next.x;
        _playerY = next.y;
        _playerPose = CreatorPose.walk;
        _playerDirection = _directionForStep(
          bundle,
          stepFromX,
          stepFromY,
          next.x,
          next.y,
        );
        _updatePlayerWorldYaw(bundle, stepFromX, stepFromY, next.x, next.y);
      }
      if (bundle.is3dRoom && !_cornerPinnedByUser) {
        final suggested = bundle.scene3d!.suggestCornerForPlayer(
          _playerX,
          _playerY,
          _activeCorner,
        );
        if (suggested != _activeCorner) {
          _triggerCornerSwitch(suggested);
        }
      }
    }

    if (bundle != null) {
      final playerPos = (x: _playerX, y: _playerY);
      final moved =
          (_playerX - prevX).abs() > 1e-6 || (_playerY - prevY).abs() > 1e-6;
      _rearmExitedDoorways(bundle);
      if (_pendingDoorway != null) {
        final targetDoor = _pendingDoorway!;
        if (_walkTarget == null ||
            bundle.isInDoorwayTriggerZone(playerPos, targetDoor)) {
          _pendingDoorway = null;
          _walkTarget = null;
          _playerPose = CreatorPose.idle;
          _playerDirection = CreatorDirection.front;
          _enterDoorway(targetDoor);
        }
      } else if (moved) {
        for (final d in bundle.layout.doorways) {
          if (_disarmedDoorwayIds.contains(d.id) ||
              _walkSuppressDoorwayId == d.id) {
            continue;
          }
          if (!_isActionableDoorway(d)) continue;
          if (bundle.isInDoorwayTriggerZone(playerPos, d)) {
            _walkTarget = null;
            _playerPose = CreatorPose.idle;
            _playerDirection = CreatorDirection.front;
            _disarmedDoorwayIds.add(d.id);
            final roomPlay = _roomPlayController;
            if (roomPlay != null && d.id == TownPorchScript.livingDoorwayId) {
              if (roomPlay.snapshot.isGatedDoorwayUnlocked) {
                roomPlay.tryEnterDoorway(d.id);
                _persistRoomPlayState();
                _enterDoorway(d);
              } else {
                roomPlay.useFixture(TownPorchScript.doorFixtureId);
                _persistRoomPlayState();
                _syncCompanionToRoomPlay(bundle);
                setState(() => _renderCurrentFrame(notifyPaint: true));
              }
            } else {
              _enterDoorway(d);
            }
            break;
          }
        }
      }
    }

    if (bundle != null &&
        _companionTarget != null &&
        _companionX != null &&
        _companionY != null) {
      final cTarget = _companionTarget!;
      final cdx = cTarget.x - _companionX!;
      final cdy = cTarget.y - _companionY!;
      final cdist = math.sqrt(cdx * cdx + cdy * cdy);
      if (cdist <= 2.5) {
        final clamped = bundle.runtime.clampToWalkable(cTarget.x, cTarget.y);
        _companionX = clamped.x;
        _companionY = clamped.y;
        _companionTarget = null;
        _companionWorldYaw = null;
        _companionDirection = _directionTowardItemOrFront(
          bundle.layout,
          _guidedFaceItemId,
          clamped,
        );
      } else {
        final next = bundle.runtime.moveTowards(
          (x: _companionX!, y: _companionY!),
          cTarget,
          4.2,
        );
        final stepDx = next.x - _companionX!;
        final stepDy = next.y - _companionY!;
        if (bundle.is3dRoom) {
          final w0 = bundle.scene3d!.roomFloorSpace.toWorld(
            _companionX!,
            _companionY!,
          );
          final w1 = bundle.scene3d!.roomFloorSpace.toWorld(next.x, next.y);
          final dwx = w1.x - w0.x;
          final dwy = w1.y - w0.y;
          if (dwx * dwx + dwy * dwy > 1e-6) {
            _companionWorldYaw = math.atan2(dwy, dwx);
          }
        }
        _companionX = next.x;
        _companionY = next.y;
        if (stepDx.abs() > stepDy.abs()) {
          _companionDirection = stepDx >= 0
              ? CreatorDirection.right
              : CreatorDirection.left;
        } else {
          _companionDirection = stepDy >= 0
              ? CreatorDirection.front
              : CreatorDirection.back;
        }
      }
    }

    if (_sparkleTicks > 0) {
      _sparkleTicks--;
    }
    if (_companionWarmTicks > 0) {
      _companionWarmTicks--;
    }

    _renderCurrentFrame(notifyPaint: true);
  }

  CreatorDirection _directionTowardItemOrFront(
    TownRoomLayout layout,
    String? itemId,
    TownPoint from,
  ) {
    if (itemId == null) return CreatorDirection.front;
    for (final ta in layout.touchAreas) {
      if (ta.itemId != itemId) continue;
      final dx = (ta.x + ta.w / 2) - from.x;
      final dy = (ta.y + ta.h / 2) - from.y;
      if (dx.abs() > dy.abs()) {
        return dx >= 0 ? CreatorDirection.right : CreatorDirection.left;
      }
      return dy >= 0 ? CreatorDirection.front : CreatorDirection.back;
    }
    return CreatorDirection.front;
  }

  void _leadCompanionToTarget({
    required TownRoomVisualBundle bundle,
    String? targetItemId,
    String? targetDoorwayId,
  }) {
    if (!isA1KidMode ||
        activeCompanionId == null ||
        _companionX == null ||
        _companionY == null) {
      return;
    }
    TownPoint? spot;
    if (targetItemId != null) {
      if (bundle.is3dRoom) {
        spot = bundle.standSpotFor3dItem(
          targetItemId,
          from: (x: _companionX!, y: _companionY!),
        );
      }
      spot ??= TownA1Teacher.companionStandSpotForProp(
        layout: bundle.layout,
        itemId: targetItemId,
        referencePos: (x: _companionX!, y: _companionY!),
      );
      if (spot == null) {
        final obs = bundle.obstacleForTouchOrItem(itemId: targetItemId);
        if (obs != null) {
          spot = bundle.runtime.standSpotForObstacle(
            obs,
            from: (x: _companionX!, y: _companionY!),
          );
        }
      }
    } else if (targetDoorwayId != null) {
      TownRoomDoorway? targetDoor;
      for (final d in bundle.layout.doorways) {
        if (d.id == targetDoorwayId) {
          targetDoor = d;
          break;
        }
      }
      spot = TownA1Teacher.companionStandSpotForDoorway(
        layout: bundle.layout,
        doorwayId: targetDoorwayId,
      );
      if (spot == null && targetDoor != null) {
        spot = bundle.doorwayArrivalSpot(targetDoor);
      }
    }
    if (spot == null) return;
    final clamped = bundle.runtime.clampToWalkable(spot.x, spot.y);
    _guidedFaceItemId = targetItemId;
    if (widget.services.reduceMotion) {
      _companionX = clamped.x;
      _companionY = clamped.y;
      _companionTarget = null;
      _companionWorldYaw = null;
      _companionDirection = _directionTowardItemOrFront(
        bundle.layout,
        targetItemId,
        clamped,
      );
      return;
    }
    final dx = clamped.x - _companionX!;
    final dy = clamped.y - _companionY!;
    if (math.sqrt(dx * dx + dy * dy) <= 2.5) {
      _companionX = clamped.x;
      _companionY = clamped.y;
      _companionTarget = null;
      _companionWorldYaw = null;
      _companionDirection = _directionTowardItemOrFront(
        bundle.layout,
        targetItemId,
        clamped,
      );
      return;
    }
    _companionTarget = clamped;
    if (bundle.is3dRoom) {
      final w0 = bundle.scene3d!.roomFloorSpace.toWorld(
        _companionX!,
        _companionY!,
      );
      final w1 = bundle.scene3d!.roomFloorSpace.toWorld(clamped.x, clamped.y);
      final dwx = w1.x - w0.x;
      final dwy = w1.y - w0.y;
      if (dwx * dwx + dwy * dwy > 1e-6) {
        _companionWorldYaw = math.atan2(dwy, dwx);
      }
    }
    if (dx.abs() > dy.abs()) {
      _companionDirection = dx >= 0
          ? CreatorDirection.right
          : CreatorDirection.left;
    } else {
      _companionDirection = dy >= 0
          ? CreatorDirection.front
          : CreatorDirection.back;
    }
  }

  void _resetIdleNudgeTimer() {
    _idleNudgeTimer?.cancel();
    if (_roomPlayController != null) return;
    if (!mounted || !isA1KidMode || activeCompanionId == null) return;
    if (effectiveActivePrompt != null ||
        _sleepTransitionActive ||
        _itemsDrawerOpen) {
      return;
    }
    _idleNudgeTimer = Timer(widget.idleNudgeDelay, _handleIdleNudge);
  }

  void _handleIdleNudge() {
    if (_roomPlayController != null) return;
    if (!mounted ||
        !isA1KidMode ||
        effectiveActivePrompt != null ||
        _sleepTransitionActive ||
        _itemsDrawerOpen) {
      return;
    }
    final snapshot = _snapshot;
    final pack = widget.services.townPack;
    final bundle = _bundle;
    final companionId = activeCompanionId;
    final companion = companionId != null ? pack?.npcs[companionId] : null;
    if (snapshot == null ||
        pack == null ||
        bundle == null ||
        companion == null) {
      return;
    }

    final due = _nextInRoomReviewTarget(pack, snapshot, bundle.layout);
    final nextItem =
        due?.item ??
        TownA1Teacher.nextUnmetRoomItem(
          pack: pack,
          layout: bundle.layout,
          progress: widget.services.progress,
          introducedItemIds: _introducedItemIds,
          preferUnintroduced: true,
          avoidDoorwayOverlap: true,
        );
    final topNeed = TownVisualFlags.topNeedFor(
      snapshot.areaNeeds,
      suppressBillsNeed: true,
    );
    final doorwayId = nextItem == null
        ? TownA1Teacher.doorwayForNeedOrNextRoom(
            pack: pack,
            layout: bundle.layout,
            progress: widget.services.progress,
            activeNeed: topNeed,
          )
        : null;
    if (nextItem == null && doorwayId == null) return;

    _allowGuidanceAutoZoom = true;
    _leadCompanionToTarget(
      bundle: bundle,
      targetItemId: nextItem?.id,
      targetDoorwayId: doorwayId,
    );
    final stageOrder = TownA1Teacher.activeA1StageOrder(
      pack: pack,
      progress: widget.services.progress,
    );
    final beckonRule = TownA1Teacher.selectBeckonOrMoveRule(
      pack: pack,
      speaker: companion,
      room: bundle.layout,
      unrecordedClipIds: _unrecordedClipIds,
      lineDeck: _lineDeck,
      activeStageOrder: stageOrder,
      forbiddenTargetItem: nextItem,
    );

    final text = beckonRule?.template.trim() ?? '';
    final clipId = beckonRule?.clipId;
    _beckoningActive = true;
    _comeCueIntroduced = TownA1Teacher.cueIntroducesComeVerb(
      pack: pack,
      rule: beckonRule,
      spokenText: text,
    );
    _activeGuidanceBeat = TownA1GuidanceBeat(
      mode: nextItem != null
          ? TownA1TeachingMode.introduce
          : TownA1TeachingMode.needGuidance,
      text: text,
      clipId: clipId,
      targetItemId: nextItem?.id,
      targetDoorwayId: doorwayId,
      isRoomGreeting: false,
      introducesComeVerb: _comeCueIntroduced,
    );
    if (text.isNotEmpty) {
      _companionWarmActive = true;
      _companionPokeText = text;
      _lastDialogueSpeakerId = companion.id;
    } else {
      _companionWarmActive = false;
      _companionPokeText = null;
    }
    if (clipId != null && clipId.trim().isNotEmpty) {
      unawaited(_playClipWithFallback(clipId));
    }
    setState(() => _renderCurrentFrame(notifyPaint: true));
    _resetIdleNudgeTimer();
  }

  CreatorDirection _directionForStep(
    TownRoomVisualBundle bundle,
    double fromX,
    double fromY,
    double toX,
    double toY,
  ) {
    if (bundle.is3dRoom) {
      final p0 = bundle.projectFloorPoint(fromX, fromY, corner: _activeCorner);
      final p1 = bundle.projectFloorPoint(toX, toY, corner: _activeCorner);
      final sdx = p1.x - p0.x;
      final sdy = p1.y - p0.y;
      if (sdx.abs() > sdy.abs()) {
        return sdx >= 0 ? CreatorDirection.right : CreatorDirection.left;
      }
      return sdy >= 0 ? CreatorDirection.front : CreatorDirection.back;
    }
    final dx = toX - fromX;
    final dy = toY - fromY;
    if (dx.abs() > dy.abs()) {
      return dx >= 0 ? CreatorDirection.right : CreatorDirection.left;
    }
    return dy >= 0 ? CreatorDirection.front : CreatorDirection.back;
  }

  void _updatePlayerWorldYaw(
    TownRoomVisualBundle bundle,
    double fromX,
    double fromY,
    double toX,
    double toY,
  ) {
    if (!bundle.is3dRoom) return;
    final w0 = bundle.scene3d!.roomFloorSpace.toWorld(fromX, fromY);
    final w1 = bundle.scene3d!.roomFloorSpace.toWorld(toX, toY);
    final dwx = w1.x - w0.x;
    final dwy = w1.y - w0.y;
    if (dwx * dwx + dwy * dwy > 1e-6) {
      _playerWorldYaw = math.atan2(dwy, dwx);
    }
  }

  void _aimPlayerTowardFocusedProp(TownRoomVisualBundle bundle) {
    if (!bundle.is3dRoom) return;
    final key = _focusedPropTouchAreaId ?? _focusedPropItemId;
    if (key == null) return;
    final targets = bundle.scene3d!
        .bakeFor(_snapshot?.timeBlock ?? TownTimeBlock.morning, _activeCorner)
        .hitTargets;
    for (final t in targets) {
      if (t.touchAreaId == key || t.itemId == key || t.id == key) {
        final pw = bundle.scene3d!.roomFloorSpace.toWorld(_playerX, _playerY);
        final dwx = t.worldCenter.x - pw.x;
        final dwy = t.worldCenter.y - pw.y;
        if (dwx * dwx + dwy * dwy > 1e-6) {
          _playerWorldYaw = math.atan2(dwy, dwx);
        }
        return;
      }
    }
  }

  void _movePlayerTo(TownPoint target, TownRoomVisualBundle bundle) {
    _manualPanX = 0.0;
    _hasManualPan = false;
    final dest = bundle.runtime.clampToWalkable(target.x, target.y);
    final dx = dest.x - _playerX;
    final dy = dest.y - _playerY;
    if (dx.abs() > 0.5 || dy.abs() > 0.5) {
      _playerDirection = _directionForStep(
        bundle,
        _playerX,
        _playerY,
        dest.x,
        dest.y,
      );
      _updatePlayerWorldYaw(bundle, _playerX, _playerY, dest.x, dest.y);
    }
    if (widget.services.reduceMotion) {
      _playerX = dest.x;
      _playerY = dest.y;
      _walkTarget = null;
      _playerPose = CreatorPose.idle;
      _aimPlayerTowardFocusedProp(bundle);
      _rearmExitedDoorways(bundle);
      if (bundle.is3dRoom && !_cornerPinnedByUser) {
        final suggested = bundle.scene3d!.suggestCornerForPlayer(
          _playerX,
          _playerY,
          _activeCorner,
        );
        if (suggested != _activeCorner) {
          _activeCorner = suggested;
          _cam3dFocusX = null;
          _cam3dFocusY = null;
        }
      }
    } else {
      _walkTarget = dest;
      _playerPose = CreatorPose.walk;
    }

    if (isA1KidMode &&
        _beckoningActive &&
        _comeCueIntroduced &&
        _companionX != null &&
        _companionY != null) {
      final cdx = dest.x - _companionX!;
      final cdy = dest.y - _companionY!;
      if (cdx * cdx + cdy * cdy <= 36.0 * 36.0) {
        final pack = widget.services.townPack;
        final comeItem = pack?.items['verb_come_imp'];
        if (comeItem != null &&
            !TownA1Layer.isItemMetInProgress(
              widget.services.progress,
              comeItem,
            )) {
          TownA1Layer.recordWordMetInProgress(
            widget.services.progress,
            'verb_come_imp',
          );
          _sessionRecheckIds.add('verb_come_imp');
        }
        _beckoningActive = false;
        _comeCueIntroduced = false;
      }
    }

    final hasGuidedTarget =
        _activeGuidanceBeat?.targetItemId != null ||
        _activeGuidanceBeat?.targetDoorwayId != null ||
        _heldCorrectionItemId != null ||
        _beckoningActive;
    final roomPlay = _roomPlayController;
    final allowTrailing =
        roomPlay == null ||
        (roomPlay.snapshot.mama.mode == TownMamaMode.withYou &&
            roomPlay.snapshot.mama.currentSpotId == null);
    if (isA1KidMode &&
        activeCompanionId != null &&
        !hasGuidedTarget &&
        allowTrailing) {
      final trail = TownA1Layer.trailingPosition(
        playerPos: dest,
        playerDir: _playerDirection,
      );
      final clampedTrail = bundle.runtime.clampToWalkable(trail.x, trail.y);
      if (widget.services.reduceMotion) {
        _companionX = clampedTrail.x;
        _companionY = clampedTrail.y;
        _companionTarget = null;
        _companionDirection = CreatorDirection.front;
      } else {
        _companionTarget = clampedTrail;
      }
    }
  }

  TownTouchArea? _resolveTouchAreaForHit(
    TownRoomVisualBundle bundle,
    Town3dHitTarget hit,
  ) {
    for (final a in bundle.layout.touchAreas) {
      if (hit.touchAreaId != null && a.id == hit.touchAreaId) return a;
      if (hit.itemId != null && a.itemId == hit.itemId) return a;
    }
    return null;
  }

  TownPoint _npcWalkDestination(
    TownRoomVisualBundle bundle,
    TownPicRect r,
    TownTimeBlock block,
  ) {
    if (!bundle.is3dRoom) {
      return (x: r.x + r.w / 2, y: r.y + r.h + 10);
    }
    return bundle.unprojectFloor(
      r.x + r.w / 2,
      r.y + r.h + 78,
      corner: _activeCorner,
      block: block,
    );
  }

  void _handleTapPixel(int dx, int dy) {
    final snapshot = _snapshot;
    final pack = widget.services.townPack;
    final bundle = _bundle;
    if (snapshot == null || pack == null || bundle == null) return;
    _resetIdleNudgeTimer();

    final p = bundle.is3dRoom
        ? (
            x: _cam[0] + (dx + 0.5) * _cam[2] / _frame.w,
            y: _cam[1] + (dy + 0.5) * _cam[3] / _frame.h,
          )
        : displayToPicture(_cam, dx, dy, frameW: _frame.w, frameH: _frame.h);

    if (bundle.is3dRoom) {
      final roomPlay = _roomPlayController;
      // 1. Listening: front-to-back 3D hit test restricted to prompt options.
      final prompt = effectiveActivePrompt;
      if (roomPlay == null &&
          prompt != null &&
          prompt.kind == TownPromptKind.listening) {
        final options = {
          for (final opt in prompt.options) (opt.itemId ?? opt.id),
        };
        final hit = bundle.hitTest3d(
          p.x,
          p.y,
          corner: _activeCorner,
          block: snapshot.timeBlock,
          allowedItemIds: options,
          includeDoorways: false,
        );
        final pick = hit != null ? _resolveTouchAreaForHit(bundle, hit) : null;
        if (pick != null) {
          _pendingDoorway = null;
          _walkSuppressDoorwayId = null;
          _focusedPropTouchAreaId = pick.id;
          _focusedPropItemId = pick.itemId;
          _movePlayerTo(
            bundle.standSpotForTouchArea(
              pick,
              from: (x: _playerX, y: _playerY),
            ),
            bundle,
          );
          _handleTouchAreaOrItemTap(touchAreaId: pick.id, itemId: pick.itemId);
          return;
        }
      }

      // 2. NPC drawn pixels.
      for (final entry in _npcDrawn.entries) {
        if (townFigureNear(
          entry.value,
          p.x,
          p.y,
          pad: bundle.is3dRoom ? 6 : 2,
        )) {
          final r = _npcHitRects[entry.key];
          if (r != null) {
            _pendingDoorway = null;
            _walkSuppressDoorwayId = null;
            _focusedPropTouchAreaId = null;
            _focusedPropItemId = null;
            _movePlayerTo(
              _npcWalkDestination(bundle, r, snapshot.timeBlock),
              bundle,
            );
            _handleTapNpc(entry.key);
            return;
          }
        }
      }

      // 3. 3D projected props and doorways (front-to-back).
      final hit = bundle.hitTest3d(
        p.x,
        p.y,
        corner: _activeCorner,
        block: snapshot.timeBlock,
        includeDoorways: true,
      );
      if (hit != null) {
        if (roomPlay != null &&
            _handleRoomPlayHit(hit, p: p, bundle: bundle, pack: pack)) {
          return;
        }
        if (hit.doorwayId != null) {
          for (final d in bundle.layout.doorways) {
            if (d.id == hit.doorwayId) {
              _focusedPropTouchAreaId = null;
              _focusedPropItemId = null;
              _handleDoorwayTap(d, bundle, pack);
              return;
            }
          }
        }
        final area = _resolveTouchAreaForHit(bundle, hit);
        if (area != null) {
          _pendingDoorway = null;
          _walkSuppressDoorwayId = null;
          _allowGuidanceAutoZoom = true;
          _focusedPropTouchAreaId = area.id;
          _focusedPropItemId = area.itemId;
          _movePlayerTo(
            bundle.standSpotForTouchArea(
              area,
              from: (x: _playerX, y: _playerY),
            ),
            bundle,
          );
          _handleTouchAreaOrItemTap(touchAreaId: area.id, itemId: area.itemId);
          return;
        }
      }

      // 4. NPC box fallback.
      for (final entry in _npcHitRects.entries) {
        final r = entry.value;
        if (p.x >= r.x && p.x < r.x + r.w && p.y >= r.y && p.y < r.y + r.h) {
          _pendingDoorway = null;
          _walkSuppressDoorwayId = null;
          _focusedPropTouchAreaId = null;
          _focusedPropItemId = null;
          _movePlayerTo(
            _npcWalkDestination(bundle, r, snapshot.timeBlock),
            bundle,
          );
          _handleTapNpc(entry.key);
          return;
        }
      }

      // 4b. Tapping the kid's own sprite while holding a filled glass drinks it.
      if (roomPlay != null && roomPlay.snapshot.heldThingId != null) {
        final kid3d = bundle.projectFloorPoint(
          _playerX,
          _playerY,
          corner: _activeCorner,
          block: snapshot.timeBlock,
        );
        if ((p.x - kid3d.x).abs() <= 38 &&
            p.y >= kid3d.y - 120 &&
            p.y <= kid3d.y + 8) {
          _handleRoomPlayDrinkHeld();
          return;
        }
      }

      // 5. Empty floor: unproject onto z=0 and walk there.
      final floorPt = bundle.unprojectFloor(
        p.x,
        p.y,
        corner: _activeCorner,
        block: snapshot.timeBlock,
      );
      setState(() {
        _pendingDoorway = null;
        _walkSuppressDoorwayId = null;
        _selectedWordMeaning = null;
        _selectedWordMeaningNotifier.value = null;
        _lastTappedClosetProp = false;
        _lastTappedBedTouchAreaId = null;
        _focusedPropTouchAreaId = null;
        _focusedPropItemId = null;
        _allowGuidanceAutoZoom = false;
        _movePlayerTo(floorPt, bundle);
        _renderCurrentFrame(notifyPaint: true);
      });
      return;
    }

    // 1. Listening: a tap inside an option's touch area picks that option (nearest centre), whoever stands there.
    final prompt = effectiveActivePrompt;
    if (prompt != null && prompt.kind == TownPromptKind.listening) {
      final options = {
        for (final opt in prompt.options) (opt.itemId ?? opt.id),
      };
      TownTouchArea? pick;
      var best = double.infinity;
      for (final a in bundle.layout.touchAreas) {
        if (a.itemId == null || !options.contains(a.itemId)) continue;
        if (p.x < a.x || p.x >= a.x + a.w || p.y < a.y || p.y >= a.y + a.h) {
          continue;
        }
        final dx = p.x - (a.x + a.w / 2), dy = p.y - (a.y + a.h / 2);
        if (dx * dx + dy * dy < best) {
          best = dx * dx + dy * dy;
          pick = a;
        }
      }
      if (pick != null) {
        _pendingDoorway = null;
        _walkSuppressDoorwayId = null;
        _movePlayerTo(
          bundle.standSpotForTouchArea(pick, from: (x: _playerX, y: _playerY)),
          bundle,
        );
        _handleTouchAreaOrItemTap(touchAreaId: pick.id, itemId: pick.itemId);
        return;
      }
    }

    // 2. A person: on (or within 2 px of) their drawn pixels.
    for (final entry in _npcDrawn.entries) {
      if (townFigureNear(entry.value, p.x, p.y)) {
        final r = _npcHitRects[entry.key];
        if (r != null) {
          _pendingDoorway = null;
          _walkSuppressDoorwayId = null;
          _movePlayerTo((x: r.x + r.w / 2, y: r.y + r.h + 10), bundle);
          _handleTapNpc(entry.key);
          return;
        }
      }
    }

    // 3. In-world doorways (inter-room & town map exits).
    final doorway = _hitTestDoorway(p.x, p.y, bundle);
    if (doorway != null) {
      _handleDoorwayTap(doorway, bundle, pack);
      return;
    }

    // 4. Room touchAreas.
    final area = bundle.hitTest(p.x, p.y);
    if (area != null) {
      _pendingDoorway = null;
      _walkSuppressDoorwayId = null;
      _movePlayerTo(
        bundle.standSpotForTouchArea(area, from: (x: _playerX, y: _playerY)),
        bundle,
      );
      _handleTouchAreaOrItemTap(touchAreaId: area.id, itemId: area.itemId);
      return;
    }

    // 5. No touch area: anywhere in a person's box.
    for (final entry in _npcHitRects.entries) {
      final r = entry.value;
      if (p.x >= r.x && p.x < r.x + r.w && p.y >= r.y && p.y < r.y + r.h) {
        _pendingDoorway = null;
        _walkSuppressDoorwayId = null;
        _movePlayerTo((x: r.x + r.w / 2, y: r.y + r.h + 10), bundle);
        _handleTapNpc(entry.key);
        return;
      }
    }

    // 6. Placed functional home items that may sit outside touchAreas.
    if (_isHomeBuilding(snapshot, pack)) {
      for (final entry in bundle.placedItemRects.entries) {
        final id = entry.key;
        if (snapshot.homeItemStates[id] != true) continue;
        final r = entry.value;
        if (p.x >= r.x && p.x < r.x + r.w && p.y >= r.y && p.y < r.y + r.h) {
          _pendingDoorway = null;
          _walkSuppressDoorwayId = null;
          _movePlayerTo(
            bundle.standSpotForItem(id, r, from: (x: _playerX, y: _playerY)),
            bundle,
          );
          _handleTouchAreaOrItemTap(touchAreaId: 'home_item_$id', itemId: id);
          return;
        }
      }
    }

    // 7. Empty floor: walk there smoothly (or snap when reduceMotion is on).
    setState(() {
      _pendingDoorway = null;
      _walkSuppressDoorwayId = null;
      _selectedWordMeaning = null;
      _lastTappedClosetProp = false;
      _lastTappedBedTouchAreaId = null;
      _movePlayerTo((x: p.x, y: p.y), bundle);
      _renderCurrentFrame(notifyPaint: true);
    });
  }

  bool _isActionableDoorway(TownRoomDoorway d) => switch (d.targetKind) {
    TownDoorwayTargetKind.townMap => widget.onOpenMap != null,
    TownDoorwayTargetKind.room =>
      d.targetRoomId != null && d.targetRoomId!.isNotEmpty,
  };

  void _rearmExitedDoorways(TownRoomVisualBundle bundle) {
    if (_disarmedDoorwayIds.isEmpty) return;
    final playerPos = (x: _playerX, y: _playerY);
    for (final id in _disarmedDoorwayIds.toList()) {
      TownRoomDoorway? match;
      for (final d in bundle.layout.doorways) {
        if (d.id == id) {
          match = d;
          break;
        }
      }
      if (match == null ||
          !bundle.isInDoorwayTriggerZone(playerPos, match, margin: 8.0)) {
        _disarmedDoorwayIds.remove(id);
      }
    }
  }

  void _handleDoorwayTap(
    TownRoomDoorway doorway,
    TownRoomVisualBundle bundle,
    TownPack pack,
  ) {
    final roomPlay = _roomPlayController;
    if (roomPlay != null && doorway.id == TownPorchScript.livingDoorwayId) {
      if (!roomPlay.snapshot.isGatedDoorwayUnlocked) {
        _pendingDoorway = null;
        _walkSuppressDoorwayId = widget.services.reduceMotion
            ? null
            : doorway.id;
        _disarmedDoorwayIds.add(doorway.id);
        _movePlayerTo(bundle.doorwayThresholdPoint(doorway), bundle);
        roomPlay.useFixture(TownPorchScript.doorFixtureId);
        _persistRoomPlayState();
        _syncCompanionToRoomPlay(bundle);
        setState(() {
          _lastReactedTouchAreaId = 'ta_fh_front_door';
          _sparkleTicks = widget.services.reduceMotion ? 0 : 10;
          _renderCurrentFrame(notifyPaint: true);
        });
        return;
      }
      roomPlay.tryEnterDoorway(doorway.id);
      _persistRoomPlayState();
    }
    _activateDoorway(doorway, bundle: bundle);
  }

  void _persistRoomPlayState() {
    final ctrl = _roomPlayController;
    if (ctrl == null) return;
    final store = widget.services.storage(TownSaveStore.storageSpace);
    final nextFlags = ctrl.writeIntoWorldFlags(
      _cachedSave?.worldFlags ?? const <String, Object?>{},
    );
    final baseSave = _cachedSave ?? widget.services.townEngine?.exportSave();
    if (baseSave != null) {
      _cachedSave = TownSave(
        schemaVersion: baseSave.schemaVersion,
        townDay: baseSave.townDay,
        timeBlock: baseSave.timeBlock,
        currentBuildingId: baseSave.currentBuildingId,
        currentRoomId: baseSave.currentRoomId,
        money: baseSave.money,
        slumpLevel: baseSave.slumpLevel,
        ownedHomeItems: baseSave.ownedHomeItems,
        activePlans: baseSave.activePlans,
        appearance: baseSave.appearance,
        dialogueCooldowns: baseSave.dialogueCooldowns,
        worldFlags: nextFlags,
        normalDailyNeedTarget: baseSave.normalDailyNeedTarget,
        lastRealDayUtc: baseSave.lastRealDayUtc,
      );
    }
    unawaited(
      TownSaveStore.persistWorldFlags(
        store: store,
        worldFlags: nextFlags,
        engine: widget.services.townEngine,
        clock: widget.services.clock,
      ).then((saved) {
        if (!mounted) return;
        _cachedSave = saved;
      }),
    );
  }

  void _handleRoomPlaySpeak(TownSpokenBeat beat) {
    _selectedWordMeaning = null;
    _selectedWordMeaningNotifier.value = null;
    _freeTapLabel = null;
    _speechFeedbackText = null;
    _lockedInteractionHint = null;
    _lastDialogueSpeakerId = beat.speakerNpcId;
    final spokenText = beat.text;
    if (spokenText != null && spokenText.isNotEmpty) {
      if (beat.speakerNpcId == activeCompanionId) {
        _companionWarmActive = true;
        _companionPokeText = spokenText;
        _dialogueText = null;
      } else {
        _dialogueText = spokenText;
        _companionWarmActive = false;
        _companionPokeText = null;
      }
    }
    _showCaption();
    final clipId = beat.clipId;
    if (clipId != null && clipId.isNotEmpty) {
      unawaited(_playClipWithFallback(clipId, fallbackText: spokenText));
    } else {
      _scheduleCaptionAutoFade();
    }
  }

  void _syncCompanionToRoomPlay(
    TownRoomVisualBundle bundle, {
    bool snap = false,
  }) {
    final ctrl = _roomPlayController;
    if (ctrl == null) return;
    final spotId = ctrl.snapshot.mama.currentSpotId;
    if (spotId != null) {
      final rawSpot =
          (bundle.scene3d is TownFront3dScene
              ? TownFront3dScene.safeSpots[spotId]
              : null) ??
          bundle.layout.spots[spotId];
      if (rawSpot != null) {
        final clamped = bundle.runtime.clampToWalkable(rawSpot.x, rawSpot.y);
        if (snap || _companionX == null || _companionY == null) {
          _companionX = clamped.x;
          _companionY = clamped.y;
          _companionTarget = null;
          _companionDirection = CreatorDirection.front;
        } else {
          final dx = clamped.x - (_companionX ?? clamped.x);
          final dy = clamped.y - (_companionY ?? clamped.y);
          if (dx * dx + dy * dy > 4.0) {
            _companionTarget = clamped;
          }
        }
        return;
      }
    }
    if (!snap && _companionX != null && _companionY != null) {
      return;
    }
    final pack = widget.services.townPack;
    final companion = pack != null ? _activeCompanionNpc(pack) : null;
    if (companion == null) return;
    final homeSpot = TownA1Layer.companionHomeSpot(bundle.layout, companion, (
      x: _playerX,
      y: _playerY,
    ));
    final clamped = bundle.runtime.clampToWalkable(homeSpot.x, homeSpot.y);
    _companionX = clamped.x;
    _companionY = clamped.y;
    _companionTarget = null;
    _companionDirection = CreatorDirection.front;
  }

  Future<void> _handleOpenQuestSheet() async {
    final ctrl = _roomPlayController;
    final pack = widget.services.townPack;
    if (ctrl == null || pack == null) return;
    _selectedWordMeaning = null;
    _selectedWordMeaningNotifier.value = null;
    await showTownQuestSheet(
      context,
      items: TownQuestCardItem.fromController(ctrl, pack),
      script: pack.language.script,
      dir: pack.language.direction.textDirection,
      locale: Locale(pack.language.code),
      onTapWord: _handleTapSubtitleWord,
      itemIcons: _bundle?.itemSprites,
      selectedWordMeaningListenable: _selectedWordMeaningNotifier,
      itemsListenable: ctrl,
      itemsBuilder: () => TownQuestCardItem.fromController(ctrl, pack),
    );
  }

  bool _handleRoomPlayHit(
    Town3dHitTarget hit, {
    required TownPoint p,
    required TownRoomVisualBundle bundle,
    required TownPack pack,
  }) {
    final ctrl = _roomPlayController;
    final snapshot = _snapshot;
    if (ctrl == null || snapshot == null) return false;
    if (hit.doorwayId != null) {
      for (final d in bundle.layout.doorways) {
        if (d.id == hit.doorwayId) {
          _focusedPropTouchAreaId = null;
          _focusedPropItemId = null;
          _handleDoorwayTap(d, bundle, pack);
          return true;
        }
      }
    }

    final touchId = hit.touchAreaId;
    if (touchId == null) return false;

    final mappedThingId = switch (touchId) {
      'ta_fh_front_water' => TownPorchScript.waterBottleId,
      'ta_fh_front_drinking_glass' => TownPorchScript.waterGlassId,
      'ta_fh_front_juice' => TownPorchScript.mamaJuiceId,
      _ => null,
    };
    final mappedFixtureId = switch (touchId) {
      'ta_fh_front_door' => TownPorchScript.doorFixtureId,
      'ta_fh_front_window' => TownPorchScript.shuttersFixtureId,
      'ta_fh_front_chair' => TownPorchScript.kidChairFixtureId,
      'ta_fh_front_chair_2' => TownPorchScript.mamaChairFixtureId,
      TownPorchScript.plantWindowBoxId => TownPorchScript.plantWindowBoxId,
      TownPorchScript.plantBigPlanterId => TownPorchScript.plantBigPlanterId,
      TownPorchScript.plantSmallPot1Id => TownPorchScript.plantSmallPot1Id,
      TownPorchScript.plantSmallPot2Id => TownPorchScript.plantSmallPot2Id,
      _ => null,
    };
    final mappedSurfaceId = touchId == TownPorchScript.sideTableSurfaceId
        ? TownPorchScript.sideTableSurfaceId
        : null;

    if (mappedThingId == null &&
        mappedFixtureId == null &&
        mappedSurfaceId == null) {
      return false;
    }

    final isFrontScene = bundle.scene3d is TownFront3dScene;
    final area = _resolveTouchAreaForHit(bundle, hit);
    final dest = area != null
        ? bundle.standSpotForTouchArea(area, from: (x: _playerX, y: _playerY))
        : (mappedFixtureId == TownPorchScript.mamaChairFixtureId &&
                  isFrontScene &&
                  TownFront3dScene.safeSpots[TownPorchScript.chairMamaSpotId] !=
                      null
              ? TownFront3dScene.safeSpots[TownPorchScript.chairMamaSpotId]!
              : bundle.unprojectFloor(
                  p.x,
                  p.y,
                  corner: _activeCorner,
                  block: snapshot.timeBlock,
                ));

    _pendingDoorway = null;
    _walkSuppressDoorwayId = null;
    _focusedPropTouchAreaId = touchId;
    _focusedPropItemId = hit.itemId;
    _movePlayerTo(dest, bundle);

    final heldId = ctrl.snapshot.heldThingId;
    final heldSpec = heldId != null
        ? ctrl.script.things.cast<TownRoomThingSpec?>().firstWhere(
            (t) => t?.id == heldId,
            orElse: () => null,
          )
        : null;
    final heldCanPour =
        heldSpec != null &&
        heldSpec.maxPours != null &&
        heldSpec.pourLiquidId != null;

    if (mappedThingId != null) {
      final targetSpec = ctrl.script.things.firstWhere(
        (t) => t.id == mappedThingId,
      );
      if (heldId == null) {
        ctrl.takeThing(mappedThingId);
      } else if (heldId != mappedThingId) {
        if (heldCanPour && targetSpec.canReceiveLiquid) {
          ctrl.pourOntoThing(mappedThingId);
        } else {
          ctrl.putHeldOnSurface(TownPorchScript.sideTableSurfaceId);
          ctrl.takeThing(mappedThingId);
        }
      }
    } else if (mappedFixtureId != null) {
      if (mappedFixtureId == TownPorchScript.doorFixtureId) {
        for (final d in bundle.layout.doorways) {
          if (d.id == TownPorchScript.livingDoorwayId) {
            _handleDoorwayTap(d, bundle, pack);
            return true;
          }
        }
      }
      final fixtureSpec = ctrl.script.fixtures.firstWhere(
        (f) => f.id == mappedFixtureId,
      );
      if (heldCanPour && fixtureSpec.acceptsPour) {
        ctrl.pourOntoFixture(mappedFixtureId);
      } else {
        ctrl.useFixture(mappedFixtureId);
      }
    } else if (mappedSurfaceId != null && heldId != null) {
      ctrl.putHeldOnSurface(mappedSurfaceId);
    }

    _persistRoomPlayState();
    _syncCompanionToRoomPlay(bundle);
    setState(() {
      _lastReactedTouchAreaId = touchId;
      _sparkleTicks = widget.services.reduceMotion ? 0 : 10;
      _refreshA1UnlockCache();
      _renderCurrentFrame(notifyPaint: true);
    });
    return true;
  }

  void _handleRoomPlayNpcTap(String npcId, {required bool canSetState}) {
    final ctrl = _roomPlayController;
    final bundle = _bundle;
    if (ctrl == null || bundle == null) return;
    _lastDialogueSpeakerId = npcId;
    if (ctrl.snapshot.heldThingId != null) {
      ctrl.giveHeldToNpc(npcId);
    } else if (npcId == ctrl.script.companionNpcId) {
      ctrl.tapMama();
    } else if (ctrl.snapshot.latestSpeech?.speakerNpcId == npcId) {
      _handleRoomPlaySpeak(ctrl.snapshot.latestSpeech!);
    }
    _persistRoomPlayState();
    _syncCompanionToRoomPlay(bundle);
    if (canSetState) {
      setState(() {
        _refreshA1UnlockCache();
        _renderCurrentFrame(notifyPaint: true);
      });
    } else {
      _refreshA1UnlockCache();
      _renderCurrentFrame(notifyPaint: false);
    }
  }

  void _handleRoomPlayDrinkHeld() {
    final ctrl = _roomPlayController;
    final bundle = _bundle;
    if (ctrl == null || bundle == null) return;
    final result = ctrl.drinkHeld();
    _persistRoomPlayState();
    _syncCompanionToRoomPlay(bundle);
    setState(() {
      if (result.outcome == TownPlayActionOutcome.succeeded ||
          result.outcome == TownPlayActionOutcome.splashed) {
        _sparkleTicks = widget.services.reduceMotion ? 0 : 10;
      }
      _refreshA1UnlockCache();
      _renderCurrentFrame(notifyPaint: true);
    });
  }

  void _activateDoorway(
    TownRoomDoorway doorway, {
    TownRoomVisualBundle? bundle,
  }) {
    final activeBundle = bundle ?? _bundle;
    if (activeBundle == null || !_isActionableDoorway(doorway)) return;
    _walkSuppressDoorwayId = null;
    _selectedWordMeaning = null;
    _lastTappedClosetProp = false;
    _lastTappedBedTouchAreaId = null;

    final threshold = activeBundle.doorwayThresholdPoint(doorway);
    if (widget.services.reduceMotion) {
      _pendingDoorway = null;
      _movePlayerTo(threshold, activeBundle);
      _enterDoorway(doorway);
      return;
    }

    final playerPos = (x: _playerX, y: _playerY);
    final dx = threshold.x - _playerX;
    final dy = threshold.y - _playerY;
    final nearThreshold = math.sqrt(dx * dx + dy * dy) <= 2.5;
    if (nearThreshold ||
        activeBundle.isInDoorwayTriggerZone(playerPos, doorway)) {
      _pendingDoorway = null;
      _enterDoorway(doorway);
      return;
    }

    setState(() {
      _pendingDoorway = doorway;
      _movePlayerTo(threshold, activeBundle);
      _renderCurrentFrame(notifyPaint: true);
    });
  }

  void _enterDoorway(TownRoomDoorway doorway) {
    final snapshot = _snapshot;
    if (snapshot == null) return;
    _disarmedDoorwayIds.add(doorway.id);
    switch (doorway.targetKind) {
      case TownDoorwayTargetKind.townMap:
        widget.services.clips.tone(440.0, dur: 0.06, wave: 'sine', vol: 0.03);
        widget.onOpenMap?.call();
      case TownDoorwayTargetKind.room:
        if (doorway.targetRoomId != null && doorway.targetRoomId!.isNotEmpty) {
          widget.services.clips.tone(
            523.25,
            dur: 0.07,
            wave: 'sine',
            vol: 0.03,
          );
          widget.services.townEngine?.dispatch(
            TravelTo(snapshot.currentBuildingId, roomId: doorway.targetRoomId),
          );
        }
    }
  }

  TownRoomDoorway? _hitTestDoorway(
    double px,
    double py,
    TownRoomVisualBundle bundle,
  ) {
    TownRoomDoorway? best;
    var bestDist = double.infinity;
    for (final d in bundle.layout.doorways) {
      final r = bundle.doorwayRect(d);
      if (px < r.x || px >= r.x + r.w || py < r.y || py >= r.y + r.h) {
        continue;
      }
      final dx = px - (r.x + r.w / 2);
      final dy = py - (r.y + r.h / 2);
      final dist = dx * dx + dy * dy;
      if (dist <= bestDist) {
        bestDist = dist;
        best = d;
      }
    }
    return best;
  }

  void _handleTouchAreaOrItemTap({
    required String touchAreaId,
    String? itemId,
  }) {
    final engine = widget.services.townEngine;
    final snapshot = _snapshot;
    final pack = widget.services.townPack;
    if (engine == null || snapshot == null || pack == null) return;

    _selectedWordMeaning = null;

    final prompt = effectiveActivePrompt;
    if (prompt != null &&
        prompt.kind == TownPromptKind.listening &&
        itemId != null) {
      _handleListeningPick(itemId);
      return;
    }

    _lockedInteractionHint = null;

    final isHome = _isHomeBuilding(snapshot, pack);
    final item = itemId != null ? pack.items[itemId] : null;
    if (isHome &&
        TownRoomArt.isSleepInteractionProp(
          id: touchAreaId,
          itemId: itemId,
          item: item,
        )) {
      final isTired =
          snapshot.slumpTier != SlumpTier.none ||
          (snapshot.areaNeeds[NeedArea.tired] ?? NeedSeverity.none) !=
              NeedSeverity.none;
      if (isTired || _lastTappedBedTouchAreaId == touchAreaId) {
        _lastTappedBedTouchAreaId = null;
        _lastTappedClosetProp = false;
        _handleSleepAtHome();
        return;
      }
      _lastTappedBedTouchAreaId = touchAreaId;
    } else {
      _lastTappedBedTouchAreaId = null;
    }

    final isClosetProp =
        isHome &&
        widget.onOpenCloset != null &&
        TownRoomArt.isClosetInteractionProp(
          id: touchAreaId,
          itemId: itemId,
          item: item,
        );

    final openShopFromRegister =
        !isHome &&
        (touchAreaId == 'prop_cash_register' ||
            touchAreaId == 'ta_colmado_register' ||
            itemId == 'item_cash_register' ||
            itemId == 'item_register');

    // Toggle placed functional home item state if placed in Home.
    if (isHome && itemId != null && snapshot.homeItemStates[itemId] == true) {
      if (_activeHomeItemToggles.contains(itemId)) {
        _activeHomeItemToggles.remove(itemId);
      } else {
        _activeHomeItemToggles.add(itemId);
      }
    }

    final event = engine.dispatch(TapObject(touchAreaId, itemId: itemId));
    widget.services.clips.tone(587.33, dur: 0.09, wave: 'sine', vol: 0.04);

    String? echo;
    String? eventClipId;
    if (event is TownObjectReactedEvent) {
      echo =
          event.label ??
          (event.itemId != null ? pack.items[event.itemId!]?.lemma : null);
      if (event.clipId != null && event.clipId!.isNotEmpty) {
        eventClipId = event.clipId;
      }
    } else if (itemId != null) {
      echo = pack.items[itemId]?.lemma;
    }

    final companionId = activeCompanionId;
    final companion = companionId != null ? pack.npcs[companionId] : null;
    final bundle = _bundle;
    final stageOrder = TownA1Teacher.activeA1StageOrder(
      pack: pack,
      progress: widget.services.progress,
    );
    final isAskableProp =
        item != null &&
        bundle != null &&
        TownA1Teacher.isAskablePhysicalProp(item: item, layout: bundle.layout);
    final canTeacherGuide =
        _roomPlayController == null &&
        prompt == null &&
        isA1KidMode &&
        companion != null &&
        item != null &&
        !isClosetProp &&
        !openShopFromRegister &&
        item.level == CefrLevel.a1 &&
        !TownA1Layer.isItemMetInProgress(widget.services.progress, item);

    if (canTeacherGuide &&
        _activeGuidanceBeat?.mode == TownA1TeachingMode.introduce &&
        _activeGuidanceBeat?.targetItemId == item.id &&
        _activeGuidanceBeat!.isWordModeled &&
        _introducedItemIds.contains(item.id)) {
      _lastReactedTouchAreaId = touchAreaId;
      _sparkleTicks = widget.services.reduceMotion ? 0 : 12;
      _lastTappedClosetProp = false;
      TownA1Layer.recordWordMetInProgress(widget.services.progress, item.id);
      _sessionRecheckIds.add(item.id);
      _metPropsSinceLastAsk++;
      widget.services.clips.tone(659.25, dur: 0.1, wave: 'sine', vol: 0.05);

      final cheerRule = TownA1Teacher.selectFeedbackRule(
        pack: pack,
        speaker: companion,
        event: 'speech_accepted',
        itemId: item.id,
        unrecordedClipIds: _unrecordedClipIds,
        lineDeck: _lineDeck,
        activeStageOrder: stageOrder,
      );
      final cheerClipId =
          (cheerRule?.clipId != null &&
              TownA1Teacher.isClipRecorded(
                pack,
                cheerRule!.clipId,
                unrecordedClipIds: _unrecordedClipIds,
              ))
          ? cheerRule.clipId
          : null;

      final askTarget = (_metPropsSinceLastAsk >= 2 && bundle != null)
          ? _nextInRoomReviewTarget(pack, snapshot, bundle.layout)
          : null;
      if (_metPropsSinceLastAsk >= 2 && askTarget != null) {
        _metPropsSinceLastAsk = 0;
        if (cheerClipId != null && cheerClipId.isNotEmpty) {
          final cheerFuture = _playClipWithFallback(cheerClipId);
          final gen = _clipChainGeneration;
          _startTeacherListeningPrompt(
            pack: pack,
            targetItem: askTarget.item,
            isIntro: false,
            progressKey: askTarget.progressKey,
            playClip: false,
          );
          unawaited(
            cheerFuture.whenComplete(() {
              if (!mounted || gen != _clipChainGeneration) return;
              final active = _localA1Prompt;
              if (active == null) return;
              unawaited(
                _playClipWithFallback(
                  active.clipId,
                  fallbackClipId: _promptFallbackClipId(active, askTarget.item),
                  fallbackText: TownA1Teacher.spokenItemLabel(askTarget.item),
                ),
              );
            }),
          );
        } else {
          _startTeacherListeningPrompt(
            pack: pack,
            targetItem: askTarget.item,
            isIntro: false,
            progressKey: askTarget.progressKey,
          );
        }
        _resetIdleNudgeTimer();
        return;
      }

      final nextProp = bundle != null
          ? TownA1Teacher.nextUnmetRoomItem(
              pack: pack,
              layout: bundle.layout,
              progress: widget.services.progress,
              introducedItemIds: _introducedItemIds,
              preferUnintroduced: true,
              avoidDoorwayOverlap: true,
            )
          : null;

      if (nextProp != null && bundle != null) {
        _introducedItemIds.add(nextProp.id);
        _leadCompanionToTarget(bundle: bundle, targetItemId: nextProp.id);
        final nextIntro = TownA1Teacher.buildIntroduceBeat(
          pack: pack,
          companion: companion,
          layout: bundle.layout,
          targetItem: nextProp,
          unrecordedClipIds: _unrecordedClipIds,
          lineDeck: _lineDeck,
          activeStageOrder: stageOrder,
        );
        final cheerText = cheerRule?.template ?? '';
        final showText = cheerText.isNotEmpty ? cheerText : nextIntro.text;
        Future<bool>? cheerFuture;
        if (cheerClipId != null && cheerClipId.isNotEmpty) {
          cheerFuture = _playClipWithFallback(cheerClipId);
        } else if (nextIntro.clipId != null && nextIntro.clipId!.isNotEmpty) {
          unawaited(
            _playClipWithFallback(
              nextIntro.clipId,
              fallbackClipId: nextProp.forms['clipId'],
              fallbackText: TownA1Teacher.spokenItemLabel(nextProp),
            ),
          );
        }
        final gen = _clipChainGeneration;
        setState(() {
          _activeGuidanceBeat = cheerFuture == null
              ? nextIntro
              : TownA1GuidanceBeat(
                  mode: TownA1TeachingMode.introduce,
                  text: showText,
                  clipId: nextIntro.clipId,
                  targetItemId: nextProp.id,
                  isRoomGreeting: false,
                  isWordModeled: false,
                );
          final display = _activeGuidanceBeat!.text;
          _companionWarmActive = display.isNotEmpty;
          _companionPokeText = display.isNotEmpty ? display : null;
          _lastDialogueSpeakerId = companion.id;
          _freeTapLabel = null;
          _dialogueText = null;
          _speechFeedbackText = null;
          _refreshA1UnlockCache();
          _renderCurrentFrame(notifyPaint: true);
        });
        if (cheerFuture != null &&
            nextIntro.clipId != null &&
            nextIntro.clipId!.isNotEmpty) {
          unawaited(
            cheerFuture.whenComplete(() {
              if (!mounted ||
                  gen != _clipChainGeneration ||
                  effectiveActivePrompt != null) {
                return;
              }
              unawaited(
                _playClipWithFallback(
                  nextIntro.clipId,
                  fallbackClipId: nextProp.forms['clipId'],
                  fallbackText: TownA1Teacher.spokenItemLabel(nextProp),
                ),
              );
              setState(() {
                _activeGuidanceBeat = nextIntro;
                _companionWarmActive = nextIntro.text.isNotEmpty;
                _companionPokeText = nextIntro.text.isNotEmpty
                    ? nextIntro.text
                    : null;
                _renderCurrentFrame(notifyPaint: true);
              });
            }),
          );
        }
        _resetIdleNudgeTimer();
        return;
      }

      _metPropsSinceLastAsk = 0;
      final topNeed = TownVisualFlags.topNeedFor(
        snapshot.areaNeeds,
        suppressBillsNeed: true,
      );
      final nextDoorway = bundle != null
          ? TownA1Teacher.doorwayForNeedOrNextRoom(
              pack: pack,
              layout: bundle.layout,
              progress: widget.services.progress,
              activeNeed: topNeed,
            )
          : null;
      if (nextDoorway != null && bundle != null) {
        _leadCompanionToTarget(bundle: bundle, targetDoorwayId: nextDoorway);
        _beckoningActive = true;
      }
      final beckonRule = (nextDoorway != null && bundle != null)
          ? TownA1Teacher.selectBeckonOrMoveRule(
              pack: pack,
              speaker: companion,
              room: bundle.layout,
              unrecordedClipIds: _unrecordedClipIds,
              lineDeck: _lineDeck,
              activeStageOrder: stageOrder,
            )
          : null;
      final endText = cheerRule?.template ?? beckonRule?.template ?? '';
      final hasBeckonClip =
          beckonRule?.clipId != null && beckonRule!.clipId!.isNotEmpty;
      final bool introducesCome;
      if (nextDoorway == null || bundle == null) {
        introducesCome = false;
      } else if (cheerRule == null) {
        introducesCome = TownA1Teacher.cueIntroducesComeVerb(
          pack: pack,
          rule: beckonRule,
          spokenText: beckonRule?.template,
        );
      } else {
        introducesCome =
            TownA1Teacher.cueIntroducesComeVerb(
              pack: pack,
              rule: cheerRule,
              spokenText: cheerRule.template,
            ) ||
            (hasBeckonClip &&
                TownA1Teacher.cueIntroducesComeVerb(
                  pack: pack,
                  rule: beckonRule,
                  spokenText: beckonRule.template,
                ));
      }
      _comeCueIntroduced = introducesCome;
      if (cheerClipId != null && cheerClipId.isNotEmpty) {
        final cheerFuture = _playClipWithFallback(cheerClipId);
        final gen = _clipChainGeneration;
        if (hasBeckonClip) {
          unawaited(
            cheerFuture.whenComplete(() {
              if (!mounted ||
                  gen != _clipChainGeneration ||
                  effectiveActivePrompt != null) {
                return;
              }
              unawaited(_playClipWithFallback(beckonRule.clipId));
            }),
          );
        }
      } else if (hasBeckonClip) {
        unawaited(_playClipWithFallback(beckonRule.clipId));
      }
      setState(() {
        _activeGuidanceBeat = TownA1GuidanceBeat(
          mode: TownA1TeachingMode.needGuidance,
          text: endText,
          clipId: cheerClipId ?? beckonRule?.clipId,
          targetDoorwayId: nextDoorway,
          isRoomGreeting: false,
          introducesComeVerb: introducesCome,
        );
        _companionWarmActive = endText.isNotEmpty;
        _companionPokeText = endText.isNotEmpty ? endText : null;
        _lastDialogueSpeakerId = companion.id;
        _freeTapLabel = null;
        _dialogueText = null;
        _speechFeedbackText = null;
        _refreshA1UnlockCache();
        _renderCurrentFrame(notifyPaint: true);
      });
      _resetIdleNudgeTimer();
      return;
    }

    if (isA1KidMode &&
        companion != null &&
        item != null &&
        !isClosetProp &&
        !openShopFromRegister &&
        bundle != null &&
        prompt == null) {
      _leadCompanionToTarget(bundle: bundle, targetItemId: item.id);
    }

    final clipId = TownA1Teacher.preferredClipId(
      pack,
      ruleClipId: eventClipId,
      item: item,
      unrecordedClipIds: _unrecordedClipIds,
    );

    TownA1GuidanceBeat? introBeat;
    if (canTeacherGuide && isAskableProp) {
      _introducedItemIds.add(item.id);
      introBeat = TownA1Teacher.buildIntroduceBeat(
        pack: pack,
        companion: companion,
        layout: bundle.layout,
        targetItem: item,
        unrecordedClipIds: _unrecordedClipIds,
        lineDeck: _lineDeck,
        activeStageOrder: stageOrder,
      );
    } else if (item != null &&
        isA1KidMode &&
        TownA1Layer.isItemMetInProgress(widget.services.progress, item)) {
      echo = TownA1Teacher.spokenItemLabel(item);
      _lineDeck.recordSpoken(echo);
    }

    final itemLabel = item != null ? TownA1Teacher.spokenItemLabel(item) : null;
    final hasIntroClip =
        introBeat != null &&
        introBeat.text != itemLabel &&
        introBeat.text != item?.lemma &&
        introBeat.clipId != null &&
        introBeat.clipId!.isNotEmpty;
    if (hasIntroClip) {
      unawaited(
        _playClipWithFallback(
          introBeat.clipId,
          fallbackClipId: clipId ?? item?.forms['clipId'],
          fallbackText: itemLabel,
        ),
      );
    } else {
      unawaited(
        _playClipWithFallback(
          introBeat?.clipId ?? clipId,
          fallbackClipId: item?.forms['clipId'],
          fallbackText: itemLabel,
        ),
      );
    }

    setState(() {
      _lastReactedTouchAreaId = touchAreaId;
      _sparkleTicks = widget.services.reduceMotion ? 0 : 12;
      _lastTappedClosetProp = isClosetProp;
      if (openShopFromRegister) {
        _itemsDrawerOpen = true;
      }
      if (introBeat != null) {
        _activeGuidanceBeat = introBeat;
        if (introBeat.text != itemLabel &&
            introBeat.text != item?.lemma &&
            introBeat.text.isNotEmpty) {
          _freeTapLabel = null;
          _dialogueText = null;
          _speechFeedbackText = null;
          _companionWarmActive = true;
          _companionPokeText = introBeat.text;
          _lastDialogueSpeakerId = companion!.id;
        } else {
          _freeTapLabel = echo ?? itemLabel;
          _dialogueText = null;
          _speechFeedbackText = null;
          _companionWarmActive = false;
          _companionPokeText = null;
          _lastDialogueSpeakerId = null;
        }
      } else {
        _freeTapLabel = echo;
        if (prompt == null) {
          _dialogueText = null;
          _speechFeedbackText = null;
          _companionWarmActive = false;
          _companionPokeText = null;
          _lastDialogueSpeakerId = null;
        }
      }
      _renderCurrentFrame(notifyPaint: true);
    });
    _resetIdleNudgeTimer();
  }

  void _preloadRoomClips({
    required TownPack pack,
    required TownRoomLayout layout,
    required TownSnapshot snapshot,
    required List<TownNpc> presentNpcs,
    required TownNpc? activeCompanion,
  }) {
    final ids = TownRoomAudioPreload.selectRoomClipIds(
      pack: pack,
      layout: layout,
      snapshot: snapshot,
      presentNpcs: presentNpcs,
      activeCompanion: activeCompanion,
      unrecordedClipIds: _unrecordedClipIds,
    );
    if (ids.isEmpty) return;
    unawaited(
      widget.services.clips.preload(ids).then((failed) {
        if (!mounted || failed.isEmpty) return;
        _unrecordedClipIds.addAll(failed);
      }),
    );
  }

  String? _promptFallbackClipId(
    TownActivePrompt? prompt,
    TownItem? targetItem,
  ) {
    if (prompt?.kind == TownPromptKind.speaking) return null;
    return targetItem?.forms['clipId'];
  }

  Future<bool> _playClipWithFallback(
    String? primaryClipId, {
    String? fallbackClipId,
    String? fallbackText,
  }) async {
    final gen = ++_clipChainGeneration;
    _showCaption();
    final primary = (primaryClipId != null && primaryClipId.trim().isNotEmpty)
        ? primaryClipId.trim()
        : null;
    final fallback =
        (fallbackClipId != null && fallbackClipId.trim().isNotEmpty)
        ? fallbackClipId.trim()
        : null;
    final usablePrimary =
        primary != null && !_unrecordedClipIds.contains(primary)
        ? primary
        : null;
    final usableFallback =
        fallback != null && !_unrecordedClipIds.contains(fallback)
        ? fallback
        : null;
    final effective = usablePrimary ?? usableFallback;
    if (effective == null) {
      _scheduleCaptionAutoFade();
      return false;
    }
    _lastSpokenClipId = effective;
    final played = await widget.services.clips.play(effective);
    if (!mounted) return played;
    if (played) {
      if (gen == _clipChainGeneration) {
        _scheduleCaptionAutoFade();
      }
      return true;
    }
    _unrecordedClipIds.add(effective);
    if (gen == _clipChainGeneration &&
        effective == usablePrimary &&
        usableFallback != null &&
        usableFallback != effective &&
        !_unrecordedClipIds.contains(usableFallback)) {
      _lastSpokenClipId = usableFallback;
      if (fallbackText != null && fallbackText.trim().isNotEmpty) {
        _applyFallbackSubtitleText(fallbackText.trim(), usableFallback);
      }
      final fallbackPlayed = await widget.services.clips.play(usableFallback);
      if (mounted && !fallbackPlayed) {
        _unrecordedClipIds.add(usableFallback);
      }
      if (mounted && gen == _clipChainGeneration) {
        _scheduleCaptionAutoFade();
      }
      return fallbackPlayed;
    }
    if (gen == _clipChainGeneration) {
      _scheduleCaptionAutoFade();
    }
    return false;
  }

  void _applyFallbackSubtitleText(String text, String clipId) {
    if (!mounted) return;
    setState(() {
      if (_localA1Prompt != null) {
        _localA1Prompt = TownActivePrompt(
          kind: _localA1Prompt!.kind,
          speakerId: _localA1Prompt!.speakerId,
          text: text,
          clipId: clipId,
          dueWordId: _localA1Prompt!.dueWordId,
          options: _localA1Prompt!.options,
          allowQuietBubbles: _localA1Prompt!.allowQuietBubbles,
        );
      }
      if (_activeGuidanceBeat != null) {
        _activeGuidanceBeat = TownA1GuidanceBeat(
          mode: _activeGuidanceBeat!.mode,
          text: text,
          clipId: clipId,
          targetItemId: _activeGuidanceBeat!.targetItemId,
          targetDoorwayId: _activeGuidanceBeat!.targetDoorwayId,
          activeNeed: _activeGuidanceBeat!.activeNeed,
          isRoomGreeting: _activeGuidanceBeat!.isRoomGreeting,
          introducesComeVerb: _activeGuidanceBeat!.introducesComeVerb,
          isWordModeled: _activeGuidanceBeat!.isWordModeled,
        );
      }
      if (_companionPokeText != null) {
        _companionPokeText = text;
      }
      if (_dialogueText != null) {
        _dialogueText = text;
      }
      if (_freeTapLabel != null) {
        _freeTapLabel = text;
      }
      _renderCurrentFrame(notifyPaint: true);
    });
  }

  void _maybeTriggerA1RoomEntryGuidance({
    required bool canSetState,
    bool roomChanged = false,
  }) {
    if (!isA1KidMode || _roomPlayController != null) return;
    final companionId = activeCompanionId;
    final snapshot = _snapshot;
    final pack = widget.services.townPack;
    final bundle = _bundle;
    if (companionId == null ||
        snapshot == null ||
        pack == null ||
        bundle == null ||
        snapshot.activePrompt != null ||
        _activeArrivalPlan != null ||
        _lastAutoGreetedRoomKey == _loadedRoomKey) {
      return;
    }
    final companion = pack.npcs[companionId];
    if (companion == null) return;
    _lastAutoGreetedRoomKey = _loadedRoomKey;
    _lineDeck.syncActiveNeeds(
      snapshot.areaNeeds,
      slumpTier: snapshot.slumpTier,
    );
    if (roomChanged) {
      final presentNpcs = TownA1Layer.npcsForRoom(
        pack: pack,
        snapshot: snapshot,
        layout: bundle.layout,
        isA1KidMode: true,
        lifeStage: _resolvedLifeStage(),
        worldFlags: _cachedSave?.worldFlags ?? const {},
      );
      final hasOtherFamily = presentNpcs.any(
        (n) => n.id != companion.id && _familyRoles.contains(n.role),
      );
      if (hasOtherFamily) {
        final helloItem = pack.items['phrase_hello'];
        if (helloItem != null &&
            !TownA1Layer.isItemMetInProgress(
              widget.services.progress,
              helloItem,
            )) {
          TownA1Layer.recordWordMetInProgress(
            widget.services.progress,
            'phrase_hello',
          );
          _sessionRecheckIds.add('phrase_hello');
        }
      }
    }
    final beat = TownA1Teacher.buildRoomEntryBeat(
      pack: pack,
      snapshot: snapshot,
      layout: bundle.layout,
      companion: companion,
      progress: widget.services.progress,
      introducedItemIds: _introducedItemIds,
      unrecordedClipIds: _unrecordedClipIds,
      nowMs: widget.services.clock.nowMs(),
      localRecheckIds: _sessionRecheckIds,
      lineDeck: _lineDeck,
    );
    if (beat == null) return;
    _activeGuidanceBeat = beat;
    if (beat.isWordModeled && beat.targetItemId != null) {
      _introducedItemIds.add(beat.targetItemId!);
    }
    if (beat.text.isNotEmpty) {
      _companionWarmActive = true;
      _companionPokeText = beat.text;
      _lastDialogueSpeakerId = companion.id;
    } else {
      _companionWarmActive = false;
      _companionPokeText = null;
    }
    if (!widget.services.reduceMotion || roomChanged || !beat.isRoomGreeting) {
      if (beat.mode == TownA1TeachingMode.introduce &&
          beat.targetItemId != null) {
        _leadCompanionToTarget(bundle: bundle, targetItemId: beat.targetItemId);
        _comeCueIntroduced = false;
      } else if (beat.targetDoorwayId != null) {
        _leadCompanionToTarget(
          bundle: bundle,
          targetDoorwayId: beat.targetDoorwayId,
        );
        _beckoningActive = true;
        _comeCueIntroduced =
            beat.introducesComeVerb ||
            TownA1Teacher.cueIntroducesComeVerb(
              pack: pack,
              spokenText: beat.text,
            );
      } else {
        _comeCueIntroduced = false;
      }
    } else {
      _comeCueIntroduced = false;
    }
    final targetItem = beat.targetItemId != null
        ? pack.items[beat.targetItemId!]
        : null;
    if (beat.clipId != null && beat.clipId!.isNotEmpty) {
      _playClipWithFallback(
        beat.clipId,
        fallbackClipId: targetItem?.forms['clipId'],
        fallbackText: targetItem != null
            ? TownA1Teacher.spokenItemLabel(targetItem)
            : null,
      );
    }
    if (canSetState) {
      setState(() => _renderCurrentFrame(notifyPaint: true));
    } else {
      _renderCurrentFrame(notifyPaint: false);
    }
  }

  void _handleTapNpc(String npcId) {
    _dispatchTapNpc(npcId, canSetState: true);
  }

  static const Set<String> _familyRoles = {
    'family',
    'father',
    'mother',
    'grandmother',
    'grandfather',
    'sister',
    'brother',
    'parent',
    'guardian',
  };

  static const Map<String, String> _familyNpcItemIds = {
    'papa': 'item_dad',
    'abuelo': 'item_grandparent',
    'abuela': 'item_grandparent',
    'hermana': 'item_sister',
    'hermano': 'item_brother',
  };

  void _dispatchTapNpc(String npcId, {required bool canSetState}) {
    final engine = widget.services.townEngine;
    final pack = widget.services.townPack;
    if (engine == null) return;
    if (_roomPlayController != null) {
      _handleRoomPlayNpcTap(npcId, canSetState: canSetState);
      return;
    }
    _resetIdleNudgeTimer();
    _allowGuidanceAutoZoom = true;

    _selectedWordMeaning = null;
    _lastTappedClosetProp = false;
    _lastTappedBedTouchAreaId = null;
    _freeTapLabel = null;
    _lastDialogueSpeakerId = npcId;

    final companionId = activeCompanionId;
    if (companionId != null && npcId == companionId && pack != null) {
      _companionTarget = null;
      final companion = pack.npcs[companionId];
      final activePrompt = effectiveActivePrompt;
      if (activePrompt != null) {
        widget.services.clips.tone(523.25, dur: 0.08, wave: 'sine', vol: 0.04);
        final targetItem = activePrompt.dueWordId != null
            ? pack.items[activePrompt.dueWordId!]
            : null;
        _playClipWithFallback(
          activePrompt.clipId,
          fallbackClipId: _promptFallbackClipId(activePrompt, targetItem),
        );
        _lockedInteractionHint = null;
        if (canSetState) {
          setState(() => _renderCurrentFrame(notifyPaint: true));
        } else {
          _renderCurrentFrame(notifyPaint: false);
        }
        return;
      }

      final event = engine.dispatch(TapPerson(npcId));
      final enginePrompt = engine.state.activePrompt;
      if (enginePrompt != null) {
        final targetItem = enginePrompt.dueWordId != null
            ? pack.items[enginePrompt.dueWordId!]
            : null;
        _playClipWithFallback(
          enginePrompt.clipId,
          fallbackClipId: _promptFallbackClipId(enginePrompt, targetItem),
        );
        _snapshot = engine.state;
        _activeGuidanceBeat = null;
        _dialogueText = enginePrompt.text;
        _speechFeedbackText = null;
        _heldCorrectionItemId = null;
        _companionWarmActive = false;
        _companionPokeText = null;
        if (canSetState) {
          setState(() => _renderCurrentFrame(notifyPaint: true));
        } else {
          _renderCurrentFrame(notifyPaint: false);
        }
        return;
      }

      _snapshot = engine.state;
      if (companion != null) {
        _advanceMamaTeacherBeat(
          pack,
          companion,
          event: event,
          canSetState: canSetState,
        );
        return;
      }
    }

    final existingEnginePrompt = engine.state.activePrompt;
    if (existingEnginePrompt != null &&
        (existingEnginePrompt.speakerId == null ||
            existingEnginePrompt.speakerId == npcId)) {
      _lockedInteractionHint = null;
      _handleRepeat();
      if (canSetState) {
        setState(() => _renderCurrentFrame(notifyPaint: true));
      } else {
        _renderCurrentFrame(notifyPaint: false);
      }
      return;
    }

    final event = engine.dispatch(TapPerson(npcId));
    String? line;
    String? clipId;

    if (event is TownDialogueEvent) {
      line = event.text;
      clipId = event.clipId;
    } else {
      final prompt = engine.state.activePrompt;
      if (prompt != null) {
        line = prompt.text;
        clipId = prompt.clipId;
      }
    }

    if (pack != null) {
      final npc = pack.npcs[npcId];
      if (isA1KidMode && npc != null && _familyRoles.contains(npc.role)) {
        final helloItem = pack.items['phrase_hello'];
        if (helloItem != null &&
            !TownA1Layer.isItemMetInProgress(
              widget.services.progress,
              helloItem,
            )) {
          TownA1Layer.recordWordMetInProgress(
            widget.services.progress,
            'phrase_hello',
          );
          _sessionRecheckIds.add('phrase_hello');
        }
        final familyItemId = _familyNpcItemIds[npc.id];
        if (familyItemId != null) {
          final familyItem = pack.items[familyItemId];
          if (familyItem != null &&
              !TownA1Layer.isItemMetInProgress(
                widget.services.progress,
                familyItem,
              )) {
            TownA1Layer.recordWordMetInProgress(
              widget.services.progress,
              familyItemId,
            );
            _sessionRecheckIds.add(familyItemId);
          }
        }
      }
      if (npc != null &&
          ((line == null || line.isEmpty) ||
              (clipId == null || clipId.isEmpty))) {
        final greetRule = TownA1Layer.selectGreetingRule(
          pack: pack,
          npc: npc,
          timeBlock: engine.state.timeBlock,
          buildingId: engine.state.currentBuildingId,
          roomId: _bundle?.layout.id,
          learnerLevel: engine.state.learnerLevel,
          unrecordedClipIds: _unrecordedClipIds,
          lineDeck: _lineDeck,
          activeStageOrder: TownA1Teacher.activeA1StageOrder(
            pack: pack,
            progress: widget.services.progress,
          ),
        );
        if (greetRule != null) {
          if (line == null || line.isEmpty) line = greetRule.template;
          if (clipId == null || clipId.isEmpty) clipId = greetRule.clipId;
        }
      }
    }

    final activePrompt = engine.state.activePrompt;
    final targetItem = (activePrompt?.dueWordId != null && pack != null)
        ? pack.items[activePrompt!.dueWordId!]
        : null;
    _playClipWithFallback(
      clipId ?? activePrompt?.clipId,
      fallbackClipId: _promptFallbackClipId(activePrompt, targetItem),
    );

    _snapshot = engine.state;
    _dialogueText = line;
    _speechFeedbackText = null;
    _heldCorrectionItemId = null;
    _companionWarmActive = false;
    _companionPokeText = null;
    _lockedInteractionHint = null;
    if (canSetState) {
      setState(() {
        _renderCurrentFrame(notifyPaint: true);
      });
    } else {
      _renderCurrentFrame(notifyPaint: false);
    }
  }

  ({TownItem item, Skill skill, String progressKey})? _nextInRoomReviewTarget(
    TownPack pack,
    TownSnapshot snapshot,
    TownRoomLayout layout, {
    NeedArea? preferredArea,
  }) {
    final askableItemIds = {
      for (final ta in layout.touchAreas)
        if (ta.itemId != null &&
            ta.itemId!.isNotEmpty &&
            pack.items[ta.itemId!] != null &&
            TownA1Teacher.isAskablePhysicalProp(
              item: pack.items[ta.itemId!]!,
              layout: layout,
            ))
          ta.itemId!,
    };
    if (preferredArea != null) {
      final areaRecheck = TownA1Layer.nextSessionRecheckItem(
        pack: pack,
        progress: widget.services.progress,
        localRecheckIds: _sessionRecheckIds,
        snapshot: snapshot,
        currentRoomId: snapshot.currentRoomId,
        preferredArea: preferredArea,
        inRoomOnly: true,
        allowedItemIds: askableItemIds,
      );
      if (areaRecheck != null &&
          areaRecheck.item.area == preferredArea &&
          askableItemIds.contains(areaRecheck.item.id)) {
        return (
          item: areaRecheck.item,
          skill: Skill.ear,
          progressKey: areaRecheck.progressKey,
        );
      }
      final areaDue = TownA1Layer.nextDueReview(
        pack: pack,
        progress: widget.services.progress,
        nowMs: widget.services.clock.nowMs(),
        learnerLevel: snapshot.learnerLevel,
        snapshot: snapshot,
        currentRoomId: snapshot.currentRoomId,
        preferredArea: preferredArea,
        inRoomOnly: true,
        allowedItemIds: askableItemIds,
      );
      if (areaDue != null &&
          areaDue.item.area == preferredArea &&
          askableItemIds.contains(areaDue.item.id)) {
        return areaDue;
      }
    }
    final recheck = TownA1Layer.nextSessionRecheckItem(
      pack: pack,
      progress: widget.services.progress,
      localRecheckIds: _sessionRecheckIds,
      snapshot: snapshot,
      currentRoomId: snapshot.currentRoomId,
      inRoomOnly: true,
      allowedItemIds: askableItemIds,
    );
    if (recheck != null && askableItemIds.contains(recheck.item.id)) {
      return (
        item: recheck.item,
        skill: Skill.ear,
        progressKey: recheck.progressKey,
      );
    }
    final due = TownA1Layer.nextDueReview(
      pack: pack,
      progress: widget.services.progress,
      nowMs: widget.services.clock.nowMs(),
      learnerLevel: snapshot.learnerLevel,
      snapshot: snapshot,
      currentRoomId: snapshot.currentRoomId,
      inRoomOnly: true,
      allowedItemIds: askableItemIds,
    );
    if (due != null && askableItemIds.contains(due.item.id)) {
      return due;
    }
    return null;
  }

  ({TownItem item, Skill skill, String progressKey})? _nextAnyA1ReviewTarget(
    TownPack pack,
    TownSnapshot snapshot,
  ) {
    final recheck = TownA1Layer.nextSessionRecheckItem(
      pack: pack,
      progress: widget.services.progress,
      localRecheckIds: _sessionRecheckIds,
      snapshot: snapshot,
      currentRoomId: snapshot.currentRoomId,
    );
    if (recheck != null) {
      return (
        item: recheck.item,
        skill: Skill.ear,
        progressKey: recheck.progressKey,
      );
    }
    return TownA1Layer.nextDueReview(
      pack: pack,
      progress: widget.services.progress,
      nowMs: widget.services.clock.nowMs(),
      learnerLevel: snapshot.learnerLevel,
      snapshot: snapshot,
      currentRoomId: snapshot.currentRoomId,
    );
  }

  void _applyTeacherGuidanceBeat(
    TownA1GuidanceBeat? beat,
    TownNpc companion, {
    TownEvent? fallbackEvent,
    required TownPack pack,
    required bool canSetState,
    bool moveToTarget = true,
  }) {
    String? line = beat?.text;
    String? clipId = beat?.clipId;
    final hasSilentGuidedTarget =
        beat != null &&
        (beat.targetItemId != null || beat.targetDoorwayId != null) &&
        beat.text.trim().isEmpty;
    if (!hasSilentGuidedTarget && (line == null || line.isEmpty)) {
      if (fallbackEvent is TownDialogueEvent && fallbackEvent.text.isNotEmpty) {
        line = fallbackEvent.text;
        clipId ??= fallbackEvent.clipId;
      } else {
        final warmRule = TownA1Layer.selectWarmPokeRule(
          pack: pack,
          companion: companion,
          cycleIndex: _companionPokeCycle++,
          unrecordedClipIds: _unrecordedClipIds,
          lineDeck: _lineDeck,
          activeStageOrder: TownA1Teacher.activeA1StageOrder(
            pack: pack,
            progress: widget.services.progress,
          ),
        );
        if (warmRule != null) {
          line = warmRule.template;
          clipId ??= warmRule.clipId;
        } else if (beat == null) {
          line = '';
        }
      }
    }
    widget.services.clips.tone(523.25, dur: 0.08, wave: 'sine', vol: 0.04);
    final targetItem = beat?.targetItemId != null
        ? pack.items[beat!.targetItemId!]
        : null;
    if (clipId != null && clipId.isNotEmpty) {
      _playClipWithFallback(
        clipId,
        fallbackClipId: targetItem?.forms['clipId'],
        fallbackText: targetItem != null
            ? TownA1Teacher.spokenItemLabel(targetItem)
            : null,
      );
    }

    final resolvedText = line ?? '';
    final bundle = _bundle;
    if (moveToTarget && bundle != null && beat != null) {
      if (beat.mode != TownA1TeachingMode.pointAndFind &&
          beat.targetItemId != null) {
        _leadCompanionToTarget(bundle: bundle, targetItemId: beat.targetItemId);
        _comeCueIntroduced = false;
      } else if (beat.targetDoorwayId != null) {
        _leadCompanionToTarget(
          bundle: bundle,
          targetDoorwayId: beat.targetDoorwayId,
        );
        _beckoningActive = true;
        _comeCueIntroduced =
            resolvedText.isNotEmpty &&
            (beat.introducesComeVerb ||
                TownA1Teacher.cueIntroducesComeVerb(
                  pack: pack,
                  spokenText: resolvedText,
                ));
      } else {
        _comeCueIntroduced = false;
      }
    } else {
      _comeCueIntroduced = false;
    }

    _activeGuidanceBeat =
        beat ??
        TownA1GuidanceBeat(
          mode: TownA1TeachingMode.needGuidance,
          text: resolvedText,
          clipId: clipId,
        );
    _companionWarmActive = resolvedText.isNotEmpty;
    _companionWarmTicks =
        (resolvedText.isNotEmpty && !widget.services.reduceMotion) ? 18 : 0;
    _companionPokeText = resolvedText.isNotEmpty ? resolvedText : null;
    _dialogueText = null;
    _speechFeedbackText = null;
    _heldCorrectionItemId = null;
    _lockedInteractionHint = null;
    if (canSetState) {
      setState(() => _renderCurrentFrame(notifyPaint: true));
    } else {
      _renderCurrentFrame(notifyPaint: false);
    }
  }

  void _startTeacherListeningPrompt({
    required TownPack pack,
    required TownItem targetItem,
    required bool isIntro,
    String? progressKey,
    bool canSetState = true,
    bool playClip = true,
  }) {
    if (_roomPlayController != null) return;
    _idleNudgeTimer?.cancel();
    final speaker = _activeCompanionNpc(pack);
    final prompt = TownA1Layer.buildA1InteractionPrompt(
      pack: pack,
      targetItem: targetItem,
      skill: Skill.ear,
      quietMode: _quietMode,
      speaker: speaker,
      room: _bundle?.layout,
      snapshot: _snapshot,
      progress: widget.services.progress,
      unlockedStages: _unlockedStages,
      unrecordedClipIds: _unrecordedClipIds,
      lineDeck: _lineDeck,
    );
    if (playClip) {
      _playClipWithFallback(
        prompt.clipId,
        fallbackClipId: _promptFallbackClipId(prompt, targetItem),
        fallbackText: TownA1Teacher.spokenItemLabel(targetItem),
      );
    }
    void apply() {
      _clearLocalA1PromptState();
      _localA1Prompt = prompt;
      _localPromptFromTeacher = true;
      _a1LocalProgressKey = progressKey ?? targetItem.id;
      _localPromptIsIntro = isIntro;
      _activeGuidanceBeat = null;
      _comeCueIntroduced = false;
      _companionWarmActive = false;
      _companionPokeText = null;
      _freeTapLabel = null;
      _dialogueText = null;
      _lockedInteractionHint = null;
      _heldCorrectionItemId = null;
      _counterPlacedItemId = null;
      _speechFeedbackText = null;
      _micState = NocheMicState.ready;
      _renderCurrentFrame(notifyPaint: true);
    }

    if (canSetState) {
      setState(apply);
    } else {
      apply();
    }
  }

  void _startTeacherSpeakingPrompt({
    required TownPack pack,
    required TownItem targetItem,
    required String progressKey,
    bool canSetState = true,
    bool playClip = true,
  }) {
    if (_roomPlayController != null) return;
    _idleNudgeTimer?.cancel();
    final speaker = _activeCompanionNpc(pack);
    final prompt = TownA1Layer.buildA1InteractionPrompt(
      pack: pack,
      targetItem: targetItem,
      skill: Skill.mouth,
      quietMode: _quietMode,
      speaker: speaker,
      room: _bundle?.layout,
      snapshot: _snapshot,
      progress: widget.services.progress,
      unlockedStages: _unlockedStages,
      unrecordedClipIds: _unrecordedClipIds,
      lineDeck: _lineDeck,
    );
    if (playClip) {
      unawaited(_playClipWithFallback(prompt.clipId));
    }
    void apply() {
      _clearLocalA1PromptState();
      _localA1Prompt = prompt;
      _localPromptFromTeacher = true;
      _a1LocalProgressKey = progressKey;
      _localPromptIsIntro = false;
      _activeGuidanceBeat = null;
      _comeCueIntroduced = false;
      _companionWarmActive = false;
      _companionPokeText = null;
      _freeTapLabel = null;
      _dialogueText = null;
      _lockedInteractionHint = null;
      _heldCorrectionItemId = null;
      _counterPlacedItemId = null;
      _speechFeedbackText = null;
      _micState = NocheMicState.ready;
      _renderCurrentFrame(notifyPaint: true);
    }

    if (canSetState) {
      setState(apply);
    } else {
      apply();
    }
  }

  void _startTeacherReviewPrompt({
    required TownPack pack,
    required ({TownItem item, Skill skill, String progressKey}) review,
    bool canSetState = true,
  }) {
    if (!_quietMode && review.skill == Skill.mouth) {
      _startTeacherSpeakingPrompt(
        pack: pack,
        targetItem: review.item,
        progressKey: review.progressKey,
        canSetState: canSetState,
      );
    } else {
      _startTeacherListeningPrompt(
        pack: pack,
        targetItem: review.item,
        isIntro: false,
        progressKey: review.progressKey,
        canSetState: canSetState,
      );
    }
  }

  void _handleTapNeedBadge(NeedArea area) {
    _resetIdleNudgeTimer();
    final engine = widget.services.townEngine;
    if (engine != null && engine.state.activePrompt != null) {
      _cancelSpeechTurn();
      engine.dispatch(const WalkAway());
      _snapshot = engine.state;
      if (_snapshot?.activePrompt != null) {
        return;
      }
    }
    _cancelSpeechTurn();
    _clearLocalA1PromptState();
    _heldCorrectionItemId = null;
    _counterPlacedItemId = null;
    _previewedQuietOptionId = null;
    _micState = NocheMicState.ready;
    final snapshot = _snapshot;
    final pack = widget.services.townPack;
    final bundle = _bundle;
    if (snapshot == null || pack == null || bundle == null) return;
    final layout = bundle.layout;

    final inRoomReview = _nextInRoomReviewTarget(
      pack,
      snapshot,
      layout,
      preferredArea: area,
    );
    if (inRoomReview != null && inRoomReview.item.area == area) {
      _startTeacherReviewPrompt(pack: pack, review: inRoomReview);
      return;
    }

    final kidMode = isA1KidMode;
    final badges = TownA1Layer.actionableNeedBadges(
      pack: pack,
      snapshot: snapshot,
      progress: widget.services.progress,
      nowMs: widget.services.clock.nowMs(),
      localRecheckIds: _sessionRecheckIds,
      unlockedStages: _unlockedStages,
      suppressBillsNeed: kidMode,
    );
    final targetRoomIds = <String>{
      for (final b in badges)
        if (b.area == area) ...b.targetRoomIds,
    };
    final unlockedRoomIds = TownA1Layer.unlockedRoomIds(
      pack: pack,
      snapshot: snapshot,
      progress: widget.services.progress,
      unlockedStages: _unlockedStages,
    );
    final doorwayId =
        TownA1Teacher.doorwayTowardRooms(
          pack: pack,
          layout: layout,
          targetRoomIds: targetRoomIds,
          unlockedRoomIds: unlockedRoomIds,
        ) ??
        TownA1Teacher.doorwayForNeedOrNextRoom(
          pack: pack,
          layout: layout,
          progress: widget.services.progress,
          activeNeed: area,
        );

    final companionId = activeCompanionId;
    final companion = companionId != null ? pack.npcs[companionId] : null;
    if (companion != null) {
      _lastDialogueSpeakerId = companion.id;
      final rule =
          TownA1Teacher.selectNeedCueRule(
            pack: pack,
            speaker: companion,
            need: area,
            buildingId: snapshot.currentBuildingId,
            unrecordedClipIds: _unrecordedClipIds,
          ) ??
          TownA1Layer.selectGreetingRule(
            pack: pack,
            npc: companion,
            timeBlock: snapshot.timeBlock,
            buildingId: snapshot.currentBuildingId,
            roomId: layout.id,
            learnerLevel: snapshot.learnerLevel,
            unrecordedClipIds: _unrecordedClipIds,
          ) ??
          TownA1Layer.selectWarmPokeRule(pack: pack, companion: companion);
      final beatText = rule?.template ?? TownWording.companionWarmFallback;
      final beat = TownA1GuidanceBeat(
        mode: TownA1TeachingMode.needGuidance,
        text: beatText,
        clipId: rule?.clipId,
        targetDoorwayId: doorwayId,
        activeNeed: area,
        introducesComeVerb: TownA1Teacher.cueIntroducesComeVerb(
          pack: pack,
          rule: rule,
          spokenText: beatText,
        ),
      );
      _applyTeacherGuidanceBeat(beat, companion, pack: pack, canSetState: true);
      return;
    }

    setState(() {
      _activeGuidanceBeat = TownA1GuidanceBeat(
        mode: TownA1TeachingMode.needGuidance,
        text: '',
        targetDoorwayId: doorwayId,
        activeNeed: area,
      );
      _renderCurrentFrame(notifyPaint: true);
    });
  }

  void _advanceMamaTeacherBeat(
    TownPack pack,
    TownNpc companion, {
    TownEvent? event,
    required bool canSetState,
  }) {
    final snapshot = _snapshot;
    final bundle = _bundle;
    if (snapshot == null || bundle == null) return;
    final layout = bundle.layout;
    final progress = widget.services.progress;
    final stageOrder = TownA1Teacher.activeA1StageOrder(
      pack: pack,
      progress: progress,
    );
    _lineDeck.syncActiveNeeds(
      snapshot.areaNeeds,
      slumpTier: snapshot.slumpTier,
    );
    var effectiveNeed = TownVisualFlags.topNeedFor(
      snapshot.areaNeeds,
      suppressBillsNeed: true,
    );
    if (effectiveNeed == null && snapshot.slumpTier != SlumpTier.none) {
      effectiveNeed = NeedArea.tired;
    }

    if (effectiveNeed != null) {
      final alreadySpoken = _lineDeck.hasSpokenNeedCue(effectiveNeed);
      final candidate = TownA1Teacher.needItemInRoom(
        pack: pack,
        layout: layout,
        need: effectiveNeed,
      );
      final unmetNeedItem =
          (candidate != null &&
              TownA1Teacher.isAskablePhysicalProp(
                item: candidate,
                layout: layout,
              ) &&
              !TownA1Layer.isItemMetInProgress(progress, candidate))
          ? candidate
          : null;
      final review = unmetNeedItem == null
          ? _nextInRoomReviewTarget(
              pack,
              snapshot,
              layout,
              preferredArea: effectiveNeed,
            )
          : null;

      if (alreadySpoken) {
        if (review != null && review.item.area == effectiveNeed) {
          _startTeacherReviewPrompt(
            pack: pack,
            review: review,
            canSetState: canSetState,
          );
          return;
        }
        final roomTarget =
            unmetNeedItem ??
            TownA1Teacher.nextUnmetRoomItem(
              pack: pack,
              layout: layout,
              progress: progress,
              introducedItemIds: _introducedItemIds,
              preferUnintroduced: true,
              avoidDoorwayOverlap: true,
            );
        if (roomTarget != null) {
          if (!_introducedItemIds.contains(roomTarget.id)) {
            _introducedItemIds.add(roomTarget.id);
            final introBeat = TownA1Teacher.buildIntroduceBeat(
              pack: pack,
              companion: companion,
              layout: layout,
              targetItem: roomTarget,
              unrecordedClipIds: _unrecordedClipIds,
              lineDeck: _lineDeck,
              activeStageOrder: stageOrder,
            );
            _applyTeacherGuidanceBeat(
              introBeat,
              companion,
              fallbackEvent: event,
              pack: pack,
              canSetState: canSetState,
              moveToTarget: false,
            );
            return;
          }
          _startTeacherListeningPrompt(
            pack: pack,
            targetItem: roomTarget,
            isIntro: true,
            canSetState: canSetState,
          );
          return;
        }
        if (review != null) {
          _startTeacherReviewPrompt(
            pack: pack,
            review: review,
            canSetState: canSetState,
          );
          return;
        }
        final beat = TownA1Teacher.buildNeedOrNextRoomBeat(
          pack: pack,
          snapshot: snapshot,
          layout: layout,
          companion: companion,
          progress: progress,
          unrecordedClipIds: _unrecordedClipIds,
          lineDeck: _lineDeck,
          activeStageOrder: stageOrder,
          needCueAlreadySpoken: true,
        );
        _applyTeacherGuidanceBeat(
          beat,
          companion,
          fallbackEvent: event,
          pack: pack,
          canSetState: canSetState,
        );
        return;
      }

      final hasNeedCue =
          TownA1Teacher.selectNeedCueRule(
            pack: pack,
            speaker: companion,
            need: effectiveNeed,
            buildingId: snapshot.currentBuildingId,
            unrecordedClipIds: _unrecordedClipIds,
          ) !=
          null;
      if (hasNeedCue &&
          (unmetNeedItem != null ||
              (review != null && review.item.area == effectiveNeed))) {
        final beat = TownA1Teacher.buildNeedOrNextRoomBeat(
          pack: pack,
          snapshot: snapshot,
          layout: layout,
          companion: companion,
          progress: progress,
          unrecordedClipIds: _unrecordedClipIds,
          lineDeck: _lineDeck,
          activeStageOrder: stageOrder,
        );
        _applyTeacherGuidanceBeat(
          beat,
          companion,
          fallbackEvent: event,
          pack: pack,
          canSetState: canSetState,
        );
        return;
      }

      final needDoorway = TownA1Teacher.doorwayForNeedOrNextRoom(
        pack: pack,
        layout: layout,
        progress: progress,
        activeNeed: effectiveNeed,
      );
      if (needDoorway != null) {
        final beat = TownA1Teacher.buildNeedOrNextRoomBeat(
          pack: pack,
          snapshot: snapshot,
          layout: layout,
          companion: companion,
          progress: progress,
          unrecordedClipIds: _unrecordedClipIds,
          lineDeck: _lineDeck,
          activeStageOrder: stageOrder,
        );
        _applyTeacherGuidanceBeat(
          beat,
          companion,
          fallbackEvent: event,
          pack: pack,
          canSetState: canSetState,
        );
        return;
      }

      if (review != null && review.item.area == effectiveNeed) {
        _startTeacherReviewPrompt(
          pack: pack,
          review: review,
          canSetState: canSetState,
        );
        return;
      }

      final roomTarget =
          unmetNeedItem ??
          TownA1Teacher.nextUnmetRoomItem(
            pack: pack,
            layout: layout,
            progress: progress,
            introducedItemIds: _introducedItemIds,
            preferUnintroduced: true,
            avoidDoorwayOverlap: true,
          );
      if (roomTarget != null) {
        if (!_introducedItemIds.contains(roomTarget.id)) {
          _introducedItemIds.add(roomTarget.id);
          final introBeat = TownA1Teacher.buildIntroduceBeat(
            pack: pack,
            companion: companion,
            layout: layout,
            targetItem: roomTarget,
            unrecordedClipIds: _unrecordedClipIds,
            lineDeck: _lineDeck,
            activeStageOrder: stageOrder,
          );
          _applyTeacherGuidanceBeat(
            introBeat,
            companion,
            fallbackEvent: event,
            pack: pack,
            canSetState: canSetState,
          );
          return;
        }
        _startTeacherListeningPrompt(
          pack: pack,
          targetItem: roomTarget,
          isIntro: true,
          canSetState: canSetState,
        );
        return;
      }

      if (review != null) {
        _startTeacherReviewPrompt(
          pack: pack,
          review: review,
          canSetState: canSetState,
        );
        return;
      }

      final beat = TownA1Teacher.buildNeedOrNextRoomBeat(
        pack: pack,
        snapshot: snapshot,
        layout: layout,
        companion: companion,
        progress: progress,
        unrecordedClipIds: _unrecordedClipIds,
        lineDeck: _lineDeck,
        activeStageOrder: stageOrder,
      );
      _applyTeacherGuidanceBeat(
        beat,
        companion,
        fallbackEvent: event,
        pack: pack,
        canSetState: canSetState,
      );
      return;
    }

    if (_activeGuidanceBeat == null || _activeGuidanceBeat!.isRoomGreeting) {
      _advanceTeacherNextOrReview(
        pack: pack,
        snapshot: snapshot,
        layout: layout,
        companion: companion,
        progress: progress,
        event: event,
        canSetState: canSetState,
        forceIntroduce: true,
        checkInRoomDueFirst: true,
        preferredArea: effectiveNeed,
      );
      return;
    }

    if (_activeGuidanceBeat!.mode == TownA1TeachingMode.introduce) {
      TownItem? targetItem;
      final guidedId = _activeGuidanceBeat!.targetItemId;
      if (guidedId != null) {
        final candidate = pack.items[guidedId];
        if (candidate != null &&
            !TownA1Layer.isItemMetInProgress(progress, candidate)) {
          targetItem = candidate;
        }
      }
      targetItem ??=
          TownA1Teacher.nextUnmetRoomItem(
            pack: pack,
            layout: layout,
            progress: progress,
            avoidDoorwayOverlap: true,
          ) ??
          TownA1Teacher.nextUnmetNonPropA1Item(
            pack: pack,
            layout: layout,
            snapshot: snapshot,
            progress: progress,
          );
      if (targetItem != null) {
        if (!_activeGuidanceBeat!.isWordModeled ||
            !_introducedItemIds.contains(targetItem.id)) {
          _introducedItemIds.add(targetItem.id);
          final introBeat = TownA1Teacher.buildIntroduceBeat(
            pack: pack,
            companion: companion,
            layout: layout,
            targetItem: targetItem,
            unrecordedClipIds: _unrecordedClipIds,
            lineDeck: _lineDeck,
            activeStageOrder: stageOrder,
          );
          _applyTeacherGuidanceBeat(
            introBeat,
            companion,
            fallbackEvent: event,
            pack: pack,
            canSetState: canSetState,
            moveToTarget: false,
          );
          return;
        }
        _startTeacherListeningPrompt(
          pack: pack,
          targetItem: targetItem,
          isIntro: true,
          canSetState: canSetState,
        );
        return;
      }

      final beat = TownA1Teacher.buildNeedOrNextRoomBeat(
        pack: pack,
        snapshot: snapshot,
        layout: layout,
        companion: companion,
        progress: progress,
        unrecordedClipIds: _unrecordedClipIds,
        lineDeck: _lineDeck,
        activeStageOrder: stageOrder,
      );
      _applyTeacherGuidanceBeat(
        beat,
        companion,
        fallbackEvent: event,
        pack: pack,
        canSetState: canSetState,
      );
      return;
    }

    // Mode 4 (needGuidance / room complete): advance to any newly unmet
    // room prop or non-prop A1 item, due/recheck review, or replay Mode 4.
    _advanceTeacherNextOrReview(
      pack: pack,
      snapshot: snapshot,
      layout: layout,
      companion: companion,
      progress: progress,
      event: event,
      canSetState: canSetState,
      forceIntroduce: false,
      checkInRoomDueFirst: true,
      preferredArea: effectiveNeed,
    );
  }

  void _advanceTeacherNextOrReview({
    required TownPack pack,
    required TownSnapshot snapshot,
    required TownRoomLayout layout,
    required TownNpc companion,
    required ProgressStore progress,
    required TownEvent? event,
    required bool canSetState,
    required bool forceIntroduce,
    bool checkInRoomDueFirst = false,
    NeedArea? preferredArea,
  }) {
    final stageOrder = TownA1Teacher.activeA1StageOrder(
      pack: pack,
      progress: progress,
    );
    if (checkInRoomDueFirst) {
      final inRoomReview = _nextInRoomReviewTarget(
        pack,
        snapshot,
        layout,
        preferredArea: preferredArea,
      );
      if (inRoomReview != null) {
        _startTeacherReviewPrompt(
          pack: pack,
          review: inRoomReview,
          canSetState: canSetState,
        );
        return;
      }
    }

    final nextItem =
        TownA1Teacher.nextUnmetRoomItem(
          pack: pack,
          layout: layout,
          progress: progress,
          introducedItemIds: _introducedItemIds,
          preferUnintroduced: true,
          avoidDoorwayOverlap: true,
        ) ??
        TownA1Teacher.nextUnmetNonPropA1Item(
          pack: pack,
          layout: layout,
          snapshot: snapshot,
          progress: progress,
          introducedItemIds: _introducedItemIds,
          preferUnintroduced: true,
        );
    if (nextItem != null) {
      if (forceIntroduce || !_introducedItemIds.contains(nextItem.id)) {
        _introducedItemIds.add(nextItem.id);
        final introBeat = TownA1Teacher.buildIntroduceBeat(
          pack: pack,
          companion: companion,
          layout: layout,
          targetItem: nextItem,
          unrecordedClipIds: _unrecordedClipIds,
          lineDeck: _lineDeck,
          activeStageOrder: stageOrder,
        );
        _applyTeacherGuidanceBeat(
          introBeat,
          companion,
          fallbackEvent: event,
          pack: pack,
          canSetState: canSetState,
          moveToTarget: false,
        );
      } else {
        _startTeacherListeningPrompt(
          pack: pack,
          targetItem: nextItem,
          isIntro: true,
          canSetState: canSetState,
        );
      }
      return;
    }

    final review =
        _nextInRoomReviewTarget(
          pack,
          snapshot,
          layout,
          preferredArea: preferredArea,
        ) ??
        _nextAnyA1ReviewTarget(pack, snapshot);
    if (review != null) {
      _startTeacherReviewPrompt(
        pack: pack,
        review: review,
        canSetState: canSetState,
      );
      return;
    }

    final beat = TownA1Teacher.buildNeedOrNextRoomBeat(
      pack: pack,
      snapshot: snapshot,
      layout: layout,
      companion: companion,
      progress: progress,
      unrecordedClipIds: _unrecordedClipIds,
      lineDeck: _lineDeck,
      activeStageOrder: stageOrder,
    );
    _applyTeacherGuidanceBeat(
      beat,
      companion,
      fallbackEvent: event,
      pack: pack,
      canSetState: canSetState,
    );
  }

  void _clearLocalA1PromptState() {
    _localA1Prompt = null;
    _localA1SpeakingPrompt = null;
    _a1LocalProgressKey = null;
    _localPromptIsIntro = false;
    _localPromptFromTeacher = false;
    _a1LocalFirstPickGraded = false;
    _a1LocalFirstPickMissed = false;
  }

  TownA1GuidanceBeat? _buildPostTeacherBeat({
    required TownPack pack,
    required TownNpc companion,
    String? celebrationText,
    String? celebrationClipId,
  }) {
    final snapshot = _snapshot;
    final bundle = _bundle;
    if (snapshot == null || bundle == null) return null;
    final stageOrder = TownA1Teacher.activeA1StageOrder(
      pack: pack,
      progress: widget.services.progress,
    );
    final nextItem = TownA1Teacher.nextUnmetRoomItem(
      pack: pack,
      layout: bundle.layout,
      progress: widget.services.progress,
      introducedItemIds: _introducedItemIds,
      preferUnintroduced: true,
      avoidDoorwayOverlap: true,
    );
    if (nextItem != null) {
      _leadCompanionToTarget(bundle: bundle, targetItemId: nextItem.id);
      _comeCueIntroduced = false;
      final text = (celebrationText != null && celebrationText.isNotEmpty)
          ? celebrationText
          : TownA1Teacher.spokenItemLabel(nextItem);
      return TownA1GuidanceBeat(
        mode: TownA1TeachingMode.introduce,
        text: text,
        clipId: celebrationClipId,
        targetItemId: nextItem.id,
        isRoomGreeting: true,
      );
    }
    final nextNonProp = TownA1Teacher.nextUnmetNonPropA1Item(
      pack: pack,
      layout: bundle.layout,
      snapshot: snapshot,
      progress: widget.services.progress,
      introducedItemIds: _introducedItemIds,
      preferUnintroduced: true,
    );
    final nextDoorBeat = TownA1Teacher.buildNeedOrNextRoomBeat(
      pack: pack,
      snapshot: snapshot,
      layout: bundle.layout,
      companion: companion,
      progress: widget.services.progress,
      unrecordedClipIds: _unrecordedClipIds,
      lineDeck: _lineDeck,
      activeStageOrder: stageOrder,
    );
    if (nextDoorBeat != null) {
      final hasCelebration =
          celebrationText != null && celebrationText.isNotEmpty;
      final spokenText = hasCelebration ? celebrationText : nextDoorBeat.text;
      if (nextDoorBeat.targetDoorwayId != null) {
        _leadCompanionToTarget(
          bundle: bundle,
          targetDoorwayId: nextDoorBeat.targetDoorwayId,
        );
        _beckoningActive = true;
        _comeCueIntroduced = hasCelebration
            ? TownA1Teacher.cueIntroducesComeVerb(
                pack: pack,
                spokenText: celebrationText,
              )
            : (nextDoorBeat.introducesComeVerb ||
                  TownA1Teacher.cueIntroducesComeVerb(
                    pack: pack,
                    spokenText: nextDoorBeat.text,
                  ));
      } else {
        _comeCueIntroduced = false;
      }
      return TownA1GuidanceBeat(
        mode: nextDoorBeat.mode,
        text: spokenText,
        clipId: celebrationClipId ?? nextDoorBeat.clipId,
        targetItemId: nextDoorBeat.targetItemId,
        targetDoorwayId: nextDoorBeat.targetDoorwayId,
        activeNeed: nextDoorBeat.activeNeed,
        isRoomGreeting: false,
        introducesComeVerb: _comeCueIntroduced,
      );
    }
    if (nextNonProp != null) {
      final doorwayId = TownA1Teacher.doorwayForNeedOrNextRoom(
        pack: pack,
        layout: bundle.layout,
        progress: widget.services.progress,
        activeNeed: null,
      );
      final spokenText = (celebrationText != null && celebrationText.isNotEmpty)
          ? celebrationText
          : nextNonProp.lemma;
      if (doorwayId != null) {
        _leadCompanionToTarget(bundle: bundle, targetDoorwayId: doorwayId);
        _beckoningActive = true;
        _comeCueIntroduced = TownA1Teacher.cueIntroducesComeVerb(
          pack: pack,
          spokenText: spokenText,
        );
      } else {
        _comeCueIntroduced = false;
      }
      return TownA1GuidanceBeat(
        mode: TownA1TeachingMode.needGuidance,
        text: spokenText,
        clipId: celebrationClipId,
        targetDoorwayId: doorwayId,
        isRoomGreeting: false,
        introducesComeVerb: _comeCueIntroduced,
      );
    }
    _comeCueIntroduced = false;
    if (celebrationText != null && celebrationText.isNotEmpty) {
      return TownA1GuidanceBeat(
        mode: TownA1TeachingMode.needGuidance,
        text: celebrationText,
        clipId: celebrationClipId,
      );
    }
    return null;
  }

  void _handleListeningPick(String itemId) {
    final engine = widget.services.townEngine;
    final pack = widget.services.townPack;
    if (engine == null) return;

    if (_snapshot?.activePrompt == null &&
        _localA1Prompt != null &&
        pack != null) {
      final prompt = _localA1Prompt!;
      final targetId = prompt.dueWordId ?? '';
      final gradeKey = _a1LocalProgressKey ?? targetId;
      final speaker = _activeCompanionNpc(pack);
      if (prompt.kind == TownPromptKind.wrongItemConfirm) {
        if (itemId == 'retry') {
          _showCaption(scheduleFadeNow: true);
          setState(() {
            if (_localA1SpeakingPrompt != null) {
              _localA1Prompt = _localA1SpeakingPrompt;
              _localA1SpeakingPrompt = null;
            }
            _counterPlacedItemId = null;
            _speechFeedbackText = null;
            _micState = NocheMicState.ready;
            _renderCurrentFrame(notifyPaint: true);
          });
          return;
        }
        if (itemId == 'confirm_wrong' ||
            (_counterPlacedItemId != null && itemId == _counterPlacedItemId)) {
          if (!_a1LocalFirstPickGraded) {
            _a1LocalFirstPickGraded = true;
            _a1LocalFirstPickMissed = true;
            if (gradeKey.isNotEmpty) {
              widget.services.progress.answer(gradeKey, Skill.mouth, ok: false);
            }
          }
          setState(() {
            _counterPlacedItemId = null;
            _speechFeedbackText = null;
            _micState = NocheMicState.notYet;
            _clearLocalA1PromptState();
            _refreshA1UnlockCache();
            _renderCurrentFrame(notifyPaint: true);
          });
          return;
        }
        return;
      }

      final correct = itemId == targetId;
      if (correct) {
        widget.services.clips.tone(659.25, dur: 0.1, wave: 'sine', vol: 0.05);
        final wasFromTeacher = _localPromptFromTeacher;
        final wasMissed = _a1LocalFirstPickMissed;
        final targetItem = targetId.isNotEmpty ? pack.items[targetId] : null;
        if (!_a1LocalFirstPickMissed) {
          _a1LocalFirstPickGraded = true;
          if (_localPromptIsIntro) {
            TownA1Layer.recordWordMetInProgress(
              widget.services.progress,
              gradeKey,
            );
            _sessionRecheckIds.add(gradeKey);
          } else {
            widget.services.progress.answer(gradeKey, Skill.ear, ok: true);
            _sessionRecheckIds.remove(gradeKey);
            if (targetId.isNotEmpty) {
              _sessionRecheckIds.remove(targetId);
            }
          }
        }
        final stageOrder = TownA1Teacher.activeA1StageOrder(
          pack: pack,
          progress: widget.services.progress,
        );
        final acceptedRule = speaker != null
            ? TownA1Teacher.selectFeedbackRule(
                pack: pack,
                speaker: speaker,
                event: 'speech_accepted',
                itemId: targetId.isNotEmpty ? targetId : null,
                unrecordedClipIds: _unrecordedClipIds,
                lineDeck: _lineDeck,
                activeStageOrder: stageOrder,
              )
            : null;
        final acceptedClipId =
            (acceptedRule?.clipId != null &&
                TownA1Teacher.isClipRecorded(
                  pack,
                  acceptedRule!.clipId,
                  unrecordedClipIds: _unrecordedClipIds,
                ))
            ? acceptedRule.clipId
            : null;

        if (wasFromTeacher &&
            !wasMissed &&
            !_quietMode &&
            targetItem != null &&
            isA1KidMode) {
          _heldCorrectionItemId = null;
          _lastReactedTouchAreaId = itemId;
          _sparkleTicks = widget.services.reduceMotion ? 0 : 12;
          _refreshA1UnlockCache();
          if (acceptedClipId != null && acceptedClipId.isNotEmpty) {
            final acceptedFuture = _playClipWithFallback(acceptedClipId);
            final gen = _clipChainGeneration;
            _startTeacherSpeakingPrompt(
              pack: pack,
              targetItem: targetItem,
              progressKey: gradeKey,
              playClip: false,
            );
            unawaited(
              acceptedFuture.whenComplete(() {
                if (!mounted || gen != _clipChainGeneration) return;
                final speakingClip = _localA1Prompt?.clipId;
                if (speakingClip != null && speakingClip.isNotEmpty) {
                  unawaited(_playClipWithFallback(speakingClip));
                }
              }),
            );
          } else {
            _startTeacherSpeakingPrompt(
              pack: pack,
              targetItem: targetItem,
              progressKey: gradeKey,
            );
          }
        } else {
          if (acceptedClipId != null) {
            unawaited(_playClipWithFallback(acceptedClipId));
          }
          final nextBeat = (wasFromTeacher && speaker != null)
              ? _buildPostTeacherBeat(
                  pack: pack,
                  companion: speaker,
                  celebrationText: acceptedRule?.template,
                  celebrationClipId: acceptedRule?.clipId,
                )
              : null;
          setState(() {
            _heldCorrectionItemId = null;
            _lastReactedTouchAreaId = itemId;
            _sparkleTicks = widget.services.reduceMotion ? 0 : 12;
            _clearLocalA1PromptState();
            if (nextBeat != null && speaker != null) {
              _activeGuidanceBeat = nextBeat;
              _companionWarmActive = true;
              _companionPokeText = nextBeat.text;
              _lastDialogueSpeakerId = speaker.id;
            }
            _refreshA1UnlockCache();
            _renderCurrentFrame(notifyPaint: true);
          });
          _resetIdleNudgeTimer();
        }
      } else {
        if (!_a1LocalFirstPickGraded) {
          _a1LocalFirstPickGraded = true;
          _a1LocalFirstPickMissed = true;
          if (gradeKey.isNotEmpty) {
            widget.services.progress.answer(gradeKey, Skill.ear, ok: false);
          }
        }
        final stageOrder = TownA1Teacher.activeA1StageOrder(
          pack: pack,
          progress: widget.services.progress,
        );
        final bundle = _bundle;
        if (bundle != null && targetId.isNotEmpty) {
          _leadCompanionToTarget(bundle: bundle, targetItemId: targetId);
        }
        final wrongRule = speaker != null
            ? TownA1Teacher.selectFeedbackRule(
                pack: pack,
                speaker: speaker,
                event: 'wrong_item',
                itemId: targetId.isNotEmpty ? targetId : null,
                unrecordedClipIds: _unrecordedClipIds,
                lineDeck: _lineDeck,
                activeStageOrder: stageOrder,
              )
            : null;
        final targetItem = targetId.isNotEmpty ? pack.items[targetId] : null;
        String? retryText = wrongRule?.template;
        if (wrongRule?.clipId != null &&
            TownA1Teacher.isClipRecorded(
              pack,
              wrongRule!.clipId,
              unrecordedClipIds: _unrecordedClipIds,
            )) {
          _playClipWithFallback(wrongRule.clipId);
        } else if (speaker != null && targetItem != null) {
          final showLine = TownA1Teacher.resolveIntroduceLine(
            pack: pack,
            speaker: speaker,
            targetItem: targetItem,
            room: bundle?.layout,
            unrecordedClipIds: _unrecordedClipIds,
            lineDeck: _lineDeck,
            activeStageOrder: stageOrder,
          );
          retryText = showLine.text;
          if (showLine.clipId != null && showLine.clipId!.isNotEmpty) {
            _playClipWithFallback(
              showLine.clipId,
              fallbackClipId: targetItem.forms['clipId'],
              fallbackText: TownA1Teacher.spokenItemLabel(targetItem),
            );
          }
        }
        setState(() {
          _heldCorrectionItemId = targetId.isNotEmpty ? targetId : null;
          if (retryText != null && retryText.isNotEmpty) {
            _speechFeedbackText = retryText;
          }
          _renderCurrentFrame(notifyPaint: true);
        });
      }
      return;
    }

    final event = engine.dispatch(SubmitListeningPick(itemId));

    if (event is TownListeningOutcomeEvent) {
      final targetItem = pack?.items[event.targetWordId];
      if (event.correct) {
        widget.services.clips.tone(659.25, dur: 0.1, wave: 'sine', vol: 0.05);
        _playClipWithFallback(
          event.correctionClipId,
          fallbackClipId: targetItem?.forms['clipId'],
        );
        setState(() {
          _heldCorrectionItemId = null;
          _lastReactedTouchAreaId = itemId;
          _sparkleTicks = widget.services.reduceMotion ? 0 : 12;
          _renderCurrentFrame(notifyPaint: true);
        });
      } else {
        _playClipWithFallback(
          event.correctionClipId,
          fallbackClipId: targetItem?.forms['clipId'],
        );
        setState(() {
          _heldCorrectionItemId = event.targetWordId;
          _renderCurrentFrame(notifyPaint: true);
        });
      }
      return;
    }

    setState(() {
      _renderCurrentFrame(notifyPaint: true);
    });
  }

  void _handleStartA1DueReview() {
    final snapshot = _snapshot;
    final pack = widget.services.townPack;
    if (snapshot == null || pack == null || !isA1KidMode) return;
    final speaker = _activeCompanionNpc(pack);
    final review = _nextAnyA1ReviewTarget(pack, snapshot);
    if (review == null) return;

    final prompt = TownA1Layer.buildA1InteractionPrompt(
      pack: pack,
      targetItem: review.item,
      skill: review.skill,
      quietMode: _quietMode,
      speaker: speaker,
      room: _bundle?.layout,
      snapshot: snapshot,
      progress: widget.services.progress,
      unlockedStages: _unlockedStages,
      unrecordedClipIds: _unrecordedClipIds,
    );
    _playClipWithFallback(
      prompt.clipId,
      fallbackClipId: _promptFallbackClipId(prompt, review.item),
    );
    setState(() {
      _clearLocalA1PromptState();
      _localA1Prompt = prompt;
      _a1LocalProgressKey = review.progressKey;
      _activeGuidanceBeat = null;
      _comeCueIntroduced = false;
      _companionWarmActive = false;
      _companionPokeText = null;
      _lockedInteractionHint = null;
      _heldCorrectionItemId = null;
      _counterPlacedItemId = null;
      _speechFeedbackText = null;
      _micState = NocheMicState.ready;
      _renderCurrentFrame(notifyPaint: true);
    });
  }

  void _handleRepeat() {
    final engine = widget.services.townEngine;
    final pack = widget.services.townPack;
    if (engine == null) return;
    if (_snapshot?.activePrompt == null && _localA1Prompt != null) {
      final prompt = _localA1Prompt!;
      final targetItem = (prompt.dueWordId != null && pack != null)
          ? pack.items[prompt.dueWordId!]
          : null;
      _playClipWithFallback(
        prompt.clipId,
        fallbackClipId: _promptFallbackClipId(prompt, targetItem),
      );
      return;
    }
    if (effectiveActivePrompt == null &&
        _lastSpokenClipId != null &&
        _lastSpokenClipId!.isNotEmpty) {
      final activeItemId = _activeGuidanceBeat?.targetItemId;
      final targetItem = (activeItemId != null && pack != null)
          ? pack.items[activeItemId]
          : null;
      _playClipWithFallback(
        _lastSpokenClipId,
        fallbackClipId: targetItem?.forms['clipId'],
      );
      return;
    }
    final event = engine.dispatch(const RepeatPrompt());
    String? clipId;
    if (event is TownDialogueEvent) {
      clipId = event.clipId;
    }
    final prompt = _snapshot?.activePrompt;
    clipId ??= prompt?.clipId;
    final targetItem = (prompt?.dueWordId != null && pack != null)
        ? pack.items[prompt!.dueWordId!]
        : null;
    _playClipWithFallback(
      clipId,
      fallbackClipId: _promptFallbackClipId(prompt, targetItem),
    );
  }

  void _handleWalkAway() {
    _clipChainGeneration++;
    _captionFadeTimer?.cancel();
    _cancelSpeechTurn();
    final engine = widget.services.townEngine;
    engine?.dispatch(const WalkAway());
    setState(() {
      _activeArrivalPlan = null;
      _activeGuidanceBeat = null;
      _beckoningActive = false;
      _comeCueIntroduced = false;
      _guidedFaceItemId = null;
      _clearLocalA1PromptState();
      _companionWarmActive = false;
      _companionPokeText = null;
      _lockedInteractionHint = null;
      _dialogueText = null;
      _speechFeedbackText = null;
      _lastDialogueSpeakerId = null;
      _lastSpokenClipId = null;
      _selectedWordMeaning = null;
      _lastTappedClosetProp = false;
      _lastTappedBedTouchAreaId = null;
      _heldCorrectionItemId = null;
      _counterPlacedItemId = null;
      _previewedQuietOptionId = null;
      _micState = NocheMicState.ready;
      _renderCurrentFrame(notifyPaint: true);
    });
    _resetIdleNudgeTimer();
  }

  void _toggleQuietMode() {
    final next = !_quietMode;
    if (next) {
      _cancelSpeechTurn();
    }
    widget.services.townEngine?.dispatch(SetQuietMode(next));
    setState(() {
      _quietMode = next;
      if (next) {
        _micState = NocheMicState.ready;
        if (_snapshot?.activePrompt == null &&
            _localA1Prompt != null &&
            (_localA1Prompt!.kind == TownPromptKind.speaking ||
                _localA1Prompt!.kind == TownPromptKind.wrongItemConfirm)) {
          _clearLocalA1PromptState();
          _counterPlacedItemId = null;
          _speechFeedbackText = null;
          _renderCurrentFrame(notifyPaint: true);
        }
      }
    });
  }

  void _cancelSpeechTurn() {
    _speechGeneration++;
    final turn = _activeSpeechTurn;
    _activeSpeechTurn = null;
    turn?.cancel();
  }

  Future<void> _handleMicPressed() async {
    if (_quietMode) return;
    if (_micState != NocheMicState.ready && _micState != NocheMicState.notYet) {
      return;
    }
    final engine = widget.services.townEngine;
    final pack = widget.services.townPack;
    if (engine == null || pack == null) return;

    final available = await widget.services.speech.available();
    if (!mounted || _quietMode) return;
    if (!available) {
      _showCaption(scheduleFadeNow: true);
      setState(() {
        _micState = NocheMicState.notYet;
        _speechFeedbackText = TownWording.micUnavailable;
      });
      return;
    }

    final gen = ++_speechGeneration;
    setState(() {
      _micState = NocheMicState.listening;
      _speechFeedbackText = null;
    });

    final turn = widget.services.speech.listen(
      locale: pack.language.recognitionLocale,
      limit: widget.speechTimeout,
      maxAlternatives: 1,
    );
    _activeSpeechTurn = turn;

    unawaited(
      turn.speechEnd.then((_) {
        if (!mounted || gen != _speechGeneration || _quietMode) return;
        if (_micState == NocheMicState.listening) {
          setState(() => _micState = NocheMicState.thinking);
        }
      }),
    );

    final result = await turn.result;
    if (!mounted || gen != _speechGeneration || _quietMode) return;
    _activeSpeechTurn = null;

    if (result.error == 'aborted') {
      setState(() => _micState = NocheMicState.ready);
      return;
    }

    if (_snapshot?.activePrompt == null && _localA1Prompt != null) {
      final targetId = _localA1Prompt!.dueWordId ?? '';
      final gradeKey = _a1LocalProgressKey ?? targetId;
      final speaker = _activeCompanionNpc(pack);
      final wasFromTeacher = _localPromptFromTeacher;
      final stageOrder = TownA1Teacher.activeA1StageOrder(
        pack: pack,
        progress: widget.services.progress,
      );
      final outcome = _evaluateLocalA1Speech(
        pack: pack,
        result: result,
        targetId: targetId,
      );
      switch (outcome.kind) {
        case TownSpeechOutcomeKind.unrecognized:
          final unrecognizedRule = speaker != null
              ? TownA1Teacher.selectFeedbackRule(
                  pack: pack,
                  speaker: speaker,
                  event: 'unrecognized',
                  itemId: targetId.isNotEmpty ? targetId : null,
                  unrecordedClipIds: _unrecordedClipIds,
                  lineDeck: _lineDeck,
                  activeStageOrder: stageOrder,
                )
              : null;
          if (unrecognizedRule?.clipId != null &&
              TownA1Teacher.isClipRecorded(
                pack,
                unrecognizedRule!.clipId,
                unrecordedClipIds: _unrecordedClipIds,
              )) {
            _playClipWithFallback(unrecognizedRule.clipId);
          } else {
            _showCaption(scheduleFadeNow: true);
          }
          setState(() {
            _micState = NocheMicState.notYet;
            _speechFeedbackText =
                unrecognizedRule?.template ??
                pack.signs['prompt_unrecognized'] ??
                pack.language.micWords['notYet'];
            _renderCurrentFrame(notifyPaint: true);
          });
        case TownSpeechOutcomeKind.wrongValidItem:
          final wrongId = outcome.matchedItemId!;
          final wrongItem = pack.items[wrongId];
          final wrongLabel = wrongItem?.lemma ?? wrongId;
          _localA1SpeakingPrompt ??= _localA1Prompt;
          final retryLabel =
              pack.signs['option_retry'] ??
              pack.language.micWords['notYet'] ??
              'retry';
          _showCaption(scheduleFadeNow: true);
          setState(() {
            _micState = NocheMicState.ready;
            _counterPlacedItemId = wrongId;
            _speechFeedbackText = pack.signs['prompt_wrong_item'] ?? wrongLabel;
            _localA1Prompt = TownActivePrompt(
              kind: TownPromptKind.wrongItemConfirm,
              speakerId: _localA1SpeakingPrompt!.speakerId,
              text: _speechFeedbackText ?? wrongLabel,
              dueWordId: targetId,
              options: [
                TownPromptOption(
                  id: 'confirm_wrong',
                  label: wrongLabel,
                  itemId: wrongId,
                ),
                TownPromptOption(id: 'retry', label: retryLabel),
              ],
              allowQuietBubbles: false,
            );
            _renderCurrentFrame(notifyPaint: true);
          });
        case TownSpeechOutcomeKind.missed:
          if (!_a1LocalFirstPickGraded) {
            _a1LocalFirstPickGraded = true;
            _a1LocalFirstPickMissed = true;
            if (gradeKey.isNotEmpty) {
              widget.services.progress.answer(gradeKey, Skill.mouth, ok: false);
            }
          }
          final missedRule = speaker != null
              ? TownA1Teacher.selectFeedbackRule(
                  pack: pack,
                  speaker: speaker,
                  event: 'speech_missed',
                  itemId: targetId.isNotEmpty ? targetId : null,
                  unrecordedClipIds: _unrecordedClipIds,
                  lineDeck: _lineDeck,
                  activeStageOrder: stageOrder,
                )
              : null;
          if (missedRule?.clipId != null &&
              TownA1Teacher.isClipRecorded(
                pack,
                missedRule!.clipId,
                unrecordedClipIds: _unrecordedClipIds,
              )) {
            _playClipWithFallback(missedRule.clipId);
          } else {
            _showCaption(scheduleFadeNow: true);
          }
          setState(() {
            if (_localA1SpeakingPrompt != null) {
              _localA1Prompt = _localA1SpeakingPrompt;
              _localA1SpeakingPrompt = null;
            }
            _counterPlacedItemId = null;
            _micState = NocheMicState.notYet;
            _speechFeedbackText =
                missedRule?.template ??
                pack.signs['prompt_unrecognized'] ??
                pack.language.micWords['notYet'];
            _refreshA1UnlockCache();
            _renderCurrentFrame(notifyPaint: true);
          });
        case TownSpeechOutcomeKind.accepted:
          if (!_a1LocalFirstPickGraded) {
            _a1LocalFirstPickGraded = true;
            if (gradeKey.isNotEmpty) {
              widget.services.progress.answer(gradeKey, Skill.mouth, ok: true);
              _sessionRecheckIds.remove(gradeKey);
            }
            if (targetId.isNotEmpty) {
              _sessionRecheckIds.remove(targetId);
            }
          }
          final acceptedRule = speaker != null
              ? TownA1Teacher.selectFeedbackRule(
                  pack: pack,
                  speaker: speaker,
                  event: 'speech_accepted',
                  itemId: targetId.isNotEmpty ? targetId : null,
                  unrecordedClipIds: _unrecordedClipIds,
                  lineDeck: _lineDeck,
                  activeStageOrder: stageOrder,
                )
              : null;
          if (acceptedRule?.clipId != null &&
              TownA1Teacher.isClipRecorded(
                pack,
                acceptedRule!.clipId,
                unrecordedClipIds: _unrecordedClipIds,
              )) {
            _playClipWithFallback(acceptedRule.clipId);
          } else {
            _showCaption(scheduleFadeNow: true);
          }
          final nextBeat = (wasFromTeacher && speaker != null)
              ? _buildPostTeacherBeat(
                  pack: pack,
                  companion: speaker,
                  celebrationText: acceptedRule?.template,
                  celebrationClipId: acceptedRule?.clipId,
                )
              : null;
          setState(() {
            _micState = NocheMicState.right;
            _counterPlacedItemId = null;
            _speechFeedbackText = null;
            _clearLocalA1PromptState();
            if (nextBeat != null && speaker != null) {
              _activeGuidanceBeat = nextBeat;
              _companionWarmActive = true;
              _companionPokeText = nextBeat.text;
              _lastDialogueSpeakerId = speaker.id;
            }
            _sparkleTicks = widget.services.reduceMotion ? 0 : 12;
            _refreshA1UnlockCache();
            _renderCurrentFrame(notifyPaint: true);
          });
          _resetIdleNudgeTimer();
      }
      return;
    }

    final event = engine.dispatch(SubmitSpeech(result));
    if (!mounted) return;

    if (event is TownSpeechOutcomeEvent) {
      _playClipWithFallback(event.clipId);
      setState(() {
        switch (event.kind) {
          case TownSpeechOutcomeKind.accepted:
            _micState = NocheMicState.right;
            _counterPlacedItemId = null;
            _speechFeedbackText = event.responseText;
            _sparkleTicks = widget.services.reduceMotion ? 0 : 12;
          case TownSpeechOutcomeKind.wrongValidItem:
            _micState = NocheMicState.ready;
            _counterPlacedItemId = event.matchedItemId;
            _speechFeedbackText = event.responseText;
          case TownSpeechOutcomeKind.unrecognized:
          case TownSpeechOutcomeKind.missed:
            _micState = NocheMicState.notYet;
            _speechFeedbackText =
                event.responseText ??
                pack.signs['prompt_unrecognized'] ??
                pack.language.micWords['notYet'];
        }
        _renderCurrentFrame(notifyPaint: true);
      });
      return;
    }

    setState(() {
      _micState = NocheMicState.ready;
      _renderCurrentFrame(notifyPaint: true);
    });
  }

  ({TownSpeechOutcomeKind kind, String? matchedItemId}) _evaluateLocalA1Speech({
    required TownPack pack,
    required SpeechResult result,
    required String targetId,
  }) {
    if (result.error != null && result.error!.trim().isNotEmpty) {
      return (kind: TownSpeechOutcomeKind.unrecognized, matchedItemId: null);
    }
    final confidence = result.confidence;
    if (confidence != null && (!confidence.isFinite || confidence < 0.5)) {
      return (kind: TownSpeechOutcomeKind.unrecognized, matchedItemId: null);
    }
    final topGuess = result.topGuess;
    if (topGuess == null) {
      return (kind: TownSpeechOutcomeKind.unrecognized, matchedItemId: null);
    }
    final spokenNorm = pack.language.normalize(topGuess).trim();
    if (spokenNorm.isEmpty) {
      return (kind: TownSpeechOutcomeKind.unrecognized, matchedItemId: null);
    }

    final targetItem = pack.items[targetId];
    if (targetItem != null &&
        _matchesSpokenItem(pack.language, spokenNorm, targetItem)) {
      return (kind: TownSpeechOutcomeKind.accepted, matchedItemId: targetId);
    }

    final roomItems = <String>{
      if (_bundle != null)
        for (final ta in _bundle!.layout.touchAreas)
          if (!_lockedTouchAreaIds.contains(ta.id) &&
              ta.itemId != null &&
              ta.itemId != targetId)
            ta.itemId!,
      if (_snapshot != null)
        for (final id in _snapshot!.homeItemStates.keys)
          if (id != targetId) id,
    };
    final sortedRoomItems = roomItems.toList()..sort();
    for (final id in sortedRoomItems) {
      final item = pack.items[id];
      if (item != null && _matchesSpokenItem(pack.language, spokenNorm, item)) {
        return (kind: TownSpeechOutcomeKind.wrongValidItem, matchedItemId: id);
      }
    }

    return (kind: TownSpeechOutcomeKind.missed, matchedItemId: null);
  }

  bool _matchesSpokenItem(Language language, String spokenNorm, TownItem item) {
    if (language.normalize(item.lemma).trim() == spokenNorm) return true;
    for (final entry in item.forms.entries) {
      if (entry.key == 'gender' || entry.key == 'article') continue;
      if (language.normalize(entry.value).trim() == spokenNorm) return true;
    }
    for (final syn in item.synonyms) {
      if (language.normalize(syn).trim() == spokenNorm) return true;
    }
    return false;
  }

  // Engine contract (coqui_world TownWorldEngine._handleSubmitQuietBubble):
  // SubmitQuietBubble is intentionally a two-tap arm-then-confirm command.
  // Tap 1 (onPreview) dispatches SubmitQuietBubble(choice.id) to arm
  // `_armedQuietBubbleOptionId` WITHOUT clearing `_activePrompt` (returning
  // TownQuietReplyEvent for audio preview; tapping a different bubble
  // re-arms without submitting). Tap 2 (onConfirm) dispatches
  // SubmitQuietBubble(choice.id) with the same optionId to confirm and call
  // `_clearPromptState(emitSnapshot: true)` (zero mastery credit; never calls
  // ProgressStore.answer). Verified by town_room_test.dart two-tap test.
  void _handlePreviewQuietOption(TownQuietReplyChoice choice) {
    if (_snapshot?.learnerLevel == CefrLevel.a1) return;
    setState(() => _previewedQuietOptionId = choice.id);
    final event = widget.services.townEngine?.dispatch(
      SubmitQuietBubble(choice.id),
    );
    final clipId = (choice.clipId != null && choice.clipId!.isNotEmpty)
        ? choice.clipId
        : (event is TownQuietReplyEvent ? event.clipId : null);
    if (clipId != null && clipId.isNotEmpty) {
      unawaited(widget.services.clips.play(clipId));
    }
  }

  void _handleConfirmQuietOption(TownQuietReplyChoice choice) {
    if (_snapshot?.learnerLevel == CefrLevel.a1) return;
    setState(() => _previewedQuietOptionId = null);
    widget.services.townEngine?.dispatch(SubmitQuietBubble(choice.id));
  }

  void _handleBuyItem(String itemId) {
    final engine = widget.services.townEngine;
    if (engine == null) return;
    final event = engine.dispatch(BuyItem(itemId));
    if (event is TownInventoryChangedEvent) {
      _shopFeedbackText = null;
      widget.services.clips.tone(659.25, dur: 0.08, wave: 'sine', vol: 0.04);
    } else if (event is TownNoOpEvent) {
      _shopFeedbackText = TownWording.buyFailedMessage(event.reason);
    } else {
      _shopFeedbackText = null;
    }
    setState(() {
      _renderCurrentFrame(notifyPaint: true);
    });
  }

  void _handlePlaceHomeItem(String itemId) {
    final engine = widget.services.townEngine;
    final bundle = _bundle;
    if (engine == null) return;
    final spotId = bundle?.layout.spots.containsKey(itemId) == true
        ? itemId
        : null;
    engine.dispatch(PlaceHomeItem(itemId, spotId: spotId));
    widget.services.clips.tone(523.25, dur: 0.08, wave: 'sine', vol: 0.04);
    setState(() {
      _renderCurrentFrame(notifyPaint: true);
    });
  }

  void _handleUseHomeItem(String itemId) {
    _handleTouchAreaOrItemTap(touchAreaId: 'home_item_$itemId', itemId: itemId);
  }

  void _applyPlanArrivalEncounter(TownPlan plan, {required bool canSetState}) {
    final snapshot = _snapshot;
    final pack = widget.services.townPack;
    final layout = _bundle?.layout ?? _resolveRoomLayout(snapshot, pack);
    if (snapshot == null || pack == null || layout == null) return;
    _activeArrivalPlan = plan;
    final npcs = TownA1Layer.npcsForRoom(
      pack: pack,
      snapshot: snapshot,
      layout: layout,
      isA1KidMode: isA1KidMode,
      lifeStage: _resolvedLifeStage(),
      worldFlags: _cachedSave?.worldFlags ?? const {},
    );
    if (npcs.isNotEmpty && snapshot.activePrompt == null) {
      _dispatchTapNpc(npcs.first.id, canSetState: canSetState);
    } else if (canSetState) {
      setState(() {});
    }
  }

  void _handleSleepAtHome() {
    final engine = widget.services.townEngine;
    if (engine == null) return;
    _clipChainGeneration++;
    _idleNudgeTimer?.cancel();
    _captionFadeTimer?.cancel();
    _cancelSpeechTurn();
    engine.dispatch(const SleepAtHome());
    _sleepTransitionTimer?.cancel();
    setState(() {
      _snapshot = engine.state;
      _sleepTransitionActive = true;
      _activeGuidanceBeat = null;
      _lastAutoGreetedRoomKey = null;
      _beckoningActive = false;
      _comeCueIntroduced = false;
      _metPropsSinceLastAsk = 0;
      _guidedFaceItemId = null;
      _clearLocalA1PromptState();
      _freeTapLabel = null;
      _dialogueText = null;
      _speechFeedbackText = null;
      _shopFeedbackText = null;
      _lastDialogueSpeakerId = null;
      _lastSpokenClipId = null;
      _selectedWordMeaning = null;
      _selectedWordMeaningNotifier.value = null;
      _lastTappedClosetProp = false;
      _lastTappedBedTouchAreaId = null;
      _heldCorrectionItemId = null;
      _counterPlacedItemId = null;
      _previewedQuietOptionId = null;
      _activeArrivalPlan = null;
      _sparkleTicks = 0;
      _syncRoomAndRender(notifyPaint: true);
    });
    final dur = widget.services.reduceMotion
        ? TownMotion.sleepTransitionReduced
        : TownMotion.sleepTransition;
    _sleepTransitionTimer = Timer(dur, () {
      if (!mounted) return;
      setState(() {
        _sleepTransitionActive = false;
      });
      _resetIdleNudgeTimer();
    });
  }

  void _handleTapSubtitleWord(
    String rawWord, {
    String? fullSubtitle,
    int? wordIndex,
  }) {
    final pack = widget.services.townPack;
    if (pack == null) return;
    final item = TownWordLookup.forPack(pack)
        .lookup(rawWord, fullSubtitle: fullSubtitle, wordIndex: wordIndex);
    if (item == null) {
      setState(() {
        _selectedWordMeaning = null;
        _selectedWordMeaningNotifier.value = null;
      });
      return;
    }
    final clipId = item.forms['clipId']?.trim();
    if (clipId != null && clipId.isNotEmpty) {
      unawaited(_playClipWithFallback(clipId));
    }
    final meaning = TownA1Layer.meaningForItem(item);
    if (meaning == null || meaning.isEmpty) {
      setState(() {
        _selectedWordMeaning = null;
        _selectedWordMeaningNotifier.value = null;
      });
      return;
    }
    final gloss = '${item.lemma} — $meaning';
    final nextGloss = (_selectedWordMeaning == gloss) ? null : gloss;
    setState(() {
      _selectedWordMeaning = nextGloss;
      _selectedWordMeaningNotifier.value = nextGloss;
    });
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = _snapshot;
    final pack = widget.services.townPack;
    final bundle = _bundle;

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

    final isHome = _isHomeBuilding(snapshot, pack);
    final dir = pack.language.direction.textDirection;
    final locale = Locale(pack.language.code);
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0;
    final pad = MediaQuery.paddingOf(context);

    return ColoredBox(
      color: NocheColors.ground,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final maxW = constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : 390.0;
          final maxH = constraints.maxHeight.isFinite
              ? constraints.maxHeight
              : 844.0;
          final availW = maxW;
          final availH = maxH;

          _ensureFrameForStage(
            availW: availW,
            availH: availH,
            dpr: dpr,
            layout: bundle.layout,
            bundle: bundle,
            snapshot: snapshot,
            pack: pack,
            isHome: isHome,
          );

          final isPortrait = maxH >= maxW;
          final stageScale = bundle.is3dRoom
              ? _frame.scale / dpr
              : (isPortrait
                    ? math.max(maxW / _frame.w, maxH / _frame.h)
                    : math.min(maxW / _frame.w, maxH / _frame.h));
          final displayW = _frame.w * stageScale;
          final displayH = _frame.h * stageScale;
          final topHudClearPicY = pad.top > 0
              ? (pad.top + 8 + 44 + 4 + (displayH - availH) * 0.5) / stageScale
              : 0.0;

          final prompt = effectiveActivePrompt;
          final isSpeakingTurn = TownSubtitleBar.isSpeakingTurnPrompt(prompt);
          final kidMode = isA1KidMode;
          final nowMs = widget.services.clock.nowMs();
          final actionableNeedBadges = TownA1Layer.actionableNeedBadges(
            pack: pack,
            snapshot: snapshot,
            progress: widget.services.progress,
            nowMs: nowMs,
            localRecheckIds: _sessionRecheckIds,
            unlockedStages: _unlockedStages,
            suppressBillsNeed: kidMode,
          );
          final hasRecheckDue =
              kidMode &&
              TownA1Layer.nextSessionRecheckItem(
                    pack: pack,
                    progress: widget.services.progress,
                    localRecheckIds: _sessionRecheckIds,
                    snapshot: snapshot,
                    currentRoomId: snapshot.currentRoomId,
                  ) !=
                  null;
          final hasDueReview =
              kidMode &&
              TownA1Layer.nextDueReview(
                    pack: pack,
                    progress: widget.services.progress,
                    nowMs: nowMs,
                    learnerLevel: snapshot.learnerLevel,
                    snapshot: snapshot,
                    currentRoomId: snapshot.currentRoomId,
                  ) !=
                  null;
          final isA1GraduationReady =
              kidMode &&
              widget.services.progress.a1Done &&
              TownA1Layer.isA1GraduationReady(
                pack: pack,
                progress: widget.services.progress,
              );
          final showDueCue =
              kidMode &&
              activeCompanionId == null &&
              prompt == null &&
              (hasDueReview || hasRecheckDue);
          final showGrowUpCue =
              kidMode &&
              prompt == null &&
              isA1GraduationReady &&
              widget.onRequestGrowUp != null;

          final roomPlay = _roomPlayController;
          final presentNpcs = TownA1Layer.npcsForRoom(
            pack: pack,
            snapshot: snapshot,
            layout: bundle.layout,
            isA1KidMode: kidMode,
            lifeStage: _resolvedLifeStage(),
            worldFlags: _cachedSave?.worldFlags ?? const {},
          );
          final presentIds = {for (final n in presentNpcs) n.id};
          final extraGuests =
              roomPlay?.snapshot.guests.values
                  .where((g) => g.visible && !presentIds.contains(g.npcId))
                  .length ??
              0;
          final speakingNpcCount =
              presentNpcs
                  .where(
                    (n) =>
                        n.role != 'mascot' &&
                        !n.appearance.bodyId.startsWith('ani_'),
                  )
                  .length +
              extraGuests;

          final speakerId =
              prompt?.speakerId ??
              (isCompanionWarmReactionActive
                  ? activeCompanionId
                  : _lastDialogueSpeakerId);
          final rawSpeakerName = speakerId != null
              ? pack.npcs[speakerId]?.name
              : null;
          final speakerName = roomPlay != null && rawSpeakerName != null
              ? rawSpeakerName.split(' (').first.trim()
              : rawSpeakerName;

          final heldThingId = roomPlay?.snapshot.heldThingId;
          final heldThing = heldThingId != null
              ? roomPlay?.snapshot.things[heldThingId]
              : null;
          final heldSpec = heldThingId != null
              ? roomPlay?.script.things.cast<TownRoomThingSpec?>().firstWhere(
                  (t) => t?.id == heldThingId,
                  orElse: () => null,
                )
              : null;
          final showHeldDrinkButton =
              roomPlay != null &&
              heldThing != null &&
              heldSpec != null &&
              heldThing.liquidId != null &&
              heldSpec.drinkable &&
              (heldSpec.ownerNpcId == null ||
                  roomPlay.snapshot.doneQuestIds.contains(
                    TownPorchScript.questEveryoneThirstyId,
                  ));

          bool hasInWorldTouchArea(String? id) {
            if (id == null || id.isEmpty) return false;
            return bundle.layout.touchAreas.any(
              (ta) => ta.itemId == id || ta.id == id,
            );
          }

          final allListeningOptionsInWorld =
              prompt != null &&
              prompt.kind == TownPromptKind.listening &&
              prompt.options.isNotEmpty &&
              (prompt.dueWordId == null ||
                  hasInWorldTouchArea(prompt.dueWordId)) &&
              prompt.options.every(
                (opt) => hasInWorldTouchArea(opt.itemId ?? opt.id),
              );
          final fallbackListeningOptions = <TownPromptOption>[
            if (prompt != null &&
                prompt.kind == TownPromptKind.listening &&
                !allListeningOptionsInWorld)
              ...prompt.options,
          ];

          var subtitleBottom = pad.bottom + 12;
          if (prompt != null && prompt.kind == TownPromptKind.listening) {
            final targetIds = <String>{
              if (prompt.dueWordId != null && prompt.dueWordId!.isNotEmpty)
                prompt.dueWordId!,
              for (final o in prompt.options)
                if ((o.itemId ?? o.id).isNotEmpty) (o.itemId ?? o.id),
            };
            final camY = _cam[1];
            final camH = _cam[3] > 0 ? _cam[3] : _frame.h.toDouble();
            final clipTop = (displayH - availH) / 2;
            for (final ta in bundle.layout.touchAreas) {
              final matchesTarget =
                  (ta.itemId != null && targetIds.contains(ta.itemId)) ||
                  targetIds.contains(ta.id);
              if (!matchesTarget || camH <= 0) continue;
              final taRect = bundle.is3dRoom
                  ? (bundle.projectedRectForItemOrTouchArea(
                          ta.id,
                          corner: _activeCorner,
                          block: snapshot.timeBlock,
                        ) ??
                        (x: ta.x, y: ta.y, w: ta.w, h: ta.h))
                  : (x: ta.x, y: ta.y, w: ta.w, h: ta.h);
              final screenTop = (taRect.y - camY) / camH * displayH - clipTop;
              final clearBottom = (maxH - screenTop) + 8;
              if (screenTop > maxH * 0.6 &&
                  clearBottom > subtitleBottom &&
                  clearBottom < maxH * 0.5) {
                subtitleBottom = clearBottom;
              }
            }
          }

          final maxPanX = math.max(0.0, (displayW - availW) * 0.5);
          final isListeningPrompt = prompt?.kind == TownPromptKind.listening;
          final hasBottomOverlay =
              _itemsDrawerOpen ||
              showHeldDrinkButton ||
              TownSubtitleBar.willRenderContent(
                learnerLevel: snapshot.learnerLevel,
                quietMode: _quietMode,
                prompt: prompt,
                freeTapLabel: _freeTapLabel,
                dialogueText: _dialogueText,
                speechFeedbackText: _speechFeedbackText,
                companionWarmReaction: isCompanionWarmReactionActive,
                companionWarmText: _companionPokeText,
                lockedInteractionHint: _lockedInteractionHint,
                showClosetAction:
                    isHome &&
                    _lastTappedClosetProp &&
                    widget.onOpenCloset != null,
                fallbackListeningOptions: fallbackListeningOptions,
                onOpenCloset: widget.onOpenCloset,
                captionVisible: _captionVisible,
                captionMounted: _captionMounted,
                hasQuietToggleHandler: true,
              );
          final bottomOverlayClearY = hasBottomOverlay
              ? (_itemsDrawerOpen
                    ? maxH * 0.44 + pad.bottom
                    : subtitleBottom + 96.0)
              : pad.bottom + 34.0;

          final stageWidget = _buildStage(
            snapshot: snapshot,
            pack: pack,
            bundle: bundle,
            availW: availW,
            availH: availH,
            pad: pad,
            bottomOverlayClearY: bottomOverlayClearY,
            displayW: displayW,
            displayH: displayH,
            topHudClearPicY: topHudClearPicY,
            locale: locale,
            isHome: isHome,
            isListeningPrompt: isListeningPrompt,
          );

          return Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onHorizontalDragUpdate: maxPanX > 0.5 && !bundle.is3dRoom
                      ? (details) {
                          final currentPanX = _computeRoomPanX(
                            bundle: bundle,
                            maxPanX: maxPanX,
                            isListeningPrompt: isListeningPrompt,
                          );
                          setState(() {
                            _manualPanX = (currentPanX + details.delta.dx)
                                .clamp(-maxPanX, maxPanX);
                            _hasManualPan = true;
                          });
                        }
                      : null,
                  child: Directionality(
                    textDirection: TextDirection.ltr,
                    child: AnimatedBuilder(
                      animation: _repaint,
                      child: stageWidget,
                      builder: (context, child) {
                        final panX = _computeRoomPanX(
                          bundle: bundle,
                          maxPanX: maxPanX,
                          isListeningPrompt: isListeningPrompt,
                        );
                        return Stack(
                          clipBehavior: Clip.hardEdge,
                          children: [
                            PositionedDirectional(
                              start: (availW - displayW) * 0.5 + panX,
                              top: (availH - displayH) * 0.5,
                              width: displayW,
                              height: displayH,
                              child: child!,
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
              PositionedDirectional(
                start: 12,
                end: 12,
                top: pad.top + 8,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TownRoomHudOverlay(
                      snapshot: snapshot,
                      isHome: isHome,
                      itemsDrawerOpen: _itemsDrawerOpen,
                      actionableNeeds: [
                        for (final b in actionableNeedBadges)
                          (area: b.area, severity: b.severity),
                      ],
                      selectedNeed: _activeGuidanceBeat?.activeNeed,
                      onTapNeedBadge: _handleTapNeedBadge,
                      showActiveQuietToggle: _quietMode && !isSpeakingTurn,
                      onToggleQuietMode: _toggleQuietMode,
                      onToggleItemsDrawer: () {
                        setState(() {
                          _itemsDrawerOpen = !_itemsDrawerOpen;
                          _shopFeedbackText = null;
                        });
                        if (_itemsDrawerOpen) {
                          _idleNudgeTimer?.cancel();
                        } else {
                          _resetIdleNudgeTimer();
                        }
                      },
                      onOpenMap: widget.onOpenMap,
                      showQuestButton: roomPlay != null,
                      questHasActive:
                          roomPlay != null &&
                          roomPlay.snapshot.revealedQuestIds.any(
                            (id) =>
                                !roomPlay.snapshot.doneQuestIds.contains(id),
                          ),
                      onOpenQuests: roomPlay != null
                          ? _handleOpenQuestSheet
                          : null,
                    ),
                    if (_activeArrivalPlan != null ||
                        showDueCue ||
                        showGrowUpCue) ...[
                      const SizedBox(height: 6),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: _activeArrivalPlan != null
                            ? MainAxisAlignment.spaceBetween
                            : MainAxisAlignment.end,
                        children: [
                          if (_activeArrivalPlan != null)
                            Flexible(
                              child: Align(
                                alignment: AlignmentDirectional.centerStart,
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: AlignmentDirectional.centerStart,
                                  child: Container(
                                    key: TownRoomKeys.planEncounterBannerKey,
                                    padding:
                                        const EdgeInsetsDirectional.symmetric(
                                          horizontal: 10,
                                          vertical: 6,
                                        ),
                                    decoration: BoxDecoration(
                                      color: NocheColors.panel.withValues(
                                        alpha: 0.90,
                                      ),
                                      borderRadius: BorderRadius.circular(
                                        NocheSize.chipRadius,
                                      ),
                                      border: Border.all(
                                        color: NocheColors.next,
                                        width: 1,
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        NocheIcon(
                                          NocheIcons.clock,
                                          size: 14,
                                          color: NocheColors.next,
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          TownWording.planEncounterLabel,
                                          maxLines: 1,
                                          softWrap: false,
                                          style: NocheType.labelStrong.copyWith(
                                            color: NocheColors.next,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          if (_activeArrivalPlan != null &&
                              (showDueCue || showGrowUpCue))
                            const SizedBox(width: 8),
                          if (showDueCue || showGrowUpCue)
                            Flexible(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  if (showDueCue)
                                    FittedBox(
                                      fit: BoxFit.scaleDown,
                                      alignment: AlignmentDirectional.centerEnd,
                                      child: NochePill.outline(
                                        key: TownRoomKeys.a1DueReviewButtonKey,
                                        label: TownWording.a1DueReviewButton,
                                        semanticLabel:
                                            TownWording.a1DueReviewSemantic(),
                                        onPressed: _handleStartA1DueReview,
                                      ),
                                    ),
                                  if (showDueCue && showGrowUpCue)
                                    const SizedBox(height: 8),
                                  if (showGrowUpCue)
                                    FittedBox(
                                      fit: BoxFit.scaleDown,
                                      alignment: AlignmentDirectional.centerEnd,
                                      child: NochePill.selected(
                                        key: TownRoomKeys.a1GrowUpButtonKey,
                                        label: TownWording.a1GrowUpButton,
                                        semanticLabel:
                                            TownWording.a1GrowUpSemantic(),
                                        onPressed: widget.onRequestGrowUp,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ],
                    if (_roomTitleMounted &&
                        _roomTitleText != null &&
                        _roomTitleText!.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Center(
                        child: AnimatedOpacity(
                          opacity: _roomTitleVisible ? 1.0 : 0.0,
                          duration: widget.services.reduceMotion
                              ? Duration.zero
                              : TownMotion.roomTitleFade,
                          onEnd: () {
                            if (!mounted || _roomTitleVisible) return;
                            setState(() => _roomTitleMounted = false);
                          },
                          child: TownRoomTitlePlate(
                            title: _roomTitleText!,
                            script: pack.language.script,
                            dir: dir,
                            locale: locale,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (bundle.is3dRoom)
                PositionedDirectional(
                  end: 12,
                  top:
                      pad.top +
                      (showDueCue && showGrowUpCue
                          ? 156
                          : (_activeArrivalPlan != null ||
                                    showDueCue ||
                                    showGrowUpCue
                                ? 112
                                : 60)),
                  child: Town3dCameraControls(
                    cameraZoom: _cameraZoom,
                    onOrbitCorner: cycleRoomCorner,
                    onToggleZoom: toggleCameraZoom,
                  ),
                ),
              if (_itemsDrawerOpen)
                PositionedDirectional(
                  start: 12,
                  end: 12,
                  bottom: pad.bottom + 12,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: maxH * 0.42),
                    child: SingleChildScrollView(
                      child: TownRoomItemsDrawer(
                        snapshot: snapshot,
                        pack: pack,
                        isHome: isHome,
                        dir: dir,
                        locale: locale,
                        activeHomeItemToggles: _activeHomeItemToggles,
                        shopFeedbackText: _shopFeedbackText,
                        onBuyItem: _handleBuyItem,
                        onPlaceHomeItem: _handlePlaceHomeItem,
                        onUseHomeItem: _handleUseHomeItem,
                        onClose: () {
                          setState(() {
                            _itemsDrawerOpen = false;
                            _shopFeedbackText = null;
                          });
                          _resetIdleNudgeTimer();
                        },
                      ),
                    ),
                  ),
                )
              else
                PositionedDirectional(
                  start: 12,
                  end: 12,
                  bottom: subtitleBottom,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (showHeldDrinkButton) ...[
                        Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: NochePill.outline(
                            key: TownRoomKeys.heldDrinkActionKey,
                            label: TownWording.drinkActionButton,
                            semanticLabel: TownWording.drinkActionSemantic,
                            onPressed: _handleRoomPlayDrinkHeld,
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                      TownSubtitleBar(
                        pack: pack,
                        dir: dir,
                        locale: locale,
                        learnerLevel: snapshot.learnerLevel,
                        quietMode: _quietMode,
                        micState: _micState,
                        previewedQuietOptionId: _previewedQuietOptionId,
                        prompt: prompt,
                        speakerName: speakerName,
                        showInlineSpeaker: speakingNpcCount >= 2,
                        freeTapLabel: _freeTapLabel,
                        dialogueText: _dialogueText,
                        speechFeedbackText: _speechFeedbackText,
                        companionWarmReaction: isCompanionWarmReactionActive,
                        companionWarmText: _companionPokeText,
                        lockedInteractionHint: _lockedInteractionHint,
                        selectedWordMeaning: _selectedWordMeaning,
                        captionVisible: _captionVisible,
                        captionMounted: _captionMounted,
                        captionFadeDuration: widget.services.reduceMotion
                            ? Duration.zero
                            : TownMotion.captionFade,
                        onCaptionFadeEnd: () {
                          if (!mounted || _captionVisible) return;
                          setState(() => _captionMounted = false);
                        },
                        showClosetAction:
                            isHome &&
                            _lastTappedClosetProp &&
                            widget.onOpenCloset != null,
                        closetActionOuterKey: TownEntryScreen.closetButtonKey,
                        fallbackListeningOptions: fallbackListeningOptions,
                        onTapWord: _handleTapSubtitleWord,
                        onWalkAway: _handleWalkAway,
                        onListeningPick: _handleListeningPick,
                        onMicPressed:
                            (_micState == NocheMicState.ready ||
                                _micState == NocheMicState.notYet)
                            ? _handleMicPressed
                            : null,
                        onToggleQuietMode: _toggleQuietMode,
                        onPreviewQuietOption: _handlePreviewQuietOption,
                        onConfirmQuietOption: _handleConfirmQuietOption,
                        onOpenCloset: widget.onOpenCloset,
                      ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  double _computeRoomPanX({
    required TownRoomVisualBundle bundle,
    required double maxPanX,
    required bool isListeningPrompt,
  }) {
    if (bundle.is3dRoom) return 0.0;
    double autoPanX = 0.0;
    if (maxPanX > 0.5 && !isListeningPrompt) {
      final roomW = bundle.layout.sizeW.toDouble();
      double walkMinX = 24.0;
      double walkMaxX = math.max(walkMinX + 1.0, roomW - 24.0);
      if (bundle.layout.walkablePolygon.isNotEmpty) {
        var minX = bundle.layout.walkablePolygon.first.x;
        var maxX = minX;
        for (final pt in bundle.layout.walkablePolygon) {
          if (pt.x < minX) minX = pt.x;
          if (pt.x > maxX) maxX = pt.x;
        }
        if (maxX - minX > 1e-3) {
          walkMinX = minX;
          walkMaxX = maxX;
        }
      }
      final centerX = roomW * 0.5;
      if (_playerX <= centerX) {
        final leftSpan = math.max(1.0, centerX - walkMinX);
        final frac = ((centerX - _playerX) / leftSpan).clamp(0.0, 1.0);
        autoPanX = frac * maxPanX;
      } else {
        final rightSpan = math.max(1.0, walkMaxX - centerX);
        final frac = ((_playerX - centerX) / rightSpan).clamp(0.0, 1.0);
        autoPanX = -frac * maxPanX;
      }
    }
    return (_hasManualPan ? _manualPanX : autoPanX).clamp(-maxPanX, maxPanX);
  }

  void _ensureFrameForStage({
    required double availW,
    required double availH,
    required double dpr,
    required TownRoomLayout layout,
    required TownRoomVisualBundle bundle,
    required TownSnapshot snapshot,
    required TownPack pack,
    required bool isHome,
  }) {
    if (bundle.is3dRoom) {
      _lastAvailW = availW;
      _lastAvailH = availH;
      _lastDpr = dpr;
      final nextFrame = Town3dRoomScene.stageFrameForViewport(
        availW: availW,
        availH: availH,
        dpr: dpr,
        pictureW: bundle.pictureW,
        pictureH: bundle.pictureH,
        cameraZoom: _cameraZoom,
      );
      if (nextFrame != _frame) {
        _frame = nextFrame;
        _displayPixels = Uint32List(nextFrame.w * nextFrame.h);
        _renderCurrentFrame(notifyPaint: false, deferFrameCallback: true);
      }
      return;
    }
    final fitted = StoryFrame.fit(availW * dpr, availH * dpr);
    final maxLayW = layout.sizeW >= 6
        ? layout.sizeW - (layout.sizeW % 6)
        : layout.sizeW;
    final maxLayH = layout.sizeH >= 6
        ? layout.sizeH - (layout.sizeH % 6)
        : layout.sizeH;
    final useFullRoom = layout.sizeW <= frameMaxW && layout.sizeH <= frameMaxH;
    final targetW = useFullRoom ? maxLayW : math.min(fitted.w, maxLayW);
    final targetH = useFullRoom ? maxLayH : math.min(fitted.h, maxLayH);
    if (targetW <= 0 || targetH <= 0) return;
    if (targetW != _frame.w || targetH != _frame.h) {
      _frame = StoryFrame(targetW, targetH, fitted.scale);
      _displayPixels = Uint32List(targetW * targetH);
      _renderCurrentFrame(notifyPaint: false, deferFrameCallback: true);
    }
  }

  Widget _buildStage({
    required TownSnapshot snapshot,
    required TownPack pack,
    required TownRoomVisualBundle bundle,
    required double availW,
    required double availH,
    required EdgeInsets pad,
    required double bottomOverlayClearY,
    required double displayW,
    required double displayH,
    required double topHudClearPicY,
    required Locale locale,
    required bool isHome,
    required bool isListeningPrompt,
  }) {
    final visibleSigns = bundle.is3dRoom
        ? [
            for (final anchor in bundle.layout.signAnchors)
              () {
                final picScaleX =
                    bundle.pictureW / math.max(1, bundle.layout.sizeW);
                final picScaleY =
                    bundle.pictureH / math.max(1, bundle.layout.sizeH);
                final sx = _frame.w / _cam[2];
                final sy = _frame.h / _cam[3];
                final x = (anchor.x * picScaleX - _cam[0]) * sx;
                final y = (anchor.y * picScaleY - _cam[1]) * sy;
                final w = anchor.w * picScaleX * sx;
                final h = anchor.h * picScaleY * sy;
                final visible =
                    w > 0 &&
                    h > 0 &&
                    x + w > 0 &&
                    x < _frame.w &&
                    y + h > 0 &&
                    y < _frame.h;
                return TownDisplayRect(
                  id: anchor.id,
                  textKey: anchor.textKey,
                  x: x,
                  y: y,
                  w: w,
                  h: h,
                  visible: visible,
                );
              }(),
          ].where((r) => r.visible).toList()
        : bundle.runtime.signRects(
            _cam,
            frameW: _frame.w,
            frameH: _frame.h,
            onlyVisible: true,
          );
    String? promotedSignAnchorId;
    for (final anchor in bundle.layout.signAnchors) {
      if (anchor.textKey.startsWith('quest_')) continue;
      final raw = pack.signs[anchor.textKey]?.trim();
      if (raw != null && raw.isNotEmpty) {
        promotedSignAnchorId = anchor.id;
        break;
      }
    }
    final rawSigns = <TownSignPlacement>[
      for (final rect in visibleSigns)
        if (rect.id != promotedSignAnchorId &&
            !rect.textKey.startsWith('quest_') &&
            (pack.signs[rect.textKey] ?? '').isNotEmpty)
          TownSignPlacement(
            id: rect.id,
            text: pack.signs[rect.textKey]!,
            x: rect.x,
            y: rect.y,
            w: rect.w,
            h: rect.h,
          ),
    ];
    final signPlacements = <TownSignPlacement>[];
    if (topHudClearPicY > 0.0 && rawSigns.isNotEmpty) {
      rawSigns.sort((a, b) => a.y.compareTo(b.y));
      final maxBottomPicY = _frame.h * 0.42;
      double prevBottom = topHudClearPicY;
      for (final sign in rawSigns) {
        var nextY = sign.y;
        var nextH = sign.h;
        if (nextY < topHudClearPicY) {
          nextH = math.min(sign.h, 16.0);
          nextY = topHudClearPicY;
        }
        if (nextY < prevBottom && signPlacements.isNotEmpty) {
          nextH = math.min(nextH, 16.0);
          nextY = math.min(
            prevBottom + 2.0,
            math.max(topHudClearPicY, maxBottomPicY - nextH),
          );
        }
        prevBottom = math.max(prevBottom, nextY + nextH);
        signPlacements.add(
          TownSignPlacement(
            id: sign.id,
            text: sign.text,
            x: sign.x,
            y: nextY,
            w: sign.w,
            h: nextH,
          ),
        );
      }
    } else {
      signPlacements.addAll(rawSigns);
    }

    final building = pack.layout.buildingById(snapshot.currentBuildingId);
    final buildingLabel = building != null
        ? TownRoomTopBar.buildingLabel(building, pack)
        : (pack.signs['sign_${snapshot.currentBuildingId}'] ??
              TownWording.buildingFallbackLabel(snapshot.currentBuildingId));
    final topNeed = _displayedTopNeed;
    final statusSemantic = [
      TownWording.roomSceneSemantic(buildingLabel),
      TownWording.slumpSemantic(snapshot.slumpTier),
      if (topNeed != null) TownWording.needVisualSemantic(topNeed),
    ].join('. ');

    return Semantics(
      container: true,
      label: statusSemantic,
      child: SizedBox(
        width: displayW,
        height: displayH,
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Stack(
            fit: StackFit.expand,
            children: [
              TownSignOverlay(
                key: TownRoomKeys.signOverlayKey,
                sceneWidth: _frame.w,
                sceneHeight: _frame.h,
                signs: signPlacements,
                languageDirection: pack.language.direction,
                script: pack.language.script,
                locale: locale,
                child: SizedBox(
                  key: TownRoomKeys.stagePixelViewKey,
                  width: displayW,
                  height: displayH,
                  child: AnimatedOpacity(
                    opacity: bundle.is3dRoom ? _cornerFadeOpacity : 1.0,
                    duration: (widget.services.reduceMotion || !bundle.is3dRoom)
                        ? Duration.zero
                        : TownMotion.cornerSwitchFade,
                    child: FittedBox(
                      fit: BoxFit.fill,
                      child: PixelView(
                        pixels: _displayPixels,
                        width: _frame.w,
                        height: _frame.h,
                        repaint: _repaint,
                        onTapPixel: _handleTapPixel,
                        semanticLabel: TownWording.roomSceneSemantic(
                          buildingLabel,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              AnimatedBuilder(
                animation: _repaint,
                builder: (context, _) {
                  final dir = pack.language.direction.textDirection;
                  final maxPanX = math.max(0.0, (displayW - availW) * 0.5);
                  final panX = _computeRoomPanX(
                    bundle: bundle,
                    maxPanX: maxPanX,
                    isListeningPrompt: isListeningPrompt,
                  );
                  final stageOffsetX = (availW - displayW) * 0.5 + panX;
                  final stageOffsetY = (availH - displayH) * 0.5;
                  final visLeft = math.max(0.0, -stageOffsetX);
                  final visRight = math.min(displayW, availW - stageOffsetX);
                  final visTop = math.max(0.0, -stageOffsetY);
                  final visBottom = math.min(displayH, availH - stageOffsetY);
                  final hudTopClear = math.max(
                    visTop + 4.0,
                    (pad.top + 8.0 + 44.0 + 6.0) - stageOffsetY,
                  );
                  final bottomClear = math.max(
                    hudTopClear + 24.0,
                    math.min(
                      visBottom,
                      (availH - bottomOverlayClearY) - stageOffsetY,
                    ),
                  );
                  final camW = _cam[2] > 0 ? _cam[2].toDouble() : 1.0;
                  final camH = _cam[3] > 0 ? _cam[3].toDouble() : 1.0;

                  const pillBoxW = 128.0;
                  const minSideSpacing = 28.0;
                  final maxSignTop = math.max(hudTopClear, bottomClear - 24.0);

                  final westSigns =
                      <({TownRoomDoorway doorway, double top, double sx0})>[];
                  final eastSigns =
                      <({TownRoomDoorway doorway, double top, double sx1})>[];
                  final centerSigns =
                      <({TownRoomDoorway doorway, double top, double cx})>[];

                  for (final d in bundle.layout.doorways) {
                    if (!_isActionableDoorway(d)) continue;
                    final r = bundle.doorwayRect(
                      d,
                      corner: _activeCorner,
                      block: snapshot.timeBlock,
                    );
                    final sx0 = (r.x - _cam[0]) * displayW / camW;
                    final sy0 = (r.y - _cam[1]) * displayH / camH;
                    final sw = r.w * displayW / camW;
                    final sh = r.h * displayH / camH;
                    switch (d.direction) {
                      case TownDoorwayDirection.west:
                        final top = (sy0 + sh * 0.5 - 12.0).clamp(
                          hudTopClear,
                          maxSignTop,
                        );
                        westSigns.add((doorway: d, top: top, sx0: sx0));
                      case TownDoorwayDirection.east:
                        final top = (sy0 + sh * 0.5 - 12.0).clamp(
                          hudTopClear,
                          maxSignTop,
                        );
                        eastSigns.add((doorway: d, top: top, sx1: sx0 + sw));
                      case TownDoorwayDirection.north:
                        final top = (sy0 + sh * 0.14).clamp(
                          hudTopClear,
                          maxSignTop,
                        );
                        centerSigns.add((
                          doorway: d,
                          top: top,
                          cx: sx0 + sw * 0.5,
                        ));
                      case TownDoorwayDirection.south ||
                          TownDoorwayDirection.exit:
                        final top = (sy0 + 2.0).clamp(hudTopClear, maxSignTop);
                        centerSigns.add((
                          doorway: d,
                          top: top,
                          cx: sx0 + sw * 0.5,
                        ));
                    }
                  }

                  List<double> deoverlapTops(List<double> rawTops) {
                    if (rawTops.isEmpty) return const [];
                    final tops = List<double>.of(rawTops);
                    for (var i = 1; i < tops.length; i++) {
                      if (tops[i] < tops[i - 1] + minSideSpacing) {
                        tops[i] = tops[i - 1] + minSideSpacing;
                      }
                    }
                    if (tops.last > maxSignTop) {
                      final excess = tops.last - maxSignTop;
                      for (var i = 0; i < tops.length; i++) {
                        tops[i] = math.max(hudTopClear, tops[i] - excess);
                      }
                      for (var i = 1; i < tops.length; i++) {
                        if (tops[i] < tops[i - 1] + minSideSpacing) {
                          tops[i] = math.min(
                            maxSignTop,
                            tops[i - 1] + minSideSpacing,
                          );
                        }
                      }
                    }
                    return tops;
                  }

                  westSigns.sort((a, b) => a.top.compareTo(b.top));
                  eastSigns.sort((a, b) => a.top.compareTo(b.top));
                  final westTops = deoverlapTops([
                    for (final s in westSigns) s.top,
                  ]);
                  final eastTops = deoverlapTops([
                    for (final s in eastSigns) s.top,
                  ]);

                  Widget buildSignChild(TownRoomDoorway doorway) =>
                      IgnorePointer(
                        ignoring: isListeningPrompt,
                        child: TownDoorwaySign(
                          key: TownRoomKeys.doorwaySignKey(doorway.id),
                          doorway: doorway,
                          pack: pack,
                          dir: dir,
                          locale: locale,
                          isGuided: _guidedDoorwayId == doorway.id,
                          onTap: () => _handleDoorwayTap(doorway, bundle, pack),
                        ),
                      );

                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      for (final entry in _npcHitRects.entries)
                        if (pack.npcs[entry.key] != null)
                          PositionedDirectional(
                            start: (entry.value.x - _cam[0]) * displayW / camW,
                            top: (entry.value.y - _cam[1]) * displayH / camH,
                            width: entry.value.w * displayW / camW,
                            height: entry.value.h * displayH / camH,
                            child: IgnorePointer(
                              ignoring: isListeningPrompt,
                              child: Semantics(
                                button: true,
                                label: TownWording.tapNpcSemantic(
                                  pack.npcs[entry.key]!.name,
                                ),
                                child: GestureDetector(
                                  key: TownRoomKeys.npcKey(entry.key),
                                  behavior: HitTestBehavior.translucent,
                                  onTapDown: bundle.is3dRoom
                                      ? (details) => _pendingNpcOverlayTap =
                                            details.localPosition
                                      : null,
                                  onTap: () {
                                    final localTap = _pendingNpcOverlayTap;
                                    _pendingNpcOverlayTap = null;
                                    if (bundle.is3dRoom && localTap != null) {
                                      final px =
                                          entry.value.x +
                                          localTap.dx * camW / displayW;
                                      final py =
                                          entry.value.y +
                                          localTap.dy * camH / displayH;
                                      final drawn = _npcDrawn[entry.key];
                                      if (drawn != null &&
                                          !townFigureNear(
                                            drawn,
                                            px,
                                            py,
                                            pad: bundle.is3dRoom ? 6 : 2,
                                          ) &&
                                          bundle.hitTest3d(
                                                px,
                                                py,
                                                corner: _activeCorner,
                                                block: snapshot.timeBlock,
                                              ) !=
                                              null) {
                                        _handleTapPixel(
                                          ((px - _cam[0]) * _frame.w / camW)
                                              .round(),
                                          ((py - _cam[1]) * _frame.h / camH)
                                              .round(),
                                        );
                                        return;
                                      }
                                    }
                                    _pendingDoorway = null;
                                    _walkSuppressDoorwayId = null;
                                    _focusedPropTouchAreaId = null;
                                    _focusedPropItemId = null;
                                    _movePlayerTo(
                                      _npcWalkDestination(
                                        bundle,
                                        entry.value,
                                        snapshot.timeBlock,
                                      ),
                                      bundle,
                                    );
                                    _handleTapNpc(entry.key);
                                  },
                                ),
                              ),
                            ),
                          ),
                      for (var i = 0; i < centerSigns.length; i++)
                        PositionedDirectional(
                          start:
                              centerSigns[i].cx.clamp(
                                visLeft + pillBoxW * 0.5 + 6.0,
                                math.max(
                                  visLeft + pillBoxW * 0.5 + 6.0,
                                  visRight - pillBoxW * 0.5 - 6.0,
                                ),
                              ) -
                              pillBoxW * 0.5,
                          top: centerSigns[i].top,
                          width: pillBoxW,
                          child: Align(
                            alignment: AlignmentDirectional.topCenter,
                            child: buildSignChild(centerSigns[i].doorway),
                          ),
                        ),
                      for (var i = 0; i < westSigns.length; i++)
                        PositionedDirectional(
                          start: math
                              .max(visLeft + 6.0, westSigns[i].sx0)
                              .clamp(
                                visLeft + 6.0,
                                math.max(
                                  visLeft + 6.0,
                                  visRight - pillBoxW - 6.0,
                                ),
                              ),
                          top: westTops[i],
                          width: pillBoxW,
                          child: Align(
                            alignment: AlignmentDirectional.topStart,
                            child: buildSignChild(westSigns[i].doorway),
                          ),
                        ),
                      for (var i = 0; i < eastSigns.length; i++)
                        PositionedDirectional(
                          end: math
                              .max(
                                displayW - visRight + 6.0,
                                displayW - eastSigns[i].sx1,
                              )
                              .clamp(
                                displayW - visRight + 6.0,
                                math.max(
                                  displayW - visRight + 6.0,
                                  displayW - visLeft - pillBoxW - 6.0,
                                ),
                              ),
                          top: eastTops[i],
                          width: pillBoxW,
                          child: Align(
                            alignment: AlignmentDirectional.topEnd,
                            child: buildSignChild(eastSigns[i].doorway),
                          ),
                        ),
                    ],
                  );
                },
              ),
              if (_sleepTransitionActive)
                PositionedDirectional(
                  start: 0,
                  end: 0,
                  top: 0,
                  bottom: 0,
                  child: Semantics(
                    liveRegion: true,
                    label: TownWording.sleepTransitionSemantic(
                      snapshot.townDay,
                    ),
                    child: ColoredBox(
                      key: TownRoomKeys.sleepTransitionKey,
                      color: NocheColors.scrim,
                      child: Center(
                        child: Container(
                          margin: const EdgeInsetsDirectional.symmetric(
                            horizontal: 16,
                          ),
                          padding: const EdgeInsetsDirectional.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            color: NocheColors.panel,
                            borderRadius: BorderRadius.circular(
                              NocheSize.tileRadius,
                            ),
                            border: Border.all(
                              color: NocheColors.line,
                              width: 1,
                            ),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const NocheIcon(
                                TownIcons.tired,
                                size: 24,
                                color: NocheColors.next,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                TownWording.dayLabel(snapshot.townDay),
                                textAlign: TextAlign.center,
                                style: NocheType.rowTitle.copyWith(
                                  color: NocheColors.text,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                TownWording.sleepingMessage,
                                textAlign: TextAlign.center,
                                style: NocheType.bodySmall.copyWith(
                                  color: NocheColors.label,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
