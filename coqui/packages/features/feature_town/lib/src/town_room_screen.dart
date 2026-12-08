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
import 'package:feature_town/src/play/room_script.dart';
import 'package:feature_town/src/play/room_script_host.dart';
import 'package:feature_town/src/play/room_scripts.dart';
import 'package:feature_town/src/play/room_views.dart';
import 'package:feature_town/src/quests/town_quest_sheet.dart';
import 'package:feature_town/src/room/room_audio_channel.dart';
import 'package:feature_town/src/room/room_actors_controller.dart';
import 'package:feature_town/src/room/room_camera_controller.dart';
import 'package:feature_town/src/room/room_controls_layer.dart';
import 'package:feature_town/src/room/room_hud_layer.dart';
import 'package:feature_town/src/room/room_idle_nudge.dart';
import 'package:feature_town/src/room/room_mama_beats.dart';
import 'package:feature_town/src/room/room_npc_routine.dart';
import 'package:feature_town/src/room/room_overlays.dart';
import 'package:feature_town/src/room/room_post_teacher_beat.dart';
import 'package:feature_town/src/room/room_prompt_controller.dart';
import 'package:feature_town/src/room/room_screen_host.dart';
import 'package:feature_town/src/room/room_session.dart';
import 'package:feature_town/src/room/room_speech_turn.dart';
import 'package:feature_town/src/room/room_stage_pan.dart';
import 'package:feature_town/src/room/room_stage_view.dart';
import 'package:feature_town/src/room/room_tap_router.dart';
import 'package:feature_town/src/room/room_teacher_answers.dart';
import 'package:feature_town/src/room/room_teacher_flow.dart';
import 'package:feature_town/src/room/room_teacher_guidance.dart';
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
    with SingleTickerProviderStateMixin
    implements RoomScreenHost {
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

  final RoomCameraController _camera = RoomCameraController();
  TownRoomCorner get _activeCorner => _camera.corner;

  /// The kid: where they stand, their walk, doorways, and tap dispatch.
  late final RoomActorsController _actors = RoomActorsController(
    camera: _camera,
    host: _actorsHost(),
  );

  /// The companion's movement.
  final RoomNpcRoutine _npc = RoomNpcRoutine();
  double _cornerFadeOpacity = 1.0;
  bool _isCornerTransitioning = false;
  Timer? _cornerFadeTimer;
  double _lastAvailW = 390.0;
  double _lastAvailH = 844.0;
  double _lastDpr = 1.0;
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

  double _manualPanX = 0.0;
  bool _hasManualPan = false;
  String? _currentRoomId;

  /// Pending doorway the player is currently walking toward before entering.
  TownRoomDoorway? get pendingDoorway => _actors.pendingDoorway;

  /// Doorway IDs temporarily disarmed until the player leaves their threshold.
  Set<String> get disarmedDoorwayIds =>
      Set.unmodifiable(_actors.disarmedDoorwayIds);

  int _animTick = 0;
  int _lastTickBucket = -1;
  String? _shopFeedbackText;
  String? _lastSpokenClipId;
  String? _selectedWordMeaning;
  final ValueNotifier<String?> _selectedWordMeaningNotifier =
      ValueNotifier<String?>(null);
  int _wordLookupGeneration = 0;
  bool _lastTappedClosetProp = false;
  String? _lastTappedBedTouchAreaId;

  RoomScriptHost? _roomHost;

  /// The host running the current room's script (e.g. the porch in A1 Kid
  /// mode), else `null`.
  @override
  RoomScriptHost? get roomHost => _roomHost;

  String? _questToastText;
  Timer? _questToastTimer;

  /// The scripted room's companion as the script shows them.
  NpcStageView? get _companionView {
    final script = _roomHost?.script;
    return script?.npcs[script.companionId];
  }

  /// The visible people the room script brings, besides the companion.
  List<String> get _scriptGuestIds {
    final script = _roomHost?.script;
    if (script == null) return const [];
    return [
      for (final v in script.npcs.values)
        if (v.npcId != script.companionId && v.visible) v.npcId,
    ];
  }

  /// The quest the top pill shows, in a scripted room with an open quest.
  QuestCard? get _activeQuestCard {
    final host = _roomHost;
    return host == null
        ? null
        : TownActiveQuestPill.primaryOf(host.script.quests, host.pack);
  }

  /// Height of the top HUD: the icon row, and the quest pill under it.
  double get _topHudHeight => _activeQuestCard == null ? 44 : 44 + 6 + 44;

  final RoomPromptController _prompts = RoomPromptController();
  Set<String> _unlockedStages = const <String>{};
  Set<String> _lockedTouchAreaIds = const <String>{};

  String? _roomTitleText;
  bool _roomTitleVisible = false;
  bool _roomTitleMounted = false;
  Timer? _roomTitleTimer;

  bool _captionVisible = true;
  bool _captionMounted = true;
  Timer? _captionFadeTimer;

  bool _itemsDrawerOpen = false;
  bool _frameCallbackScheduled = false;
  bool _sleepTransitionActive = false;
  Timer? _sleepTransitionTimer;
  TownPlan? _activeArrivalPlan;
  String? _handledArrivalPlanId;
  late RoomAudioChannel _audio;

  /// State the screen shares with its controllers.
  final RoomSession _session = RoomSession();
  late final RoomSpeechTurn _speech = RoomSpeechTurn(
    this,
    _session,
    onLocalA1Outcome: ({required pack, required targetId, required outcome}) =>
        _answers.applyLocalA1SpeechOutcome(
          pack: pack,
          targetId: targetId,
          outcome: outcome,
        ),
  );
  late final RoomIdleNudge _idleNudge = RoomIdleNudge(this, _session);
  late final RoomTeacherFlow _teacher = RoomTeacherFlow(
    this,
    _session,
    _idleNudge,
  );
  late final RoomTeacherGuidance _guidance = RoomTeacherGuidance(
    this,
    _session,
    _teacher,
    _idleNudge,
    _speech,
  );
  late final RoomMamaBeats _mamaBeats = RoomMamaBeats(this, _session, _teacher);
  late final RoomTeacherAnswers _answers = RoomTeacherAnswers(
    this,
    _session,
    _teacher,
    RoomPostTeacherBeat(this, _session),
    _idleNudge,
  );

  @override
  Services get services => widget.services;
  @override
  Duration get speechTimeout => widget.speechTimeout;
  @override
  TownSnapshot? get snapshot => _snapshot;
  @override
  RoomPromptController get prompts => _prompts;
  @override
  RoomAudioChannel get audio => _audio;
  @override
  List<TownTouchArea> get roomTouchAreas =>
      _bundle?.layout.touchAreas ?? const <TownTouchArea>[];
  @override
  void update(VoidCallback change) => setState(change);
  @override
  void render({bool notifyPaint = true}) =>
      _renderCurrentFrame(notifyPaint: notifyPaint);
  @override
  void showCaption({bool scheduleFadeNow = false}) =>
      _showCaption(scheduleFadeNow: scheduleFadeNow);
  @override
  void sayClip(String? id, {String? fallbackClipId, String? fallbackText}) =>
      _sayClip(id, fallbackClipId: fallbackClipId, fallbackText: fallbackText);
  @override
  set snapshot(TownSnapshot? next) => _snapshot = next;
  @override
  Duration get idleNudgeDelay => widget.idleNudgeDelay;
  @override
  bool get isItemsDrawerOpen => _itemsDrawerOpen;
  @override
  String? get loadedRoomKey => _loadedRoomKey;
  @override
  Set<String> get unlockedStages => _unlockedStages;
  @override
  Map<String, Object?> get worldFlags => _cachedSave?.worldFlags ?? const {};
  @override
  TownLifeStage resolvedLifeStage() => _resolvedLifeStage();
  @override
  TownNpc? activeCompanionNpc(TownPack pack) => _activeCompanionNpc(pack);
  @override
  void refreshA1UnlockCache() => _refreshA1UnlockCache();
  @override
  void syncCompanionToRoomPlay(TownRoomVisualBundle bundle) =>
      _syncCompanionToRoomPlay(bundle);
  @override
  void leadCompanionToTarget({
    required TownRoomVisualBundle bundle,
    String? targetItemId,
    String? targetDoorwayId,
  }) => _leadCompanionToTarget(
    bundle: bundle,
    targetItemId: targetItemId,
    targetDoorwayId: targetDoorwayId,
  );

  /// Whether A1 Kid + Companion mode is currently active.
  @override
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
  @override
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
  TownPoint? get companionPosition => _npc.position;

  /// Current walk target for the active A1 companion, if moving.
  TownPoint? get companionTarget => _npc.target;

  /// Shuffled-deck dialogue memory used by the A1 companion teacher.
  TownA1LineDeck get a1LineDeck => _prompts.lineDeck;

  /// Current pose of the active A1 companion.
  TownNpcPose get companionPose {
    final companionId = activeCompanionId;
    if (companionId == null) return TownNpcPose.idle;
    if (_npc.target != null) return TownNpcPose.walk;
    if (_roomHost != null) {
      return switch (_companionView?.pose) {
        'kneeling_point' => TownNpcPose.kneeling,
        'laughing' => TownNpcPose.waving,
        _ => TownNpcPose.idle,
      };
    }
    if (_session.heldCorrectionItemId != null) return TownNpcPose.kneeling;
    final prompt = effectiveActivePrompt;
    if (prompt != null &&
        (prompt.speakerId == companionId || _prompts.localPrompt != null)) {
      return TownNpcPose.kneeling;
    }
    if (_session.companionWarmActive || _prompts.guidanceBeat != null) {
      return TownNpcPose.kneeling;
    }
    return TownNpcPose.idle;
  }

  /// Active non-blocking A1 teacher beat, if any.
  TownA1GuidanceBeat? get activeGuidanceBeat => _prompts.guidanceBeat;

  String? get _guidedTargetItemId {
    if (_roomHost != null) return _roomHost!.script.highlightTargetId;
    final prompt = effectiveActivePrompt;
    if (prompt?.kind == TownPromptKind.speaking) {
      return prompt!.dueWordId;
    }
    if (prompt == null) {
      return _prompts.guidanceBeat?.targetItemId;
    }
    return null;
  }

  String? get _guidedDoorwayId => _roomHost != null
      ? null
      : (effectiveActivePrompt == null
            ? _prompts.guidanceBeat?.targetDoorwayId
            : null);

  /// Whether the companion is currently displaying a warm poke reaction.
  bool get isCompanionWarmReactionActive => _roomHost != null
      ? (_session.companionWarmActive || _companionView?.pose == 'laughing')
      : _session.companionWarmActive;

  /// Current warm poke line shown for the companion, if any.
  String? get companionPokeText => _session.companionPokeText;

  /// Currently active prompt (engine-owned or local A1 rhythm prompt).
  @override
  TownActivePrompt? get effectiveActivePrompt => _roomHost != null
      ? null
      : (_snapshot?.activePrompt ?? _prompts.localPrompt);

  /// Touch area IDs in the current room locked above the learner's current
  /// CEFR level or A1 stage.
  @override
  Set<String> get lockedTouchAreaIds => _lockedTouchAreaIds;

  /// Active visual bundle for the current room, if loaded.
  @override
  TownRoomVisualBundle? get currentVisualBundle => _bundle;

  /// Whether the calm sleep transition overlay is currently visible.
  @override
  bool get isSleepTransitionActive => _sleepTransitionActive;

  /// Scheduled visit plan that triggered an arrival encounter in this room.
  @override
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
  Set<String> get unrecordedClipIds =>
      Set.unmodifiable(_prompts.unrecordedClipIds);

  /// Top active need icon displayed over the player, or `null` if none.
  NeedArea? get displayedTopNeed => _displayedTopNeed;

  /// Player slump tier currently displayed.
  SlumpTier get displayedSlumpTier => _snapshot?.slumpTier ?? SlumpTier.none;

  /// Whether Quiet mode is currently active.
  bool get isQuietMode => _session.quietMode;

  /// Current Noche mic state for speaking turns.
  NocheMicState get micState => _session.micState;

  /// Item ID held up by the NPC during a listening wrong-tap correction.
  String? get heldCorrectionItemId => _session.heldCorrectionItemId;

  /// Item ID placed on the counter during a speaking wrong-valid-item turn.
  String? get counterPlacedItemId => _session.counterPlacedItemId;

  /// Most recent touch area or item ID reacted to by a free tap.
  String? get lastReactedTouchAreaId => _session.lastReactedTouchAreaId;

  /// Set of currently toggled active home item IDs.
  Set<String> get activeHomeItemToggles =>
      Set.unmodifiable(_activeHomeItemToggles);

  /// Current player position in picture coordinates.
  TownPoint get playerPosition => (x: _actors.playerX, y: _actors.playerY);

  /// Remaining sparkle reaction animation ticks.
  int get sparkleTicksRemaining => _session.sparkleTicks;

  /// Active 3D diorama camera corner (`se`, `sw`, `nw`, `ne`).
  TownRoomCorner get activeRoomCorner => _activeCorner;

  /// Active whole-number camera zoom multiplier (`1` or `2`).
  int get cameraZoom => _camera.zoom;

  /// Whether the user chose the zoom.
  bool get zoomPinnedByUser => _camera.zoomPinnedByUser;

  /// Whether the player is on the way somewhere.
  @visibleForTesting
  bool get isWalking => _actors.walkTarget != null;

  /// Current drag offset of the follow-cam, in picture px.
  @visibleForTesting
  ({double x, double y}) get cameraPan =>
      (x: _camera.panPicX, y: _camera.panPicY);

  /// Whether a short corner-switch fade transition is currently in flight.
  bool get isCornerTransitioning => _isCornerTransitioning;

  /// Switches the active 3D room corner view (pinning it by default so auto-orbit stops overriding).
  void setRoomCorner(TownRoomCorner corner, {bool pin = true}) {
    _triggerCornerSwitch(corner, pin: pin);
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
    if (!_camera.setZoom(zoom, pin: pin)) return;
    setState(() {
      _sync3dFrameForZoom(_camera.zoom);
      _renderCurrentFrame(notifyPaint: true);
    });
  }

  /// Toggles the 3D room camera zoom between `1×` and `2×`.
  void toggleCameraZoom() {
    setCameraZoom(_camera.zoom == 1 ? 2 : 1, pin: true);
  }

  void _triggerCornerSwitch(TownRoomCorner nextCorner, {bool pin = false}) {
    if (!_camera.setCorner(nextCorner, pin: pin)) return;
    _cornerFadeTimer?.cancel();
    if (widget.services.reduceMotion) {
      setState(() {
        _cornerFadeOpacity = 1.0;
        _isCornerTransitioning = false;
        _renderCurrentFrame(notifyPaint: true);
      });
      return;
    }
    setState(() {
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
    _audio = _createAudioChannel();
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

    _prompts.lineDeck = TownA1LineDeck(rng: widget.services.rng);
    _ticker = createTicker(_onTick);
    _refreshCachedSave();
    _bindEngine(widget.services.townEngine);
    _bindProgress(widget.services.progress);
    final initialPack = widget.services.townPack;
    if (initialPack != null) {
      _prompts.unrecordedClipIds.addAll(
        TownA1Teacher.unrecordedManifestClipIds(initialPack),
      );
    }
    _session.quietMode = _snapshot?.quietMode ?? false;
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
    _guidance.maybeTriggerA1RoomEntryGuidance(canSetState: false);
    _idleNudge.reset();
    if (!widget.services.reduceMotion) {
      _ticker.start();
    }
  }

  @override
  void didUpdateWidget(TownRoomScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.services.clips, widget.services.clips) ||
        !identical(oldWidget.services.phoneVoice, widget.services.phoneVoice)) {
      _audio.dispose();
      _audio = _createAudioChannel();
    }
    if (!identical(oldWidget.services.dictionary, widget.services.dictionary)) {
      _wordLookupGeneration++;
    }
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
      _actors.clearDoorwayState();
      _lastPreloadedAudioKey = null;
      _prompts.lastAutoGreetedRoomKey = null;
      _prompts.guidanceBeat = null;
      _lastTappedClosetProp = false;
      _lastTappedBedTouchAreaId = null;
      _clearSelectedWordMeaning();
      _session.dialogueText = null;
      _session.speechFeedbackText = null;
      _prompts.unrecordedClipIds.clear();
      final nextPack = widget.services.townPack;
      if (nextPack != null) {
        _prompts.unrecordedClipIds.addAll(
          TownA1Teacher.unrecordedManifestClipIds(nextPack),
        );
      }
      _roomHost?.dispose();
      _roomHost = null;
      _prompts.beckoningActive = false;
      _prompts.comeCueIntroduced = false;
      _prompts.metPropsSinceLastAsk = 0;
      _prompts.guidedFaceItemId = null;
      _syncRoomAndRender(notifyPaint: true);
      _guidance.maybeTriggerA1RoomEntryGuidance(canSetState: false);
      _idleNudge.reset();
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
        _actors.snapToTarget();
        _npc.snapToTarget();
        _session.sparkleTicks = 0;
        _session.companionWarmTicks = 0;
        _renderCurrentFrame(notifyPaint: true);
      } else {
        if (!_ticker.isActive) _ticker.start();
      }
    }
  }

  @override
  void dispose() {
    _audio.dispose();
    _idleNudge.cancel();
    _questToastTimer?.cancel();
    _sleepTransitionTimer?.cancel();
    _roomTitleTimer?.cancel();
    _captionFadeTimer?.cancel();
    _cornerFadeTimer?.cancel();
    _speech.cancel();
    _snapshotSub?.cancel();
    _progressSub?.cancel();
    _roomHost?.dispose();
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
    _session.quietMode = engine.state.quietMode;
    _snapshotSub = engine.changes.listen(_handleSnapshot);
  }

  void _handleSnapshot(TownSnapshot next) {
    if (!mounted) return;
    final prev = _snapshot;
    _snapshot = next;

    if (prev == null || prev.quietMode != next.quietMode) {
      _session.quietMode = next.quietMode;
      if (_session.quietMode) {
        _speech.cancel();
        _session.micState = NocheMicState.ready;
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
      _cancelRoomAudio();
      _actors.walkTarget = null;
      _actors.clearDoorwayState();
      _manualPanX = 0.0;
      _hasManualPan = false;
      _actors.playerDirection = CreatorDirection.front;
      _actors.playerPose = CreatorPose.idle;
      _actors.playerWorldYaw = 0.0;
      _npc.target = null;
      _npc.direction = CreatorDirection.front;
      _npc.worldYaw = null;
      _camera.resetFocus();
      _session.companionWarmTicks = 0;
      _session.companionWarmActive = false;
      _session.companionPokeText = null;
      _prompts.guidanceBeat = null;
      _prompts.lastAutoGreetedRoomKey = null;
      _session.lockedInteractionHint = null;
      _shopFeedbackText = null;
      _itemsDrawerOpen = false;
      _session.lastDialogueSpeakerId = null;
      _lastSpokenClipId = null;
      _clearSelectedWordMeaning();
      _lastTappedClosetProp = false;
      _lastTappedBedTouchAreaId = null;
      _prompts.clearLocalPrompt();
      _session.freeTapLabel = null;
      _session.speechFeedbackText = null;
      _session.heldCorrectionItemId = null;
      _session.counterPlacedItemId = null;
      _session.previewedQuietOptionId = null;
      _session.sparkleTicks = 0;
      _prompts.beckoningActive = false;
      _prompts.comeCueIntroduced = false;
      _prompts.metPropsSinceLastAsk = 0;
      _prompts.guidedFaceItemId = null;
      _idleNudge.cancel();
      if (_activeArrivalPlan?.buildingId != next.currentBuildingId) {
        _activeArrivalPlan = null;
        _session.dialogueText = null;
      }
    }

    if (next.activePrompt != null) {
      _prompts.guidanceBeat = null;
      _prompts.comeCueIntroduced = false;
      _prompts.clearLocalPrompt();
    }

    if (next.activePrompt == null && _prompts.localPrompt == null) {
      _session.heldCorrectionItemId = null;
      _session.counterPlacedItemId = null;
      _session.previewedQuietOptionId = null;
      if (_session.micState != NocheMicState.right) {
        _session.micState = NocheMicState.ready;
      }
    } else if (next.activePrompt != null) {
      if (next.activePrompt!.kind != TownPromptKind.listening) {
        _session.heldCorrectionItemId = null;
      }
      if (next.activePrompt!.kind != TownPromptKind.wrongItemConfirm) {
        _session.counterPlacedItemId = null;
      }
      if (prev?.activePrompt != next.activePrompt) {
        _session.speechFeedbackText = null;
        _clearSelectedWordMeaning();
        _lastTappedClosetProp = false;
        _session.previewedQuietOptionId = null;
        _session.companionWarmActive = false;
        _session.companionPokeText = null;
        _showCaption(
          scheduleFadeNow:
              next.activePrompt!.clipId == null ||
              next.activePrompt!.clipId!.isEmpty,
        );
        if (_session.activeSpeechTurn != null) {
          _speech.cancel();
        }
        if (next.activePrompt!.kind == TownPromptKind.speaking) {
          _session.micState = NocheMicState.ready;
        }
      }
    }

    setState(() {
      _syncRoomAndRender(notifyPaint: true);
      if (roomChanged) {
        _guidance.maybeTriggerA1RoomEntryGuidance(
          canSetState: false,
          roomChanged: true,
        );
        _idleNudge.reset();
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
      _roomHost?.dispose();
      _roomHost = null;
      _bundle = null;
      _ppEngine = null;
      _loadedRoomKey = null;
      _currentRoomId = null;
      _actors.clearDoorwayState();
      _lastPreloadedAudioKey = null;
      _unlockedStages = const <String>{};
      _lockedTouchAreaIds = const <String>{};
      return;
    }

    final nextScript = RoomScripts.forRoom(
      layout.id,
      pack,
      isA1KidMode: isA1KidMode,
    );
    var enteredRoomPlay = false;
    if (nextScript == null) {
      _roomHost?.dispose();
      _roomHost = null;
    } else if (_roomHost == null ||
        _roomHost!.script.roomId != nextScript.roomId) {
      _roomHost?.dispose();
      _roomHost = _createRoomHost(nextScript, pack);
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
        _actors.resetForRoom();
        _cornerFadeTimer?.cancel();
        _camera.resetForRoom(is3d: _bundle!.is3dRoom);
        _cornerFadeOpacity = 1.0;
        _isCornerTransitioning = false;
        _npc.worldYaw = null;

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
          _actors.playerX = arrival.x;
          _actors.playerY = arrival.y;
          _actors.disarmedDoorwayIds.add(matchingReturn.id);
        } else {
          _actors.playerX = spawn?.x ?? (layout.sizeW / 2);
          _actors.playerY = spawn?.y ?? (layout.sizeH * 0.7);
        }
        _showRoomTitle(layout, pack, snapshot);
      }
      final clamped = _bundle!.runtime.clampToWalkable(
        _actors.playerX,
        _actors.playerY,
      );
      _actors.playerX = clamped.x;
      _actors.playerY = clamped.y;
      if (!keepScene) {
        for (final d in _bundle!.layout.doorways) {
          if (_bundle!.isInDoorwayTriggerZone(
            (x: _actors.playerX, y: _actors.playerY),
            d,
            margin: 8.0,
          )) {
            _actors.disarmedDoorwayIds.add(d.id);
          }
        }
      }

      if (_bundle!.is3dRoom) {
        _sync3dFrameForZoom(_camera.zoom);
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
      if (enteredRoomPlay) _roomHost?.enter();
      _syncCompanionInRoom(preserveExisting: keepScene);
    } else {
      if (enteredRoomPlay) _roomHost?.enter();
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
    final guestIds = _scriptGuestIds;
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
    final companion = (pack == null || bundle == null)
        ? null
        : _activeCompanionNpc(pack);
    if (pack == null || bundle == null || companion == null) {
      _npc.clear();
      return;
    }
    if (_roomHost != null) {
      _syncCompanionToRoomPlay(
        bundle,
        snap: !preserveExisting || widget.services.reduceMotion,
      );
      return;
    }
    if (preserveExisting && _npc.position != null) return;
    final homeSpot = TownA1Layer.companionHomeSpot(bundle.layout, companion, (
      x: _actors.playerX,
      y: _actors.playerY,
    ));
    final targetY = bundle.is3dRoom
        ? homeSpot.y
        : math.min(homeSpot.y, bundle.layout.sizeH * 0.66);
    _npc.placeAt(bundle.runtime.clampToWalkable(homeSpot.x, targetY));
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
      _camera.applyPromptZoom(
        listening: effectiveActivePrompt?.kind == TownPromptKind.listening,
      );
      _sync3dFrameForZoom(_camera.zoom);
    }
    _cam = _camera.computeCam(
      bundle: bundle,
      frame: _frame,
      playerX: _actors.playerX,
      playerY: _actors.playerY,
      block: snapshot.timeBlock,
      reduceMotion: widget.services.reduceMotion,
      walking: _actors.walkTarget != null,
    );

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
      playerX: _actors.playerX,
      playerY: _actors.playerY,
      playerDirection: _actors.playerDirection,
      playerPose: _actors.playerPose,
      animTick: _animTick,
      spritePack: _spritePack,
      angledSpritePack: _angledSpritePack,
      playerSpriteOut: _playerPixels,
      highlightTouchAreaId: _session.lastReactedTouchAreaId,
      sparkleTicks: _session.sparkleTicks,
      listeningOptionItemIds: listeningIds,
      heldCorrectionItemId: _session.heldCorrectionItemId,
      counterPlacedItemId: _session.counterPlacedItemId,
      companionNpcId: activeCompanionId,
      companionPosition: companionPosition,
      companionDirection: _npc.direction,
      companionPose: companionPose,
      companionWarmReaction: isCompanionWarmReactionActive,
      playerWorldYaw: _actors.playerWorldYaw,
      companionWorldYaw: _npc.worldYaw,
      suppressBillsNeed: kidMode,
      lockedTouchAreaIds: lockedTouchAreaIds,
      guidedTargetItemId: _guidedTargetItemId,
      guidedDoorwayId: _guidedDoorwayId,
      isA1KidMode: kidMode,
      lifeStage: _resolvedLifeStage(),
      worldFlags: _cachedSave?.worldFlags ?? const {},
      corner: _activeCorner,
      roomScript: _roomHost?.script,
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
    if (bundle != null) {
      _actors.tick(bundle);
      _npc.step(bundle, faceItemId: _prompts.guidedFaceItemId);
    }

    if (_session.sparkleTicks > 0) {
      _session.sparkleTicks--;
    }
    if (_session.companionWarmTicks > 0) {
      _session.companionWarmTicks--;
    }

    _renderCurrentFrame(notifyPaint: true);
  }

  void _leadCompanionToTarget({
    required TownRoomVisualBundle bundle,
    String? targetItemId,
    String? targetDoorwayId,
  }) {
    if (!isA1KidMode ||
        activeCompanionId == null ||
        _npc.x == null ||
        _npc.y == null) {
      return;
    }
    TownPoint? spot;
    if (targetItemId != null) {
      if (bundle.is3dRoom) {
        spot = bundle.standSpotFor3dItem(
          targetItemId,
          from: (x: _npc.x!, y: _npc.y!),
        );
      }
      spot ??= TownA1Teacher.companionStandSpotForProp(
        layout: bundle.layout,
        itemId: targetItemId,
        referencePos: (x: _npc.x!, y: _npc.y!),
      );
      if (spot == null) {
        final obs = bundle.obstacleForTouchOrItem(itemId: targetItemId);
        if (obs != null) {
          spot = bundle.runtime.standSpotForObstacle(
            obs,
            from: (x: _npc.x!, y: _npc.y!),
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
    _prompts.guidedFaceItemId = targetItemId;
    _npc.leadTo(
      bundle,
      clamped,
      faceItemId: targetItemId,
      reduceMotion: widget.services.reduceMotion,
    );
  }

  RoomActorsHost _actorsHost() => RoomActorsHost(
    reduceMotion: () => widget.services.reduceMotion,
    canOpenMap: () => widget.onOpenMap != null,
    timeBlock: () => _snapshot?.timeBlock ?? TownTimeBlock.morning,
    isScriptDoorway: (id) => _doorTargetTouchId(id) != null,
    spotById: (id) => _bundle?.scene3d?.roomSafeSpots[id],
    turnCorner: _triggerCornerSwitch,
    requestRender: () => setState(() => _renderCurrentFrame(notifyPaint: true)),
    onTapAck: () =>
        widget.services.clips.tone(392.0, dur: 0.05, wave: 'sine', vol: 0.02),
    onPlayerMoved: _onPlayerMoved,
    onPropTap: (id, itemId) =>
        _handleTouchAreaOrItemTap(touchAreaId: id, itemId: itemId),
    onNpcTap: _handleTapNpc,
    onScriptAct: _handleRoomPlayAct,
    onDrinkHeld: () => _actInRoom((h) => h.tapSelf(), sparkle: true),
    onFloorTap: _handleFloorTap,
    onDoorwayActivated: () {
      _clearSelectedWordMeaning();
      _lastTappedClosetProp = false;
      _lastTappedBedTouchAreaId = null;
    },
    onScriptDoorReached: (door, {required react}) => _actInRoom(
      (h) => h.tapDoor(door.id),
      sparkle: react,
      sparkleAt: _doorTargetTouchId(door.id),
    ),
    onEnterDoorway: _enterDoorway,
  );

  /// The kid has been sent to [dest]: the companion reacts.
  void _onPlayerMoved(TownPoint dest) {
    _manualPanX = 0.0;
    _hasManualPan = false;
    final bundle = _bundle;
    if (bundle == null) return;
    final npcPos = _npc.position;
    if (isA1KidMode &&
        _prompts.beckoningActive &&
        _prompts.comeCueIntroduced &&
        npcPos != null) {
      final cdx = dest.x - npcPos.x;
      final cdy = dest.y - npcPos.y;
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
          _prompts.sessionRecheckIds.add('verb_come_imp');
        }
        _prompts.beckoningActive = false;
        _prompts.comeCueIntroduced = false;
      }
    }

    final hasGuidedTarget =
        _prompts.guidanceBeat?.targetItemId != null ||
        _prompts.guidanceBeat?.targetDoorwayId != null ||
        _session.heldCorrectionItemId != null ||
        _prompts.beckoningActive;
    if (isA1KidMode && activeCompanionId != null) {
      _npc.followKid(
        bundle,
        dest,
        _actors.playerDirection,
        hasScript: _roomHost != null,
        guided: hasGuidedTarget,
        reduceMotion: widget.services.reduceMotion,
      );
    }
  }

  void _handleTapPixel(int dx, int dy) {
    final snapshot = _snapshot;
    final pack = widget.services.townPack;
    final bundle = _bundle;
    if (snapshot == null || pack == null || bundle == null) return;
    _idleNudge.reset();
    final prompt = effectiveActivePrompt;
    final script = _roomHost?.script;
    final tap = RoomTapRouter.classify(
      bundle: bundle,
      dx: dx,
      dy: dy,
      cam: _cam,
      frameW: _frame.w,
      frameH: _frame.h,
      corner: _activeCorner,
      block: snapshot.timeBlock,
      npcDrawn: _npcDrawn,
      npcHitRects: _npcHitRects,
      listeningOptionIds:
          prompt != null && prompt.kind == TownPromptKind.listening
          ? {for (final opt in prompt.options) (opt.itemId ?? opt.id)}
          : null,
      targets: script?.targets,
      holdingThing: script?.heldItem != null,
      kidPos: _actors.playerPos,
      isHome: _isHomeBuilding(snapshot, pack),
      homeItemStates: snapshot.homeItemStates,
    );
    _actors.dispatch(tap, bundle);
  }

  void _handleFloorTap({required bool is3d, required VoidCallback walk}) {
    setState(() {
      _clearSelectedWordMeaning();
      _lastTappedClosetProp = false;
      _lastTappedBedTouchAreaId = null;
      walk();
      _renderCurrentFrame(notifyPaint: true);
    });
  }

  /// The touch area of the room script's door target for [doorwayId], if the
  /// script has one.
  String? _doorTargetTouchId(String doorwayId) {
    for (final e
        in _roomHost?.script.targets.entries ??
            const Iterable<MapEntry<String, RoomTarget>>.empty()) {
      if (e.value.kind == RoomTargetKind.door && e.value.id == doorwayId) {
        return e.key;
      }
    }
    return null;
  }

  RoomScriptHost _createRoomHost(RoomScript script, TownPack pack) =>
      RoomScriptHost(
        script: script,
        pack: pack,
        lineDeck: _prompts.lineDeck,
        worldFlags: _cachedSave?.worldFlags ?? const <String, Object?>{},
        onLines: _sayRoomLines,
        onPersist: _persistRoomWorldFlags,
        markWordMet: (id) =>
            TownA1Layer.recordWordMetInProgress(widget.services.progress, id),
        onQuestDone: _showQuestDone,
        onEnterDoor: (id) {
          final bundle = _bundle;
          if (bundle == null) return;
          final door = RoomTapRouter.doorwayById(bundle, id);
          if (door != null) _enterDoorway(door);
        },
      );

  void _persistRoomWorldFlags(Map<String, Object?> nextFlags) {
    final store = widget.services.storage(TownSaveStore.storageSpace);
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

  RoomAudioChannel _createAudioChannel() {
    return RoomAudioChannel(
      clips: widget.services.clips,
      phoneVoice: widget.services.phoneVoice,
      unrecordedClipIds: _prompts.unrecordedClipIds,
      onWordsProven: (ids) {
        for (final id in ids) {
          if (id.isNotEmpty) {
            TownA1Layer.recordWordMetInProgress(widget.services.progress, id);
          }
        }
      },
      onBeatStart: (beat, clipId, usingFallback) {
        if (!mounted) return;
        setState(() {
          if (clipId != null) _lastSpokenClipId = clipId;
          _showCaption();
        });
        final fallbackText = beat.fallbackText?.trim();
        if (usingFallback &&
            clipId != null &&
            fallbackText != null &&
            fallbackText.isNotEmpty) {
          _applyFallbackSubtitleText(fallbackText, clipId);
        }
      },
      onSequenceEnd: () {
        if (mounted) _scheduleCaptionAutoFade();
      },
    );
  }

  void _cancelRoomAudio() {
    _audio.cancel();
  }

  void _sayClip(
    String? clipId, {
    String? fallbackClipId,
    String? fallbackText,
    String? speakerId,
  }) {
    unawaited(
      _audio.say([
        RoomBeat(
          speakerId: speakerId,
          clipId: clipId,
          fallbackClipId: fallbackClipId,
          fallbackText: fallbackText,
        ),
      ]),
    );
  }

  /// One script call's lines, spoken one after another.
  void _sayRoomLines(List<RoomLine> lines) {
    unawaited(
      _audio.say([
        for (final line in lines)
          RoomBeat(
            speakerId: line.speakerId,
            text: line.text,
            clipId: line.clipId,
            fallbackText: line.text,
            provesWordIds: line.provesWordIds,
            onStart: () => _showRoomLine(line),
          ),
      ]),
    );
  }

  void _showRoomLine(RoomLine line) {
    if (!mounted) return;
    setState(() {
      _clearSelectedWordMeaning();
      _session.freeTapLabel = null;
      _session.speechFeedbackText = null;
      _session.lockedInteractionHint = null;
      _session.lastDialogueSpeakerId = line.speakerId;
      final spokenText = line.text;
      if (spokenText != null && spokenText.isNotEmpty) {
        if (line.speakerId == activeCompanionId) {
          _session.companionWarmActive = true;
          _session.companionPokeText = spokenText;
          _session.dialogueText = null;
        } else {
          _session.dialogueText = spokenText;
          _session.companionWarmActive = false;
          _session.companionPokeText = null;
        }
      }
      _showCaption();
    });
  }

  /// A finished quest: two rising notes, and its sentence for a moment. The
  /// screen redraws after the script call that reported it.
  void _showQuestDone(QuestCard card) {
    widget.services.clips
      ..tone(523.25, dur: 0.09, wave: 'sine', vol: 0.04)
      ..tone(659.25, at: 0.1, dur: 0.12, wave: 'sine', vol: 0.04);
    final sentence = widget.services.townPack?.signs[card.labelKey]?.trim();
    if (sentence == null || sentence.isEmpty) return;
    _questToastText = sentence;
    _questToastTimer?.cancel();
    _questToastTimer = Timer(TownMotion.questToastDisplay, () {
      if (!mounted) return;
      setState(() => _questToastText = null);
    });
  }

  void _syncCompanionToRoomPlay(
    TownRoomVisualBundle bundle, {
    bool snap = false,
  }) {
    if (_roomHost == null) return;
    final placed = _npc.syncToSpot(
      bundle,
      _companionView?.spotId,
      (spotId) =>
          bundle.scene3d?.roomSafeSpots[spotId] ?? bundle.layout.spots[spotId],
      snap: snap,
      reduceMotion: widget.services.reduceMotion,
    );
    if (placed || (!snap && _npc.position != null)) return;
    final pack = widget.services.townPack;
    final companion = pack != null ? _activeCompanionNpc(pack) : null;
    if (companion == null) return;
    final homeSpot = TownA1Layer.companionHomeSpot(
      bundle.layout,
      companion,
      _actors.playerPos,
    );
    _npc.placeAt(bundle.runtime.clampToWalkable(homeSpot.x, homeSpot.y));
  }

  Future<void> _handleOpenQuestSheet() async {
    final host = _roomHost;
    final pack = widget.services.townPack;
    if (host == null || pack == null) return;
    _idleNudge.reset();
    _clearSelectedWordMeaning();
    List<TownQuestCardItem> items() =>
        TownQuestCardItem.fromCards(host.script.quests, pack);
    await showTownQuestSheet(
      context,
      items: items(),
      script: pack.language.script,
      dir: pack.language.direction.textDirection,
      locale: Locale(pack.language.code),
      onTapWord: _handleTapSubtitleWord,
      itemIcons: _bundle?.itemSprites,
      selectedWordMeaningListenable: _selectedWordMeaningNotifier,
      itemsListenable: host,
      itemsBuilder: items,
    );
  }

  /// Runs one tap on the room script and redraws what it changed. A sparkle
  /// (when [sparkle] asks for one) says something really happened: only when
  /// [act] answers true.
  void _actInRoom(
    bool Function(RoomScriptHost host) act, {
    bool sparkle = false,
    String? sparkleAt,
    bool canSetState = true,
  }) {
    final host = _roomHost;
    final bundle = _bundle;
    if (host == null || bundle == null) return;
    _idleNudge.reset();
    final changed = act(host);
    // A script door may have taken the kid out of this room.
    if (!identical(_roomHost, host)) return;
    _syncCompanionToRoomPlay(bundle);
    void apply() {
      if (changed && sparkle) {
        if (sparkleAt != null) _session.lastReactedTouchAreaId = sparkleAt;
        _session.sparkleTicks = widget.services.reduceMotion ? 0 : 10;
      }
      _refreshA1UnlockCache();
      _renderCurrentFrame(notifyPaint: canSetState);
    }

    if (canSetState) {
      setState(apply);
    } else {
      apply();
    }
  }

  /// The kid has arrived at a script target: a seat or a prop.
  void _handleRoomPlayAct(RoomTapBound tap) => _actInRoom(
    (h) => tap is RoomTapSeat
        ? h.tapChair(tap.target.id)
        : h.tapProp(tap.target.id),
    sparkle: true,
    sparkleAt: tap.touchAreaId,
  );

  void _enterDoorway(TownRoomDoorway doorway) {
    final snapshot = _snapshot;
    if (snapshot == null) return;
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

  void _handleTouchAreaOrItemTap({
    required String touchAreaId,
    String? itemId,
  }) {
    final engine = widget.services.townEngine;
    final snapshot = _snapshot;
    final pack = widget.services.townPack;
    if (engine == null || snapshot == null || pack == null) return;

    _clearSelectedWordMeaning();

    final prompt = effectiveActivePrompt;
    if (prompt != null &&
        prompt.kind == TownPromptKind.listening &&
        itemId != null) {
      _answers.handleListeningPick(itemId);
      return;
    }

    _session.lockedInteractionHint = null;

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
        _roomHost == null &&
        prompt == null &&
        isA1KidMode &&
        companion != null &&
        item != null &&
        !isClosetProp &&
        !openShopFromRegister &&
        item.level == CefrLevel.a1 &&
        !TownA1Layer.isItemMetInProgress(widget.services.progress, item);

    if (canTeacherGuide &&
        _prompts.guidanceBeat?.mode == TownA1TeachingMode.introduce &&
        _prompts.guidanceBeat?.targetItemId == item.id &&
        _prompts.guidanceBeat!.isWordModeled &&
        _prompts.introducedItemIds.contains(item.id)) {
      _session.lastReactedTouchAreaId = touchAreaId;
      _session.sparkleTicks = widget.services.reduceMotion ? 0 : 12;
      _lastTappedClosetProp = false;
      TownA1Layer.recordWordMetInProgress(widget.services.progress, item.id);
      _prompts.sessionRecheckIds.add(item.id);
      _prompts.metPropsSinceLastAsk++;
      widget.services.clips.tone(659.25, dur: 0.1, wave: 'sine', vol: 0.05);

      final cheerRule = TownA1Teacher.selectFeedbackRule(
        pack: pack,
        speaker: companion,
        event: 'speech_accepted',
        itemId: item.id,
        unrecordedClipIds: _prompts.unrecordedClipIds,
        lineDeck: _prompts.lineDeck,
        activeStageOrder: stageOrder,
      );
      final cheerClipId =
          (cheerRule?.clipId != null &&
              TownA1Teacher.isClipRecorded(
                pack,
                cheerRule!.clipId,
                unrecordedClipIds: _prompts.unrecordedClipIds,
              ))
          ? cheerRule.clipId
          : null;

      final askTarget = (_prompts.metPropsSinceLastAsk >= 2 && bundle != null)
          ? _prompts.nextInRoomReview(
              pack,
              snapshot,
              bundle.layout,
              progress: widget.services.progress,
              nowMs: widget.services.clock.nowMs,
            )
          : null;
      if (_prompts.metPropsSinceLastAsk >= 2 && askTarget != null) {
        _prompts.metPropsSinceLastAsk = 0;
        if (cheerClipId != null && cheerClipId.isNotEmpty) {
          _teacher.startTeacherListeningPrompt(
            pack: pack,
            targetItem: askTarget.item,
            isIntro: false,
            progressKey: askTarget.progressKey,
            playClip: false,
          );
          final active = _prompts.localPrompt;
          unawaited(
            _audio.say([
              RoomBeat(clipId: cheerClipId),
              if (active != null)
                RoomBeat(
                  clipId: active.clipId,
                  fallbackClipId: RoomPromptController.promptFallbackClipId(
                    active,
                    askTarget.item,
                  ),
                  fallbackText: TownA1Teacher.spokenItemLabel(askTarget.item),
                ),
            ]),
          );
        } else {
          _teacher.startTeacherListeningPrompt(
            pack: pack,
            targetItem: askTarget.item,
            isIntro: false,
            progressKey: askTarget.progressKey,
          );
        }
        _idleNudge.reset();
        return;
      }

      final nextProp = bundle != null
          ? TownA1Teacher.nextUnmetRoomItem(
              pack: pack,
              layout: bundle.layout,
              progress: widget.services.progress,
              introducedItemIds: _prompts.introducedItemIds,
              preferUnintroduced: true,
              avoidDoorwayOverlap: true,
            )
          : null;

      if (nextProp != null && bundle != null) {
        _prompts.introducedItemIds.add(nextProp.id);
        _leadCompanionToTarget(bundle: bundle, targetItemId: nextProp.id);
        final nextIntro = TownA1Teacher.buildIntroduceBeat(
          pack: pack,
          companion: companion,
          layout: bundle.layout,
          targetItem: nextProp,
          unrecordedClipIds: _prompts.unrecordedClipIds,
          lineDeck: _prompts.lineDeck,
          activeStageOrder: stageOrder,
        );
        final cheerText = cheerRule?.template ?? '';
        final showText = cheerText.isNotEmpty ? cheerText : nextIntro.text;
        final hasCheer = cheerClipId != null && cheerClipId.isNotEmpty;
        final hasIntroClip =
            nextIntro.clipId != null && nextIntro.clipId!.isNotEmpty;
        if (hasCheer && hasIntroClip) {
          unawaited(
            _audio.say([
              RoomBeat(clipId: cheerClipId),
              RoomBeat(
                clipId: nextIntro.clipId,
                fallbackClipId: nextProp.forms['clipId'],
                fallbackText: TownA1Teacher.spokenItemLabel(nextProp),
                guard: () => mounted && effectiveActivePrompt == null,
                onStart: () {
                  if (!mounted) return;
                  setState(() {
                    _prompts.guidanceBeat = nextIntro;
                    _session.companionWarmActive = nextIntro.text.isNotEmpty;
                    _session.companionPokeText = nextIntro.text.isNotEmpty
                        ? nextIntro.text
                        : null;
                    _renderCurrentFrame(notifyPaint: true);
                  });
                },
              ),
            ]),
          );
        } else if (hasCheer) {
          _sayClip(cheerClipId);
        } else if (hasIntroClip) {
          _sayClip(
            nextIntro.clipId,
            fallbackClipId: nextProp.forms['clipId'],
            fallbackText: TownA1Teacher.spokenItemLabel(nextProp),
          );
        }
        setState(() {
          _prompts.guidanceBeat = !hasCheer
              ? nextIntro
              : TownA1GuidanceBeat(
                  mode: TownA1TeachingMode.introduce,
                  text: showText,
                  clipId: nextIntro.clipId,
                  targetItemId: nextProp.id,
                  isRoomGreeting: false,
                  isWordModeled: false,
                );
          final display = _prompts.guidanceBeat!.text;
          _session.companionWarmActive = display.isNotEmpty;
          _session.companionPokeText = display.isNotEmpty ? display : null;
          _session.lastDialogueSpeakerId = companion.id;
          _session.freeTapLabel = null;
          _session.dialogueText = null;
          _session.speechFeedbackText = null;
          _refreshA1UnlockCache();
          _renderCurrentFrame(notifyPaint: true);
        });
        _idleNudge.reset();
        return;
      }

      _prompts.metPropsSinceLastAsk = 0;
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
        _prompts.beckoningActive = true;
      }
      final beckonRule = (nextDoorway != null && bundle != null)
          ? TownA1Teacher.selectBeckonOrMoveRule(
              pack: pack,
              speaker: companion,
              room: bundle.layout,
              unrecordedClipIds: _prompts.unrecordedClipIds,
              lineDeck: _prompts.lineDeck,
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
      _prompts.comeCueIntroduced = introducesCome;
      if (cheerClipId != null && cheerClipId.isNotEmpty) {
        if (hasBeckonClip) {
          unawaited(
            _audio.say([
              RoomBeat(clipId: cheerClipId),
              RoomBeat(
                clipId: beckonRule.clipId,
                guard: () => mounted && effectiveActivePrompt == null,
              ),
            ]),
          );
        } else {
          _sayClip(cheerClipId);
        }
      } else if (hasBeckonClip) {
        _sayClip(beckonRule.clipId);
      }
      setState(() {
        _prompts.guidanceBeat = TownA1GuidanceBeat(
          mode: TownA1TeachingMode.needGuidance,
          text: endText,
          clipId: cheerClipId ?? beckonRule?.clipId,
          targetDoorwayId: nextDoorway,
          isRoomGreeting: false,
          introducesComeVerb: introducesCome,
        );
        _session.companionWarmActive = endText.isNotEmpty;
        _session.companionPokeText = endText.isNotEmpty ? endText : null;
        _session.lastDialogueSpeakerId = companion.id;
        _session.freeTapLabel = null;
        _session.dialogueText = null;
        _session.speechFeedbackText = null;
        _refreshA1UnlockCache();
        _renderCurrentFrame(notifyPaint: true);
      });
      _idleNudge.reset();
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
      unrecordedClipIds: _prompts.unrecordedClipIds,
    );

    TownA1GuidanceBeat? introBeat;
    if (canTeacherGuide && isAskableProp) {
      _prompts.introducedItemIds.add(item.id);
      introBeat = TownA1Teacher.buildIntroduceBeat(
        pack: pack,
        companion: companion,
        layout: bundle.layout,
        targetItem: item,
        unrecordedClipIds: _prompts.unrecordedClipIds,
        lineDeck: _prompts.lineDeck,
        activeStageOrder: stageOrder,
      );
    } else if (item != null &&
        isA1KidMode &&
        TownA1Layer.isItemMetInProgress(widget.services.progress, item)) {
      echo = TownA1Teacher.spokenItemLabel(item);
      _prompts.lineDeck.recordSpoken(echo);
    }

    final itemLabel = item != null ? TownA1Teacher.spokenItemLabel(item) : null;
    final hasIntroClip =
        introBeat != null &&
        introBeat.text != itemLabel &&
        introBeat.text != item?.lemma &&
        introBeat.clipId != null &&
        introBeat.clipId!.isNotEmpty;
    if (hasIntroClip) {
      _sayClip(
        introBeat.clipId,
        fallbackClipId: clipId ?? item?.forms['clipId'],
        fallbackText: itemLabel,
      );
    } else {
      _sayClip(
        introBeat?.clipId ?? clipId,
        fallbackClipId: item?.forms['clipId'],
        fallbackText: itemLabel,
      );
    }

    setState(() {
      _session.lastReactedTouchAreaId = touchAreaId;
      _session.sparkleTicks = widget.services.reduceMotion ? 0 : 12;
      _lastTappedClosetProp = isClosetProp;
      if (openShopFromRegister) {
        _itemsDrawerOpen = true;
      }
      if (introBeat != null) {
        _prompts.guidanceBeat = introBeat;
        if (introBeat.text != itemLabel &&
            introBeat.text != item?.lemma &&
            introBeat.text.isNotEmpty) {
          _session.freeTapLabel = null;
          _session.dialogueText = null;
          _session.speechFeedbackText = null;
          _session.companionWarmActive = true;
          _session.companionPokeText = introBeat.text;
          _session.lastDialogueSpeakerId = companion!.id;
        } else {
          _session.freeTapLabel = echo ?? itemLabel;
          _session.dialogueText = null;
          _session.speechFeedbackText = null;
          _session.companionWarmActive = false;
          _session.companionPokeText = null;
          _session.lastDialogueSpeakerId = null;
        }
      } else {
        _session.freeTapLabel = echo;
        if (prompt == null) {
          _session.dialogueText = null;
          _session.speechFeedbackText = null;
          _session.companionWarmActive = false;
          _session.companionPokeText = null;
          _session.lastDialogueSpeakerId = null;
        }
      }
      _renderCurrentFrame(notifyPaint: true);
    });
    _idleNudge.reset();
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
      unrecordedClipIds: _prompts.unrecordedClipIds,
    );
    if (ids.isEmpty) return;
    unawaited(
      widget.services.clips.preload(ids).then((failed) {
        if (!mounted || failed.isEmpty) return;
        _prompts.unrecordedClipIds.addAll(failed);
      }),
    );
  }

  void _applyFallbackSubtitleText(String text, String clipId) {
    if (!mounted) return;
    setState(() {
      if (_prompts.localPrompt != null) {
        _prompts.localPrompt = TownActivePrompt(
          kind: _prompts.localPrompt!.kind,
          speakerId: _prompts.localPrompt!.speakerId,
          text: text,
          clipId: clipId,
          dueWordId: _prompts.localPrompt!.dueWordId,
          options: _prompts.localPrompt!.options,
          allowQuietBubbles: _prompts.localPrompt!.allowQuietBubbles,
        );
      }
      if (_prompts.guidanceBeat != null) {
        _prompts.guidanceBeat = TownA1GuidanceBeat(
          mode: _prompts.guidanceBeat!.mode,
          text: text,
          clipId: clipId,
          targetItemId: _prompts.guidanceBeat!.targetItemId,
          targetDoorwayId: _prompts.guidanceBeat!.targetDoorwayId,
          activeNeed: _prompts.guidanceBeat!.activeNeed,
          isRoomGreeting: _prompts.guidanceBeat!.isRoomGreeting,
          introducesComeVerb: _prompts.guidanceBeat!.introducesComeVerb,
          isWordModeled: _prompts.guidanceBeat!.isWordModeled,
        );
      }
      if (_session.companionPokeText != null) {
        _session.companionPokeText = text;
      }
      if (_session.dialogueText != null) {
        _session.dialogueText = text;
      }
      if (_session.freeTapLabel != null) {
        _session.freeTapLabel = text;
      }
      _renderCurrentFrame(notifyPaint: true);
    });
  }

  void _handleTapNpc(String npcId) {
    _dispatchTapNpc(npcId, canSetState: true);
  }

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
    if (_roomHost != null) {
      _session.lastDialogueSpeakerId = npcId;
      _actInRoom((h) => h.tapNpc(npcId), canSetState: canSetState);
      return;
    }
    _idleNudge.reset();

    _clearSelectedWordMeaning();
    _lastTappedClosetProp = false;
    _lastTappedBedTouchAreaId = null;
    _session.freeTapLabel = null;
    _session.lastDialogueSpeakerId = npcId;

    final companionId = activeCompanionId;
    if (companionId != null && npcId == companionId && pack != null) {
      _npc.target = null;
      final companion = pack.npcs[companionId];
      final activePrompt = effectiveActivePrompt;
      if (activePrompt != null) {
        widget.services.clips.tone(523.25, dur: 0.08, wave: 'sine', vol: 0.04);
        final targetItem = activePrompt.dueWordId != null
            ? pack.items[activePrompt.dueWordId!]
            : null;
        _sayClip(
          activePrompt.clipId,
          fallbackClipId: RoomPromptController.promptFallbackClipId(
            activePrompt,
            targetItem,
          ),
        );
        _session.lockedInteractionHint = null;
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
        _sayClip(
          enginePrompt.clipId,
          fallbackClipId: RoomPromptController.promptFallbackClipId(
            enginePrompt,
            targetItem,
          ),
        );
        _snapshot = engine.state;
        _prompts.guidanceBeat = null;
        _session.dialogueText = enginePrompt.text;
        _session.speechFeedbackText = null;
        _session.heldCorrectionItemId = null;
        _session.companionWarmActive = false;
        _session.companionPokeText = null;
        if (canSetState) {
          setState(() => _renderCurrentFrame(notifyPaint: true));
        } else {
          _renderCurrentFrame(notifyPaint: false);
        }
        return;
      }

      _snapshot = engine.state;
      if (companion != null) {
        _mamaBeats.advanceMamaTeacherBeat(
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
      _session.lockedInteractionHint = null;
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
      if (isA1KidMode &&
          npc != null &&
          RoomTeacherGuidance.familyRoles.contains(npc.role)) {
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
          _prompts.sessionRecheckIds.add('phrase_hello');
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
            _prompts.sessionRecheckIds.add(familyItemId);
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
          unrecordedClipIds: _prompts.unrecordedClipIds,
          lineDeck: _prompts.lineDeck,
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
    _sayClip(
      clipId ?? activePrompt?.clipId,
      fallbackClipId: RoomPromptController.promptFallbackClipId(
        activePrompt,
        targetItem,
      ),
    );

    _snapshot = engine.state;
    _session.dialogueText = line;
    _session.speechFeedbackText = null;
    _session.heldCorrectionItemId = null;
    _session.companionWarmActive = false;
    _session.companionPokeText = null;
    _session.lockedInteractionHint = null;
    if (canSetState) {
      setState(() {
        _renderCurrentFrame(notifyPaint: true);
      });
    } else {
      _renderCurrentFrame(notifyPaint: false);
    }
  }

  void _handleRepeat() {
    final engine = widget.services.townEngine;
    final pack = widget.services.townPack;
    if (engine == null) return;
    if (_snapshot?.activePrompt == null && _prompts.localPrompt != null) {
      final prompt = _prompts.localPrompt!;
      final targetItem = (prompt.dueWordId != null && pack != null)
          ? pack.items[prompt.dueWordId!]
          : null;
      _sayClip(
        prompt.clipId,
        fallbackClipId: RoomPromptController.promptFallbackClipId(
          prompt,
          targetItem,
        ),
      );
      return;
    }
    if (effectiveActivePrompt == null &&
        _lastSpokenClipId != null &&
        _lastSpokenClipId!.isNotEmpty) {
      final activeItemId = _prompts.guidanceBeat?.targetItemId;
      final targetItem = (activeItemId != null && pack != null)
          ? pack.items[activeItemId]
          : null;
      _sayClip(_lastSpokenClipId, fallbackClipId: targetItem?.forms['clipId']);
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
    _sayClip(
      clipId,
      fallbackClipId: RoomPromptController.promptFallbackClipId(
        prompt,
        targetItem,
      ),
    );
  }

  void _handleWalkAway() {
    _cancelRoomAudio();
    _captionFadeTimer?.cancel();
    _speech.cancel();
    final engine = widget.services.townEngine;
    engine?.dispatch(const WalkAway());
    setState(() {
      _activeArrivalPlan = null;
      _prompts.guidanceBeat = null;
      _prompts.beckoningActive = false;
      _prompts.comeCueIntroduced = false;
      _prompts.guidedFaceItemId = null;
      _prompts.clearLocalPrompt();
      _session.companionWarmActive = false;
      _session.companionPokeText = null;
      _session.lockedInteractionHint = null;
      _session.dialogueText = null;
      _session.speechFeedbackText = null;
      _session.lastDialogueSpeakerId = null;
      _lastSpokenClipId = null;
      _clearSelectedWordMeaning();
      _lastTappedClosetProp = false;
      _lastTappedBedTouchAreaId = null;
      _session.heldCorrectionItemId = null;
      _session.counterPlacedItemId = null;
      _session.previewedQuietOptionId = null;
      _session.micState = NocheMicState.ready;
      _renderCurrentFrame(notifyPaint: true);
    });
    _idleNudge.reset();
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
    _cancelRoomAudio();
    _idleNudge.cancel();
    _captionFadeTimer?.cancel();
    _speech.cancel();
    engine.dispatch(const SleepAtHome());
    _sleepTransitionTimer?.cancel();
    setState(() {
      _snapshot = engine.state;
      _sleepTransitionActive = true;
      _prompts.guidanceBeat = null;
      _prompts.lastAutoGreetedRoomKey = null;
      _prompts.beckoningActive = false;
      _prompts.comeCueIntroduced = false;
      _prompts.metPropsSinceLastAsk = 0;
      _prompts.guidedFaceItemId = null;
      _prompts.clearLocalPrompt();
      _session.freeTapLabel = null;
      _session.dialogueText = null;
      _session.speechFeedbackText = null;
      _shopFeedbackText = null;
      _session.lastDialogueSpeakerId = null;
      _lastSpokenClipId = null;
      _clearSelectedWordMeaning();
      _lastTappedClosetProp = false;
      _lastTappedBedTouchAreaId = null;
      _session.heldCorrectionItemId = null;
      _session.counterPlacedItemId = null;
      _session.previewedQuietOptionId = null;
      _activeArrivalPlan = null;
      _session.sparkleTicks = 0;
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
      _idleNudge.reset();
    });
  }

  void _clearSelectedWordMeaning() {
    _wordLookupGeneration++;
    _selectedWordMeaning = null;
    _selectedWordMeaningNotifier.value = null;
  }

  String? _toggleSelectedWordMeaning(String gloss) {
    final nextGloss = (_selectedWordMeaning == gloss) ? null : gloss;
    setState(() {
      _selectedWordMeaning = nextGloss;
      _selectedWordMeaningNotifier.value = nextGloss;
    });
    return nextGloss;
  }

  void _handleTapSubtitleWord(
    String rawWord, {
    String? fullSubtitle,
    int? wordIndex,
  }) {
    final pack = widget.services.townPack;
    if (pack == null) return;
    final gen = ++_wordLookupGeneration;
    final item = TownWordLookup.forPack(pack)
        .lookup(rawWord, fullSubtitle: fullSubtitle, wordIndex: wordIndex);
    final packMeaning = item != null
        ? TownA1Layer.meaningForItem(item)?.trim()
        : null;
    final clipId = item?.forms['clipId']?.trim();

    if (item != null && packMeaning != null && packMeaning.isNotEmpty) {
      if (clipId != null && clipId.isNotEmpty) {
        unawaited(_audio.sayWordGloss(clipId));
      }
      _toggleSelectedWordMeaning(
        TownWording.wordMeaningGloss(item.lemma, packMeaning),
      );
      return;
    }

    final stripped = TownWordLookup.stripSurroundingPunctuation(rawWord);
    final displayWord = stripped.isNotEmpty ? stripped : rawWord.trim();
    if (displayWord.isEmpty) {
      setState(_clearSelectedWordMeaning);
      return;
    }

    final dict = TownWordLookup.dictionaryForPack(
      pack,
      widget.services.dictionary,
    );
    if (dict == null) {
      if (clipId != null && clipId.isNotEmpty) {
        unawaited(_audio.sayWordGloss(clipId));
      }
      _toggleSelectedWordMeaning(
        TownWording.wordNotInDictionaryGloss(displayWord),
      );
      return;
    }

    unawaited(
      _resolveWordFromDictionary(
        gen: gen,
        dict: dict,
        pack: pack,
        displayWord: displayWord,
        clipId: clipId,
      ),
    );
  }

  Future<void> _resolveWordFromDictionary({
    required int gen,
    required WordDictionary dict,
    required TownPack pack,
    required String displayWord,
    required String? clipId,
  }) async {
    List<DictionaryMeaning> meanings;
    try {
      meanings = await dict.lookup(displayWord);
    } on Object {
      meanings = const <DictionaryMeaning>[];
    }
    if (!mounted || _wordLookupGeneration != gen) return;

    final foundGloss = TownWordLookup.formatDictionaryGloss(meanings);
    if (foundGloss != null) {
      final nextGloss = _toggleSelectedWordMeaning(foundGloss);
      if (nextGloss != null) {
        unawaited(
          _audio.sayWordGlossWithFallback(
            clipId,
            fallbackText: displayWord,
            locale: pack.language.recognitionLocale,
          ),
        );
      } else {
        _audio.stopWordGloss();
      }
      return;
    }

    if (clipId != null && clipId.isNotEmpty) {
      unawaited(_audio.sayWordGloss(clipId));
    }
    _toggleSelectedWordMeaning(
      TownWording.wordNotInDictionaryGloss(displayWord),
    );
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
              ? (pad.top + 8 + _topHudHeight + 4 + (displayH - availH) * 0.5) /
                    stageScale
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
            localRecheckIds: _prompts.sessionRecheckIds,
            unlockedStages: _unlockedStages,
            suppressBillsNeed: kidMode,
          );
          final hasRecheckDue =
              kidMode &&
              TownA1Layer.nextSessionRecheckItem(
                    pack: pack,
                    progress: widget.services.progress,
                    localRecheckIds: _prompts.sessionRecheckIds,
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

          final host = _roomHost;
          final questCard = _activeQuestCard;
          final presentNpcs = TownA1Layer.npcsForRoom(
            pack: pack,
            snapshot: snapshot,
            layout: bundle.layout,
            isA1KidMode: kidMode,
            lifeStage: _resolvedLifeStage(),
            worldFlags: _cachedSave?.worldFlags ?? const {},
          );
          final presentIds = {for (final n in presentNpcs) n.id};
          final extraGuests = _scriptGuestIds
              .where((id) => !presentIds.contains(id))
              .length;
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
                  : _session.lastDialogueSpeakerId);
          final rawSpeakerName = speakerId != null
              ? pack.npcs[speakerId]?.name
              : null;
          final speakerName = host != null && rawSpeakerName != null
              ? rawSpeakerName.split(' (').first.trim()
              : rawSpeakerName;

          final held = host?.script.heldItem;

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
          final showClosetAction =
              isHome && _lastTappedClosetProp && widget.onOpenCloset != null;
          final hasBottomOverlay =
              _itemsDrawerOpen ||
              held != null ||
              TownSubtitleBar.willRenderContent(
                learnerLevel: snapshot.learnerLevel,
                quietMode: _session.quietMode,
                prompt: prompt,
                freeTapLabel: _session.freeTapLabel,
                dialogueText: _session.dialogueText,
                speechFeedbackText: _session.speechFeedbackText,
                companionWarmReaction: isCompanionWarmReactionActive,
                companionWarmText: _session.companionPokeText,
                lockedInteractionHint: _session.lockedInteractionHint,
                showClosetAction: showClosetAction,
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

          double panXFor(double maxPanX) => computeRoomPanX(
            bundle: bundle,
            maxPanX: maxPanX,
            isListeningPrompt: isListeningPrompt,
            playerX: _actors.playerX,
            hasManualPan: _hasManualPan,
            manualPanX: _manualPanX,
          );

          final stageWidget = _buildStage(
            scene: RoomStageScene(
              snapshot: snapshot,
              pack: pack,
              bundle: bundle,
              locale: locale,
              isListeningPrompt: isListeningPrompt,
              topNeed: _displayedTopNeed,
            ),
            geometry: RoomStageGeometry(
              availW: availW,
              availH: availH,
              displayW: displayW,
              displayH: displayH,
              padTop: pad.top,
              bottomOverlayClearY: bottomOverlayClearY,
              topHudClearPicY: topHudClearPicY,
            ),
            panXFor: panXFor,
          );

          final cues = RoomHudCues(
            hasArrivalPlan: _activeArrivalPlan != null,
            showDueCue: showDueCue,
            showGrowUpCue: showGrowUpCue,
          );

          return Stack(
            fit: StackFit.expand,
            children: [
              RoomStagePan(
                availW: availW,
                availH: availH,
                displayW: displayW,
                displayH: displayH,
                repaint: _repaint,
                panX: () => panXFor(maxPanX),
                onDragSideways: maxPanX > 0.5 && !bundle.is3dRoom
                    ? (dx) {
                        final currentPanX = panXFor(maxPanX);
                        setState(() {
                          _manualPanX = (currentPanX + dx).clamp(
                            -maxPanX,
                            maxPanX,
                          );
                          _hasManualPan = true;
                        });
                      }
                    : null,
                onPan3d: bundle.is3dRoom && _camera.zoom == 2
                    ? (delta) {
                        _camera.dragBy(
                          screenDx: delta.dx,
                          screenDy: delta.dy,
                          displayW: displayW,
                          cam: _cam,
                        );
                        // The sign overlay is placed at build time.
                        setState(() => _renderCurrentFrame(notifyPaint: true));
                      }
                    : null,
                stage: stageWidget,
              ),
              RoomHudLayer(
                padTop: pad.top,
                reduceMotion: widget.services.reduceMotion,
                status: RoomHudStatus(
                  snapshot: snapshot,
                  isHome: isHome,
                  itemsDrawerOpen: _itemsDrawerOpen,
                  actionableNeeds: [
                    for (final b in actionableNeedBadges)
                      (area: b.area, severity: b.severity),
                  ],
                  selectedNeed: _prompts.guidanceBeat?.activeNeed,
                  showActiveQuietToggle: _session.quietMode && !isSpeakingTurn,
                ),
                cues: cues,
                text: RoomHudText(
                  pack: pack,
                  dir: dir,
                  locale: locale,
                  questCard: questCard,
                  questToastText: _questToastText,
                  roomTitleText: _roomTitleText,
                  roomTitleVisible: _roomTitleVisible,
                  roomTitleMounted: _roomTitleMounted,
                ),
                actions: RoomHudActions(
                  onTapNeedBadge: _guidance.handleTapNeedBadge,
                  onToggleQuietMode: _speech.toggleQuietMode,
                  onToggleItemsDrawer: _toggleItemsDrawer,
                  onOpenMap: widget.onOpenMap,
                  onOpenQuestSheet: _handleOpenQuestSheet,
                  onStartDueReview: _teacher.handleStartA1DueReview,
                  onGrowUp: widget.onRequestGrowUp,
                  onRoomTitleFadeEnd: _handleRoomTitleFadeEnd,
                ),
              ),
              if (bundle.is3dRoom)
                RoomCameraControlsLayer(
                  top: pad.top + cues.cameraControlsTop,
                  cameraZoom: _camera.zoom,
                  onOrbitCorner: cycleRoomCorner,
                  onToggleZoom: toggleCameraZoom,
                ),
              if (_itemsDrawerOpen)
                RoomItemsDrawerLayer(
                  bottom: pad.bottom + 12,
                  maxHeight: maxH * 0.42,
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
                  onClose: _closeItemsDrawer,
                )
              else
                RoomSubtitleLayer(
                  bottom: subtitleBottom,
                  pack: pack,
                  dir: dir,
                  locale: locale,
                  held: held,
                  status: RoomSubtitleStatus(
                    learnerLevel: snapshot.learnerLevel,
                    quietMode: _session.quietMode,
                    micState: _session.micState,
                    previewedQuietOptionId: _session.previewedQuietOptionId,
                    captionVisible: _captionVisible,
                    captionMounted: _captionMounted,
                    captionFadeDuration: widget.services.reduceMotion
                        ? Duration.zero
                        : TownMotion.captionFade,
                    showClosetAction: showClosetAction,
                    closetActionOuterKey: TownEntryScreen.closetButtonKey,
                  ),
                  lines: RoomSubtitleLines(
                    prompt: prompt,
                    speakerName: speakerName,
                    showInlineSpeaker: speakingNpcCount >= 2,
                    freeTapLabel: _session.freeTapLabel,
                    dialogueText: _session.dialogueText,
                    speechFeedbackText: _session.speechFeedbackText,
                    companionWarmReaction: isCompanionWarmReactionActive,
                    companionWarmText: _session.companionPokeText,
                    lockedInteractionHint: _session.lockedInteractionHint,
                    selectedWordMeaning: _selectedWordMeaning,
                    fallbackListeningOptions: fallbackListeningOptions,
                  ),
                  actions: RoomSubtitleActions(
                    onDrinkHeld: () =>
                        _actInRoom((h) => h.drinkHeld(), sparkle: true),
                    onPutDownHeld: () =>
                        _actInRoom((h) => h.putDownHeld(), sparkle: true),
                    onCaptionFadeEnd: _handleCaptionFadeEnd,
                    onTapWord: _handleTapSubtitleWord,
                    onWalkAway: _handleWalkAway,
                    onListeningPick: _answers.handleListeningPick,
                    onMicPressed:
                        (_session.micState == NocheMicState.ready ||
                            _session.micState == NocheMicState.notYet)
                        ? _speech.handleMicPressed
                        : null,
                    onToggleQuietMode: _speech.toggleQuietMode,
                    onPreviewQuietOption: _speech.previewQuietOption,
                    onConfirmQuietOption: _speech.confirmQuietOption,
                    onOpenCloset: widget.onOpenCloset,
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  void _toggleItemsDrawer() {
    setState(() {
      _itemsDrawerOpen = !_itemsDrawerOpen;
      _shopFeedbackText = null;
    });
    if (_itemsDrawerOpen) {
      _idleNudge.cancel();
    } else {
      _idleNudge.reset();
    }
  }

  void _closeItemsDrawer() {
    setState(() {
      _itemsDrawerOpen = false;
      _shopFeedbackText = null;
    });
    _idleNudge.reset();
  }

  void _handleRoomTitleFadeEnd() {
    if (!mounted || _roomTitleVisible) return;
    setState(() => _roomTitleMounted = false);
  }

  void _handleCaptionFadeEnd() {
    if (!mounted || _captionVisible) return;
    setState(() => _captionMounted = false);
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
        cameraZoom: _camera.zoom,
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
    required RoomStageScene scene,
    required RoomStageGeometry geometry,
    required double Function(double maxPanX) panXFor,
  }) => RoomStageView(
    scene: scene,
    geometry: geometry,
    picture: RoomStagePicture(
      pixels: _displayPixels,
      frame: _frame,
      cam: _cam,
      repaint: _repaint,
      cornerFadeOpacity: _cornerFadeOpacity,
      reduceMotion: widget.services.reduceMotion,
    ),
    live: RoomStageLive(
      frame: () => _frame,
      cam: () => _cam,
      corner: () => _activeCorner,
      panX: panXFor,
      topHudHeight: () => _topHudHeight,
      npcHitRects: () => _npcHitRects,
      npcDrawn: (id) => _npcDrawn[id],
      hiddenDoorwayIds: () =>
          _roomHost?.script.hiddenDoorwayIds ?? const <String>{},
      guidedDoorwayId: () => _guidedDoorwayId,
    ),
    taps: RoomStageTaps(
      onTapPixel: _handleTapPixel,
      onNpcTapDown: (at) => _pendingNpcOverlayTap = at,
      takeNpcTapDown: () {
        final at = _pendingNpcOverlayTap;
        _pendingNpcOverlayTap = null;
        return at;
      },
      onRoomTap: (tap) => _actors.dispatch(tap, scene.bundle),
    ),
    canOpenMap: widget.onOpenMap != null,
    sleepTransitionActive: _sleepTransitionActive,
  );
}
