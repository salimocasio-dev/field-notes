import 'dart:ui' show VoidCallback;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/room/room_actors_controller.dart';
import 'package:feature_town/src/room/room_camera_controller.dart';
import 'package:feature_town/src/room/room_companion_sync.dart';
import 'package:feature_town/src/room/room_corner_switch.dart';
import 'package:feature_town/src/room/room_frame_renderer.dart';
import 'package:feature_town/src/room/room_npc_routine.dart';
import 'package:feature_town/src/room/room_screen_host.dart';
import 'package:feature_town/src/room/room_session.dart';
import 'package:feature_town/src/town_angled_prop_pack.dart';
import 'package:feature_town/src/town_point_pack_loader.dart';
import 'package:feature_town/src/town_room_visual_cache.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';

/// The sprite packs, and the picture of the room on screen built from them.
final class RoomBundleLoader {
  RoomBundleLoader(
    this.host,
    this.session, {
    required this.actors,
    required this.camera,
    required this.npc,
    required this.corner,
    required this.renderer,
    required this.companion,
    required this.roomCache,
    required this.onPacksArrived,
  });

  final RoomScreenHost host;
  final RoomSession session;
  final RoomActorsController actors;
  final RoomCameraController camera;
  final RoomNpcRoutine npc;
  final RoomCornerSwitch corner;
  final RoomFrameRenderer renderer;
  final RoomCompanionSync companion;
  final TownRoomVisualCache? Function() roomCache;

  /// Builds the room again. The parts wire this to the visit sync.
  final VoidCallback onPacksArrived;

  CreatorSpritePack? spritePack;
  CreatorSpritePack? angledSpritePack;
  TownWorldSpritePack? worldSprites;
  TownPointPack? pointPack;
  TownAngledPropPack? angledPropPack;
  TownRoomVisualBundle? bundle;
  PpEngine? ppEngine;
  String? loadedRoomKey;
  String? currentRoomId;

  /// Takes the packs the screen was given and loads the ones it was not.
  void loadPacks({
    required CreatorSpritePack? givenSprites,
    required CreatorSpritePack? givenAngledSprites,
    required TownWorldSpritePack? givenWorldSprites,
    required TownPointPack? givenPointPack,
    required TownAngledPropPack? givenAngledPropPack,
  }) {
    spritePack = givenSprites;
    if (spritePack == null) {
      CreatorSpritePack.load().then((pack) {
        if (!host.mounted || spritePack != null) return;
        host.update(() {
          spritePack = pack;
          host.render();
        });
      });
    }

    angledSpritePack =
        givenAngledSprites ?? CreatorSpritePack.loadedAngledOrNull;
    if (angledSpritePack == null) {
      CreatorSpritePack.loadAngled()
          .then((pack) {
            if (!host.mounted || angledSpritePack != null) return;
            host.update(() {
              angledSpritePack = pack;
              host.render();
            });
          })
          .catchError((Object _) {});
    }

    worldSprites = givenWorldSprites ?? TownWorldSpritePack.loadedOrNull;
    if (worldSprites == null) {
      TownWorldSpritePack.load()
          .then((pack) {
            if (!host.mounted || worldSprites != null) return;
            host.update(() {
              worldSprites = pack;
              onPacksArrived();
            });
          })
          .catchError((Object _) {});
    }

    pointPack = givenPointPack ?? TownPointPackLoader.loadedOrNull;
    if (pointPack == null) {
      TownPointPackLoader.load()
          .then((pack) {
            if (!host.mounted || pointPack != null) return;
            host.update(() {
              pointPack = pack;
              onPacksArrived();
            });
          })
          .catchError((Object _) {});
    }

    angledPropPack = givenAngledPropPack ?? TownAngledPropPack.loadedOrNull;
    if (angledPropPack == null) {
      TownAngledPropPack.load()
          .then((pack) {
            if (!host.mounted || angledPropPack != null) return;
            host.update(() {
              angledPropPack = pack;
              onPacksArrived();
            });
          })
          .catchError((Object _) {});
    }
  }

  /// No room on screen.
  void clear() {
    bundle = null;
    ppEngine = null;
    loadedRoomKey = null;
    currentRoomId = null;
  }

  /// Builds the room under [roomKey] and puts the player and the companion in
  /// it. With [keepScene] the same room is built again and they stay put.
  void load({
    required String roomKey,
    required TownRoomLayout layout,
    required TownPack pack,
    required TownSnapshot snapshot,
    required bool keepScene,
    required bool enteredRoomPlay,
    required VoidCallback showTitle,
  }) {
    loadedRoomKey = roomKey;
    final isHome = host.isHomeBuilding(snapshot, pack);
    final cache = roomCache();
    bundle = cache != null
        ? cache.getOrBuild(
            layout: layout,
            pack: pack,
            isHomeBuilding: isHome,
            worldSprites: worldSprites,
            pointPack: pointPack,
            angledPropPack: angledPropPack,
            block: snapshot.timeBlock,
          )
        : TownRoomVisualBundle.build(
            layout: layout,
            pack: pack,
            isHomeBuilding: isHome,
            worldSprites: worldSprites,
            pointPack: pointPack,
            angledPropPack: angledPropPack,
            initialBlock: snapshot.timeBlock,
          );
    ppEngine = bundle!.is3dRoom
        ? null
        : PpEngine(w: layout.sizeW, h: layout.sizeH, s: 26);
    final spawn = bundle!.layout.spots['spawn'];
    // the same room built again (the sprites arrived): the player and the companion stay where they were, before
    // the first picture of the new bundle is drawn
    if (!keepScene) {
      final fromRoomId = currentRoomId;
      currentRoomId = layout.id;
      actors.resetForRoom();
      corner.resetForRoom(is3d: bundle!.is3dRoom);
      npc.worldYaw = null;

      TownRoomDoorway? matchingReturn;
      if (fromRoomId != null && fromRoomId != layout.id) {
        for (final d in bundle!.layout.doorways) {
          if (d.targetKind == TownDoorwayTargetKind.room &&
              d.targetRoomId == fromRoomId) {
            matchingReturn = d;
            break;
          }
        }
      }
      if (matchingReturn != null) {
        final arrival = bundle!.doorwayArrivalSpot(matchingReturn);
        actors.playerX = arrival.x;
        actors.playerY = arrival.y;
        actors.disarmedDoorwayIds.add(matchingReturn.id);
      } else {
        actors.playerX = spawn?.x ?? (layout.sizeW / 2);
        actors.playerY = spawn?.y ?? (layout.sizeH * 0.7);
      }
      showTitle();
    }
    final clamped = bundle!.runtime.clampToWalkable(
      actors.playerX,
      actors.playerY,
    );
    actors.playerX = clamped.x;
    actors.playerY = clamped.y;
    if (!keepScene) {
      for (final d in bundle!.layout.doorways) {
        if (bundle!.isInDoorwayTriggerZone(
          (x: actors.playerX, y: actors.playerY),
          d,
          margin: 8.0,
        )) {
          actors.disarmedDoorwayIds.add(d.id);
        }
      }
    }

    if (bundle!.is3dRoom) {
      renderer.sync3dFrameForZoom(camera.zoom);
    } else {
      renderer.fitFrameForNewRoom(layout);
    }
    if (enteredRoomPlay) session.roomHost?.enter();
    companion.syncCompanionInRoom(
      preserveExisting: keepScene,
      initialEntry: !keepScene && enteredRoomPlay,
    );
  }
}
