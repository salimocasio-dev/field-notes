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
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:material_ui/material_ui.dart';

/// Bridges `HouseLoopSave.heldItemId` across all house rooms and computes
/// calm soft destination outlines for valid held-item drop/give targets.
abstract final class RoomHeldItemBridge {
  /// Extracts `HouseLoopSave.heldItemId` from [save] and converts it to a
  /// displayable [HeldItemView] when present.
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
    final liquidId = switch (itemId) {
      'item_water' => 'water',
      'item_juice' => 'juice',
      _ => null,
    };
    return HeldItemView(
      id: rawHeld ?? itemId,
      itemId: itemId,
      liquidId: liquidId,
      canDrink: itemId == 'item_water' || itemId == 'item_juice',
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
    final scriptHeld = script?.heldItem;
    if (scriptHeld != null) return scriptHeld;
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
      onDrink: () {
        if (bridge.session.roomHost != null || script != null) {
          bridge.actInRoom((h) => h.drinkHeld(), sparkle: true);
          return;
        }
        drinkHeldWithoutScript(
          bridge: bridge,
          pack: pack,
          roomId: bundle.layout.id,
        );
      },
    );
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
        TownSaveStore.read(store) ??
        session.cachedSave ??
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
    houseSave.heldItemId = null;
    final nextFlags = <String, Object?>{
      ...currentSave.worldFlags,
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

  /// Keeps [houseSave.heldItemId] aligned with [script.heldItem] when the
  /// active house script picks up or replaces an item.
  static void syncHeldItemToHouseSave(
    RoomScript script,
    HouseLoopSave houseSave,
  ) {
    final held = script.heldItem;
    if (held != null) {
      houseSave.heldItemId = held.itemId;
    }
  }

  /// Canonical target IDs (`npcId` or `touchAreaId`) that accept [heldItemId]
  /// inside [roomId] given [presentNpcIds].
  static Set<String> validDropTargets({
    required String? heldItemId,
    required String roomId,
    Set<String> presentNpcIds = const {},
  }) => HouseFloorPlanGraph.validDropTargets(
    heldItemId: heldItemId,
    roomId: roomId,
    presentNpcIds: presentNpcIds,
  );

  /// Computes which destination targets should display a calm soft outline
  /// right now under Section 2.6 rules:
  /// - Outside an active check (`isCheckStepActive == false`): immediate.
  /// - Inside an active check (`isCheckStepActive == true`): after 5s
  ///   ([TownMotion.inRoomCheckDelay]) via [checkDelayElapsed].
  static Set<String> resolveActiveSoftOutlineTargetIds({
    required RoomScript? script,
    required String? heldItemId,
    required String roomId,
    Set<String> presentNpcIds = const {},
    required bool checkDelayElapsed,
  }) {
    final scriptTargets = script?.softOutlineTargetIds ?? const <String>{};
    final dropTargets = validDropTargets(
      heldItemId: heldItemId,
      roomId: roomId,
      presentNpcIds: presentNpcIds,
    );
    final candidates = <String>{...scriptTargets, ...dropTargets};
    if (candidates.isEmpty) return const <String>{};
    if (script?.isCheckStepActive == true && !checkDelayElapsed) {
      return const <String>{};
    }
    return Set<String>.unmodifiable(candidates);
  }
}

/// Arms and resets the 5-second (`TownMotion.inRoomCheckDelay`) check delay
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
      if (session.roomHost?.script.isCheckStepActive != true) return;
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
