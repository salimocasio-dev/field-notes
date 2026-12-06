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

  test('a highlight is on the word it names (es, fr, ar)', () {
    var checked = 0;
    for (final lang in const ['es', 'fr', 'ar']) {
      final content = TownShotContent.load(lang);
      for (final room in content.rooms.values) {
        RenderedRoom draw([
          List<String> listening = const [],
          ({double x, double y})? playerAt,
        ]) => renderRoom(
          content: content,
          room: room,
          world: world,
          creators: creators,
          block: TownTimeBlock.morning,
          listening: listening,
          playerAt: playerAt,
        );
        final base = draw();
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
            double y1,
          ) {
            var changed = 0;
            for (var i = 0; i < litShot.pix.length; i++) {
              if (litShot.pix[i] == baseShot.pix[i]) continue;
              changed++;
              final x = i % room.sizeW, y = i ~/ room.sizeW;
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
            final baseAt = draw(const [], spot);
            final lit = draw([id], spot);
            final cam = b.cameraAt(
              spot.x,
              spot.y,
              zoom: 1,
              frame: StoryFrame(room.sizeW, room.sizeH, 1),
            );
            final proj = b.projectedRectForItemOrTouchArea(ta.id)!;
            checkHighlight(
              baseAt,
              lit,
              proj.x - cam[0] - 2,
              proj.y - cam[1] - 2,
              proj.x + proj.w - cam[0] + 2,
              proj.y + proj.h - cam[1] + 2,
            );
            checked++;
            continue;
          }
          final lit = draw([id]);
          checkHighlight(
            base,
            lit,
            math.min(art.x, ta.x) - 2,
            math.min(art.y, ta.y) - 2,
            math.max(art.x + art.w, ta.x + ta.w) + 2,
            math.max(art.y + art.h, ta.y + ta.h) + 2,
          );
          checked++;
        }
      }
    }
    expect(checked, greaterThan(250));
  });
}
