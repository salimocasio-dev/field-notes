import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_town/src/motion.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/town_a1_layer.dart';
import 'package:feature_town/src/town_map_art.dart';
import 'package:feature_town/src/town_map_painter.dart';
import 'package:feature_town/src/town_play_time.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/town_room_visual_cache.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/town_street_router.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:feature_town/src/wording.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:material_ui/material_ui.dart';

class _MapFrameNotifier extends ChangeNotifier {
  void notify() => notifyListeners();
}

/// Shared widget keys for [TownMapScreen].
abstract final class TownMapKeys {
  static const Key screenKey = ValueKey<String>('town_map_screen');
  static const Key pixelViewKey = ValueKey<String>('town_map_pixel_view');
  static const Key backToRoomKey = ValueKey<String>('town_map_back_to_room');
  static const Key timeBlockKey = ValueKey<String>('town_map_time_block');
  static const Key lockedHintKey = ValueKey<String>('town_map_locked_hint');
  static const Key travelBannerKey = ValueKey<String>('town_map_travel_banner');

  static Key buildingCardKey(String id) =>
      ValueKey<String>('town_map_building_$id');
  static Key buildingLockKey(String id) =>
      ValueKey<String>('town_map_lock_$id');
  static Key needBadgeKey(String id) =>
      ValueKey<String>('town_map_need_badge_$id');
  static Key planIndicatorKey(String id) =>
      ValueKey<String>('town_map_plan_$id');
}

/// Coherent exterior Town Map screen displaying open and locked buildings on
/// one street network, live wordless need cues, street/drive travel, and
/// target-room pre-baking before arrival.
class TownMapScreen extends StatefulWidget {
  const TownMapScreen({
    super.key,
    required this.services,
    this.spritePack,
    this.worldSprites,
    this.roomCache,
    this.onBackToRoom,
    this.onTravelCompleted,
    this.onFrameRendered,
    this.lifeStage,
  });

  final Services services;
  final CreatorSpritePack? spritePack;
  final TownWorldSpritePack? worldSprites;
  final TownRoomVisualCache? roomCache;
  final VoidCallback? onBackToRoom;
  final void Function(String buildingId, TownPlan? resolvedPlan)?
  onTravelCompleted;

  /// Retained for [TownEntryScreen] API compatibility until #1400; unused by
  /// the GPU Canvas renderer.
  final ValueChanged<Uint32List>? onFrameRendered;
  final String? lifeStage;

  @override
  State<TownMapScreen> createState() => TownMapScreenState();
}

class TownMapScreenState extends State<TownMapScreen>
    with TickerProviderStateMixin {
  static const int _logicalW = 216;
  static const int _logicalH = 384;
  static const double _minZoom = 1.0;
  static const double _maxZoom = 1.8;

  int _stageLogicalW = _logicalW;
  bool _isRtl = false;
  double _minSunTopY = 0.0;

  final _MapFrameNotifier _repaint = _MapFrameNotifier();
  late final Ticker _ticker;
  late final TownPlayTimeTracker _playTime;
  bool _tickerEnabled = true;
  late final AnimationController _travelController;
  late TownRoomVisualCache _roomCache;
  StreamSubscription<TownSnapshot>? _snapshotSub;
  StreamSubscription<void>? _progressSub;

  TownSnapshot? _snapshot;
  TownSave? _cachedSave;
  Set<String> _effectiveUnlockedBuildingIds = const {};
  TownSnapshot? _effectiveSnapshot;
  CreatorSpritePack? _spritePack;
  TownWorldSpritePack? _worldSprites;

  TownMapFrameState? _currentFrameState;
  Map<String, TownPicRect> _buildingHitRects = const {};

  double _animBaseSeconds = 0.0;
  double _animSeconds = 0.0;

  bool _isTravelling = false;
  TownRoutePath? _activeRoute;
  String? _travellingToBuildingId;
  double _travelProgress = 0.0;
  double _panX = 0.0;
  double _panY = 0.0;
  double _zoom = 1.0;
  double _zoomAtScaleStart = 1.0;
  bool _targetRoomPrebaked = false;
  String? _mapHint;

  /// Current immutable GPU Town Map frame state.
  TownMapFrameState? get currentFrameState => _currentFrameState;

  /// Current logical map stage dimensions (expands horizontally on landscape).
  ({int w, int h}) get currentFrame => (w: _stageLogicalW, h: _logicalH);

  /// Whether a street/drive travel animation is currently in progress.
  bool get isTravelling => _isTravelling;

  /// Active street route during travel, or `null` when idle.
  TownRoutePath? get activeRoute => _activeRoute;

  /// Destination building ID during travel, or `null` when idle.
  String? get travellingToBuildingId => _travellingToBuildingId;

  /// Whether the destination room bundle was pre-baked during travel.
  bool get targetRoomPrebaked => _targetRoomPrebaked;

  /// Visual cache shared between the Town Map and [TownRoomScreen].
  TownRoomVisualCache get roomCache => _roomCache;

  void _syncPlayTimeVisibility() {
    _playTime.setScreenVisible(
      _snapshot != null && widget.services.townPack != null && _tickerEnabled,
    );
  }

  @override
  void initState() {
    super.initState();
    _playTime = TownPlayTimeTracker(
      progress: widget.services.progress,
      clock: widget.services.clock,
    );
    _roomCache = widget.roomCache ?? TownRoomVisualCache();
    _worldSprites = widget.worldSprites ?? TownWorldSpritePack.loadedOrNull;
    if (_worldSprites == null) {
      TownWorldSpritePack.load()
          .then((pack) {
            if (!mounted || _worldSprites != null) return;
            setState(() {
              _worldSprites = pack;
              _renderCurrentFrame(notifyPaint: true);
            });
          })
          .catchError((Object _) {});
    }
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
    _travelController =
        AnimationController(vsync: this, duration: TownMotion.streetTravel)
          ..addListener(_onTravelTick)
          ..addStatusListener(_onTravelStatus);

    _refreshCachedSave();
    _bindEngine(widget.services.townEngine);
    _bindProgress(widget.services.progress);
    _refreshEffectiveMapState();
    _renderCurrentFrame(notifyPaint: false);
    _syncPlayTimeVisibility();
    if (!widget.services.reduceMotion) {
      _ticker.start();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    final nextRtl = Directionality.maybeOf(context) == TextDirection.rtl;
    if (_isRtl != nextRtl) {
      _isRtl = nextRtl;
      _renderCurrentFrame(notifyPaint: false);
    }
    _syncPlayTimeVisibility();
  }

  @override
  void didUpdateWidget(TownMapScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    _playTime.updateServices(
      progress: widget.services.progress,
      clock: widget.services.clock,
    );
    if (!identical(oldWidget.roomCache, widget.roomCache) &&
        widget.roomCache != null) {
      _roomCache = widget.roomCache!;
    }
    if (!identical(oldWidget.spritePack, widget.spritePack) &&
        widget.spritePack != null) {
      _spritePack = widget.spritePack;
    }
    if (!identical(oldWidget.worldSprites, widget.worldSprites) &&
        widget.worldSprites != null) {
      _worldSprites = widget.worldSprites;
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
        !identical(oldWidget.services.townEngine, widget.services.townEngine) ||
        !identical(oldWidget.services.progress, widget.services.progress) ||
        oldWidget.spritePack != widget.spritePack ||
        oldWidget.worldSprites != widget.worldSprites ||
        oldWidget.lifeStage != widget.lifeStage) {
      _refreshEffectiveMapState();
      _renderCurrentFrame(notifyPaint: true);
    }
    if (oldWidget.services.reduceMotion != widget.services.reduceMotion) {
      if (widget.services.reduceMotion) {
        if (_ticker.isActive) _ticker.stop();
        _animBaseSeconds = _animSeconds;
        _renderCurrentFrame(notifyPaint: true);
      } else {
        _animBaseSeconds = _animSeconds;
        if (!_ticker.isActive) _ticker.start();
      }
    }
    _syncPlayTimeVisibility();
  }

  @override
  void dispose() {
    _snapshotSub?.cancel();
    _progressSub?.cancel();
    _playTime.dispose();
    _travelController
      ..removeListener(_onTravelTick)
      ..removeStatusListener(_onTravelStatus)
      ..dispose();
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
        _refreshEffectiveMapState();
        _renderCurrentFrame(notifyPaint: true);
      });
    });
  }

  void _bindEngine(TownEngine? engine) {
    if (engine == null) {
      _snapshot = null;
      return;
    }
    _snapshot = engine.state;
    _snapshotSub = engine.changes.listen(_handleSnapshot);
  }

  void _handleSnapshot(TownSnapshot next) {
    if (!mounted) return;
    setState(() {
      _snapshot = next;
      _refreshEffectiveMapState();
      _renderCurrentFrame(notifyPaint: true);
    });
    _syncPlayTimeVisibility();
  }

  void _refreshEffectiveMapState() {
    final snapshot = _snapshot;
    final pack = widget.services.townPack;
    if (snapshot == null) {
      _effectiveUnlockedBuildingIds = const {};
      _effectiveSnapshot = null;
      return;
    }
    if (pack == null) {
      _effectiveUnlockedBuildingIds = snapshot.unlockedBuildingIds.isEmpty
          ? {snapshot.currentBuildingId}
          : snapshot.unlockedBuildingIds;
      _effectiveSnapshot = snapshot;
      return;
    }

    final unlockedStages = snapshot.learnerLevel == CefrLevel.a1
        ? TownA1Layer.computeUnlockedA1Stages(
            pack: pack,
            progress: widget.services.progress,
          )
        : null;
    final unlocked = <String>{
      for (final b in TownStreetRouter.mapLayout(pack.layout).buildings)
        if (TownA1Layer.isBuildingUnlockedForA1(
          building: b,
          snapshot: snapshot,
          pack: pack,
          progress: widget.services.progress,
          unlockedStages: unlockedStages,
        ))
          b.id,
      snapshot.currentBuildingId,
    };
    final kidMode = _isA1KidMode(snapshot, pack);
    final effectiveBuildingNeeds = kidMode
        ? {
            for (final entry in snapshot.buildingNeeds.entries)
              entry.key: {
                for (final area in entry.value)
                  if (area != NeedArea.bills) area,
              },
          }
        : snapshot.buildingNeeds;

    _effectiveUnlockedBuildingIds = Set.unmodifiable(unlocked);
    _effectiveSnapshot = TownSnapshot(
      currentBuildingId: snapshot.currentBuildingId,
      currentRoomId: snapshot.currentRoomId,
      timeBlock: snapshot.timeBlock,
      townDay: snapshot.townDay,
      learnerLevel: snapshot.learnerLevel,
      areaNeeds: snapshot.areaNeeds,
      buildingNeeds: effectiveBuildingNeeds,
      slumpTier: snapshot.slumpTier,
      activePrompt: snapshot.activePrompt,
      homeItemStates: snapshot.homeItemStates,
      ownedHomeItems: snapshot.ownedHomeItems,
      activePlans: snapshot.activePlans,
      money: snapshot.money,
      appearance: snapshot.appearance,
      unlockedBuildingIds: _effectiveUnlockedBuildingIds,
      quietMode: snapshot.quietMode,
    );
  }

  void _onTick(Duration elapsed) {
    if (!mounted || widget.services.reduceMotion) return;
    _animSeconds = _animBaseSeconds + (elapsed.inMicroseconds / 1000000.0);
    _renderCurrentFrame(notifyPaint: true);
  }

  void _onTravelTick() {
    if (!mounted || !_isTravelling) return;
    _travelProgress = NocheMotion.travel.transform(_travelController.value);
    _renderCurrentFrame(notifyPaint: true);
  }

  void _onTravelStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed || !mounted || !_isTravelling) {
      return;
    }
    final destinationId = _travellingToBuildingId;
    final engine = widget.services.townEngine;
    TownPlan? resolvedPlan;
    var arrived = false;

    if (engine != null && destinationId != null) {
      final before = engine.state;
      final matchingPlans = [
        for (final plan in before.activePlans)
          if (plan.buildingId == destinationId &&
              plan.townDay == before.townDay &&
              plan.timeBlock == before.timeBlock)
            plan,
      ];
      final event = engine.dispatch(TravelTo(destinationId));
      arrived =
          event is! TownNoOpEvent &&
          engine.state.currentBuildingId == destinationId;
      if (arrived) {
        if (event is TownPlanResolvedEvent && event.remembered) {
          resolvedPlan = event.plan;
        } else if (matchingPlans.isNotEmpty) {
          resolvedPlan = matchingPlans.first;
        }
      }
    }

    setState(() {
      _isTravelling = false;
      _travellingToBuildingId = null;
      _activeRoute = null;
      _travelProgress = 0.0;
      _mapHint = arrived ? null : TownWording.travelUnavailableHint;
      _renderCurrentFrame(notifyPaint: true);
    });

    if (arrived && destinationId != null) {
      widget.onTravelCompleted?.call(destinationId, resolvedPlan);
    }
  }

  void _renderCurrentFrame({required bool notifyPaint}) {
    final effectiveSnapshot = _effectiveSnapshot;
    final pack = widget.services.townPack;
    if (effectiveSnapshot == null || pack == null) {
      return;
    }

    final frameState = TownMapArt.prepareFrame(
      width: _stageLogicalW,
      height: _logicalH,
      layout: pack.layout,
      snapshot: effectiveSnapshot,
      animSeconds: _animSeconds,
      reduceMotion: widget.services.reduceMotion,
      spritePack: _spritePack,
      worldSprites: _worldSprites,
      activeRoute: _activeRoute,
      travelProgress: _travelProgress,
      pack: pack,
      isRtl: _isRtl,
      minSunTopY: _minSunTopY,
    );
    _currentFrameState = frameState;
    _buildingHitRects = frameState.hitRects;

    if (notifyPaint) {
      _repaint.notify();
    }
  }

  bool _isA1KidMode(TownSnapshot snapshot, TownPack pack) {
    if (snapshot.learnerLevel.index >= CefrLevel.a2.index) return false;
    if (widget.lifeStage == TownSaveStore.lifeStageAdult) return false;
    if (widget.lifeStage == TownSaveStore.lifeStageKid) return true;
    return TownA1Layer.isA1KidMode(
      snapshot: snapshot,
      pack: pack,
      save: _cachedSave,
    );
  }

  bool _isBuildingOpen(TownBuilding building, TownSnapshot snapshot) {
    if (_effectiveSnapshot != null &&
        (identical(snapshot, _snapshot) ||
            identical(snapshot, _effectiveSnapshot))) {
      return _effectiveUnlockedBuildingIds.contains(building.id);
    }
    final pack = widget.services.townPack;
    if (pack == null) {
      return snapshot.unlockedBuildingIds.isEmpty
          ? building.id == snapshot.currentBuildingId
          : snapshot.unlockedBuildingIds.contains(building.id);
    }
    return TownA1Layer.isBuildingUnlockedForA1(
      building: building,
      snapshot: snapshot,
      pack: pack,
      progress: widget.services.progress,
    );
  }

  ({NeedArea area, NeedSeverity severity})? _topBuildingNeed(
    String buildingId,
    TownSnapshot snapshot,
  ) {
    final needs = snapshot.buildingNeeds[buildingId];
    if (needs == null || needs.isEmpty) return null;
    final pack = widget.services.townPack;
    final suppressBills = pack != null && _isA1KidMode(snapshot, pack);

    NeedArea? bestArea;
    var bestSeverity = NeedSeverity.none;
    var bestRank = 0;

    for (final area in NeedArea.values) {
      if (suppressBills && area == NeedArea.bills) continue;
      if (!needs.contains(area)) continue;
      final sev = snapshot.areaNeeds[area] ?? NeedSeverity.none;
      final rank = switch (sev) {
        NeedSeverity.none => 0,
        NeedSeverity.low => 1,
        NeedSeverity.medium => 2,
        NeedSeverity.high => 3,
      };
      if (bestArea == null || rank > bestRank) {
        bestArea = area;
        bestSeverity = sev;
        bestRank = rank;
      }
    }

    if (bestArea == null) return null;
    if (bestSeverity == NeedSeverity.none) {
      bestSeverity = NeedSeverity.medium;
    }
    return (area: bestArea, severity: bestSeverity);
  }

  void _selectBuilding(String buildingId) {
    if (_isTravelling) return;
    final snapshot = _snapshot;
    final pack = widget.services.townPack;
    if (snapshot == null || pack == null) return;
    final layout = TownStreetRouter.mapLayout(pack.layout);
    final building = layout.buildingById(buildingId);
    if (building == null) return;
    _playTime.recordActivity();

    if (!_isBuildingOpen(building, snapshot)) {
      widget.services.clips.tone(240.0, dur: 0.06, wave: 'sine', vol: 0.03);
      setState(() {
        _mapHint = TownWording.buildingLockedHint;
      });
      return;
    }

    final targetLayout = TownRoomVisualCache.resolveRoomLayout(
      pack,
      buildingId,
      roomId: building.entryRoomId,
    );
    if (buildingId != snapshot.currentBuildingId &&
        pack.rooms.isNotEmpty &&
        targetLayout == null) {
      setState(() {
        _mapHint = TownWording.travelUnavailableHint;
      });
      return;
    }

    var prebaked = false;
    if (targetLayout != null) {
      _roomCache.prebake(
        layout: targetLayout,
        pack: pack,
        isHomeBuilding: TownRoomVisualCache.isHomeBuildingFor(pack, buildingId),
        worldSprites: _worldSprites,
        block: snapshot.timeBlock,
      );
      prebaked = _roomCache.hasBaked(buildingId, targetLayout.id, pack: pack);
    }

    if (buildingId == snapshot.currentBuildingId) {
      setState(() {
        _mapHint = null;
        _targetRoomPrebaked = prebaked;
      });
      if (widget.onTravelCompleted != null) {
        widget.onTravelCompleted!(buildingId, null);
      } else {
        widget.onBackToRoom?.call();
      }
      return;
    }

    final currentBuilding = layout.buildingById(snapshot.currentBuildingId);
    final fromNodeId = currentBuilding?.nodeId ?? building.nodeId;
    final route = TownStreetRouter.shortestPath(
      layout,
      fromNodeId,
      building.nodeId,
      learnerLevel: snapshot.learnerLevel,
      gearIds: snapshot.appearance.gearIds,
    );

    _travelController.duration = widget.services.reduceMotion
        ? TownMotion.streetTravelReduced
        : TownMotion.streetTravel;

    setState(() {
      _mapHint = null;
      _isTravelling = true;
      _travellingToBuildingId = buildingId;
      _activeRoute = route;
      _travelProgress = 0.0;
      _targetRoomPrebaked = prebaked;
      _renderCurrentFrame(notifyPaint: true);
    });

    _travelController.forward(from: 0.0);
  }

  void _handleTapLogical(double lx, double ly) {
    final entries = _buildingHitRects.entries.toList().reversed;
    for (final entry in entries) {
      final r = entry.value;
      if (lx >= r.x && lx < r.x + r.w && ly >= r.y && ly < r.y + r.h) {
        _selectBuilding(entry.key);
        return;
      }
    }
    const pad = 8.0;
    for (final entry in entries) {
      final r = entry.value;
      if (lx >= r.x - pad &&
          lx < r.x + r.w + pad &&
          ly >= r.y - pad &&
          ly < r.y + r.h + pad) {
        _selectBuilding(entry.key);
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = _snapshot;
    final pack = widget.services.townPack;

    if (snapshot == null || pack == null) {
      return ColoredBox(
        key: TownMapKeys.screenKey,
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

    final locale = Locale(pack.language.code);
    final dir = pack.language.uiTextDirection;
    final pad = MediaQuery.paddingOf(context);

    return ColoredBox(
      key: TownMapKeys.screenKey,
      color: NocheColors.ground,
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => _playTime.recordActivity(),
        onPointerMove: (_) => _playTime.recordActivity(),
        onPointerUp: (_) => _playTime.recordActivity(),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final maxW = constraints.maxWidth.isFinite
                ? constraints.maxWidth
                : 390.0;
            final maxH = constraints.maxHeight.isFinite
                ? constraints.maxHeight
                : 844.0;
            final isPortrait = maxH >= maxW;
            final int targetLogicalW;
            if (isPortrait) {
              targetLogicalW = _logicalW;
            } else {
              final rawW = (_logicalH * (maxW / maxH)).round();
              targetLogicalW = (((rawW + 16) ~/ 32) * 32).clamp(_logicalW, 672);
            }
            final baseScale = math.max(maxW / targetLogicalW, maxH / _logicalH);
            final stageScale = baseScale * _zoom;
            final stageW = targetLogicalW * stageScale;
            final stageH = _logicalH * stageScale;
            final stageOffsetX = (maxW - stageW) * 0.5;
            final stageOffsetY = (maxH - stageH) * 0.5;
            final baseStageOffsetY = (maxH - _logicalH * baseScale) * 0.5;
            final clearanceScreenY = math.max(
              66.0,
              math.min(pad.top, 72.0) + 2.0,
            );
            final targetMinSunTopY =
                ((clearanceScreenY - baseStageOffsetY) / baseScale).clamp(
                  0.0,
                  (_logicalH * 0.14) - 12.0,
                );
            if (_stageLogicalW != targetLogicalW ||
                (_minSunTopY - targetMinSunTopY).abs() > 0.25) {
              _stageLogicalW = targetLogicalW;
              _minSunTopY = targetMinSunTopY;
              _renderCurrentFrame(notifyPaint: false);
            }
            final maxPanX = math.max(0.0, (stageW - maxW) * 0.5);
            final maxPanY = math.max(0.0, (stageH - maxH) * 0.5);
            final panX = _panX.clamp(-maxPanX, maxPanX);
            final panY = _panY.clamp(-maxPanY, maxPanY);

            final stageWidget = _buildMapStage(
              snapshot: snapshot,
              pack: pack,
              stageW: stageW,
              stageH: stageH,
              stageScale: stageScale,
              stageOffsetX: stageOffsetX,
              stageOffsetY: stageOffsetY,
              panX: panX,
              panY: panY,
              viewW: maxW,
              viewH: maxH,
              pad: pad,
              locale: locale,
              dir: dir,
            );

            return Stack(
              fit: StackFit.expand,
              children: [
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onScaleStart: (_) {
                      _zoomAtScaleStart = _zoom;
                    },
                    onScaleUpdate: (details) {
                      setState(() {
                        final nextZoom = (_zoomAtScaleStart * details.scale)
                            .clamp(_minZoom, _maxZoom);
                        final nextStageScale = baseScale * nextZoom;
                        final nextMaxPanX = math.max(
                          0.0,
                          (_stageLogicalW * nextStageScale - maxW) * 0.5,
                        );
                        final nextMaxPanY = math.max(
                          0.0,
                          (_logicalH * nextStageScale - maxH) * 0.5,
                        );
                        _zoom = nextZoom;
                        _panX = (panX + details.focalPointDelta.dx).clamp(
                          -nextMaxPanX,
                          nextMaxPanX,
                        );
                        _panY = (panY + details.focalPointDelta.dy).clamp(
                          -nextMaxPanY,
                          nextMaxPanY,
                        );
                      });
                    },
                    child: Directionality(
                      textDirection: TextDirection.ltr,
                      child: Stack(
                        clipBehavior: Clip.hardEdge,
                        children: [
                          PositionedDirectional(
                            start: stageOffsetX + panX,
                            top: stageOffsetY + panY,
                            width: stageW,
                            height: stageH,
                            child: stageWidget,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                PositionedDirectional(
                  top: pad.top + 8,
                  start: 12,
                  end: 12,
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: _buildTopBar(snapshot),
                    ),
                  ),
                ),
                if (_mapHint != null || _isTravelling)
                  PositionedDirectional(
                    bottom: pad.bottom + 12,
                    start: 12,
                    end: 12,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_mapHint != null)
                          Container(
                            key: TownMapKeys.lockedHintKey,
                            padding: const EdgeInsetsDirectional.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: NocheColors.panel.withValues(alpha: 0.92),
                              borderRadius: BorderRadius.circular(
                                NocheSize.tileRadius,
                              ),
                              border: Border.all(
                                color: NocheColors.line,
                                width: 1,
                              ),
                            ),
                            child: Row(
                              children: [
                                NocheIcon(
                                  NocheIcons.lock,
                                  size: 16,
                                  color: NocheColors.label,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _mapHint!,
                                    style: NocheType.bodySmall.copyWith(
                                      color: NocheColors.text,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (_mapHint != null && _isTravelling)
                          const SizedBox(height: 8),
                        if (_isTravelling)
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: Container(
                              key: TownMapKeys.travelBannerKey,
                              padding: const EdgeInsetsDirectional.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: NocheColors.listeningSoft.withValues(
                                  alpha: 0.94,
                                ),
                                borderRadius: BorderRadius.circular(
                                  NocheSize.chipRadius,
                                ),
                                border: Border.all(
                                  color: NocheColors.listening,
                                  width: 1,
                                ),
                              ),
                              child: Text(
                                TownWording.travellingMessage,
                                style: NocheType.button.copyWith(
                                  color: NocheColors.text,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildTopBar(TownSnapshot snapshot) {
    final pack = widget.services.townPack;
    final back =
        pack?.signs['sign_back'] ??
        pack?.items['adv_back']?.lemma ??
        TownWording.backToRoomButton;
    final block = snapshot.timeBlock;
    final time =
        pack?.signs['sign_${block.name}'] ??
        pack?.items['item_${block.name}']?.lemma ??
        (switch (block) {
          TownTimeBlock.midday => pack?.items['item_noon']?.lemma,
          TownTimeBlock.evening => pack?.items['item_night']?.lemma,
          _ => null,
        }) ??
        TownWording.timeBlockLabel(block);
    final chipBg = NocheColors.panel.withValues(alpha: 0.88);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.onBackToRoom != null) ...[
          Semantics(
            button: true,
            label: back,
            excludeSemantics: true,
            onTap: _isTravelling ? null : widget.onBackToRoom,
            child: GestureDetector(
              key: TownMapKeys.backToRoomKey,
              behavior: HitTestBehavior.opaque,
              onTap: _isTravelling ? null : widget.onBackToRoom,
              child: Container(
                constraints: const BoxConstraints(minHeight: 40),
                padding: const EdgeInsetsDirectional.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: chipBg,
                  borderRadius: BorderRadius.circular(NocheSize.chipRadius),
                  border: Border.all(color: NocheColors.line, width: 1),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const NocheIcon(
                      NocheIcons.back,
                      size: 16,
                      color: NocheColors.text,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      back,
                      maxLines: 1,
                      softWrap: false,
                      style: NocheType.labelStrong.copyWith(
                        color: NocheColors.text,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
        ],
        Container(
          key: TownMapKeys.timeBlockKey,
          constraints: const BoxConstraints(minHeight: 40),
          padding: const EdgeInsetsDirectional.symmetric(
            horizontal: 10,
            vertical: 8,
          ),
          decoration: BoxDecoration(
            color: chipBg,
            borderRadius: BorderRadius.circular(NocheSize.chipRadius),
            border: Border.all(color: NocheColors.line, width: 1),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              NocheIcon(NocheIcons.clock, size: 14, color: NocheColors.text),
              const SizedBox(width: 6),
              Text(
                time,
                maxLines: 1,
                softWrap: false,
                style: NocheType.labelStrong.copyWith(color: NocheColors.text),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMapStage({
    required TownSnapshot snapshot,
    required TownPack pack,
    required double stageW,
    required double stageH,
    required double stageScale,
    required double stageOffsetX,
    required double stageOffsetY,
    required double panX,
    required double panY,
    required double viewW,
    required double viewH,
    required EdgeInsets pad,
    required Locale locale,
    required TextDirection dir,
  }) {
    final layout = TownStreetRouter.mapLayout(pack.layout);
    final projection = TownLayoutProjection.fromLayout(
      layout,
      canvasW: _stageLogicalW,
      canvasH: _logicalH,
    );

    return SizedBox(
      width: stageW,
      height: stageH,
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Stack(
          fit: StackFit.expand,
          children: [
            TownMapCanvasView(
              key: TownMapKeys.pixelViewKey,
              frameState: () => _currentFrameState,
              width: stageW,
              height: stageH,
              logicalWidth: _stageLogicalW.toDouble(),
              logicalHeight: _logicalH.toDouble(),
              repaint: _repaint,
              onTapLogical: _handleTapLogical,
              semanticLabel: TownWording.townMapButton,
            ),
            for (final b in layout.buildings)
              ..._buildBuildingOverlays(
                building: b,
                rect:
                    _buildingHitRects[b.id] ??
                    projection.buildingRect(b, layout),
                snapshot: snapshot,
                pack: pack,
                stageScale: stageScale,
                stageW: stageW,
                stageH: stageH,
                stageOffsetX: stageOffsetX,
                stageOffsetY: stageOffsetY,
                panX: panX,
                panY: panY,
                viewW: viewW,
                viewH: viewH,
                pad: pad,
                locale: locale,
                dir: dir,
              ),
          ],
        ),
      ),
    );
  }

  static String _mapPinLabel(String fullLabel) {
    final idx = fullLabel.indexOf(' — ');
    if (idx < 0) return fullLabel;
    final head = fullLabel.substring(0, idx).trim();
    final tail = fullLabel.substring(idx + 3).trim();
    if (head.isEmpty) return tail;
    if (tail.isEmpty) return head;
    final hasDigit = RegExp(r'\d');
    if (hasDigit.hasMatch(head) && !hasDigit.hasMatch(tail)) {
      return tail;
    }
    return head;
  }

  List<Widget> _buildBuildingOverlays({
    required TownBuilding building,
    required TownPicRect rect,
    required TownSnapshot snapshot,
    required TownPack pack,
    required double stageScale,
    required double stageW,
    required double stageH,
    required double stageOffsetX,
    required double stageOffsetY,
    required double panX,
    required double panY,
    required double viewW,
    required double viewH,
    required EdgeInsets pad,
    required Locale locale,
    required TextDirection dir,
  }) {
    final overlays = <Widget>[];
    final isOpen = _isBuildingOpen(building, snapshot);
    final isCurrent = building.id == snapshot.currentBuildingId;
    final label = TownRoomTopBar.buildingLabel(building, pack);
    final pinLabel = _mapPinLabel(label);
    final topNeed = isOpen ? _topBuildingNeed(building.id, snapshot) : null;
    final hasPlan =
        isOpen && snapshot.activePlans.any((p) => p.buildingId == building.id);

    final minStageX = math.max(4.0, -stageOffsetX - panX + 4.0);
    final maxStageX = math.min(
      stageW - 4.0,
      -stageOffsetX - panX + viewW - 4.0,
    );
    final minStageY = math.max(2.0, -stageOffsetY - panY + pad.top + 48.0);
    final maxStageY = math.min(
      stageH - 4.0,
      -stageOffsetY - panY + viewH - pad.bottom - 8.0,
    );

    double clampX(double x, double w) {
      final hi = math.max(minStageX, maxStageX - w);
      return x.clamp(minStageX, hi).toDouble();
    }

    double clampY(double y, double h) {
      final hi = math.max(minStageY, maxStageY - h);
      return y.clamp(minStageY, hi).toDouble();
    }

    if (isOpen) {
      if (topNeed != null) {
        final badgeStart = clampX(
          (rect.x + rect.w) * stageScale - 24.0,
          NocheSize.touch,
        );
        final badgeTop = clampY(rect.y * stageScale - 16.0, NocheSize.touch);
        overlays.add(
          PositionedDirectional(
            start: badgeStart,
            top: badgeTop,
            child: TownNeedBadge.forKind(
              key: TownMapKeys.needBadgeKey(building.id),
              kind: topNeed.area.uiNeedKind,
              level: topNeed.severity.uiNeedLevel,
              selected: isCurrent,
              semanticLabel: TownWording.needVisualSemantic(topNeed.area),
              onPressed: () => _selectBuilding(building.id),
            ),
          ),
        );
      }

      if (hasPlan) {
        const planSize = 20.0;
        final planStart = clampX(rect.x * stageScale - 4.0, planSize);
        final planTop = clampY(rect.y * stageScale - 4.0, planSize);
        overlays.add(
          PositionedDirectional(
            start: planStart,
            top: planTop,
            child: IgnorePointer(
              child: Container(
                key: TownMapKeys.planIndicatorKey(building.id),
                width: planSize,
                height: planSize,
                alignment: AlignmentDirectional.center,
                decoration: BoxDecoration(
                  color: NocheColors.panel.withValues(alpha: 0.92),
                  shape: BoxShape.circle,
                  border: Border.all(color: NocheColors.next, width: 1.5),
                ),
                child: NocheIcon(
                  NocheIcons.clock,
                  size: 11,
                  color: NocheColors.next,
                  semanticLabel: TownWording.planEncounterLabel,
                ),
              ),
            ),
          ),
        );
      }
    }

    // Compact floating map pin anchored right beneath the 3D building footprint.
    final semantic = isOpen
        ? TownWording.buildingOpenSemantic(
            label,
            isCurrent: isCurrent,
            topNeed: topNeed?.area,
            hasPlan: hasPlan,
          )
        : TownWording.buildingLockedSemantic(label);

    final maxPinW = viewW >= 720 ? 176.0 : 138.0;
    const pinH = 26.0;
    final estPinW = (pinLabel.length * 7.2 + (isOpen ? 18.0 : 34.0)).clamp(
      44.0,
      maxPinW,
    );
    final hitW = math.max(estPinW, NocheSize.touch);
    const hitH = NocheSize.touch;
    final pinStart = clampX(
      (rect.x + rect.w * 0.5) * stageScale - hitW * 0.5,
      hitW,
    );
    final pinTop = clampY(
      (rect.y + rect.h) * stageScale - 4.0 - (hitH - pinH) * 0.5,
      hitH,
    );

    final pinBg = isCurrent && isOpen
        ? NocheColors.chip.withValues(alpha: 0.92)
        : (isOpen
              ? NocheColors.panel.withValues(alpha: 0.86)
              : NocheColors.ground.withValues(alpha: 0.82));
    final pinBorder = isCurrent && isOpen
        ? NocheColors.next
        : (isOpen ? NocheColors.line : NocheColors.dimLine);

    overlays.add(
      PositionedDirectional(
        start: pinStart,
        top: pinTop,
        child: Semantics(
          button: true,
          label: semantic,
          excludeSemantics: true,
          onTap: () => _selectBuilding(building.id),
          child: GestureDetector(
            key: TownMapKeys.buildingCardKey(building.id),
            behavior: HitTestBehavior.opaque,
            onTap: () => _selectBuilding(building.id),
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minWidth: NocheSize.touch,
                minHeight: NocheSize.touch,
              ),
              child: Align(
                alignment: AlignmentDirectional.center,
                child: Container(
                  constraints: BoxConstraints(
                    minWidth: 36,
                    maxWidth: maxPinW,
                    minHeight: 22,
                    maxHeight: pinH,
                  ),
                  padding: const EdgeInsetsDirectional.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: pinBg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: pinBorder,
                      width: isCurrent && isOpen ? 1.5 : 1.0,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!isOpen) ...[
                        NocheIcon(
                          NocheIcons.lock,
                          key: TownMapKeys.buildingLockKey(building.id),
                          size: 12,
                          color: NocheColors.label,
                        ),
                        const SizedBox(width: 4),
                      ],
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: AlignmentDirectional.center,
                          child: Text(
                            pinLabel,
                            maxLines: 1,
                            softWrap: false,
                            textDirection: dir,
                            locale: locale,
                            style:
                                NocheType.forScript(
                                  NocheType.labelStrong,
                                  pack.language.script,
                                ).copyWith(
                                  color: isOpen
                                      ? NocheColors.text
                                      : NocheColors.label,
                                ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    return overlays;
  }
}
