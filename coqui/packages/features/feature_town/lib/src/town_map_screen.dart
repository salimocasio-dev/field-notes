import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_town/src/motion.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/town_a1_layer.dart';
import 'package:feature_town/src/town_map_art.dart';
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
  final ValueChanged<Uint32List>? onFrameRendered;
  final String? lifeStage;

  @override
  State<TownMapScreen> createState() => TownMapScreenState();
}

class TownMapScreenState extends State<TownMapScreen>
    with TickerProviderStateMixin {
  static const int _frameIntervalMicros = 1000000 ~/ 14;

  final _MapFrameNotifier _repaint = _MapFrameNotifier();
  late final Ticker _ticker;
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
  PpEngine? _ppEngine;

  StoryFrame _frame = const StoryFrame(frameMaxW, safeH, 1);
  Uint32List _displayPixels = Uint32List(frameMaxW * safeH);
  Map<String, TownPicRect> _buildingHitRects = const {};

  int _animTick = 0;
  int _lastTickBucket = -1;
  bool _frameCallbackScheduled = false;

  bool _isTravelling = false;
  TownRoutePath? _activeRoute;
  String? _travellingToBuildingId;
  double _travelProgress = 0.0;
  bool _targetRoomPrebaked = false;
  String? _mapHint;

  /// Current `frame: 2` rendered Town Map pixel buffer (`0xAABBGGRR`).
  Uint32List get currentPixels => _displayPixels;

  /// Current [StoryFrame] dimensions and scale.
  StoryFrame get currentFrame => _frame;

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

  @override
  void initState() {
    super.initState();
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
    _rebuildEngineForFrame();
    _renderCurrentFrame(notifyPaint: false, deferFrameCallback: true);
    if (!widget.services.reduceMotion) {
      _ticker.start();
    }
  }

  @override
  void didUpdateWidget(TownMapScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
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
        _renderCurrentFrame(notifyPaint: true);
      } else {
        if (!_ticker.isActive) _ticker.start();
      }
    }
  }

  @override
  void dispose() {
    _snapshotSub?.cancel();
    _progressSub?.cancel();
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
      for (final b in pack.layout.buildings)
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

  void _rebuildEngineForFrame() {
    _ppEngine = PpEngine(w: _frame.w, h: _frame.h, s: 26);
    _displayPixels = Uint32List(_frame.w * _frame.h);
  }

  void _onTick(Duration elapsed) {
    if (!mounted || widget.services.reduceMotion) return;
    final bucket = elapsed.inMicroseconds ~/ _frameIntervalMicros;
    if (bucket == _lastTickBucket) return;
    _lastTickBucket = bucket;
    _animTick = bucket;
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

  void _renderCurrentFrame({
    required bool notifyPaint,
    bool deferFrameCallback = false,
  }) {
    final effectiveSnapshot = _effectiveSnapshot;
    final pack = widget.services.townPack;
    final engine = _ppEngine;
    if (effectiveSnapshot == null || pack == null || engine == null) {
      return;
    }

    _buildingHitRects = TownMapArt.renderTownFrame(
      engine: engine,
      display: _displayPixels,
      layout: pack.layout,
      snapshot: effectiveSnapshot,
      animTick: _animTick,
      spritePack: _spritePack,
      worldSprites: _worldSprites,
      activeRoute: _activeRoute,
      travelProgress: _travelProgress,
      pack: pack,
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

  void _ensureFrameForStage({
    required double availW,
    required double availH,
    required double dpr,
  }) {
    final fitted = StoryFrame.fit(availW * dpr, availH * dpr);
    if (fitted.w != _frame.w || fitted.h != _frame.h) {
      _frame = fitted;
      _rebuildEngineForFrame();
      _renderCurrentFrame(notifyPaint: false, deferFrameCallback: true);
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
    final building = pack.layout.buildingById(buildingId);
    if (building == null) return;

    if (!_isBuildingOpen(building, snapshot)) {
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

    final currentBuilding = pack.layout.buildingById(
      snapshot.currentBuildingId,
    );
    final fromNodeId = currentBuilding?.nodeId ?? building.nodeId;
    final route = TownStreetRouter.shortestPath(
      pack.layout,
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

  void _handleTapPixel(int dx, int dy) {
    final entries = _buildingHitRects.entries.toList().reversed;
    for (final entry in entries) {
      final r = entry.value;
      if (dx >= r.x && dx < r.x + r.w && dy >= r.y && dy < r.y + r.h) {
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
    final dir = pack.language.direction.textDirection;
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0;

    return ColoredBox(
      key: TownMapKeys.screenKey,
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

            final topBar = _buildTopBar(snapshot);
            final stageWidget = _buildMapStage(
              snapshot: snapshot,
              pack: pack,
              displayW: displayW,
              displayH: displayH,
            );
            final detailsPanel = _buildDetailsPanel(
              snapshot: snapshot,
              pack: pack,
              locale: locale,
              dir: dir,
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
                            child: SingleChildScrollView(child: detailsPanel),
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
                        detailsPanel,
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

  Widget _buildTopBar(TownSnapshot snapshot) => Padding(
    padding: const EdgeInsetsDirectional.fromSTEB(16, 6, 16, 6),
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          if (widget.onBackToRoom != null) ...[
            NochePill.outline(
              key: TownMapKeys.backToRoomKey,
              label: TownWording.backToRoomButton,
              leading: const NocheIcon(
                NocheIcons.back,
                size: 16,
                color: NocheColors.text,
              ),
              onPressed: _isTravelling ? null : widget.onBackToRoom,
            ),
            const SizedBox(width: 8),
          ],
          Container(
            key: TownMapKeys.timeBlockKey,
            height: NocheSize.chipHeight,
            padding: const EdgeInsetsDirectional.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: NocheColors.chip,
              borderRadius: BorderRadius.circular(NocheSize.chipRadius),
              border: Border.all(color: NocheColors.line, width: 1),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                NocheIcon(NocheIcons.clock, size: 14, color: NocheColors.text),
                const SizedBox(width: 6),
                Text(
                  TownWording.timeBlockLabel(snapshot.timeBlock),
                  maxLines: 1,
                  softWrap: false,
                  style: NocheType.labelStrong.copyWith(
                    color: NocheColors.text,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _buildMapStage({
    required TownSnapshot snapshot,
    required TownPack pack,
    required double displayW,
    required double displayH,
  }) {
    final projection = TownLayoutProjection.fromLayout(
      pack.layout,
      canvasW: _frame.w,
      canvasH: _frame.h,
    );
    final sx = displayW / _frame.w;
    final sy = displayH / _frame.h;

    return SizedBox(
      width: displayW,
      height: displayH,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(NocheSize.tileRadius),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Stack(
            fit: StackFit.expand,
            children: [
              PixelView(
                key: TownMapKeys.pixelViewKey,
                pixels: _displayPixels,
                width: _frame.w,
                height: _frame.h,
                repaint: _repaint,
                onTapPixel: _handleTapPixel,
                semanticLabel: TownWording.townMapButton,
              ),
              for (final b in pack.layout.buildings)
                ..._buildBuildingOverlays(
                  building: b,
                  rect:
                      _buildingHitRects[b.id] ??
                      projection.buildingRect(b, pack.layout),
                  snapshot: snapshot,
                  pack: pack,
                  sx: sx,
                  sy: sy,
                  displayW: displayW,
                  displayH: displayH,
                ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildBuildingOverlays({
    required TownBuilding building,
    required TownPicRect rect,
    required TownSnapshot snapshot,
    required TownPack pack,
    required double sx,
    required double sy,
    required double displayW,
    required double displayH,
  }) {
    final overlays = <Widget>[];
    final isOpen = _isBuildingOpen(building, snapshot);
    final label = TownRoomTopBar.buildingLabel(building, pack);

    if (!isOpen) {
      const lockBadgeSize = 24.0;
      final maxStart = math.max(0.0, displayW - lockBadgeSize);
      final maxTop = math.max(0.0, displayH - lockBadgeSize);
      final start = ((rect.x + rect.w * 0.5) * sx - lockBadgeSize * 0.5)
          .clamp(0.0, maxStart)
          .toDouble();
      final top = ((rect.y + rect.h * 0.5) * sy - lockBadgeSize * 0.5)
          .clamp(0.0, maxTop)
          .toDouble();
      overlays.add(
        PositionedDirectional(
          start: start,
          top: top,
          child: IgnorePointer(
            child: Container(
              key: TownMapKeys.buildingLockKey(building.id),
              width: lockBadgeSize,
              height: lockBadgeSize,
              alignment: AlignmentDirectional.center,
              decoration: BoxDecoration(
                color: NocheColors.panel,
                shape: BoxShape.circle,
                border: Border.all(color: NocheColors.line, width: 1.5),
              ),
              child: NocheIcon(
                NocheIcons.lock,
                size: 13,
                color: NocheColors.label,
                semanticLabel: TownWording.buildingLockedSemantic(label),
              ),
            ),
          ),
        ),
      );
      return overlays;
    }

    final topNeed = _topBuildingNeed(building.id, snapshot);
    if (topNeed != null) {
      final maxStart = math.max(0.0, displayW - NocheSize.touch);
      final maxTop = math.max(0.0, displayH - NocheSize.touch);
      final badgeStart = ((rect.x + rect.w) * sx - 28.0)
          .clamp(0.0, maxStart)
          .toDouble();
      final badgeTop = (rect.y * sy - 14.0).clamp(0.0, maxTop).toDouble();
      overlays.add(
        PositionedDirectional(
          start: badgeStart,
          top: badgeTop,
          child: TownNeedBadge(
            key: TownMapKeys.needBadgeKey(building.id),
            area: topNeed.area,
            severity: topNeed.severity,
            selected: building.id == snapshot.currentBuildingId,
            semanticLabel: TownWording.needVisualSemantic(topNeed.area),
            onPressed: () => _selectBuilding(building.id),
          ),
        ),
      );
    }

    final hasPlan = snapshot.activePlans.any(
      (p) => p.buildingId == building.id,
    );
    if (hasPlan) {
      const planSize = 22.0;
      final maxStart = math.max(0.0, displayW - planSize);
      final maxTop = math.max(0.0, displayH - planSize);
      final planStart = (rect.x * sx - 4.0).clamp(0.0, maxStart).toDouble();
      final planTop = (rect.y * sy - 6.0).clamp(0.0, maxTop).toDouble();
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
                color: NocheColors.panel,
                shape: BoxShape.circle,
                border: Border.all(color: NocheColors.next, width: 1.5),
              ),
              child: NocheIcon(
                NocheIcons.clock,
                size: 12,
                color: NocheColors.next,
                semanticLabel: TownWording.planEncounterLabel,
              ),
            ),
          ),
        ),
      );
    }

    return overlays;
  }

  Widget _buildDetailsPanel({
    required TownSnapshot snapshot,
    required TownPack pack,
    required Locale locale,
    required TextDirection dir,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_mapHint != null) ...[
          Container(
            key: TownMapKeys.lockedHintKey,
            padding: const EdgeInsetsDirectional.symmetric(
              horizontal: 14,
              vertical: 10,
            ),
            decoration: BoxDecoration(
              color: NocheColors.panel,
              borderRadius: BorderRadius.circular(NocheSize.tileRadius),
              border: Border.all(color: NocheColors.line, width: 1),
            ),
            child: Row(
              children: [
                NocheIcon(NocheIcons.lock, size: 16, color: NocheColors.label),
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
          const SizedBox(height: 10),
        ],
        if (_isTravelling) ...[
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Container(
              key: TownMapKeys.travelBannerKey,
              padding: const EdgeInsetsDirectional.symmetric(
                horizontal: 14,
                vertical: 8,
              ),
              decoration: BoxDecoration(
                color: NocheColors.listeningSoft,
                borderRadius: BorderRadius.circular(NocheSize.chipRadius),
                border: Border.all(color: NocheColors.listening, width: 1),
              ),
              child: Text(
                TownWording.travellingMessage,
                style: NocheType.button.copyWith(color: NocheColors.text),
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final b in pack.layout.buildings)
              _buildBuildingStripItem(
                building: b,
                snapshot: snapshot,
                pack: pack,
                locale: locale,
                dir: dir,
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildBuildingStripItem({
    required TownBuilding building,
    required TownSnapshot snapshot,
    required TownPack pack,
    required Locale locale,
    required TextDirection dir,
  }) {
    final isOpen = _isBuildingOpen(building, snapshot);
    final isCurrent = building.id == snapshot.currentBuildingId;
    final label = TownRoomTopBar.buildingLabel(building, pack);
    final topNeed = isOpen ? _topBuildingNeed(building.id, snapshot) : null;
    final hasPlan =
        isOpen && snapshot.activePlans.any((p) => p.buildingId == building.id);

    final semantic = isOpen
        ? TownWording.buildingOpenSemantic(
            label,
            isCurrent: isCurrent,
            topNeed: topNeed?.area,
            hasPlan: hasPlan,
          )
        : TownWording.buildingLockedSemantic(label);

    final leadingIcon = !isOpen
        ? NocheIcon(NocheIcons.lock, size: 14, color: NocheColors.label)
        : (topNeed != null
              ? NocheIcon(
                  TownNeedBadge.iconFor(topNeed.area),
                  size: 16,
                  color: isCurrent ? NocheColors.ground : NocheColors.listening,
                )
              : (hasPlan
                    ? NocheIcon(
                        NocheIcons.clock,
                        size: 14,
                        color: isCurrent
                            ? NocheColors.ground
                            : NocheColors.next,
                      )
                    : null));

    if (isCurrent && isOpen) {
      return NochePill.selected(
        key: TownMapKeys.buildingCardKey(building.id),
        label: label,
        leading: leadingIcon,
        script: pack.language.script,
        locale: locale,
        semanticLabel: semantic,
        onPressed: () => _selectBuilding(building.id),
      );
    }

    return Pressable(
      key: TownMapKeys.buildingCardKey(building.id),
      semanticLabel: semantic,
      onPressed: () => _selectBuilding(building.id),
      builder: (context, _) => Container(
        constraints: const BoxConstraints(minHeight: NocheSize.touch),
        padding: const EdgeInsetsDirectional.symmetric(
          horizontal: 14,
          vertical: 10,
        ),
        decoration: BoxDecoration(
          color: isOpen ? NocheColors.panel : NocheColors.ground,
          borderRadius: BorderRadius.circular(NocheSize.pillRadius),
          border: Border.all(
            color: isOpen ? NocheColors.line : NocheColors.dimLine,
            width: 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (leadingIcon != null) ...[leadingIcon, const SizedBox(width: 6)],
            Text(
              label,
              maxLines: 1,
              softWrap: false,
              textDirection: dir,
              locale: locale,
              style: NocheType.forScript(
                NocheType.button,
                pack.language.script,
              ).copyWith(color: isOpen ? NocheColors.text : NocheColors.label),
            ),
          ],
        ),
      ),
    );
  }
}
