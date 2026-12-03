import 'package:coqui_contracts/coqui_contracts.dart' show TownTimeBlock;
import 'package:feature_town/src/rooms/shells_home.dart';
import 'package:feature_town/src/rooms/shells_outdoor.dart';
import 'package:feature_town/src/rooms/town_room_kit.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final shells = <String, void Function(TownRoomKit)>{
    'living': livingShell,
    'bedroom': bedroomShell,
    'square': squareShell,
  };

  test('smoke: the stand-alone shells build in all five time blocks, with depth, colour and doorways', () {
    for (final e in shells.entries) {
      final seen = <int>{};
      for (final block in TownTimeBlock.values) {
        final k = TownRoomKit(block);
        e.value(k);
        k.shellDone();
        k.lightPass();
        k.cutAll();
        final lit = k.e.pix.where((c) => c != 0).length;
        expect(
          lit,
          greaterThan(TownRoomKit.W * TownRoomKit.H * .9),
          reason: '${e.key} $block leaves holes',
        );
        expect(
          k.doorways,
          isNotEmpty,
          reason: '${e.key} $block has no doorway',
        );
        seen.add(Object.hashAll(k.e.pix));
      }
      expect(seen.length, 5, reason: '${e.key}: five blocks, five pictures');
    }
  });

  test(
    'a reset kit starts clean: no doorways, no cut-outs, no pending cuts',
    () {
      final k = TownRoomKit(TownTimeBlock.midday);
      livingShell(k);
      k.shellDone();
      k.cutAll();
      expect(k.doorways, isNotEmpty);
      k.reset();
      expect(k.doorways, isEmpty);
      expect(k.cutouts, isEmpty);
      k.cutAll();
      expect(k.cutouts, isEmpty);
    },
  );
}
