import 'dart:io';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/town_room_screen.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:flutter_test/flutter_test.dart';

import 'town_room_test_helpers.dart';
import 'town_shots_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late TownWorldSpritePack world;
  late CreatorSpritePack creators;
  late TownShotContent content;

  setUpAll(() {
    world = TownWorldSpritePack.decode(
      File('assets/town_world_smooth_angled_manifest.json').readAsStringSync(),
      File('assets/town_world_smooth_angled_sprites.bin').readAsBytesSync(),
    );
    creators = CreatorSpritePack.decode(
      File('assets/creator_smooth_angled_manifest.json').readAsStringSync(),
      File('assets/creator_smooth_angled_sprites.bin').readAsBytesSync(),
    );
    content = TownShotContent.load('es');
  });

  Future<(TownRoomScreenState, FakeTownEngine)> open(
    WidgetTester tester,
    String roomId, {
    TownActivePrompt? prompt,
  }) async {
    setPhoneViewport(tester);
    TownWorldSpritePack.resetCacheForTest();
    final room = content.rooms[roomId]!;
    final engine = FakeTownEngine(
      initialState: copyTownSnapshot(
        FakeTownEngine.defaultSnapshot(),
        currentBuildingId: room.buildingId,
        currentRoomId: room.id,
        activePrompt: prompt,
        unlockedBuildingIds: {
          'home',
          'colmado',
          'family_house',
          'grocery_store',
          'town_square',
          room.buildingId,
        },
      ),
    );
    final pack = content.castPack(
      room,
      castFor(room.id, TownTimeBlock.morning),
    );
    await tester.pumpWidget(
      wrapRoom(
        TownRoomScreen(
          services: makeRoomServices(
            engine: engine,
            pack: pack,
            reduceMotion: true,
          ),
          spritePack: creators,
          worldSprites: world,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    return (
      tester.state<TownRoomScreenState>(find.byType(TownRoomScreen)),
      engine,
    );
  }

  for (final id in authoredRooms) {
    testWidgets(
      '$id: with a listening prompt, a tap on the centre of each word picks that word, whoever stands there',
      (tester) async {
        final (state, engine) = await open(tester, id);
        final areas = [
          for (final a in state.currentVisualBundle!.layout.touchAreas)
            if (a.itemId != null) a,
        ];
        expect(areas, isNotEmpty);
        for (final a in areas) {
          final distractor = areas.firstWhere(
            (b) => b.itemId != a.itemId,
            orElse: () => a,
          );
          final prompt = TownActivePrompt(
            kind: TownPromptKind.listening,
            speakerId: 'x',
            text: '?',
            clipId: 'c',
            dueWordId: a.itemId,
            options: [
              TownPromptOption(id: a.itemId!, label: 'a', itemId: a.itemId),
              if (distractor.itemId != a.itemId)
                TownPromptOption(
                  id: distractor.itemId!,
                  label: 'z',
                  itemId: distractor.itemId,
                ),
            ],
          );
          engine.emitSnapshot(
            copyTownSnapshot(engine.state, activePrompt: prompt),
          );
          await tester.pump();
          if (state.currentVisualBundle!.is3dRoom) {
            final proj = state.currentVisualBundle!
                .projectedRectForItemOrTouchArea(
                  a.id,
                  corner: state.activeRoomCorner,
                )!;
            final cx = proj.x + proj.w / 2;
            final cam = state.currentCamera;
            if (cx >= cam[0] + cam[2] - 2) {
              await tapScenePixel(tester, cam[0] + cam[2] - 12.0, 240.0);
            } else if (cx <= cam[0] + 2) {
              await tapScenePixel(tester, cam[0] + 12.0, 240.0);
            }
          }
          engine.commands.clear();
          await tapScenePixel(tester, 0, 0, area: a.id);
          expect(
            engine.commands.whereType<SubmitListeningPick>().map(
              (c) => c.itemId,
            ),
            [a.itemId],
            reason: '$id ${a.id}: the tap must submit its own word',
          );
        }
      },
    );

    testWidgets(
      '$id: without a prompt, a tap on a person\'s chest talks to the person',
      (tester) async {
        final (state, engine) = await open(tester, id);
        if (state.currentVisualBundle!.is3dRoom) {
          state.setCameraZoom(1);
          await tester.pump();
        }
        expect(state.npcDrawn.keys.toSet(), state.npcHitRects.keys.toSet());
        for (final e in state.npcDrawn.entries.toList()) {
          final f = e.value;
          // an opaque pixel in the middle of the body
          var cx = f.sprite.w ~/ 2, cy = (f.sprite.h * .45).round();
          for (var y = cy; y < f.sprite.h; y++) {
            if ((f.sprite.px[y * f.sprite.w + cx] >> 24) != 0) {
              cy = y;
              break;
            }
          }
          final px = (f.x + .5).floor() - (f.sprite.w >> 1) + cx + .5;
          final py = (f.y + .5).floor() - f.sprite.h + cy + .5;
          engine.commands.clear();
          await tapScenePixel(tester, px, py);
          expect(engine.commands.whereType<TapPerson>().map((c) => c.npcId), [
            e.key,
          ], reason: '$id: ${e.key}');
        }
      },
    );
  }
}
