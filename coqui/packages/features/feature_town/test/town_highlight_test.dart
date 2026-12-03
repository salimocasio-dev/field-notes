import 'dart:io';
import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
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

  test('a highlight is on the word it names: every touch area of es, fr and ar, rim and plan', () {
    var checked = 0;
    for (final lang in const ['es', 'fr', 'ar']) {
      final content = TownShotContent.load(lang);
      for (final room in content.rooms.values) {
        RenderedRoom draw([List<String> listening = const []]) => renderRoom(
          content: content,
          room: room,
          world: world,
          creators: creators,
          block: TownTimeBlock.morning,
          listening: listening,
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
          final lit = draw([id]);
          final x0 = math.min(art.x, ta.x) - 2, y0 = math.min(art.y, ta.y) - 2;
          final x1 = math.max(art.x + art.w, ta.x + ta.w) + 2;
          final y1 = math.max(art.y + art.h, ta.y + ta.h) + 2;
          var changed = 0;
          for (var i = 0; i < lit.pix.length; i++) {
            if (lit.pix[i] == base.pix[i]) continue;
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
          checked++;
        }
      }
    }
    expect(checked, greaterThan(250));
  });
}
