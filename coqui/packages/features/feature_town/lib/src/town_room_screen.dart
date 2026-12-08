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
import 'package:feature_town/src/play/room_script_host.dart';
import 'package:feature_town/src/play/room_scripts.dart';
import 'package:feature_town/src/play/room_views.dart';
import 'package:feature_town/src/quests/town_quest_sheet.dart';
import 'package:feature_town/src/room/room_audio_channel.dart';
import 'package:feature_town/src/room/room_actors_controller.dart';
import 'package:feature_town/src/room/room_camera_controller.dart';
import 'package:feature_town/src/room/room_controls_layer.dart';
import 'package:feature_town/src/room/room_home_actions.dart';
import 'package:feature_town/src/room/room_hud_layer.dart';
import 'package:feature_town/src/room/room_idle_nudge.dart';
import 'package:feature_town/src/room/room_mama_beats.dart';
import 'package:feature_town/src/room/room_npc_routine.dart';
import 'package:feature_town/src/room/room_overlays.dart';
import 'package:feature_town/src/room/room_post_teacher_beat.dart';
import 'package:feature_town/src/room/room_prompt_controller.dart';
import 'package:feature_town/src/room/room_prop_taps.dart';
import 'package:feature_town/src/room/room_script_bridge.dart';
import 'package:feature_town/src/room/room_screen_host.dart';
import 'package:feature_town/src/room/room_session.dart';
import 'package:feature_town/src/room/room_speech_turn.dart';
import 'package:feature_town/src/room/room_stage_pan.dart';
import 'package:feature_town/src/room/room_stage_taps.dart' as stage_taps;
import 'package:feature_town/src/room/room_stage_view.dart';
import 'package:feature_town/src/room/room_teacher_answers.dart';
import 'package:feature_town/src/room/room_teacher_flow.dart';
import 'package:feature_town/src/room/room_teacher_guidance.dart';
import 'package:feature_town/src/room/room_voice_lines.dart';
import 'package:feature_town/src/room/room_word_meaning.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_a1_layer.dart';
import 'package:feature_town/src/town_a1_line_deck.dart';
import 'package:feature_town/src/town_a1_teacher.dart';
import 'package:feature_town/src/town_angled_prop_pack.dart';
import 'package:feature_town/src/town_entry_screen.dart';
import 'package:feature_town/src/town_point_pack_loader.dart';
import 'package:feature_town/src/town_room_art.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/town_room_visual_cache.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/town_save_store.dart';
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

  late final Ticker _ticker;
  StreamSubscription<TownSnapshot>? _snapshotSub;
  StreamSubscription<void>? _progressSub;

  TownSnapshot? _snapshot;
  CreatorSpritePack? _spritePack;
  CreatorSpritePack? _angledSpritePack;
  TownWorldSpritePack? _worldSprites;
  TownPointPack? _pointPack;
  TownAngledPropPack? _angledPropPack;
  TownRoomVisualBundle? _bundle;
  PpEngine? _ppEngine;
  String? _loadedRoomKey;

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
  @override
  Map<String, TownDrawnFigure> get npcDrawn => _npcDrawn;

  /// Where the people of the room can be tapped, in picture px.
  @override
  Map<String, TownPicRect> get npcHitRects => _npcHitRects;
  Set<String> _activeVisualFlags = const {};
  NeedArea? _displayedTopNeed;

  String? _currentRoomId;

  /// Pending doorway the player is currently walking toward before entering.
  TownRoomDoorway? get pendingDoorway => _actors.pendingDoorway;

  /// Doorway IDs temporarily disarmed until the player leaves their threshold.
  Set<String> get disarmedDoorwayIds =>
      Set.unmodifiable(_actors.disarmedDoorwayIds);

  int _animTick = 0;
  int _lastTickBucket = -1;

  /// The host running the current room's script (e.g. the porch in A1 Kid
  /// mode), else `null`.
  @override
  RoomScriptHost? get roomHost => _session.roomHost;

  /// The visible people the room script brings, besides the companion.
  List<String> get _scriptGuestIds {
    final script = _session.roomHost?.script;
    if (script == null) return const [];
    return [
      for (final v in script.npcs.values)
        if (v.npcId != script.companionId && v.visible) v.npcId,
    ];
  }

  /// The quest the top pill shows, in a scripted room with an open quest.
  QuestCard? get _activeQuestCard {
    final host = _session.roomHost;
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

  bool _frameCallbackScheduled = false;
  String? _handledArrivalPlanId;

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
  late final RoomWordMeaning _wordMeaning = RoomWordMeaning(this, _session);
  late final RoomVoiceLines _voice = RoomVoiceLines(
    this,
    _session,
    _wordMeaning,
  );
  late final RoomScriptBridge _bridge = RoomScriptBridge(
    this,
    _session,
    voice: _voice,
    wordMeaning: _wordMeaning,
    idleNudge: _idleNudge,
    npc: _npc,
    actors: _actors,
  );
  late final RoomPropTaps _propTaps = RoomPropTaps(
    this,
    _session,
    wordMeaning: _wordMeaning,
    answers: _answers,
    teacher: _teacher,
    idleNudge: _idleNudge,
    onSleepAtHome: () => _homeActions.handleSleepAtHome(),
  );
  late final RoomHomeActions _homeActions = RoomHomeActions(
    this,
    _session,
    voice: _voice,
    wordMeaning: _wordMeaning,
    speech: _speech,
    idleNudge: _idleNudge,
    propTaps: _propTaps,
    onDispatchTapNpc: (npcId, {required canSetState}) =>
        _stageTaps.dispatchTapNpc(npcId, canSetState: canSetState),
  );
  late final stage_taps.RoomStageTaps _stageTaps = stage_taps.RoomStageTaps(
    this,
    _session,
    bridge: _bridge,
    homeActions: _homeActions,
    wordMeaning: _wordMeaning,
    idleNudge: _idleNudge,
    mamaBeats: _mamaBeats,
    npc: _npc,
    actors: _actors,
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
  RoomAudioChannel get audio => _voice.audio;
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
      _voice.sayClip(
        id,
        fallbackClipId: fallbackClipId,
        fallbackText: fallbackText,
      );
  @override
  set snapshot(TownSnapshot? next) => _snapshot = next;
  @override
  Duration get idleNudgeDelay => widget.idleNudgeDelay;
  @override
  bool get isItemsDrawerOpen => _session.itemsDrawerOpen;
  @override
  String? get loadedRoomKey => _loadedRoomKey;
  @override
  Set<String> get unlockedStages => _unlockedStages;
  @override
  Map<String, Object?> get worldFlags =>
      _session.cachedSave?.worldFlags ?? const {};
  @override
  TownLifeStage resolvedLifeStage() => _resolvedLifeStage();
  @override
  TownNpc? activeCompanionNpc(TownPack pack) => _activeCompanionNpc(pack);
  @override
  void refreshA1UnlockCache() => _refreshA1UnlockCache();
  @override
  void syncCompanionToRoomPlay(TownRoomVisualBundle bundle) =>
      _bridge.syncCompanionToRoomPlay(bundle);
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
  @override
  void scheduleCaptionAutoFade() => _scheduleCaptionAutoFade();
  @override
  void cancelCaptionFade() => _captionFadeTimer?.cancel();
  @override
  void syncRoomAndRender({required bool notifyPaint}) =>
      _syncRoomAndRender(notifyPaint: notifyPaint);
  @override
  TownRoomLayout? resolveRoomLayout(TownSnapshot? snapshot, TownPack? pack) =>
      _resolveRoomLayout(snapshot, pack);
  @override
  bool isHomeBuilding(TownSnapshot snapshot, TownPack pack) =>
      _isHomeBuilding(snapshot, pack);
  @override
  VoidCallback? get onOpenMap => widget.onOpenMap;
  @override
  VoidCallback? get onOpenCloset => widget.onOpenCloset;
  @override
  Future<void> showQuestSheet(RoomScriptHost roomHost, TownPack pack) {
    List<TownQuestCardItem> items() =>
        TownQuestCardItem.fromCards(roomHost.script.quests, pack);
    return showTownQuestSheet(
      context,
      items: items(),
      script: pack.language.script,
      dir: pack.language.direction.textDirection,
      locale: Locale(pack.language.code),
      onTapWord: _wordMeaning.handleTapSubtitleWord,
      itemIcons: _bundle?.itemSprites,
      selectedWordMeaningListenable: _wordMeaning.selectedWordMeaningNotifier,
      itemsListenable: roomHost,
      itemsBuilder: items,
    );
  }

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
      save: _session.cachedSave,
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
    final flags = _session.cachedSave?.worldFlags ?? const <String, Object?>{};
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
    if (_session.roomHost != null) {
      return switch (_bridge.companionView?.pose) {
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
    if (_session.roomHost != null) {
      return _session.roomHost!.script.highlightTargetId;
    }
    final prompt = effectiveActivePrompt;
    if (prompt?.kind == TownPromptKind.speaking) {
      return prompt!.dueWordId;
    }
    if (prompt == null) {
      return _prompts.guidanceBeat?.targetItemId;
    }
    return null;
  }

  String? get _guidedDoorwayId => _session.roomHost != null
      ? null
      : (effectiveActivePrompt == null
            ? _prompts.guidanceBeat?.targetDoorwayId
            : null);

  /// Whether the companion is currently displaying a warm poke reaction.
  bool get isCompanionWarmReactionActive => _session.roomHost != null
      ? (_session.companionWarmActive ||
            _bridge.companionView?.pose == 'laughing')
      : _session.companionWarmActive;

  /// Current warm poke line shown for the companion, if any.
  String? get companionPokeText => _session.companionPokeText;

  /// Currently active prompt (engine-owned or local A1 rhythm prompt).
  @override
  TownActivePrompt? get effectiveActivePrompt => _session.roomHost != null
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
  bool get isSleepTransitionActive => _session.sleepTransitionActive;

  /// Scheduled visit plan that triggered an arrival encounter in this room.
  @override
  TownPlan? get activeArrivalPlan => _session.activeArrivalPlan;

  /// Current `frame: 2` rendered display pixel buffer (`0xAABBGGRR`).
  Uint32List get currentPixels => _displayPixels;

  /// Current 48 × 64 composited player sprite buffer (`0xAABBGGRR`).
  Uint32List get currentPlayerPixels => _playerPixels;

  /// Current [StoryFrame] dimensions and scale.
  @override
  StoryFrame get currentFrame => _frame;

  /// Current camera view `[x, y, w, h]` in picture coordinates.
  @override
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
      Set.unmodifiable(_session.activeHomeItemToggles);

  /// Current player position in picture coordinates.
  TownPoint get playerPosition => (x: _actors.playerX, y: _actors.playerY);

  /// Remaining sparkle reaction animation ticks.
  int get sparkleTicksRemaining => _session.sparkleTicks;

  /// Active 3D diorama camera corner (`se`, `sw`, `nw`, `ne`).
  @override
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
    _voice.audio = _voice.createAudioChannel();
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
      _homeActions.applyPlanArrivalEncounter(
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
      _voice.audio.dispose();
      _voice.audio = _voice.createAudioChannel();
    }
    if (!identical(oldWidget.services.dictionary, widget.services.dictionary)) {
      _wordMeaning.wordLookupGeneration++;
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
      _voice.lastPreloadedAudioKey = null;
      _prompts.lastAutoGreetedRoomKey = null;
      _prompts.guidanceBeat = null;
      _session.lastTappedClosetProp = false;
      _session.lastTappedBedTouchAreaId = null;
      _wordMeaning.clearSelectedWordMeaning();
      _session.dialogueText = null;
      _session.speechFeedbackText = null;
      _prompts.unrecordedClipIds.clear();
      final nextPack = widget.services.townPack;
      if (nextPack != null) {
        _prompts.unrecordedClipIds.addAll(
          TownA1Teacher.unrecordedManifestClipIds(nextPack),
        );
      }
      _session.roomHost?.dispose();
      _session.roomHost = null;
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
      _homeActions.applyPlanArrivalEncounter(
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
    _voice.audio.dispose();
    _idleNudge.cancel();
    _bridge.cancelQuestToast();
    _homeActions.cancelSleepTransition();
    _roomTitleTimer?.cancel();
    _captionFadeTimer?.cancel();
    _cornerFadeTimer?.cancel();
    _speech.cancel();
    _snapshotSub?.cancel();
    _progressSub?.cancel();
    _session.roomHost?.dispose();
    _wordMeaning.selectedWordMeaningNotifier.dispose();
    _ticker.dispose();
    _repaint.dispose();
    super.dispose();
  }

  void _refreshCachedSave() {
    _session.cachedSave = TownSaveStore.read(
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
      _voice.cancelRoomAudio();
      _actors.walkTarget = null;
      _actors.clearDoorwayState();
      _session.manualPanX = 0.0;
      _session.hasManualPan = false;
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
      _session.shopFeedbackText = null;
      _session.itemsDrawerOpen = false;
      _session.lastDialogueSpeakerId = null;
      _session.lastSpokenClipId = null;
      _wordMeaning.clearSelectedWordMeaning();
      _session.lastTappedClosetProp = false;
      _session.lastTappedBedTouchAreaId = null;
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
      if (_session.activeArrivalPlan?.buildingId != next.currentBuildingId) {
        _session.activeArrivalPlan = null;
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
        _wordMeaning.clearSelectedWordMeaning();
        _session.lastTappedClosetProp = false;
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
      _session.roomHost?.dispose();
      _session.roomHost = null;
      _bundle = null;
      _ppEngine = null;
      _loadedRoomKey = null;
      _currentRoomId = null;
      _actors.clearDoorwayState();
      _voice.lastPreloadedAudioKey = null;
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
      _session.roomHost?.dispose();
      _session.roomHost = null;
    } else if (_session.roomHost == null ||
        _session.roomHost!.script.roomId != nextScript.roomId) {
      _session.roomHost?.dispose();
      _session.roomHost = _bridge.createRoomHost(nextScript, pack);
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
      if (enteredRoomPlay) _session.roomHost?.enter();
      _syncCompanionInRoom(preserveExisting: keepScene);
    } else {
      if (enteredRoomPlay) _session.roomHost?.enter();
      _syncCompanionInRoom(preserveExisting: true);
    }

    final presentNpcs = TownA1Layer.npcsForRoom(
      pack: pack,
      snapshot: snapshot,
      layout: layout,
      isA1KidMode: isA1KidMode,
      lifeStage: _resolvedLifeStage(),
      worldFlags: _session.cachedSave?.worldFlags ?? const {},
    );
    final guestIds = _scriptGuestIds;
    final activeCompanion = _activeCompanionNpc(pack);
    final preloadKey =
        '${snapshot.currentBuildingId}:${layout.id}:${snapshot.timeBlock.name}:${snapshot.learnerLevel.name}:${presentNpcs.map((n) => n.id).join(',')}:${guestIds.join(',')}';
    if (_voice.lastPreloadedAudioKey != preloadKey) {
      _voice.lastPreloadedAudioKey = preloadKey;
      _voice.preloadRoomClips(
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
      worldFlags: _session.cachedSave?.worldFlags ?? const {},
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
    if (_session.roomHost != null) {
      _bridge.syncCompanionToRoomPlay(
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
      activeHomeItemToggles: _session.activeHomeItemToggles,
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
      activeHomeItemToggles: _session.activeHomeItemToggles,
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
      worldFlags: _session.cachedSave?.worldFlags ?? const {},
      corner: _activeCorner,
      roomScript: _session.roomHost?.script,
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
    isScriptDoorway: (id) => _bridge.doorTargetTouchId(id) != null,
    spotById: (id) => _bundle?.scene3d?.roomSafeSpots[id],
    turnCorner: _triggerCornerSwitch,
    requestRender: () => setState(() => _renderCurrentFrame(notifyPaint: true)),
    onTapAck: () =>
        widget.services.clips.tone(392.0, dur: 0.05, wave: 'sine', vol: 0.02),
    onPlayerMoved: (dest) => _stageTaps.onPlayerMoved(dest),
    onPropTap: (id, itemId) =>
        _propTaps.handleTouchAreaOrItemTap(touchAreaId: id, itemId: itemId),
    onNpcTap: (id) => _stageTaps.handleTapNpc(id),
    onScriptAct: (tap) => _bridge.handleRoomPlayAct(tap),
    onDrinkHeld: () => _bridge.actInRoom((h) => h.tapSelf(), sparkle: true),
    onFloorTap: ({required is3d, required walk}) =>
        _stageTaps.handleFloorTap(is3d: is3d, walk: walk),
    onDoorwayActivated: () {
      _wordMeaning.clearSelectedWordMeaning();
      _session.lastTappedClosetProp = false;
      _session.lastTappedBedTouchAreaId = null;
    },
    onScriptDoorReached: (door, {required react}) => _bridge.actInRoom(
      (h) => h.tapDoor(door.id),
      sparkle: react,
      sparkleAt: _bridge.doorTargetTouchId(door.id),
    ),
    onEnterDoorway: (door) => _bridge.enterDoorway(door),
  );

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

          final host = _session.roomHost;
          final questCard = _activeQuestCard;
          final presentNpcs = TownA1Layer.npcsForRoom(
            pack: pack,
            snapshot: snapshot,
            layout: bundle.layout,
            isA1KidMode: kidMode,
            lifeStage: _resolvedLifeStage(),
            worldFlags: _session.cachedSave?.worldFlags ?? const {},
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
              isHome &&
              _session.lastTappedClosetProp &&
              widget.onOpenCloset != null;
          final hasBottomOverlay =
              _session.itemsDrawerOpen ||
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
              ? (_session.itemsDrawerOpen
                    ? maxH * 0.44 + pad.bottom
                    : subtitleBottom + 96.0)
              : pad.bottom + 34.0;

          double panXFor(double maxPanX) => computeRoomPanX(
            bundle: bundle,
            maxPanX: maxPanX,
            isListeningPrompt: isListeningPrompt,
            playerX: _actors.playerX,
            hasManualPan: _session.hasManualPan,
            manualPanX: _session.manualPanX,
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
            hasArrivalPlan: _session.activeArrivalPlan != null,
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
                          _session.manualPanX = (currentPanX + dx).clamp(
                            -maxPanX,
                            maxPanX,
                          );
                          _session.hasManualPan = true;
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
                  itemsDrawerOpen: _session.itemsDrawerOpen,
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
                  questToastText: _session.questToastText,
                  roomTitleText: _roomTitleText,
                  roomTitleVisible: _roomTitleVisible,
                  roomTitleMounted: _roomTitleMounted,
                ),
                actions: RoomHudActions(
                  onTapNeedBadge: _guidance.handleTapNeedBadge,
                  onToggleQuietMode: _speech.toggleQuietMode,
                  onToggleItemsDrawer: _toggleItemsDrawer,
                  onOpenMap: widget.onOpenMap,
                  onOpenQuestSheet: _bridge.handleOpenQuestSheet,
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
              if (_session.itemsDrawerOpen)
                RoomItemsDrawerLayer(
                  bottom: pad.bottom + 12,
                  maxHeight: maxH * 0.42,
                  snapshot: snapshot,
                  pack: pack,
                  isHome: isHome,
                  dir: dir,
                  locale: locale,
                  activeHomeItemToggles: _session.activeHomeItemToggles,
                  shopFeedbackText: _session.shopFeedbackText,
                  onBuyItem: _homeActions.handleBuyItem,
                  onPlaceHomeItem: _homeActions.handlePlaceHomeItem,
                  onUseHomeItem: _homeActions.handleUseHomeItem,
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
                    selectedWordMeaning: _wordMeaning.selectedWordMeaning,
                    fallbackListeningOptions: fallbackListeningOptions,
                  ),
                  actions: RoomSubtitleActions(
                    onDrinkHeld: () =>
                        _bridge.actInRoom((h) => h.drinkHeld(), sparkle: true),
                    onPutDownHeld: () => _bridge.actInRoom(
                      (h) => h.putDownHeld(),
                      sparkle: true,
                    ),
                    onCaptionFadeEnd: _handleCaptionFadeEnd,
                    onTapWord: _wordMeaning.handleTapSubtitleWord,
                    onWalkAway: _homeActions.handleWalkAway,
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
      _session.itemsDrawerOpen = !_session.itemsDrawerOpen;
      _session.shopFeedbackText = null;
    });
    if (_session.itemsDrawerOpen) {
      _idleNudge.cancel();
    } else {
      _idleNudge.reset();
    }
  }

  void _closeItemsDrawer() {
    setState(() {
      _session.itemsDrawerOpen = false;
      _session.shopFeedbackText = null;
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
          _session.roomHost?.script.hiddenDoorwayIds ?? const <String>{},
      guidedDoorwayId: () => _guidedDoorwayId,
    ),
    taps: RoomStageTaps(
      onTapPixel: _stageTaps.handleTapPixel,
      onNpcTapDown: (at) => _pendingNpcOverlayTap = at,
      takeNpcTapDown: () {
        final at = _pendingNpcOverlayTap;
        _pendingNpcOverlayTap = null;
        return at;
      },
      onRoomTap: (tap) => _actors.dispatch(tap, scene.bundle),
    ),
    canOpenMap: widget.onOpenMap != null,
    sleepTransitionActive: _session.sleepTransitionActive,
  );
}
