import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/play/house_loop_save.dart';
import 'package:feature_town/src/room/room_actors_controller.dart';
import 'package:feature_town/src/room/room_npc_routine.dart';
import 'package:feature_town/src/room/room_screen_host.dart';
import 'package:feature_town/src/room/room_script_bridge.dart';
import 'package:feature_town/src/room/room_session.dart';
import 'package:feature_town/src/town_a1_layer.dart';
import 'package:feature_town/src/town_a1_teacher.dart';
import 'package:feature_town/src/town_room_art.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/town_save_store.dart';

/// The companion: whether there is one, where they stand, how they hold
/// themselves, and what they point the learner to.
final class RoomCompanionSync {
  RoomCompanionSync(
    this.host,
    this.session, {
    required this.actors,
    required this.npc,
    required this.bridge,
    required this.lifeStage,
  });

  final RoomScreenHost host;
  final RoomSession session;
  final RoomActorsController actors;
  final RoomNpcRoutine npc;
  final RoomScriptBridge bridge;

  /// The life stage the screen was given, if it was given one.
  final String? Function() lifeStage;

  /// Whether A1 Kid + Companion mode is currently active.
  bool get isA1KidMode {
    final snapshot = host.snapshot;
    final pack = host.services.townPack;
    if (snapshot == null || pack == null) return false;
    if (snapshot.learnerLevel.index >= CefrLevel.a2.index) return false;
    if (lifeStage() == TownSaveStore.lifeStageAdult) return false;
    if (lifeStage() == TownSaveStore.lifeStageKid) return true;
    return TownA1Layer.isA1KidMode(
      snapshot: snapshot,
      pack: pack,
      save: session.cachedSave,
    );
  }

  /// Active A1 companion NPC ID when [isA1KidMode] is true, else `null`.
  String? get activeCompanionId {
    final pack = host.services.townPack;
    if (!isA1KidMode || pack == null) return null;
    return activeCompanionNpc(pack)?.id;
  }

  TownLifeStage resolvedLifeStage() {
    if (lifeStage() == TownSaveStore.lifeStageAdult) {
      return TownLifeStage.a2Adult;
    }
    if (lifeStage() == TownSaveStore.lifeStageKid) return TownLifeStage.a1Kid;
    final snapshot = host.snapshot;
    final flags = session.cachedSave?.worldFlags ?? const <String, Object?>{};
    final adult =
        (snapshot != null &&
            snapshot.learnerLevel.index >= CefrLevel.a2.index) ||
        flags[TownA1Layer.lifeStageFlag] == TownA1Layer.lifeStageAdult ||
        flags[TownA1Layer.movedOutFlag] == true;
    return adult ? TownLifeStage.a2Adult : TownLifeStage.a1Kid;
  }

  /// The visible people the room script brings, besides the companion.
  List<String> get scriptGuestIds {
    final script = session.activeScript;
    if (script == null) return const [];
    return [
      for (final v in script.npcs.values)
        if (v.npcId != script.companionId && v.visible) v.npcId,
    ];
  }

  /// Current pose of the active A1 companion.
  TownNpcPose get pose {
    final companionId = host.activeCompanionId;
    if (companionId == null) return TownNpcPose.idle;
    if (npc.target != null) return TownNpcPose.walk;
    if (session.companionIdleWaveActive) return TownNpcPose.waving;
    if (session.hasActiveScript) {
      if (session.activeScript!.isGuidingHouseDoor) {
        return TownNpcPose.pointing;
      }
      return switch (bridge.companionView?.pose) {
        'pointing' => TownNpcPose.pointing,
        'kneeling_point' => TownNpcPose.kneelingPoint,
        'waving' || 'laughing' => TownNpcPose.waving,
        'scolding_warm' => TownNpcPose.scoldingWarm,
        _ => TownNpcPose.idle,
      };
    }
    if (session.heldCorrectionItemId != null) return TownNpcPose.kneeling;
    final p = effectiveActivePrompt;
    final speaking =
        p != null &&
        (p.speakerId == companionId || host.prompts.localPrompt != null);
    final standingGuidance =
        host.currentVisualBundle?.standingCompanionGuidance == true;
    if (speaking ||
        session.companionWarmActive ||
        (!standingGuidance && host.prompts.guidanceBeat != null)) {
      return TownNpcPose.kneeling;
    }
    return TownNpcPose.idle;
  }

  /// Currently active prompt (engine-owned or local A1 rhythm prompt).
  TownActivePrompt? get effectiveActivePrompt => session.hasActiveScript
      ? (activeCompanionId == null ? host.prompts.localPrompt : null)
      : (host.snapshot?.activePrompt ?? host.prompts.localPrompt);

  String? get guidedTargetItemId {
    if (session.hasActiveScript) {
      return session.activeScript!.highlightTargetId;
    }
    final prompt = effectiveActivePrompt;
    if (prompt?.kind == TownPromptKind.speaking) {
      return prompt!.dueWordId;
    }
    if (prompt == null) {
      return host.prompts.guidanceBeat?.targetItemId;
    }
    return null;
  }

  String? get guidedDoorwayId => session.hasActiveScript
      ? session.activeScript!.guidedDoorwayId
      : (effectiveActivePrompt == null
            ? host.prompts.guidanceBeat?.targetDoorwayId
            : null);

  /// Whether the companion is currently displaying a warm poke reaction.
  bool get isWarmReactionActive => session.hasActiveScript
      ? (session.companionWarmActive ||
            bridge.companionView?.pose == 'laughing')
      : session.companionWarmActive;

  TownNpc? activeCompanionNpc(TownPack pack) {
    final snapshot = host.snapshot;
    final layout = host.currentVisualBundle?.layout;
    if (!isA1KidMode || snapshot == null || layout == null) return null;
    return TownA1Layer.activeCompanionForRoom(
      pack: pack,
      snapshot: snapshot,
      layout: layout,
      isA1KidMode: true,
      lifeStage: resolvedLifeStage(),
      worldFlags: session.cachedSave?.worldFlags ?? const {},
      houseLoopActive:
          session.hasActiveScript ||
          HouseLoopSave.isLoopActiveInFlags(
            session.cachedSave?.worldFlags ?? const {},
          ),
    );
  }

  void syncCompanionInRoom({
    bool preserveExisting = false,
    bool initialEntry = false,
  }) {
    final pack = host.services.townPack;
    final bundle = host.currentVisualBundle;
    final companion = (pack == null || bundle == null)
        ? null
        : activeCompanionNpc(pack);
    if (pack == null || bundle == null || companion == null) {
      npc.clear();
      return;
    }
    if (session.hasActiveScript) {
      bridge.syncCompanionToRoomPlay(
        bundle,
        snap: !preserveExisting || host.services.reduceMotion,
        initialEntry: initialEntry,
      );
      return;
    }
    if (preserveExisting && npc.position != null) return;
    final homeSpot = TownA1Layer.companionHomeSpot(bundle.layout, companion, (
      x: actors.playerX,
      y: actors.playerY,
    ));
    final targetY = bundle.is3dRoom
        ? homeSpot.y
        : math.min(homeSpot.y, bundle.layout.sizeH * 0.66);
    npc.placeAt(bundle.runtime.clampToWalkable(homeSpot.x, targetY));
  }

  void leadCompanionToTarget({
    required TownRoomVisualBundle bundle,
    String? targetItemId,
    String? targetDoorwayId,
  }) {
    if (!host.isA1KidMode ||
        host.activeCompanionId == null ||
        npc.x == null ||
        npc.y == null) {
      return;
    }
    TownPoint? spot;
    final npcPos = (x: npc.x!, y: npc.y!);
    if (targetItemId != null) {
      spot =
          (bundle.is3dRoom
              ? bundle.standSpotFor3dItem(targetItemId, from: npcPos)
              : null) ??
          TownA1Teacher.companionStandSpotForProp(
            layout: bundle.layout,
            itemId: targetItemId,
            referencePos: npcPos,
          );
      final obs = spot == null
          ? bundle.obstacleForTouchOrItem(itemId: targetItemId)
          : null;
      spot ??= obs == null
          ? null
          : bundle.runtime.standSpotForObstacle(obs, from: npcPos);
    } else if (targetDoorwayId != null) {
      final targetDoor = bundle.layout.doorways
          .where((d) => d.id == targetDoorwayId)
          .firstOrNull;
      spot =
          TownA1Teacher.companionStandSpotForDoorway(
            layout: bundle.layout,
            doorwayId: targetDoorwayId,
          ) ??
          (targetDoor == null ? null : bundle.doorwayArrivalSpot(targetDoor));
    }
    if (spot == null) return;
    final clamped = bundle.runtime.clampToWalkable(spot.x, spot.y);
    host.prompts.guidedFaceItemId = targetItemId;
    npc.leadTo(
      bundle,
      clamped,
      faceItemId: targetItemId,
      reduceMotion: host.services.reduceMotion,
    );
  }
}
