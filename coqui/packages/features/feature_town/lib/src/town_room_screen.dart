import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/town_entry_screen.dart';
import 'package:feature_town/src/town_room_visuals.dart';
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
    this.initialQuietMode,
    this.onOpenCloset,
    this.onQuietModeChanged,
    this.onFrameRendered,
    this.speechTimeout = _defaultSpeechTimeout,
  });

  static const Key stagePixelViewKey = ValueKey<String>('town_room_pixel_view');
  static const Key signOverlayKey = ValueKey<String>('town_room_sign_overlay');
  static const Key quietToggleKey = ValueKey<String>('town_room_quiet_toggle');
  static const Key repeatButtonKey = ValueKey<String>(
    'town_room_repeat_button',
  );
  static const Key walkAwayButtonKey = ValueKey<String>(
    'town_room_walk_away_button',
  );
  static const Key micButtonKey = ValueKey<String>('town_room_mic_button');
  static const Key dialogueBubbleKey = ValueKey<String>(
    'town_room_dialogue_bubble',
  );
  static const Key quietBubblesKey = ValueKey<String>(
    'town_room_quiet_bubbles',
  );
  static const Key itemsDrawerToggleKey = ValueKey<String>(
    'town_room_items_drawer_toggle',
  );
  static const Key freeTapEchoKey = ValueKey<String>('town_room_free_tap_echo');

  static Key buildingTabKey(String id) => ValueKey<String>('town_building_$id');
  static Key npcKey(String id) => ValueKey<String>('town_npc_$id');
  static Key listeningOptionKey(String id) =>
      ValueKey<String>('town_listening_option_$id');
  static Key wrongItemOptionKey(String id) =>
      ValueKey<String>('town_wrong_item_option_$id');
  static Key buyItemKey(String id) => ValueKey<String>('town_buy_item_$id');
  static Key placeItemKey(String id) => ValueKey<String>('town_place_item_$id');
  static Key useHomeItemKey(String id) =>
      ValueKey<String>('town_use_home_item_$id');

  final Services services;
  final CreatorSpritePack? spritePack;
  final bool? initialQuietMode;
  final VoidCallback? onOpenCloset;
  final ValueChanged<bool>? onQuietModeChanged;
  final ValueChanged<Uint32List>? onFrameRendered;
  final Duration speechTimeout;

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

  TownSnapshot? _snapshot;
  CreatorSpritePack? _spritePack;
  TownRoomVisualBundle? _bundle;
  PpEngine? _ppEngine;
  String? _loadedRoomKey;

  StoryFrame _frame = const StoryFrame(frameMaxW, frameMaxH, 1);
  Uint32List _displayPixels = Uint32List(frameMaxW * frameMaxH);
  List<int> _cam = const [0, 0, frameMaxW, frameMaxH];

  Map<String, TownPicRect> _npcHitRects = const {};
  Set<String> _activeVisualFlags = const {};
  NeedArea? _displayedTopNeed;

  double _playerX = 108;
  double _playerY = 260;
  TownPoint? _walkTarget;
  CreatorDirection _playerDirection = CreatorDirection.front;
  CreatorPose _playerPose = CreatorPose.idle;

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

  bool _quietMode = false;
  bool _itemsDrawerOpen = false;
  bool _frameCallbackScheduled = false;
  NocheMicState _micState = NocheMicState.ready;
  SpeechTurn? _activeSpeechTurn;
  int _speechGeneration = 0;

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

    _ticker = createTicker(_onTick);
    _bindEngine(widget.services.townEngine);
    _quietMode = widget.initialQuietMode ?? _snapshot?.quietMode ?? false;
    _syncRoomAndRender(notifyPaint: false, deferFrameCallback: true);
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
    if (!identical(oldWidget.services.townEngine, widget.services.townEngine)) {
      _snapshotSub?.cancel();
      _bindEngine(widget.services.townEngine);
    }
    if (!identical(oldWidget.services.townPack, widget.services.townPack) ||
        !identical(oldWidget.services.townEngine, widget.services.townEngine)) {
      _loadedRoomKey = null;
      _syncRoomAndRender(notifyPaint: true);
    } else if (oldWidget.spritePack != widget.spritePack) {
      _renderCurrentFrame(notifyPaint: true);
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
        _sparkleTicks = 0;
        _renderCurrentFrame(notifyPaint: true);
      } else {
        if (!_ticker.isActive) _ticker.start();
      }
    }
  }

  @override
  void dispose() {
    _cancelSpeechTurn();
    _snapshotSub?.cancel();
    _ticker.dispose();
    _repaint.dispose();
    super.dispose();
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
    if (roomChanged) {
      _walkTarget = null;
      _playerDirection = CreatorDirection.front;
      _playerPose = CreatorPose.idle;
      _freeTapLabel = null;
      _dialogueText = null;
      _speechFeedbackText = null;
      _heldCorrectionItemId = null;
      _counterPlacedItemId = null;
      _previewedQuietOptionId = null;
      _sparkleTicks = 0;
    }

    if (next.activePrompt == null) {
      _heldCorrectionItemId = null;
      _counterPlacedItemId = null;
      _previewedQuietOptionId = null;
      if (_micState != NocheMicState.right) {
        _micState = NocheMicState.ready;
      }
    } else {
      if (next.activePrompt!.kind != TownPromptKind.listening) {
        _heldCorrectionItemId = null;
      }
      if (next.activePrompt!.kind != TownPromptKind.wrongItemConfirm) {
        _counterPlacedItemId = null;
      }
      if (prev?.activePrompt != next.activePrompt) {
        _speechFeedbackText = null;
        _previewedQuietOptionId = null;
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
    final building = pack.layout.buildingById(snapshot.currentBuildingId);
    final roomId = snapshot.currentRoomId ?? building?.entryRoomId;
    if (roomId != null && pack.rooms.containsKey(roomId)) {
      return pack.rooms[roomId];
    }
    for (final room in pack.rooms.values) {
      if (room.buildingId == snapshot.currentBuildingId) return room;
    }
    return null;
  }

  bool _isHomeBuilding(TownSnapshot snapshot, TownPack pack) {
    final building = pack.layout.buildingById(snapshot.currentBuildingId);
    if (building?.primaryArea == NeedArea.tired) return true;
    if (snapshot.currentBuildingId == 'home') return true;
    final room = _resolveRoomLayout(snapshot, pack);
    final looksLikeShop =
        room != null &&
        (room.spots.containsKey('clerk') || room.spots.containsKey('counter'));
    if (looksLikeShop) return false;
    return pack.layout.buildings.isNotEmpty &&
        snapshot.currentBuildingId == pack.layout.buildings.first.id;
  }

  void _syncRoomAndRender({
    required bool notifyPaint,
    bool deferFrameCallback = false,
  }) {
    final snapshot = _snapshot;
    final pack = widget.services.townPack;
    final layout = _resolveRoomLayout(snapshot, pack);
    if (snapshot == null || pack == null || layout == null) {
      _bundle = null;
      _ppEngine = null;
      _loadedRoomKey = null;
      return;
    }

    final roomKey = '${snapshot.currentBuildingId}:${layout.id}';
    if (_loadedRoomKey != roomKey) {
      _loadedRoomKey = roomKey;
      final isHome = _isHomeBuilding(snapshot, pack);
      _bundle = TownRoomVisualBundle.build(
        layout: layout,
        pack: pack,
        isHomeBuilding: isHome,
      );
      _ppEngine = PpEngine(w: layout.sizeW, h: layout.sizeH, s: 26);
      final spawn = layout.spots['spawn'];
      _playerX = spawn?.x ?? (layout.sizeW / 2);
      _playerY = spawn?.y ?? (layout.sizeH * 0.7);
      final clamped = _bundle!.runtime.clampToWalkable(_playerX, _playerY);
      _playerX = clamped.x;
      _playerY = clamped.y;

      final initW = math.min(_frame.w, layout.sizeW);
      final initH = math.min(_frame.h, layout.sizeH);
      if (initW > 0 && initH > 0 && (initW != _frame.w || initH != _frame.h)) {
        _frame = StoryFrame(initW, initH, 1);
        _displayPixels = Uint32List(initW * initH);
      }
    }

    _renderCurrentFrame(
      notifyPaint: notifyPaint,
      deferFrameCallback: deferFrameCallback,
    );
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
    final flags = TownVisualFlags.computeFlags(
      layout: bundle.layout,
      snapshot: snapshot,
      isHomeBuilding: isHome,
      activeHomeItemToggles: _activeHomeItemToggles,
    );
    _activeVisualFlags = flags;
    _displayedTopNeed = TownVisualFlags.topNeedFor(snapshot.areaNeeds);

    _cam = bundle.runtime.cameraAt(_playerX, _playerY, zoom: 1, frame: _frame);

    final prompt = snapshot.activePrompt;
    final listeningIds =
        prompt != null && prompt.kind == TownPromptKind.listening
        ? [
            for (final opt in prompt.options)
              if ((opt.itemId ?? opt.id).isNotEmpty) (opt.itemId ?? opt.id),
          ]
        : const <String>[];

    _npcHitRects = bundle.renderFrame(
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

    if (_sparkleTicks > 0) {
      _sparkleTicks--;
    }

    _renderCurrentFrame(notifyPaint: true);
  }

  void _movePlayerTo(TownPoint target, TownRoomVisualBundle bundle) {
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

    // 1. Check NPCs in picture space.
    for (final entry in _npcHitRects.entries) {
      final r = entry.value;
      if (p.x >= r.x && p.x < r.x + r.w && p.y >= r.y && p.y < r.y + r.h) {
        _movePlayerTo((x: r.x + r.w / 2, y: r.y + r.h + 10), bundle);
        _handleTapNpc(entry.key);
        return;
      }
    }

    // 2. Check room touchAreas.
    final area = bundle.runtime.hitTestPicture(p.x, p.y);
    if (area != null) {
      _movePlayerTo((x: area.x + area.w / 2, y: area.y + area.h), bundle);
      _handleTouchAreaOrItemTap(touchAreaId: area.id, itemId: area.itemId);
      return;
    }

    // 3. Check placed functional home items that may sit outside touchAreas.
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

    // 4. Empty floor: walk there smoothly (or snap when reduceMotion is on).
    setState(() {
      _movePlayerTo((x: p.x, y: p.y), bundle);
      _renderCurrentFrame(notifyPaint: true);
    });
  }

  void _handleTouchAreaOrItemTap({
    required String touchAreaId,
    String? itemId,
  }) {
    final engine = widget.services.townEngine;
    final snapshot = _snapshot;
    final pack = widget.services.townPack;
    if (engine == null || snapshot == null || pack == null) return;

    final prompt = snapshot.activePrompt;
    if (prompt != null &&
        prompt.kind == TownPromptKind.listening &&
        itemId != null) {
      _handleListeningPick(itemId);
      return;
    }

    // Toggle placed functional home item state if placed in Home.
    if (_isHomeBuilding(snapshot, pack) &&
        itemId != null &&
        snapshot.homeItemStates[itemId] == true) {
      if (_activeHomeItemToggles.contains(itemId)) {
        _activeHomeItemToggles.remove(itemId);
      } else {
        _activeHomeItemToggles.add(itemId);
      }
    }

    final event = engine.dispatch(TapObject(touchAreaId, itemId: itemId));
    widget.services.clips.tone(587.33, dur: 0.09, wave: 'sine', vol: 0.04);

    String? echo;
    if (event is TownObjectReactedEvent) {
      echo =
          event.label ??
          (event.itemId != null ? pack.items[event.itemId!]?.lemma : null);
      if (event.clipId != null && event.clipId!.isNotEmpty) {
        unawaited(widget.services.clips.play(event.clipId!));
      }
    } else if (itemId != null) {
      echo = pack.items[itemId]?.lemma;
    }

    setState(() {
      _lastReactedTouchAreaId = touchAreaId;
      _sparkleTicks = widget.services.reduceMotion ? 0 : 12;
      _freeTapLabel = echo;
      _renderCurrentFrame(notifyPaint: true);
    });
  }

  void _handleTapNpc(String npcId) {
    final engine = widget.services.townEngine;
    if (engine == null) return;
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

    if (clipId != null && clipId.isNotEmpty) {
      unawaited(widget.services.clips.play(clipId));
    } else if (engine.state.activePrompt?.clipId != null &&
        engine.state.activePrompt!.clipId!.isNotEmpty) {
      unawaited(widget.services.clips.play(engine.state.activePrompt!.clipId!));
    }

    setState(() {
      _dialogueText = line;
      _speechFeedbackText = null;
      _heldCorrectionItemId = null;
      _renderCurrentFrame(notifyPaint: true);
    });
  }

  void _handleListeningPick(String itemId) {
    final engine = widget.services.townEngine;
    if (engine == null) return;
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

  void _handleRepeat() {
    final engine = widget.services.townEngine;
    if (engine == null) return;
    final event = engine.dispatch(const RepeatPrompt());
    String? clipId;
    if (event is TownDialogueEvent) {
      clipId = event.clipId;
    }
    clipId ??= _snapshot?.activePrompt?.clipId;
    if (clipId != null && clipId.isNotEmpty) {
      unawaited(widget.services.clips.play(clipId));
    }
  }

  void _handleWalkAway() {
    _cancelSpeechTurn();
    final engine = widget.services.townEngine;
    engine?.dispatch(const WalkAway());
    setState(() {
      _dialogueText = null;
      _speechFeedbackText = null;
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
    setState(() {
      _quietMode = next;
      if (next) {
        _micState = NocheMicState.ready;
      }
    });
    widget.onQuietModeChanged?.call(next);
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

  void _handleBuyItem(String itemId) {
    final engine = widget.services.townEngine;
    if (engine == null) return;
    engine.dispatch(BuyItem(itemId));
    widget.services.clips.tone(659.25, dur: 0.08, wave: 'sine', vol: 0.04);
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

  void _handleTravel(String buildingId) {
    final engine = widget.services.townEngine;
    if (engine == null || _snapshot?.currentBuildingId == buildingId) return;
    _cancelSpeechTurn();
    engine.dispatch(TravelTo(buildingId));
  }

  String _buildingLabel(TownBuilding b, TownPack pack) {
    final signKey = 'sign_${b.id}';
    final signText = pack.signs[signKey];
    if (signText != null && signText.isNotEmpty) return signText;
    final roomSignKey = pack.rooms[b.entryRoomId]?.signAnchors
        .map((a) => pack.signs[a.textKey])
        .firstWhere((s) => s != null && s.isNotEmpty, orElse: () => null);
    if (roomSignKey != null && roomSignKey.isNotEmpty) return roomSignKey;
    return TownWording.buildingFallbackLabel(b.id);
  }

  List<TownItem> _shoppableHomeItems(TownPack pack, TownSnapshot snapshot) {
    final owned = snapshot.ownedHomeItems.toSet();
    return [
      for (final item in pack.items.values)
        if (TownVisualFlags.isFunctionalHomeItem(item) &&
            !owned.contains(item.id))
          item,
    ];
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

    return ColoredBox(
      color: NocheColors.ground,
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final maxW = constraints.maxWidth.isFinite
                ? constraints.maxWidth
                : 390.0;
            final maxH = constraints.maxHeight.isFinite
                ? constraints.maxHeight
                : 844.0;
            final isShortLandscape = maxW >= 600 && maxH <= 480;

            final stageAvailW = isShortLandscape
                ? (maxW * 0.44).clamp(180.0, 420.0)
                : (maxW - 32).clamp(180.0, 432.0);
            final stageAvailH = isShortLandscape
                ? (maxH - 70).clamp(180.0, 384.0)
                : (maxH * 0.50).clamp(200.0, 460.0);

            _ensureFrameForStage(
              availW: stageAvailW,
              availH: stageAvailH,
              dpr: dpr,
              layout: bundle.layout,
              bundle: bundle,
              snapshot: snapshot,
              pack: pack,
              isHome: isHome,
            );

            var pxScale = pixelViewScale(
              availableWidth: stageAvailW,
              devicePixelRatio: dpr,
              width: _frame.w,
            );
            while (pxScale > 1 && (_frame.h * pxScale / dpr) > stageAvailH) {
              pxScale--;
            }
            final displayW = (_frame.w * pxScale / dpr).clamp(1.0, stageAvailW);
            final displayH = (_frame.h * pxScale / dpr).clamp(1.0, stageAvailH);

            final topBar = _buildTopBar(
              snapshot: snapshot,
              pack: pack,
              isHome: isHome,
              locale: locale,
            );
            final stageWidget = _buildStage(
              snapshot: snapshot,
              pack: pack,
              bundle: bundle,
              displayW: displayW,
              displayH: displayH,
              locale: locale,
            );
            final controlsPanel = _buildInteractionPanel(
              snapshot: snapshot,
              pack: pack,
              isHome: isHome,
              dir: dir,
              locale: locale,
            );

            if (isShortLandscape) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  topBar,
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(
                        16,
                        0,
                        16,
                        8,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          stageWidget,
                          const SizedBox(width: 16),
                          Expanded(
                            child: SingleChildScrollView(child: controlsPanel),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                topBar,
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsetsDirectional.fromSTEB(
                      16,
                      0,
                      16,
                      16,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(child: stageWidget),
                        const SizedBox(height: 12),
                        controlsPanel,
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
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
    final targetW = math.min(fitted.w, maxLayW);
    final targetH = math.min(fitted.h, maxLayH);
    if (targetW <= 0 || targetH <= 0) return;
    if (targetW != _frame.w || targetH != _frame.h) {
      _frame = StoryFrame(targetW, targetH, fitted.scale);
      _displayPixels = Uint32List(targetW * targetH);
      _renderCurrentFrame(notifyPaint: false, deferFrameCallback: true);
    }
  }

  Widget _buildTopBar({
    required TownSnapshot snapshot,
    required TownPack pack,
    required bool isHome,
    required Locale locale,
  }) {
    final unlockedBuildings = [
      for (final b in pack.layout.buildings)
        if (snapshot.unlockedBuildingIds.isEmpty ||
            snapshot.unlockedBuildingIds.contains(b.id))
          b,
    ];

    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 6, 16, 6),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final b in unlockedBuildings) ...[
              b.id == snapshot.currentBuildingId
                  ? NochePill.selected(
                      key: TownRoomScreen.buildingTabKey(b.id),
                      label: _buildingLabel(b, pack),
                      script: pack.language.script,
                      locale: locale,
                      onPressed: () => _handleTravel(b.id),
                    )
                  : NochePill.outline(
                      key: TownRoomScreen.buildingTabKey(b.id),
                      label: _buildingLabel(b, pack),
                      script: pack.language.script,
                      locale: locale,
                      onPressed: () => _handleTravel(b.id),
                    ),
              const SizedBox(width: 8),
            ],
            Semantics(
              toggled: _quietMode,
              label: _quietMode
                  ? TownWording.quietModeOnSemantic
                  : TownWording.quietModeOffSemantic,
              child: _quietMode
                  ? NochePill.selected(
                      key: TownRoomScreen.quietToggleKey,
                      label: TownWording.quietModeLabel,
                      leading: NocheIcon(
                        NocheIcons.headphones,
                        size: 16,
                        color: NocheColors.ground,
                      ),
                      onPressed: _toggleQuietMode,
                    )
                  : NochePill.outline(
                      key: TownRoomScreen.quietToggleKey,
                      label: TownWording.quietModeLabel,
                      leading: NocheIcon(
                        NocheIcons.headphones,
                        size: 16,
                        color: NocheColors.text,
                      ),
                      onPressed: _toggleQuietMode,
                    ),
            ),
            const SizedBox(width: 8),
            _itemsDrawerOpen
                ? NochePill.selected(
                    key: TownRoomScreen.itemsDrawerToggleKey,
                    label: isHome
                        ? TownWording.homeItemsButton
                        : TownWording.shopItemsButton,
                    onPressed: () =>
                        setState(() => _itemsDrawerOpen = !_itemsDrawerOpen),
                  )
                : NochePill.outline(
                    key: TownRoomScreen.itemsDrawerToggleKey,
                    label: isHome
                        ? TownWording.homeItemsButton
                        : TownWording.shopItemsButton,
                    onPressed: () =>
                        setState(() => _itemsDrawerOpen = !_itemsDrawerOpen),
                  ),
            if (isHome && widget.onOpenCloset != null) ...[
              const SizedBox(width: 8),
              NochePill.outline(
                key: TownEntryScreen.closetButtonKey,
                label: TownWording.closetButton,
                leading: const NocheIcon(
                  TownIcons.body,
                  size: 16,
                  color: NocheColors.text,
                ),
                onPressed: widget.onOpenCloset,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildStage({
    required TownSnapshot snapshot,
    required TownPack pack,
    required TownRoomVisualBundle bundle,
    required double displayW,
    required double displayH,
    required Locale locale,
  }) {
    final visibleSigns = bundle.runtime.signRects(
      _cam,
      frameW: _frame.w,
      frameH: _frame.h,
      onlyVisible: true,
    );
    final signPlacements = <TownSignPlacement>[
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

    final buildingLabel =
        pack.signs['sign_${snapshot.currentBuildingId}'] ??
        TownWording.buildingFallbackLabel(snapshot.currentBuildingId);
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
        child: ClipRRect(
          borderRadius: BorderRadius.circular(NocheSize.tileRadius),
          child: TownSignOverlay(
            key: TownRoomScreen.signOverlayKey,
            sceneWidth: _frame.w,
            sceneHeight: _frame.h,
            signs: signPlacements,
            languageDirection: pack.language.direction,
            script: pack.language.script,
            locale: locale,
            child: PixelView(
              key: TownRoomScreen.stagePixelViewKey,
              pixels: _displayPixels,
              width: _frame.w,
              height: _frame.h,
              repaint: _repaint,
              onTapPixel: _handleTapPixel,
              semanticLabel: TownWording.roomSceneSemantic(buildingLabel),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildInteractionPanel({
    required TownSnapshot snapshot,
    required TownPack pack,
    required bool isHome,
    required TextDirection dir,
    required Locale locale,
  }) {
    final prompt = snapshot.activePrompt;
    final npcs =
        pack.npcs.values
            .where((n) => n.homeBuildingId == snapshot.currentBuildingId)
            .toList()
          ..sort((a, b) => a.id.compareTo(b.id));

    final bubbleText = _speechFeedbackText ?? prompt?.text ?? _dialogueText;
    final showQuietBubbles =
        _quietMode &&
        snapshot.learnerLevel.index >= CefrLevel.a2.index &&
        prompt != null &&
        prompt.allowQuietBubbles &&
        prompt.options.length >= 2 &&
        prompt.options.length <= 3;

    final showMic =
        !_quietMode &&
        prompt != null &&
        (prompt.kind == TownPromptKind.speaking ||
            prompt.kind == TownPromptKind.wrongItemConfirm);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (npcs.isNotEmpty) ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final npc in npcs)
                NochePill.outline(
                  key: TownRoomScreen.npcKey(npc.id),
                  label: npc.name,
                  semanticLabel: TownWording.tapNpcSemantic(npc.name),
                  script: pack.language.script,
                  locale: locale,
                  onPressed: () => _handleTapNpc(npc.id),
                ),
            ],
          ),
          const SizedBox(height: 10),
        ],

        if (_freeTapLabel != null && _freeTapLabel!.isNotEmpty) ...[
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Container(
              key: TownRoomScreen.freeTapEchoKey,
              padding: const EdgeInsetsDirectional.symmetric(
                horizontal: 14,
                vertical: 8,
              ),
              decoration: BoxDecoration(
                color: NocheColors.chip,
                borderRadius: BorderRadius.circular(NocheSize.chipRadius),
                border: Border.all(color: NocheColors.line, width: 1),
              ),
              child: Text(
                _freeTapLabel!,
                textDirection: dir,
                locale: locale,
                style: NocheType.forScript(
                  NocheType.rowTitle,
                  pack.language.script,
                ).copyWith(color: NocheColors.text),
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],

        if (bubbleText != null && bubbleText.isNotEmpty) ...[
          LessonSpeechBubble(
            key: TownRoomScreen.dialogueBubbleKey,
            text: bubbleText,
            textDirection: dir,
            script: pack.language.script,
            locale: locale,
            tailSide: BubbleTailSide.none,
            dark: true,
          ),
          const SizedBox(height: 10),
        ],

        if (prompt != null) ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              NochePill.outline(
                key: TownRoomScreen.repeatButtonKey,
                label: TownWording.repeatButton,
                leading: NocheIcon(
                  NocheIcons.speaker,
                  size: 16,
                  color: NocheColors.text,
                ),
                onPressed: _handleRepeat,
              ),
              NochePill.outline(
                key: TownRoomScreen.walkAwayButtonKey,
                label: TownWording.walkAwayButton,
                onPressed: _handleWalkAway,
              ),
            ],
          ),
          const SizedBox(height: 10),
        ],

        if (prompt != null &&
            prompt.kind == TownPromptKind.listening &&
            prompt.options.isNotEmpty) ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final opt in prompt.options)
                NochePill.outline(
                  key: TownRoomScreen.listeningOptionKey(opt.itemId ?? opt.id),
                  label: opt.label,
                  script: pack.language.script,
                  locale: locale,
                  onPressed: () => _handleListeningPick(opt.itemId ?? opt.id),
                ),
            ],
          ),
          const SizedBox(height: 10),
        ],

        if (prompt != null &&
            prompt.kind == TownPromptKind.wrongItemConfirm &&
            prompt.options.isNotEmpty) ...[
          // Engine contract (TownWorldEngine._handleSubmitListeningPick):
          // Explicitly handles TownPromptKind.wrongItemConfirm: 'retry'
          // returns to speaking; 'confirm_wrong' / pendingWrongItemId records
          // (Skill.mouth, ok: false) and never awards speaking credit.
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final opt in prompt.options)
                NochePill.outline(
                  key: TownRoomScreen.wrongItemOptionKey(opt.id),
                  label: opt.label,
                  script: pack.language.script,
                  locale: locale,
                  onPressed: () => _handleListeningPick(opt.id),
                ),
            ],
          ),
          const SizedBox(height: 10),
        ],

        if (showMic) ...[
          Center(
            child: NocheMic.custom(
              key: TownRoomScreen.micButtonKey,
              state: _micState,
              micWords: pack.language.micWords,
              script: pack.language.script,
              textDirection: dir,
              locale: locale,
              a11yWords: pack.language.a11yWords,
              onPressed:
                  (_micState == NocheMicState.ready ||
                      _micState == NocheMicState.notYet)
                  ? _handleMicPressed
                  : null,
            ),
          ),
          const SizedBox(height: 10),
        ],

        if (showQuietBubbles) ...[
          // Engine contract (TownWorldEngine._handleSubmitQuietBubble):
          // - First SubmitQuietBubble(choice.id) from onPreview arms
          //   _armedQuietBubbleOptionId while keeping _activePrompt open and
          //   returns a TownQuietReplyEvent for audio preview.
          // - Tapping a different bubble re-arms _armedQuietBubbleOptionId to
          //   the new choice without confirming or clearing _activePrompt.
          // - Second SubmitQuietBubble(choice.id) with the same optionId from
          //   onConfirm confirms the reply and calls
          //   _clearPromptState(emitSnapshot: true), advancing dialogue with
          //   zero ProgressStore.answer mastery credit.
          TownQuietReplyBubbles.controlled(
            key: TownRoomScreen.quietBubblesKey,
            choices: [
              for (final opt in prompt.options)
                TownQuietReplyChoice.fromPromptOption(opt),
            ],
            previewedId: _previewedQuietOptionId,
            onPreview: (choice) {
              setState(() => _previewedQuietOptionId = choice.id);
              final event = widget.services.townEngine?.dispatch(
                SubmitQuietBubble(choice.id),
              );
              final clipId =
                  (choice.clipId != null && choice.clipId!.isNotEmpty)
                  ? choice.clipId
                  : (event is TownQuietReplyEvent ? event.clipId : null);
              if (clipId != null && clipId.isNotEmpty) {
                unawaited(widget.services.clips.play(clipId));
              }
            },
            onConfirm: (choice) {
              setState(() => _previewedQuietOptionId = null);
              widget.services.townEngine?.dispatch(
                SubmitQuietBubble(choice.id),
              );
            },
            languageDirection: pack.language.direction,
            script: pack.language.script,
            locale: locale,
          ),
          const SizedBox(height: 10),
        ],

        if (_itemsDrawerOpen)
          _buildItemsDrawer(
            snapshot: snapshot,
            pack: pack,
            isHome: isHome,
            dir: dir,
            locale: locale,
          ),
      ],
    );
  }

  Widget _buildItemsDrawer({
    required TownSnapshot snapshot,
    required TownPack pack,
    required bool isHome,
    required TextDirection dir,
    required Locale locale,
  }) {
    if (!isHome) {
      final shopItems = _shoppableHomeItems(pack, snapshot);
      return NocheCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              TownWording.shopItemsButton,
              style: NocheType.rowTitle.copyWith(color: NocheColors.text),
            ),
            const SizedBox(height: 8),
            if (shopItems.isEmpty)
              Text(
                TownWording.placedLabel,
                style: NocheType.bodySmall.copyWith(color: NocheColors.label),
              )
            else
              for (final item in shopItems)
                Padding(
                  padding: const EdgeInsetsDirectional.only(bottom: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          item.lemma,
                          textDirection: dir,
                          locale: locale,
                          style: NocheType.forScript(
                            NocheType.bodyLarge,
                            pack.language.script,
                          ).copyWith(color: NocheColors.text),
                        ),
                      ),
                      NochePill.outline(
                        key: TownRoomScreen.buyItemKey(item.id),
                        label: TownWording.buyAction,
                        onPressed: () => _handleBuyItem(item.id),
                      ),
                    ],
                  ),
                ),
          ],
        ),
      );
    }

    return NocheCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            TownWording.homeItemsButton,
            style: NocheType.rowTitle.copyWith(color: NocheColors.text),
          ),
          const SizedBox(height: 8),
          if (snapshot.ownedHomeItems.isEmpty)
            Text(
              TownWording.shopItemsButton,
              style: NocheType.bodySmall.copyWith(color: NocheColors.label),
            )
          else
            for (final id in snapshot.ownedHomeItems)
              Padding(
                padding: const EdgeInsetsDirectional.only(bottom: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        pack.items[id]?.lemma ??
                            TownWording.buildingFallbackLabel(id),
                        textDirection: dir,
                        locale: locale,
                        style: NocheType.forScript(
                          NocheType.bodyLarge,
                          pack.language.script,
                        ).copyWith(color: NocheColors.text),
                      ),
                    ),
                    if (snapshot.homeItemStates[id] == true)
                      _activeHomeItemToggles.contains(id)
                          ? NochePill.selected(
                              key: TownRoomScreen.useHomeItemKey(id),
                              label: TownWording.useAction,
                              semanticLabel:
                                  TownWording.itemInteractionSemantic(
                                    pack.items[id]?.lemma ?? id,
                                  ),
                              onPressed: () => _handleUseHomeItem(id),
                            )
                          : NochePill.outline(
                              key: TownRoomScreen.useHomeItemKey(id),
                              label: TownWording.useAction,
                              semanticLabel:
                                  TownWording.itemInteractionSemantic(
                                    pack.items[id]?.lemma ?? id,
                                  ),
                              onPressed: () => _handleUseHomeItem(id),
                            )
                    else
                      NochePill.outline(
                        key: TownRoomScreen.placeItemKey(id),
                        label: TownWording.placeAction,
                        onPressed: () => _handlePlaceHomeItem(id),
                      ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}
