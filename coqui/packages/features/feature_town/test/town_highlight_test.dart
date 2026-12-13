import 'dart:io';
import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:flutter_test/flutter_test.dart';

import 'town_shots_support.dart';

void main() {
  late TownWorldSpritePack world;
  late CreatorSpritePack creators;

  setUpAll(() {
    world = TownWorldSpritePack.decode(
      File('assets/town_world_manifest.json').readAsStringSync(),
      File('assets/town_world_sprites.bin').readAsBytesSync(),
    );
    creators = CreatorSpritePack.decode(
      File('assets/creator_manifest.json').readAsStringSync(),
      File('assets/creator_sprites.bin').readAsBytesSync(),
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
        ]) => renderRoomAsync(
          content: content,
          room: room,
          world: world,
          creators: creators,
          block: TownTimeBlock.morning,
          listening: listening,
          playerAt: playerAt,
          frame: frame,
        );
        final base = await draw();
        final b = base.bundle;
        final seen = <String>{};
        for (final ta in b.layout.touchAreas) {
          final id = ta.itemId;
          if (id == null) continue;
          final art = b.plan.touchRects[ta.id]!;
          // the plan's one answer to "what shows this touch area" is the sprite it was given
          final it = b.plan.itemFor(ta.id) ?? b.plan.itemFor(id);
          if (it != null && art.w > 0) {
            expect(
              it.rect,
              art,
              reason: '$lang ${room.id} ${ta.id} -> wrong sprite',
            );
          }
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

          if (b.is3dRoom) {
            final spot = b.standSpotForTouchArea(ta);
            final frame3d = StoryFrame(b.pictureW, b.pictureH, 1);
            final baseAt = await draw(const [], spot, frame3d);
            final lit = await draw([id], spot, frame3d);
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
            continue;
          }
          final lit = await draw([id]);
          checkHighlight(
            base,
            lit,
            math.min(art.x, ta.x) - 2,
            math.min(art.y, ta.y) - 2,
            math.max(art.x + art.w, ta.x + ta.w) + 2,
            math.max(art.y + art.h, ta.y + ta.h) + 2,
            frameW: room.sizeW,
          );
          checked++;
        }
      }
    }
    expect(checked, greaterThan(250));
  }, timeout: const Timeout(Duration(minutes: 2)));
}
