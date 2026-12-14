import 'dart:io';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:flutter_test/flutter_test.dart';

import 'town_shots_support.dart';

void main() {
  late TownWorldSpritePack world;
  late CreatorSpritePack creators;
  late TownShotContent content;
  final outDir = Platform.environment['TOWN_SHOTS_DIR'];
  final reviewDir = Platform.environment['TOWN_REVIEW_DIR'];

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
    if (outDir != null) Directory(outDir).createSync(recursive: true);
    if (reviewDir != null) Directory(reviewDir).createSync(recursive: true);
  });

  const review = {
    'family_house_front': [TownTimeBlock.morning, TownTimeBlock.evening],
    'family_house_living': [TownTimeBlock.morning, TownTimeBlock.evening],
    'family_house_kitchen': [TownTimeBlock.morning],
    'family_house_patio': [TownTimeBlock.morning],
    'family_house_bedroom': [TownTimeBlock.night],
    'family_house_bathroom': [TownTimeBlock.morning],
    'home_living': [TownTimeBlock.evening],
    'home_kitchen': [TownTimeBlock.morning],
    'home_doorstep': [TownTimeBlock.evening],
    'colmado_interior': [TownTimeBlock.midday],
    'plaza_square': [TownTimeBlock.morning, TownTimeBlock.night],
  };

  test('prints the table of rectangles the built rooms give (for the content story)', () {
    final dir = Platform.environment['TOWN_TABLE_FILE'];
    if (dir == null) return;
    final b = StringBuffer(
      '| room | what | id | x | y | w | h |\n| --- | --- | --- | ---: | ---: | ---: | ---: |\n',
    );
    for (final id in authoredRooms) {
      final room = content.rooms[id]!;
      final isHome =
          room.buildingId == 'family_house' || room.buildingId == 'home';
      final bundle = TownRoomVisualBundle.build(
        layout: room,
        pack: content.pack,
        isHomeBuilding: isHome,
        worldSprites: world,
      );
      String n(num v) => v.round().toString();
      for (final t in bundle.layout.touchAreas) {
        b.writeln(
          '| $id | touch | ${t.id} | ${n(t.x)} | ${n(t.y)} | ${n(t.w)} | ${n(t.h)} |',
        );
      }
      for (final d in bundle.layout.doorways) {
        final r = bundle.doorwayRect(d);
        b.writeln(
          '| $id | doorway | ${d.id} | ${n(r.x)} | ${n(r.y)} | ${n(r.w)} | ${n(r.h)} |',
        );
      }
      for (final e in bundle.layout.spots.entries) {
        if (e.key == 'clerk' ||
            e.key == 'colmado_clerk' ||
            e.key == 'papa' ||
            e.key == 'spawn') {
          b.writeln(
            '| $id | spot | ${e.key} | ${n(e.value.x)} | ${n(e.value.y)} | | |',
          );
        }
      }
      final poly = bundle.layout.walkablePolygon
          .map((p) => '(${n(p.x)},${n(p.y)})')
          .join(' ');
      b.writeln('| $id | floor polygon | walkable | $poly | | | |');
    }
    File(dir).writeAsStringSync(b.toString());
  });

  for (final id in authoredRooms) {
    for (final block in TownTimeBlock.values) {
      test('$id ${block.name} renders a real picture through renderFrame', () async {
        final room = content.rooms[id]!;
        final sw = Stopwatch()..start();
        final r = await renderRoomAsync(
          content: content,
          room: room,
          world: world,
          creators: creators,
          block: block,
        );
        sw.stop();
        expect(distinctColours(r.pix), greaterThan(80));
        // ignore: avoid_print
        print(
          '$id ${block.name}: build+first frame ${sw.elapsedMilliseconds} ms, ${distinctColours(r.pix)} colours',
        );
        if (outDir != null) {
          File('$outDir/${id}_${block.name}.png')
              .writeAsBytesSync(encodePng(r.pix, 216, 384));
          File('$outDir/${id}_${block.name}_x3.png')
              .writeAsBytesSync(encodePng(r.pix, 216, 384, scale: 3));
        }
        if (reviewDir != null && (review[id] ?? const []).contains(block)) {
          File('$reviewDir/${id}_${block.name}.png')
              .writeAsBytesSync(encodePng(r.pix, 216, 384, scale: 2));
        }
      });
    }
  }
}
