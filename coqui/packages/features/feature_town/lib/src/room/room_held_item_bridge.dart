import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/motion.dart';
import 'package:feature_town/src/play/house_floor_plan_graph.dart';
import 'package:feature_town/src/play/house_loop_save.dart';
import 'package:feature_town/src/play/room_script.dart';
import 'package:feature_town/src/play/room_views.dart';
import 'package:feature_town/src/room/house_floor_plan.dart';
import 'package:feature_town/src/room/room_hand_badge.dart';
import 'package:feature_town/src/room/room_screen_host.dart';
import 'package:feature_town/src/room/room_script_bridge.dart';
import 'package:feature_town/src/room/room_session.dart';
import 'package:feature_town/src/room/room_touch_feedback.dart';
import 'package:feature_town/src/town_a1_layer.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:material_ui/material_ui.dart';

/// Bridges `HouseLoopSave.heldItemId` across all house rooms and computes
/// calm soft destination outlines for valid held-item drop/give targets.
abstract final class RoomHeldItemBridge {
  /// Extracts `HouseLoopSave.heldItemId` and held metadata from [save] and
  /// converts it to a displayable [HeldItemView] when present.
  static HeldItemView? heldViewFromSave(TownSave? save, TownPack pack) {
    if (save == null) return null;
    final rawHouse = save.worldFlags[HouseLoopSave.worldFlagKey];
    if (rawHouse is! Map) return null;
    final houseSave = HouseLoopSave.fromJson(
      Map<String, Object?>.from(rawHouse),
    );
    final rawHeld = houseSave.heldItemId;
    final itemId = HouseFloorPlanGraph.canonicalItemId(rawHeld);
    if (itemId == null) return null;
    final hasExplicitCanDrink = rawHouse['heldCanDrink'] is bool;
    final hasExplicitLiquid = rawHouse.containsKey('heldLiquidId');
    final liquidId = hasExplicitLiquid
        ? houseSave.heldLiquidId
        : switch (itemId) {
            'item_water' => 'water',
            'item_juice' => 'juice',
            _ => null,
          };
    final canDrink = hasExplicitCanDrink
        ? houseSave.heldCanDrink
        : (itemId == 'item_water' || itemId == 'item_juice');
    return HeldItemView(
      id: houseSave.heldPropId ?? rawHeld ?? itemId,
      itemId: itemId,
      liquidId: liquidId,
      canDrink: canDrink,
    );
  }

  /// Resolves the held item view to show in `RoomHandBadge`: prefers a live
  /// [RoomScript.heldItem], falling back to `HouseLoopSave.heldItemId` across
  /// all house rooms so carried items never vanish across doors.
  static HeldItemView? resolveHeldView({
    required RoomScript? script,
    required TownSave? save,
    required TownPack pack,
    required String roomId,
  }) {
    if (script != null) return script.heldItem;
    if (!HouseFloorPlan.isHouseRoom(roomId)) return null;
    return heldViewFromSave(save, pack);
  }

  /// Builds [RoomHandBadge] for [held], or `null` when nothing is held.
  static Widget? buildHandBadge({
    required HeldItemView? held,
    required RoomScript? script,
    required RoomScriptBridge bridge,
    required TownRoomVisualBundle bundle,
    required TownPack pack,
  }) {
    if (held == null) return null;
    return RoomHandBadge(
      held: held,
      pack: pack,
      sprite: bundle.itemSprites[held.itemId],
      glowing: script?.highlightTargetId == RoomHighlight.heldItem,
      reduceMotion: bridge.host.services.reduceMotion,
      onTapBadge: () {
        if (bridge.session.hasActiveScript || script != null) {
          bridge.actInRoom((h) => h.tapSelf(), sparkle: true);
          return;
        }
        if (held.itemId == 'item_banana') {
          eatHeldBananaWithoutScript(
            bridge: bridge,
            pack: pack,
            roomId: bundle.layout.id,
          );
        } else if (held.canDrink) {
          drinkHeldWithoutScript(
            bridge: bridge,
            pack: pack,
            roomId: bundle.layout.id,
          );
        }
      },
      onDrink: () {
        if (bridge.session.hasActiveScript || script != null) {
          bridge.actInRoom(
            (h) => held.canDrink ? h.drinkHeld() : h.tapSelf(),
            sparkle: true,
          );
          return;
        }
        if (held.itemId == 'item_banana') {
          eatHeldBananaWithoutScript(
            bridge: bridge,
            pack: pack,
            roomId: bundle.layout.id,
          );
        } else {
          drinkHeldWithoutScript(
            bridge: bridge,
            pack: pack,
            roomId: bundle.layout.id,
          );
        }
      },
    );
  }

  /// Clears a stale `'held'` field on `worldFlags['quest.family_house_front']`
  /// when an item carried out of the porch has been consumed or dropped in
  /// another room.
  static Map<String, Object?> reconcilePorchHeldFlag(
    Map<String, Object?> worldFlags, {
    String? propId,
    String? itemId,
  }) {
    const porchKey = 'quest.family_house_front';
    final rawPorch = worldFlags[porchKey];
    if (rawPorch is! Map) return worldFlags;
    final porchHeld = rawPorch['held'];
    if (porchHeld is! String || porchHeld.isEmpty) return worldFlags;
    final canonicalPorch = HouseFloorPlanGraph.canonicalItemId(porchHeld);
    final matches =
        (propId != null && porchHeld == propId) ||
        (itemId != null &&
            (porchHeld == itemId ||
                canonicalPorch == itemId ||
                (porchHeld == 'porch_water_glass' &&
                    itemId == 'item_drinking_glass') ||
                (porchHeld == 'porch_mama_juice' && itemId == 'item_juice') ||
                (porchHeld == 'porch_water_bottle' && itemId == 'item_water')));
    if (!matches) return worldFlags;
    final nextPorch = Map<String, Object?>.from(rawPorch)..['held'] = null;
    return <String, Object?>{...worldFlags, porchKey: nextPorch};
  }

  /// Drinks and clears a carried drinkable item from [HouseLoopSave] when the
  /// current house room has no active [RoomScript].
  static void drinkHeldWithoutScript({
    required RoomScriptBridge bridge,
    required TownPack pack,
    required String roomId,
  }) {
    final host = bridge.host;
    final session = bridge.session;
    final store = host.services.storage(TownSaveStore.storageSpace);
    final currentSave =
        session.cachedSave ??
        TownSaveStore.read(store) ??
        host.services.townEngine?.exportSave();
    final currentHeld = resolveHeldView(
      script: null,
      save: currentSave,
      pack: pack,
      roomId: roomId,
    );
    if (currentSave == null || currentHeld == null || !currentHeld.canDrink) {
      return;
    }
    final rawHouse = currentSave.worldFlags[HouseLoopSave.worldFlagKey];
    if (rawHouse is! Map) return;
    final houseSave = HouseLoopSave.fromJson(
      Map<String, Object?>.from(rawHouse),
    );
    if (houseSave.heldItemId == null) return;
    final consumedPropId = houseSave.heldPropId ?? currentHeld.id;
    final consumedItemId = houseSave.heldItemId ?? currentHeld.itemId;
    houseSave.clearHeld();
    final reconciledFlags = reconcilePorchHeldFlag(
      currentSave.worldFlags,
      propId: consumedPropId,
      itemId: consumedItemId,
    );
    final nextFlags = <String, Object?>{
      ...reconciledFlags,
      HouseLoopSave.worldFlagKey: houseSave.toJson(),
    };
    session.cachedSave = currentSave;
    bridge.persistWorldFlags(nextFlags);
    RoomTouchFeedback.playPropSoundEffect(
      host.services.clips,
      touchAreaId: currentHeld.id,
      itemId: currentHeld.itemId,
      item: pack.items[currentHeld.itemId],
    );
    host.update(() {
      session.sparkleTicks = host.services.reduceMotion ? 0 : 10;
      host.render();
    });
  }

  /// Persists a held-item pickup or clear in [HouseLoopSave] (and reconciles
  /// any stale porch `'held'` entry when clearing).
  static void persistHouseHeldState({
    required RoomScriptBridge bridge,
    required String? itemId,
    String? propId,
    String? liquidId,
    bool canDrink = false,
    String? clearedPropId,
    String? clearedItemId,
  }) {
    final host = bridge.host;
    final session = bridge.session;
    final store = host.services.storage(TownSaveStore.storageSpace);
    final currentSave =
        session.cachedSave ??
        TownSaveStore.read(store) ??
        host.services.townEngine?.exportSave();
    final baseFlags = currentSave?.worldFlags ?? host.worldFlags;
    final rawHouse = baseFlags[HouseLoopSave.worldFlagKey];
    final houseSave = rawHouse is Map
        ? HouseLoopSave.fromJson(Map<String, Object?>.from(rawHouse))
        : HouseLoopSave();
    if (itemId != null && itemId.isNotEmpty) {
      houseSave.setHeld(
        itemId: itemId,
        propId: propId,
        liquidId: liquidId,
        canDrink: canDrink,
      );
    } else {
      houseSave.clearHeld();
    }
    final reconciled = itemId == null
        ? reconcilePorchHeldFlag(
            baseFlags,
            propId: clearedPropId,
            itemId: clearedItemId,
          )
        : baseFlags;
    final nextFlags = <String, Object?>{
      ...reconciled,
      HouseLoopSave.worldFlagKey: houseSave.toJson(),
    };
    if (currentSave != null) {
      session.cachedSave = currentSave;
    }
    bridge.persistWorldFlags(nextFlags);
  }

  /// Keeps [houseSave] aligned with [script.heldItem] when the active house
  /// script picks up, replaces, or clears an item.
  static void syncHeldItemToHouseSave(
    RoomScript script,
    HouseLoopSave houseSave,
  ) {
    final held = script.heldItem;
    if (held != null) {
      houseSave.setHeld(
        itemId: held.itemId,
        propId: held.id,
        liquidId: held.liquidId,
        canDrink: held.canDrink,
      );
    } else {
      houseSave.clearHeld();
    }
  }

  /// Canonical target IDs (`npcId` or `touchAreaId`) that accept [heldItemId]
  /// inside [roomId] given [presentNpcIds].
  static Set<String> validDropTargets({
    required String? heldItemId,
    required String roomId,
    Set<String> presentNpcIds = const {},
    String? heldLiquidId,
  }) => HouseFloorPlanGraph.validDropTargets(
    heldItemId: heldItemId,
    roomId: roomId,
    presentNpcIds: presentNpcIds,
    heldLiquidId: heldLiquidId,
  );

  /// Computes which destination targets should display a calm soft outline
  /// right now under Section 2.6 rules:
  /// - Outside an active check (`isCheckStepActive == false`): immediate.
  /// - Inside an active check (`isCheckStepActive == true`): after 10s
  ///   ([TownMotion.inRoomCheckDelay]) via [checkDelayElapsed].
  static Set<String> resolveActiveSoftOutlineTargetIds({
    required RoomScript? script,
    required String? heldItemId,
    required String roomId,
    Set<String> presentNpcIds = const {},
    required bool checkDelayElapsed,
    String? heldLiquidId,
  }) {
    final scriptTargets = script?.softOutlineTargetIds ?? const <String>{};
    final dropTargets = script != null
        ? const <String>{}
        : validDropTargets(
            heldItemId: heldItemId,
            roomId: roomId,
            presentNpcIds: presentNpcIds,
            heldLiquidId: heldLiquidId,
          );
    final candidates = <String>{...scriptTargets, ...dropTargets};
    if (candidates.isEmpty) return const <String>{};
    if (script?.isCheckStepActive == true && !checkDelayElapsed) {
      return const <String>{};
    }
    return Set<String>.unmodifiable(candidates);
  }

  /// Whether tapping the player avatar should consume/eat the held item first
  /// (before furniture behind the player).
  static bool preferSelfTapForHeldItem({
    required RoomScript? script,
    required HeldItemView? held,
    required TownPack pack,
    required TownSnapshot snapshot,
    required TownRoomLayout layout,
    required bool isA1KidMode,
    required TownLifeStage lifeStage,
    required Map<String, Object?> worldFlags,
  }) {
    if (held == null) return false;
    if (script != null && held.canConsume) return true;
    if (script?.highlightTargetId == RoomHighlight.heldItem) return true;
    if (held.itemId != 'item_banana') return false;
    return resolveActiveSoftOutlineTargetIds(
      script: script,
      heldItemId: held.itemId,
      roomId: layout.id,
      presentNpcIds: resolvePresentNpcIds(
        pack: pack,
        snapshot: snapshot,
        layout: layout,
        isA1KidMode: isA1KidMode,
        lifeStage: lifeStage,
        worldFlags: worldFlags,
        roomScript: script,
      ),
      checkDelayElapsed: true,
      heldLiquidId: held.liquidId,
    ).isEmpty;
  }

  /// Resolves the set of NPC IDs currently present in [layout].
  static Set<String> resolvePresentNpcIds({
    required TownPack pack,
    required TownSnapshot? snapshot,
    required TownRoomLayout? layout,
    required bool isA1KidMode,
    required TownLifeStage lifeStage,
    required Map<String, Object?> worldFlags,
    required RoomScript? roomScript,
  }) {
    final scriptNpcs = {
      for (final g in roomScript?.npcs.values ?? const <NpcStageView>[])
        if (g.visible) g.npcId,
    };
    if (snapshot == null || layout == null) return scriptNpcs;
    final houseLoopActive =
        roomScript != null || HouseLoopSave.isLoopActiveInFlags(worldFlags);
    return {
      for (final item in TownA1Layer.npcsForRoom(
        pack: pack,
        snapshot: snapshot,
        layout: layout,
        isA1KidMode: isA1KidMode,
        lifeStage: lifeStage,
        worldFlags: worldFlags,
        houseLoopActive: houseLoopActive,
      ))
        item.id,
      ...scriptNpcs,
    };
  }

  static bool _consumeHeldBananaWithoutScript({
    required RoomScriptBridge bridge,
    required TownPack pack,
    required String roomId,
    required bool Function() applyPropAction,
    bool canSetState = true,
  }) {
    final host = bridge.host;
    final session = bridge.session;
    if (!HouseFloorPlanGraph.isHouseRoom(roomId)) return false;
    final held = resolveHeldView(
      script: null,
      save: session.cachedSave,
      pack: pack,
      roomId: roomId,
    );
    if (held == null || held.itemId != 'item_banana') return false;
    session.houseProps.heldItemId = 'item_banana';
    if (!applyPropAction()) return false;
    persistHouseHeldState(
      bridge: bridge,
      itemId: null,
      clearedPropId: held.id,
      clearedItemId: held.itemId,
    );
    RoomTouchFeedback.playPropSoundEffect(
      host.services.clips,
      touchAreaId: held.id,
      itemId: held.itemId,
      item: pack.items[held.itemId],
    );
    session.sparkleTicks = host.services.reduceMotion ? 0 : 10;
    if (canSetState) {
      host.update(() => host.render());
    } else {
      host.render(notifyPaint: false);
    }
    return true;
  }

  /// Eats a carried banana/guineo outside a room script, clearing save state
  /// and triggering bite sound + sparkles.
  static bool eatHeldBananaWithoutScript({
    required RoomScriptBridge bridge,
    required TownPack pack,
    required String roomId,
  }) => _consumeHeldBananaWithoutScript(
    bridge: bridge,
    pack: pack,
    roomId: roomId,
    applyPropAction: () => bridge.session.houseProps.eatKitchenGuineo(),
  );

  /// Gives a carried banana/guineo to a valid present family NPC outside a
  /// room script, clearing save state and triggering sound + sparkles.
  static bool giveHeldBananaToNpcWithoutScript({
    required RoomScriptBridge bridge,
    required TownPack pack,
    required String roomId,
    required String npcId,
    bool canSetState = true,
  }) {
    if (!validDropTargets(
      heldItemId: 'item_banana',
      roomId: roomId,
      presentNpcIds: {npcId},
    ).contains(npcId)) {
      return false;
    }
    return _consumeHeldBananaWithoutScript(
      bridge: bridge,
      pack: pack,
      roomId: roomId,
      applyPropAction: () => bridge.session.houseProps.giveKitchenGuineo(),
      canSetState: canSetState,
    );
  }

  /// Checks active prompt/pack/room state and gives a carried banana/guineo to
  /// [npcId] when tapping them outside a room script.
  static bool tryGiveHeldBananaToNpcWithoutScript({
    required RoomScriptBridge bridge,
    required String npcId,
    bool canSetState = true,
  }) {
    final host = bridge.host;
    final pack = host.services.townPack;
    final roomId = host.currentVisualBundle?.layout.id;
    if (host.effectiveActivePrompt != null || pack == null || roomId == null) {
      return false;
    }
    return giveHeldBananaToNpcWithoutScript(
      bridge: bridge,
      pack: pack,
      roomId: roomId,
      npcId: npcId,
      canSetState: canSetState,
    );
  }

  /// Applies V3 house prop/seat interactions outside a room script and
  /// persists any held-item change.
  static void applyInsideHouseTap({
    required RoomScriptBridge bridge,
    required String touchAreaId,
    required String roomId,
    required TownPack pack,
  }) {
    final host = bridge.host;
    final session = bridge.session;
    if (!HouseFloorPlanGraph.isHouseRoom(roomId)) return;
    final held = resolveHeldView(
      script: null,
      save: session.cachedSave,
      pack: pack,
      roomId: roomId,
    );
    final outcome = session.houseProps.applyInsideRoomTap(
      touchAreaId,
      currentHeldPropId: held?.id,
      currentHeldItemId: held?.itemId,
      heldLiquidId: held?.liquidId,
      onSettled: () {
        if (!host.mounted) return;
        host.update(() => host.render());
      },
    );
    if (outcome == null) return;
    if (outcome.seatId != null) {
      final bundle = host.currentVisualBundle;
      final occupant = bundle?.scene3d
          ?.seatById(outcome.seatId!)
          ?.occupantActorId;
      if (occupant != null) {
        final worldFlags = session.cachedSave?.worldFlags ?? host.worldFlags;
        final presentNpcIds = resolvePresentNpcIds(
          pack: pack,
          snapshot: host.snapshot,
          layout: bundle?.layout,
          isA1KidMode: host.isA1KidMode,
          lifeStage: host.resolvedLifeStage(),
          worldFlags: worldFlags,
          roomScript: session.activeScript,
        );
        if (presentNpcIds.contains(occupant)) {
          host.services.clips.tone(330.0, dur: 0.06, wave: 'sine', vol: 0.03);
          return;
        }
      }
      session.activePlayerSeatId = outcome.seatId;
    }
    if (outcome.persistHeld) {
      persistHouseHeldState(
        bridge: bridge,
        itemId: outcome.heldItemId,
        propId: outcome.heldPropId,
        canDrink: outcome.heldCanDrink,
        clearedPropId: outcome.clearedPropId,
        clearedItemId: outcome.clearedItemId,
      );
    }
  }
}

/// Arms and resets the 10-second (`TownMotion.inRoomCheckDelay`) check delay
/// gating soft destination outlines when `RoomScript.isCheckStepActive` is on.
final class RoomSoftOutlineTracker {
  RoomSoftOutlineTracker(this.host, this.session);

  final RoomScreenHost host;
  final RoomSession session;

  Timer? _timer;
  bool _armedForActiveCheck = false;

  /// Syncs check timer state with [script] (`true` when transitioning into an
  /// active check step, cancelling/resetting when leaving it).
  void syncWithScript(RoomScript? script) {
    final isCheck = script?.isCheckStepActive ?? false;
    if (!isCheck) {
      reset();
      return;
    }
    if (_armedForActiveCheck) return;
    _armedForActiveCheck = true;
    session.checkSoftOutlineVisible = false;
    _timer?.cancel();
    _timer = Timer(TownMotion.inRoomCheckDelay, () {
      _timer = null;
      if (!host.mounted) return;
      if (session.activeScript?.isCheckStepActive != true) return;
      host.update(() {
        session.checkSoftOutlineVisible = true;
        host.render();
      });
    });
  }

  /// Clears any running check timer and resets soft-outline check visibility.
  void reset() {
    _timer?.cancel();
    _timer = null;
    _armedForActiveCheck = false;
    session.checkSoftOutlineVisible = false;
  }

  void dispose() => reset();
}

/// Caches per-frame present NPC IDs, held-item views, and active prop states
/// across ticks unless save/worldFlags/room inputs change.
final class RoomRenderStateCache {
  TownSave? _heldSaveRef;
  String? _heldRoomId;
  HeldItemView? _heldView;
  String? _npcKey;
  Map<String, Object?>? _npcWorldFlagsRef;
  Set<String> _presentNpcIds = const <String>{};

  ({Set<String> softOutlineTargetIds, Map<String, String> propStates}) resolve({
    required RoomSession session,
    required TownRoomLayout layout,
    required TownSnapshot snapshot,
    required TownPack pack,
    required bool isA1KidMode,
    required TownLifeStage lifeStage,
    required Map<String, Object?> worldFlags,
  }) {
    final roomScript = session.activeScript;
    final houseLoopActive =
        roomScript != null ||
        HouseLoopSave.isLoopActiveInFlags(
          session.cachedSave?.worldFlags ?? const {},
        );
    final npcKey =
        '${layout.id}:${snapshot.timeBlock.name}:${snapshot.learnerLevel.name}:$isA1KidMode:${lifeStage.name}:$houseLoopActive';
    if (_npcKey != npcKey || !identical(_npcWorldFlagsRef, worldFlags)) {
      _npcKey = npcKey;
      _npcWorldFlagsRef = worldFlags;
      _presentNpcIds = Set<String>.unmodifiable({
        for (final item in TownA1Layer.npcsForRoom(
          pack: pack,
          snapshot: snapshot,
          layout: layout,
          isA1KidMode: isA1KidMode,
          lifeStage: lifeStage,
          worldFlags: worldFlags,
          houseLoopActive: houseLoopActive,
        ))
          item.id,
      });
    }
    final presentNpcIds = {
      ..._presentNpcIds,
      for (final g in roomScript?.npcs.values ?? const <NpcStageView>[])
        if (g.visible) g.npcId,
    };
    final HeldItemView? effectiveHeld;
    if (roomScript?.heldItem != null) {
      effectiveHeld = roomScript!.heldItem;
    } else if (identical(session.cachedSave, _heldSaveRef) &&
        _heldRoomId == layout.id) {
      effectiveHeld = _heldView;
    } else {
      _heldSaveRef = session.cachedSave;
      _heldRoomId = layout.id;
      _heldView = RoomHeldItemBridge.resolveHeldView(
        script: roomScript,
        save: session.cachedSave,
        pack: pack,
        roomId: layout.id,
      );
      effectiveHeld = _heldView;
    }
    return (
      softOutlineTargetIds:
          RoomHeldItemBridge.resolveActiveSoftOutlineTargetIds(
            script: roomScript,
            heldItemId: effectiveHeld?.itemId,
            roomId: layout.id,
            presentNpcIds: presentNpcIds,
            checkDelayElapsed: session.checkSoftOutlineVisible,
            heldLiquidId: effectiveHeld?.liquidId,
          ),
      propStates: roomScript != null
          ? roomScript.propStates
          : (HouseFloorPlanGraph.isHouseRoom(layout.id)
                ? session.houseProps.propStates
                : const <String, String>{}),
    );
  }
}
