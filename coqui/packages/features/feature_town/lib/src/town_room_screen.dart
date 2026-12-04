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
import 'package:feature_town/src/town_a1_layer.dart';
import 'package:feature_town/src/town_entry_screen.dart';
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
    this.worldSprites,
    this.roomCache,
    this.onOpenCloset,
    this.onOpenMap,
    this.initialArrivalPlan,
    this.onArrivalPlanHandled,
    this.onFrameRendered,
    this.speechTimeout = _defaultSpeechTimeout,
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

  static Key buildingTabKey(String id) => TownRoomKeys.buildingTabKey(id);
  static Key npcKey(String id) => TownRoomKeys.npcKey(id);
  static Key listeningOptionKey(String id) =>
      TownRoomKeys.listeningOptionKey(id);
  static Key wrongItemOptionKey(String id) =>
      TownRoomKeys.wrongItemOptionKey(id);
  static Key buyItemKey(String id) => TownRoomKeys.buyItemKey(id);
  static Key placeItemKey(String id) => TownRoomKeys.placeItemKey(id);
  static Key useHomeItemKey(String id) => TownRoomKeys.useHomeItemKey(id);

  final Services services;
  final CreatorSpritePack? spritePack;

  /// The Meshy world sprites; loaded by the screen when null. Until they are there the room shows its 3D shell only.
  final TownWorldSpritePack? worldSprites;
  final TownRoomVisualCache? roomCache;
  final VoidCallback? onOpenCloset;
  final VoidCallback? onOpenMap;
  final TownPlan? initialArrivalPlan;
  final VoidCallback? onArrivalPlanHandled;
  final ValueChanged<Uint32List>? onFrameRendered;
  final Duration speechTimeout;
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
  final Uint32List _playerPixels = Uint32List(_spritePixelCount);
  final Set<String> _activeHomeItemToggles = <String>{};

  late final Ticker _ticker;
  StreamSubscription<TownSnapshot>? _snapshotSub;
  StreamSubscription<void>? _progressSub;

  TownSnapshot? _snapshot;
  TownSave? _cachedSave;
  CreatorSpritePack? _spritePack;
  TownWorldSpritePack? _worldSprites;
  TownRoomVisualBundle? _bundle;
  PpEngine? _ppEngine;
  String? _loadedRoomKey;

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
  bool _lastTappedClosetProp = false;

  static final Expando<Map<String, TownItem>> _wordLookupCache =
      Expando<Map<String, TownItem>>('townWordLookup');

  TownActivePrompt? _localA1Prompt;
  TownActivePrompt? _localA1SpeakingPrompt;
  String? _a1LocalProgressKey;
  final List<TownItem> _extraIntroQueue = <TownItem>[];
  final Set<String> _sessionRecheckIds = <String>{};
  bool _localPromptIsIntro = false;
  bool _a1LocalFirstPickGraded = false;
  bool _a1LocalFirstPickMissed = false;
  Set<String> _unlockedStages = const <String>{};
  Set<String> _lockedTouchAreaIds = const <String>{};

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

  /// Current pose of the active A1 companion.
  TownNpcPose get companionPose {
    final companionId = activeCompanionId;
    if (companionId == null) return TownNpcPose.idle;
    if (_heldCorrectionItemId != null) return TownNpcPose.kneeling;
    final prompt = effectiveActivePrompt;
    if (prompt != null &&
        (prompt.speakerId == companionId || _localA1Prompt != null)) {
      return TownNpcPose.kneeling;
    }
    if (_companionWarmActive) return TownNpcPose.kneeling;
    if (_companionTarget != null) return TownNpcPose.walk;
    return TownNpcPose.idle;
  }

  /// Whether the companion is currently displaying a warm poke reaction.
  bool get isCompanionWarmReactionActive => _companionWarmActive;

  /// Current warm poke line shown for the companion, if any.
  String? get companionPokeText => _companionPokeText;

  /// Currently active prompt (engine-owned or local A1 rhythm prompt).
  TownActivePrompt? get effectiveActivePrompt =>
      _snapshot?.activePrompt ?? _localA1Prompt;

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

    _ticker = createTicker(_onTick);
    _refreshCachedSave();
    _bindEngine(widget.services.townEngine);
    _bindProgress(widget.services.progress);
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
    if (!identical(oldWidget.worldSprites, widget.worldSprites) &&
        widget.worldSprites != null) {
      _worldSprites = widget.worldSprites;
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
      _syncRoomAndRender(notifyPaint: true);
    } else if (!identical(
          oldWidget.services.progress,
          widget.services.progress,
        ) ||
        oldWidget.spritePack != widget.spritePack ||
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
    _sleepTransitionTimer?.cancel();
    _cancelSpeechTurn();
    _snapshotSub?.cancel();
    _progressSub?.cancel();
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
    final bundle = _bundle;
    if (snapshot == null || pack == null) {
      _unlockedStages = const <String>{};
      _lockedTouchAreaIds = const <String>{};
      return;
    }
    final unlockedStages = snapshot.learnerLevel == CefrLevel.a1
        ? TownA1Layer.computeUnlockedA1Stages(
            pack: pack,
            progress: widget.services.progress,
          )
        : const <String>{};
    _unlockedStages = unlockedStages;
    if (bundle == null) {
      _lockedTouchAreaIds = const <String>{};
      return;
    }
    final locked = <String>{};
    for (final ta in bundle.layout.touchAreas) {
      final itemId = ta.itemId;
      if (itemId == null) continue;
      final item = pack.items[itemId];
      if (item == null) continue;
      if (!TownA1Layer.isItemUnlockedForLevel(
        item: item,
        snapshot: snapshot,
        pack: pack,
        progress: widget.services.progress,
        unlockedStages: unlockedStages,
      )) {
        locked.add(ta.id);
      }
    }
    _lockedTouchAreaIds = Set.unmodifiable(locked);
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
      _walkTarget = null;
      _manualPanX = 0.0;
      _hasManualPan = false;
      _playerDirection = CreatorDirection.front;
      _playerPose = CreatorPose.idle;
      _companionTarget = null;
      _companionDirection = CreatorDirection.front;
      _companionWarmTicks = 0;
      _companionWarmActive = false;
      _companionPokeText = null;
      _lockedInteractionHint = null;
      _shopFeedbackText = null;
      _itemsDrawerOpen = false;
      _lastDialogueSpeakerId = null;
      _lastSpokenClipId = null;
      _selectedWordMeaning = null;
      _lastTappedClosetProp = false;
      _clearLocalA1PromptState(clearQueue: true);
      _freeTapLabel = null;
      _speechFeedbackText = null;
      _heldCorrectionItemId = null;
      _counterPlacedItemId = null;
      _previewedQuietOptionId = null;
      _sparkleTicks = 0;
      if (_activeArrivalPlan?.buildingId != next.currentBuildingId) {
        _activeArrivalPlan = null;
        _dialogueText = null;
      }
    }

    if (next.activePrompt != null) {
      _clearLocalA1PromptState(clearQueue: true);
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
      _bundle = null;
      _ppEngine = null;
      _loadedRoomKey = null;
      _unlockedStages = const <String>{};
      _lockedTouchAreaIds = const <String>{};
      return;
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
              block: snapshot.timeBlock,
            )
          : TownRoomVisualBundle.build(
              layout: layout,
              pack: pack,
              isHomeBuilding: isHome,
              worldSprites: _worldSprites,
              initialBlock: snapshot.timeBlock,
            );
      _ppEngine = PpEngine(w: layout.sizeW, h: layout.sizeH, s: 26);
      final spawn = layout.spots['spawn'];
      // the same room built again (the sprites arrived): the player and the companion stay where they were, before
      // the first picture of the new bundle is drawn
      if (!keepScene) {
        _playerX = spawn?.x ?? (layout.sizeW / 2);
        _playerY = spawn?.y ?? (layout.sizeH * 0.7);
      }
      final clamped = _bundle!.runtime.clampToWalkable(_playerX, _playerY);
      _playerX = clamped.x;
      _playerY = clamped.y;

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
      if (initW > 0 && initH > 0 && (initW != _frame.w || initH != _frame.h)) {
        _frame = StoryFrame(initW, initH, 1);
        _displayPixels = Uint32List(initW * initH);
      }
      _syncCompanionInRoom(preserveExisting: keepScene);
    } else {
      _syncCompanionInRoom(preserveExisting: true);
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
    if (preserveExisting && _companionX != null && _companionY != null) {
      return;
    }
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

    _cam = bundle.runtime.cameraAt(_playerX, _playerY, zoom: 1, frame: _frame);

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
      suppressBillsNeed: kidMode,
      lockedTouchAreaIds: lockedTouchAreaIds,
      isA1KidMode: kidMode,
      lifeStage: _resolvedLifeStage(),
      worldFlags: _cachedSave?.worldFlags ?? const {},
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
      } else {
        final next = bundle.runtime.moveTowards(
          (x: _playerX, y: _playerY),
          target,
          4.5,
        );
        final stepDx = next.x - _playerX;
        final stepDy = next.y - _playerY;
        _playerX = next.x;
        _playerY = next.y;
        _playerPose = CreatorPose.walk;
        if (stepDx.abs() > stepDy.abs()) {
          _playerDirection = stepDx >= 0
              ? CreatorDirection.right
              : CreatorDirection.left;
        } else {
          _playerDirection = stepDy >= 0
              ? CreatorDirection.front
              : CreatorDirection.back;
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
        _companionDirection = CreatorDirection.front;
      } else {
        final next = bundle.runtime.moveTowards(
          (x: _companionX!, y: _companionY!),
          cTarget,
          4.2,
        );
        final stepDx = next.x - _companionX!;
        final stepDy = next.y - _companionY!;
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

  void _movePlayerTo(TownPoint target, TownRoomVisualBundle bundle) {
    _manualPanX = 0.0;
    _hasManualPan = false;
    final dest = bundle.runtime.clampToWalkable(target.x, target.y);
    final dx = dest.x - _playerX;
    final dy = dest.y - _playerY;
    if (dx.abs() > 0.5 || dy.abs() > 0.5) {
      if (dx.abs() > dy.abs()) {
        _playerDirection = dx >= 0
            ? CreatorDirection.right
            : CreatorDirection.left;
      } else {
        _playerDirection = dy >= 0
            ? CreatorDirection.front
            : CreatorDirection.back;
      }
    }
    if (widget.services.reduceMotion) {
      _playerX = dest.x;
      _playerY = dest.y;
      _walkTarget = null;
      _playerPose = CreatorPose.idle;
    } else {
      _walkTarget = dest;
      _playerPose = CreatorPose.walk;
    }

    if (isA1KidMode && activeCompanionId != null) {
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

  void _handleTapPixel(int dx, int dy) {
    final snapshot = _snapshot;
    final pack = widget.services.townPack;
    final bundle = _bundle;
    if (snapshot == null || pack == null || bundle == null) return;

    final p = displayToPicture(
      _cam,
      dx,
      dy,
      frameW: _frame.w,
      frameH: _frame.h,
    );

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
        _movePlayerTo((x: pick.x + pick.w / 2, y: pick.y + pick.h), bundle);
        _handleTouchAreaOrItemTap(touchAreaId: pick.id, itemId: pick.itemId);
        return;
      }
    }

    // 2. A person: on (or within 2 px of) their drawn pixels.
    for (final entry in _npcDrawn.entries) {
      if (townFigureNear(entry.value, p.x, p.y)) {
        final r = _npcHitRects[entry.key];
        if (r != null) {
          _movePlayerTo((x: r.x + r.w / 2, y: r.y + r.h + 10), bundle);
          _handleTapNpc(entry.key);
          return;
        }
      }
    }

    // 3. In-world doorways (inter-room & town map exits).
    final doorway = _hitTestDoorway(p.x, p.y, bundle);
    if (doorway != null) {
      _selectedWordMeaning = null;
      _lastTappedClosetProp = false;
      switch (doorway.targetKind) {
        case TownDoorwayTargetKind.townMap:
          widget.services.clips.tone(440.0, dur: 0.06, wave: 'sine', vol: 0.03);
          widget.onOpenMap?.call();
          return;
        case TownDoorwayTargetKind.room:
          if (doorway.targetRoomId != null &&
              doorway.targetRoomId!.isNotEmpty) {
            widget.services.clips.tone(
              523.25,
              dur: 0.07,
              wave: 'sine',
              vol: 0.03,
            );
            widget.services.townEngine?.dispatch(
              TravelTo(
                snapshot.currentBuildingId,
                roomId: doorway.targetRoomId,
              ),
            );
            return;
          }
      }
    }

    // 4. Room touchAreas.
    final area = bundle.hitTest(p.x, p.y);
    if (area != null) {
      _movePlayerTo((x: area.x + area.w / 2, y: area.y + area.h), bundle);
      _handleTouchAreaOrItemTap(touchAreaId: area.id, itemId: area.itemId);
      return;
    }

    // 5. No touch area: anywhere in a person's box.
    for (final entry in _npcHitRects.entries) {
      final r = entry.value;
      if (p.x >= r.x && p.x < r.x + r.w && p.y >= r.y && p.y < r.y + r.h) {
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
          _movePlayerTo((x: r.x + r.w / 2, y: r.y + r.h), bundle);
          _handleTouchAreaOrItemTap(touchAreaId: 'home_item_$id', itemId: id);
          return;
        }
      }
    }

    // 7. Empty floor: walk there smoothly (or snap when reduceMotion is on).
    setState(() {
      _selectedWordMeaning = null;
      _lastTappedClosetProp = false;
      _movePlayerTo((x: p.x, y: p.y), bundle);
      _renderCurrentFrame(notifyPaint: true);
    });
  }

  TownRoomDoorway? _hitTestDoorway(
    double px,
    double py,
    TownRoomVisualBundle bundle,
  ) {
    TownRoomDoorway? best;
    var bestDist = double.infinity;
    for (final d in bundle.layout.doorways) {
      var rx = d.x;
      var ry = d.y;
      var rw = d.w;
      var rh = d.h;
      for (final bd in bundle.doorways) {
        if (bd.id == d.id) {
          rx = bd.x.toDouble();
          ry = bd.y.toDouble();
          rw = bd.w.toDouble();
          rh = bd.h.toDouble();
          break;
        }
      }
      if (px < rx || px >= rx + rw || py < ry || py >= ry + rh) continue;
      final dx = px - (rx + rw / 2);
      final dy = py - (ry + rh / 2);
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

    if (lockedTouchAreaIds.contains(touchAreaId)) {
      setState(() {
        _lastTappedClosetProp = false;
        _lockedInteractionHint = TownWording.lockedInteractionHint;
        _renderCurrentFrame(notifyPaint: true);
      });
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
      _lastTappedClosetProp = false;
      _handleSleepAtHome();
      return;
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
    String? clipId;
    if (event is TownObjectReactedEvent) {
      echo =
          event.label ??
          (event.itemId != null ? pack.items[event.itemId!]?.lemma : null);
      if (event.clipId != null && event.clipId!.isNotEmpty) {
        clipId = event.clipId;
      }
    } else if (itemId != null) {
      echo = pack.items[itemId]?.lemma;
    }
    clipId ??= item?.forms['clipId'];
    if (clipId != null && clipId.isNotEmpty) {
      _lastSpokenClipId = clipId;
      unawaited(widget.services.clips.play(clipId));
    }

    setState(() {
      _lastReactedTouchAreaId = touchAreaId;
      _sparkleTicks = widget.services.reduceMotion ? 0 : 12;
      _freeTapLabel = echo;
      _lastTappedClosetProp = isClosetProp;
      if (openShopFromRegister) {
        _itemsDrawerOpen = true;
      }
      if (prompt == null) {
        _dialogueText = null;
        _speechFeedbackText = null;
        _companionWarmActive = false;
        _companionPokeText = null;
        _lastDialogueSpeakerId = null;
      }
      _renderCurrentFrame(notifyPaint: true);
    });
  }

  void _handleTapNpc(String npcId) {
    _dispatchTapNpc(npcId, canSetState: true);
  }

  void _dispatchTapNpc(String npcId, {required bool canSetState}) {
    final engine = widget.services.townEngine;
    final pack = widget.services.townPack;
    if (engine == null) return;

    _selectedWordMeaning = null;
    _lastTappedClosetProp = false;
    _freeTapLabel = null;
    _lastDialogueSpeakerId = npcId;

    final companionId = activeCompanionId;
    if (companionId != null && npcId == companionId && pack != null) {
      final companion = pack.npcs[companionId];
      final activePrompt = effectiveActivePrompt;
      if (activePrompt != null && activePrompt.dueWordId != null) {
        final targetItem = pack.items[activePrompt.dueWordId!];
        final safeRule = companion != null
            ? TownA1Layer.selectWarmPokeRule(
                pack: pack,
                companion: companion,
                cycleIndex: _companionPokeCycle++,
                forbiddenTargetItem: targetItem,
              )
            : null;
        widget.services.clips.tone(523.25, dur: 0.08, wave: 'sine', vol: 0.04);
        if (safeRule?.clipId != null && safeRule!.clipId!.isNotEmpty) {
          _lastSpokenClipId = safeRule.clipId;
          unawaited(widget.services.clips.play(safeRule.clipId!));
        }
        _companionWarmActive = true;
        _companionWarmTicks = widget.services.reduceMotion ? 0 : 18;
        _companionPokeText = safeRule?.template;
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
        if (enginePrompt.clipId != null && enginePrompt.clipId!.isNotEmpty) {
          _lastSpokenClipId = enginePrompt.clipId;
          unawaited(widget.services.clips.play(enginePrompt.clipId!));
        }
        _snapshot = engine.state;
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

      String? warmLine;
      String? warmClip;
      if (event is TownDialogueEvent && event.text.isNotEmpty) {
        warmLine = event.text;
        warmClip = event.clipId;
      } else if (companion != null) {
        final rule = TownA1Layer.selectWarmPokeRule(
          pack: pack,
          companion: companion,
          cycleIndex: _companionPokeCycle++,
        );
        warmLine = rule?.template;
        warmClip = rule?.clipId;
      }
      if ((warmClip == null || warmClip.isEmpty) && companion != null) {
        final greetRule = TownA1Layer.selectGreetingRule(
          pack: pack,
          npc: companion,
          timeBlock: engine.state.timeBlock,
          buildingId: engine.state.currentBuildingId,
        );
        if (greetRule != null) {
          warmLine ??= greetRule.template;
          if (greetRule.clipId != null && greetRule.clipId!.isNotEmpty) {
            warmClip = greetRule.clipId;
          }
        }
      }
      warmLine ??= TownWording.companionWarmFallback;
      widget.services.clips.tone(523.25, dur: 0.08, wave: 'sine', vol: 0.04);
      if (warmClip != null && warmClip.isNotEmpty) {
        _lastSpokenClipId = warmClip;
        unawaited(widget.services.clips.play(warmClip));
      }
      _snapshot = engine.state;
      _companionWarmActive = true;
      _companionWarmTicks = widget.services.reduceMotion ? 0 : 18;
      _companionPokeText = warmLine;
      _dialogueText = null;
      _speechFeedbackText = null;
      _heldCorrectionItemId = null;
      _lockedInteractionHint = null;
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
      if (npc != null &&
          ((line == null || line.isEmpty) ||
              (clipId == null || clipId.isEmpty))) {
        final greetRule = TownA1Layer.selectGreetingRule(
          pack: pack,
          npc: npc,
          timeBlock: engine.state.timeBlock,
          buildingId: engine.state.currentBuildingId,
        );
        if (greetRule != null) {
          if (line == null || line.isEmpty) line = greetRule.template;
          if (clipId == null || clipId.isEmpty) clipId = greetRule.clipId;
        }
      }
    }

    if (clipId != null && clipId.isNotEmpty) {
      _lastSpokenClipId = clipId;
      unawaited(widget.services.clips.play(clipId));
    } else if (engine.state.activePrompt?.clipId != null &&
        engine.state.activePrompt!.clipId!.isNotEmpty) {
      _lastSpokenClipId = engine.state.activePrompt!.clipId;
      unawaited(widget.services.clips.play(engine.state.activePrompt!.clipId!));
    }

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

  void _clearLocalA1PromptState({bool clearQueue = false}) {
    _localA1Prompt = null;
    _localA1SpeakingPrompt = null;
    _a1LocalProgressKey = null;
    _localPromptIsIntro = false;
    _a1LocalFirstPickGraded = false;
    _a1LocalFirstPickMissed = false;
    if (clearQueue) {
      _extraIntroQueue.clear();
    }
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
      if (prompt.kind == TownPromptKind.wrongItemConfirm) {
        if (itemId == 'retry') {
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
        setState(() {
          _heldCorrectionItemId = null;
          _lastReactedTouchAreaId = itemId;
          _sparkleTicks = widget.services.reduceMotion ? 0 : 12;
          _clearLocalA1PromptState();
          if (_extraIntroQueue.isNotEmpty) {
            _activateNextExtraIntro(pack);
          }
          _refreshA1UnlockCache();
          _renderCurrentFrame(notifyPaint: true);
        });
      } else {
        if (!_a1LocalFirstPickGraded) {
          _a1LocalFirstPickGraded = true;
          _a1LocalFirstPickMissed = true;
          if (gradeKey.isNotEmpty) {
            widget.services.progress.answer(gradeKey, Skill.ear, ok: false);
          }
        }
        setState(() {
          _heldCorrectionItemId = targetId.isNotEmpty ? targetId : null;
          _renderCurrentFrame(notifyPaint: true);
        });
      }
      return;
    }

    final event = engine.dispatch(SubmitListeningPick(itemId));

    if (event is TownListeningOutcomeEvent) {
      if (event.correct) {
        widget.services.clips.tone(659.25, dur: 0.1, wave: 'sine', vol: 0.05);
        if (event.correctionClipId != null &&
            event.correctionClipId!.isNotEmpty) {
          unawaited(widget.services.clips.play(event.correctionClipId!));
        }
        setState(() {
          _heldCorrectionItemId = null;
          _lastReactedTouchAreaId = itemId;
          _sparkleTicks = widget.services.reduceMotion ? 0 : 12;
          _renderCurrentFrame(notifyPaint: true);
        });
      } else {
        if (event.correctionClipId != null &&
            event.correctionClipId!.isNotEmpty) {
          unawaited(widget.services.clips.play(event.correctionClipId!));
        }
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
    final recheck = TownA1Layer.nextSessionRecheckItem(
      pack: pack,
      progress: widget.services.progress,
      localRecheckIds: _sessionRecheckIds,
      snapshot: snapshot,
      currentRoomId: snapshot.currentRoomId,
    );
    final due = recheck == null
        ? TownA1Layer.nextDueReview(
            pack: pack,
            progress: widget.services.progress,
            nowMs: widget.services.clock.nowMs(),
            learnerLevel: snapshot.learnerLevel,
            snapshot: snapshot,
            currentRoomId: snapshot.currentRoomId,
          )
        : null;
    final targetItem = recheck?.item ?? due?.item;
    final progressKey = recheck?.progressKey ?? due?.progressKey;
    final skill = recheck != null ? Skill.ear : (due?.skill ?? Skill.ear);
    if (targetItem == null) return;

    final prompt = TownA1Layer.buildA1InteractionPrompt(
      pack: pack,
      targetItem: targetItem,
      skill: skill,
      quietMode: _quietMode,
      speaker: speaker,
      room: _bundle?.layout,
      snapshot: snapshot,
      progress: widget.services.progress,
      unlockedStages: _unlockedStages,
    );
    if (prompt.clipId != null && prompt.clipId!.isNotEmpty) {
      unawaited(widget.services.clips.play(prompt.clipId!));
    }
    setState(() {
      _clearLocalA1PromptState(clearQueue: true);
      _localA1Prompt = prompt;
      _a1LocalProgressKey = progressKey;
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

  void _handleStartA1ExtraIntro() {
    final snapshot = _snapshot;
    final pack = widget.services.townPack;
    if (snapshot == null || pack == null || !isA1KidMode) return;
    final batch = TownA1Layer.nextExtraIntroBatch(
      pack: pack,
      progress: widget.services.progress,
      snapshot: snapshot,
      currentRoomId: snapshot.currentRoomId,
    );
    if (batch.isEmpty) return;

    setState(() {
      _clearLocalA1PromptState(clearQueue: true);
      _extraIntroQueue.addAll(batch);
      _companionWarmActive = false;
      _companionPokeText = null;
      _lockedInteractionHint = null;
      _heldCorrectionItemId = null;
      _counterPlacedItemId = null;
      _speechFeedbackText = null;
      _micState = NocheMicState.ready;
      _activateNextExtraIntro(pack);
      _renderCurrentFrame(notifyPaint: true);
    });
  }

  void _activateNextExtraIntro(TownPack pack) {
    if (_extraIntroQueue.isEmpty) {
      _clearLocalA1PromptState();
      return;
    }
    final nextItem = _extraIntroQueue.removeAt(0);
    final prompt = TownA1Layer.buildA1InteractionPrompt(
      pack: pack,
      targetItem: nextItem,
      skill: Skill.ear,
      quietMode: _quietMode,
      speaker: _activeCompanionNpc(pack),
      room: _bundle?.layout,
      snapshot: _snapshot,
      progress: widget.services.progress,
      unlockedStages: _unlockedStages,
    );
    _localA1Prompt = prompt;
    _localA1SpeakingPrompt = null;
    _a1LocalProgressKey = nextItem.id;
    _localPromptIsIntro = true;
    _a1LocalFirstPickGraded = false;
    _a1LocalFirstPickMissed = false;
    if (prompt.clipId != null && prompt.clipId!.isNotEmpty) {
      unawaited(widget.services.clips.play(prompt.clipId!));
    }
  }

  void _handleRepeat() {
    final engine = widget.services.townEngine;
    if (engine == null) return;
    if (_snapshot?.activePrompt == null && _localA1Prompt != null) {
      final clipId = _localA1Prompt!.clipId;
      if (clipId != null && clipId.isNotEmpty) {
        _lastSpokenClipId = clipId;
        unawaited(widget.services.clips.play(clipId));
      }
      return;
    }
    if (effectiveActivePrompt == null &&
        _lastSpokenClipId != null &&
        _lastSpokenClipId!.isNotEmpty) {
      unawaited(widget.services.clips.play(_lastSpokenClipId!));
      return;
    }
    final event = engine.dispatch(const RepeatPrompt());
    String? clipId;
    if (event is TownDialogueEvent) {
      clipId = event.clipId;
    }
    clipId ??= _snapshot?.activePrompt?.clipId;
    if (clipId != null && clipId.isNotEmpty) {
      _lastSpokenClipId = clipId;
      unawaited(widget.services.clips.play(clipId));
    }
  }

  void _handleWalkAway() {
    _cancelSpeechTurn();
    final engine = widget.services.townEngine;
    engine?.dispatch(const WalkAway());
    setState(() {
      _activeArrivalPlan = null;
      _clearLocalA1PromptState(clearQueue: true);
      _companionWarmActive = false;
      _companionPokeText = null;
      _lockedInteractionHint = null;
      _dialogueText = null;
      _speechFeedbackText = null;
      _lastDialogueSpeakerId = null;
      _lastSpokenClipId = null;
      _selectedWordMeaning = null;
      _lastTappedClosetProp = false;
      _heldCorrectionItemId = null;
      _counterPlacedItemId = null;
      _previewedQuietOptionId = null;
      _micState = NocheMicState.ready;
      _renderCurrentFrame(notifyPaint: true);
    });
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
      final outcome = _evaluateLocalA1Speech(
        pack: pack,
        result: result,
        targetId: targetId,
      );
      switch (outcome.kind) {
        case TownSpeechOutcomeKind.unrecognized:
          setState(() {
            _micState = NocheMicState.notYet;
            _speechFeedbackText =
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
          setState(() {
            if (_localA1SpeakingPrompt != null) {
              _localA1Prompt = _localA1SpeakingPrompt;
              _localA1SpeakingPrompt = null;
            }
            _counterPlacedItemId = null;
            _micState = NocheMicState.notYet;
            _speechFeedbackText =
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
          setState(() {
            _micState = NocheMicState.right;
            _counterPlacedItemId = null;
            _speechFeedbackText = null;
            _clearLocalA1PromptState();
            _sparkleTicks = widget.services.reduceMotion ? 0 : 12;
            _refreshA1UnlockCache();
            _renderCurrentFrame(notifyPaint: true);
          });
      }
      return;
    }

    final event = engine.dispatch(SubmitSpeech(result));
    if (!mounted) return;

    if (event is TownSpeechOutcomeEvent) {
      if (event.clipId != null && event.clipId!.isNotEmpty) {
        unawaited(widget.services.clips.play(event.clipId!));
      }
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
    _cancelSpeechTurn();
    engine.dispatch(const SleepAtHome());
    _sleepTransitionTimer?.cancel();
    setState(() {
      _snapshot = engine.state;
      _sleepTransitionActive = true;
      _clearLocalA1PromptState(clearQueue: true);
      _freeTapLabel = null;
      _dialogueText = null;
      _speechFeedbackText = null;
      _shopFeedbackText = null;
      _lastDialogueSpeakerId = null;
      _lastSpokenClipId = null;
      _selectedWordMeaning = null;
      _lastTappedClosetProp = false;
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
    });
  }

  String _normalizeWord(Language language, String raw) {
    try {
      return language.normalize(raw).trim();
    } on UnsupportedError {
      return raw.trim().toLowerCase();
    }
  }

  Map<String, TownItem> _wordIndexForPack(TownPack pack) {
    final cached = _wordLookupCache[pack];
    if (cached != null) return cached;
    final map = <String, TownItem>{};
    void put(String rawKey, TownItem item) {
      final norm = _normalizeWord(pack.language, rawKey);
      if (norm.isEmpty) return;
      final existing = map[norm];
      if (existing == null) {
        map[norm] = item;
        return;
      }
      final existingExplicit = existing.meaning?.trim();
      final itemExplicit = item.meaning?.trim();
      if ((existingExplicit == null || existingExplicit.isEmpty) &&
          itemExplicit != null &&
          itemExplicit.isNotEmpty) {
        map[norm] = item;
        return;
      }
      if (TownA1Layer.meaningForItem(existing) == null &&
          TownA1Layer.meaningForItem(item) != null) {
        map[norm] = item;
      }
    }

    for (final item in pack.items.values) {
      put(item.lemma, item);
      for (final entry in item.forms.entries) {
        if (entry.key == 'gender' ||
            entry.key == 'article' ||
            entry.key == 'clipId') {
          continue;
        }
        put(entry.value, item);
      }
      for (final syn in item.synonyms) {
        put(syn, item);
      }
    }
    _wordLookupCache[pack] = map;
    return map;
  }

  void _handleTapSubtitleWord(
    String rawWord, {
    String? fullSubtitle,
    int? wordIndex,
  }) {
    final pack = widget.services.townPack;
    if (pack == null) return;
    final lookup = _wordIndexForPack(pack);
    final norm = _normalizeWord(pack.language, rawWord);
    if (norm.isEmpty) {
      setState(() => _selectedWordMeaning = null);
      return;
    }

    var item = lookup[norm];
    var meaning = item != null ? TownA1Layer.meaningForItem(item) : null;

    if ((item == null || meaning == null) &&
        fullSubtitle != null &&
        wordIndex != null) {
      final words = fullSubtitle
          .split(RegExp(r'\s+'))
          .where((w) => w.isNotEmpty)
          .toList();
      if (wordIndex >= 0 && wordIndex < words.length) {
        final candidates = <String>[
          if (wordIndex + 1 < words.length)
            '${words[wordIndex]} ${words[wordIndex + 1]}',
          if (wordIndex > 0) '${words[wordIndex - 1]} ${words[wordIndex]}',
        ];
        for (final pair in candidates) {
          final pairNorm = _normalizeWord(pack.language, pair);
          if (pairNorm.isEmpty) continue;
          final pairItem = lookup[pairNorm];
          final pairMeaning = pairItem != null
              ? TownA1Layer.meaningForItem(pairItem)
              : null;
          if (pairItem != null && pairMeaning != null) {
            item = pairItem;
            meaning = pairMeaning;
            break;
          }
        }
      }
    }

    if (item == null) {
      setState(() => _selectedWordMeaning = null);
      return;
    }
    final clipId = item.forms['clipId'];
    if (clipId != null && clipId.isNotEmpty) {
      _lastSpokenClipId = clipId;
      unawaited(widget.services.clips.play(clipId));
    }
    if (meaning == null || meaning.isEmpty) {
      setState(() => _selectedWordMeaning = null);
      return;
    }
    final gloss = '${item.lemma} — $meaning';
    setState(() {
      _selectedWordMeaning = (_selectedWordMeaning == gloss) ? null : gloss;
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
          final stageScale = isPortrait
              ? math.max(maxW / _frame.w, maxH / _frame.h)
              : math.min(maxW / _frame.w, maxH / _frame.h);
          final displayW = _frame.w * stageScale;
          final displayH = _frame.h * stageScale;
          final topHudClearPicY = pad.top > 0
              ? (pad.top + 8 + 44 + 4 + (displayH - availH) * 0.5) / stageScale
              : 0.0;

          final prompt = effectiveActivePrompt;
          final stageWidget = _buildStage(
            snapshot: snapshot,
            pack: pack,
            bundle: bundle,
            displayW: displayW,
            displayH: displayH,
            topHudClearPicY: topHudClearPicY,
            locale: locale,
            isHome: isHome,
            isListeningPrompt: prompt?.kind == TownPromptKind.listening,
          );

          final kidMode = isA1KidMode;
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
                    nowMs: widget.services.clock.nowMs(),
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
              kidMode && prompt == null && (hasDueReview || hasRecheckDue);
          final hasExtraIntro =
              kidMode &&
              prompt == null &&
              TownA1Layer.nextExtraIntroBatch(
                pack: pack,
                progress: widget.services.progress,
                snapshot: snapshot,
                currentRoomId: snapshot.currentRoomId,
              ).isNotEmpty;
          final showExtraIntroAction =
              hasExtraIntro && isCompanionWarmReactionActive;
          final showGrowUpCue =
              kidMode &&
              prompt == null &&
              isA1GraduationReady &&
              widget.onRequestGrowUp != null;

          final speakerId =
              prompt?.speakerId ??
              (isCompanionWarmReactionActive
                  ? activeCompanionId
                  : _lastDialogueSpeakerId);
          final speakerName = speakerId != null
              ? pack.npcs[speakerId]?.name
              : null;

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
              final screenTop = (ta.y - camY) / camH * displayH - clipTop;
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

          return Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onHorizontalDragUpdate: maxPanX > 0.5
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
                child: TownRoomHudOverlay(
                  snapshot: snapshot,
                  isHome: isHome,
                  quietMode: _quietMode,
                  itemsDrawerOpen: _itemsDrawerOpen,
                  onToggleQuietMode: _toggleQuietMode,
                  onToggleItemsDrawer: () => setState(() {
                    _itemsDrawerOpen = !_itemsDrawerOpen;
                    _shopFeedbackText = null;
                  }),
                  onOpenMap: widget.onOpenMap,
                  onSleep: isHome ? _handleSleepAtHome : null,
                ),
              ),
              if (_activeArrivalPlan != null || showDueCue || showGrowUpCue)
                PositionedDirectional(
                  start: 12,
                  end: 12,
                  top: pad.top + 56,
                  child: Row(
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
                                padding: const EdgeInsetsDirectional.symmetric(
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
                        onClose: () => setState(() {
                          _itemsDrawerOpen = false;
                          _shopFeedbackText = null;
                        }),
                      ),
                    ),
                  ),
                )
              else
                PositionedDirectional(
                  start: 12,
                  end: 12,
                  bottom: subtitleBottom,
                  child: TownSubtitleBar(
                    pack: pack,
                    dir: dir,
                    locale: locale,
                    learnerLevel: snapshot.learnerLevel,
                    quietMode: _quietMode,
                    micState: _micState,
                    previewedQuietOptionId: _previewedQuietOptionId,
                    prompt: prompt,
                    speakerName: speakerName,
                    freeTapLabel: _freeTapLabel,
                    dialogueText: _dialogueText,
                    speechFeedbackText: _speechFeedbackText,
                    companionWarmReaction: isCompanionWarmReactionActive,
                    companionWarmText: _companionPokeText,
                    lockedInteractionHint: _lockedInteractionHint,
                    selectedWordMeaning: _selectedWordMeaning,
                    canReplay:
                        prompt != null ||
                        (_lastSpokenClipId != null &&
                            _lastSpokenClipId!.isNotEmpty),
                    showClosetAction:
                        isHome &&
                        _lastTappedClosetProp &&
                        widget.onOpenCloset != null,
                    showExtraIntroAction: showExtraIntroAction,
                    fallbackListeningOptions: fallbackListeningOptions,
                    onTapWord: _handleTapSubtitleWord,
                    onRepeat: _handleRepeat,
                    onWalkAway: _handleWalkAway,
                    onListeningPick: _handleListeningPick,
                    onMicPressed:
                        (_micState == NocheMicState.ready ||
                            _micState == NocheMicState.notYet)
                        ? _handleMicPressed
                        : null,
                    onPreviewQuietOption: _handlePreviewQuietOption,
                    onConfirmQuietOption: _handleConfirmQuietOption,
                    onOpenCloset: widget.onOpenCloset,
                    onStartExtraIntro: _handleStartA1ExtraIntro,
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
    required double displayW,
    required double displayH,
    required double topHudClearPicY,
    required Locale locale,
    required bool isHome,
    required bool isListeningPrompt,
  }) {
    final visibleSigns = bundle.runtime.signRects(
      _cam,
      frameW: _frame.w,
      frameH: _frame.h,
      onlyVisible: true,
    );
    final rawSigns = <TownSignPlacement>[
      for (final rect in visibleSigns)
        if ((pack.signs[rect.textKey] ?? '').isNotEmpty)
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
              AnimatedBuilder(
                animation: _repaint,
                builder: (context, _) {
                  final clampedPlayer = bundle.runtime.clampToWalkable(
                    _playerX,
                    _playerY,
                  );
                  final playerHitW = math.min(
                    36.0,
                    bundle.layout.sizeW.toDouble(),
                  );
                  final playerHitH = math.min(
                    58.0,
                    bundle.layout.sizeH.toDouble(),
                  );
                  final playerRectX = TownRoomArt.clampDouble(
                    clampedPlayer.x - playerHitW / 2,
                    0.0,
                    bundle.layout.sizeW - playerHitW,
                  );
                  final playerRectY = TownRoomArt.clampDouble(
                    clampedPlayer.y - (playerHitH - 2),
                    0.0,
                    bundle.layout.sizeH - playerHitH,
                  );

                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      for (final entry in _npcHitRects.entries)
                        if (pack.npcs[entry.key] != null)
                          PositionedDirectional(
                            start:
                                (entry.value.x - _cam[0]) * displayW / _cam[2],
                            top: (entry.value.y - _cam[1]) * displayH / _cam[3],
                            width: entry.value.w * displayW / _cam[2],
                            height: entry.value.h * displayH / _cam[3],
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
                                  onTap: () {
                                    _movePlayerTo((
                                      x: entry.value.x + entry.value.w / 2,
                                      y: entry.value.y + entry.value.h + 10,
                                    ), bundle);
                                    _handleTapNpc(entry.key);
                                  },
                                ),
                              ),
                            ),
                          ),
                      if (isHome &&
                          widget.onOpenCloset != null &&
                          !isListeningPrompt)
                        PositionedDirectional(
                          start: (playerRectX - _cam[0]) * displayW / _cam[2],
                          top: (playerRectY - _cam[1]) * displayH / _cam[3],
                          width: playerHitW * displayW / _cam[2],
                          height: playerHitH * displayH / _cam[3],
                          child: Semantics(
                            button: true,
                            label: TownWording.closetButton,
                            child: GestureDetector(
                              key: TownEntryScreen.closetButtonKey,
                              behavior: HitTestBehavior.translucent,
                              onTap: widget.onOpenCloset,
                            ),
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
