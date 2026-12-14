import 'dart:io';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_frame.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:flutter_test/flutter_test.dart';

import 'town_shots_support.dart';

void main() {
  late TownWorldSpritePack world;
  late CreatorSpritePack creators;

  setUpAll(() {
    world = TownWorldSpritePack.decode(
      File('assets/town_world_smooth_angled_manifest.json').readAsStringSync(),
      File('assets/town_world_smooth_angled_sprites.bin').readAsBytesSync(),
    );
    creators = CreatorSpritePack.decode(
      File('assets/creator_smooth_angled_manifest.json').readAsStringSync(),
      File('assets/creator_smooth_angled_sprites.bin').readAsBytesSync(),
    );
  });

  test('a highlight is on the word it names (es, fr, ar)', () async {
    var checked = 0;
    for (final lang in const ['es', 'fr', 'ar']) {
      final content = TownShotContent.load(lang);
      for (final room in content.rooms.values) {
        Future<RenderedRoom> draw([
          List<String> listening = const [],
          ({double x, double y})? playerAt,
          StoryFrame? frame,
          TownRoomVisualBundle? reuse,
        ]) => renderRoomAsync(
          content: content,
          room: room,
          world: world,
          creators: creators,
          block: TownTimeBlock.morning,
          listening: listening,
          playerAt: playerAt,
          frame: frame,
          reuse: reuse,
        );
        final base = await draw();
        final b = base.bundle;
        final bake = b.scene3d.bakeFor(
          TownTimeBlock.morning,
          TownRoomCorner.se,
        );
        final seen = <String>{};
        for (final ta in b.layout.touchAreas) {
          final id = ta.itemId;
          if (id == null) continue;
          final art = bake.touchRects[ta.id];
          expect(art, isNotNull, reason: '$lang ${room.id} ${ta.id}');
          if (!seen.add(id)) continue;
          void checkHighlight(
            RenderedRoom baseShot,
            RenderedRoom litShot,
            double x0,
            double y0,
            double x1,
            double y1, {
            required int frameW,
          }) {
            var changed = 0;
            for (var i = 0; i < litShot.pix.length; i++) {
              if (litShot.pix[i] == baseShot.pix[i]) continue;
              changed++;
              final x = i % frameW, y = i ~/ frameW;
              expect(
                x >= x0 && x <= x1 && y >= y0 && y <= y1,
                isTrue,
                reason:
                    '$lang ${room.id} $id: a highlight pixel at $x,$y is off its own art',
              );
            }
            expect(
              changed,
              greaterThan(0),
              reason: '$lang ${room.id} $id: nothing is lit',
            );
          }

          final spot = b.standSpotForTouchArea(ta);
          final frame3d = StoryFrame(b.pictureW, b.pictureH, 1);
          final baseAt = await draw(const [], spot, frame3d, b);
          final lit = await draw([id], spot, frame3d, b);
          final cam = b.cameraAt(spot.x, spot.y, zoom: 1, frame: frame3d);
          final proj = b.projectedRectForItemOrTouchArea(ta.id)!;
          checkHighlight(
            baseAt,
            lit,
            proj.x - cam[0] - 4,
            proj.y - cam[1] - 4,
            proj.x + proj.w - cam[0] + 4,
            proj.y + proj.h - cam[1] + 4,
            frameW: frame3d.w,
          );
          checked++;
        }
      }
    }
    expect(checked, greaterThan(250));
  }, timeout: const Timeout(Duration(minutes: 2)));
}
