import 'package:feature_town/src/town_drawn_items.dart';
import 'package:feature_town/src/town_frame_art.dart';
import 'package:feature_town/src/town_item_art.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('every drawn item paints a small sprite with opaque pixels', () {
    for (final id in TownDrawnItems.itemIds) {
      final s = TownDrawnItems.forItem(id);
      expect(s, isNotNull, reason: id);
      expect(s!.w, inInclusiveRange(8, 24), reason: id);
      expect(s.h, inInclusiveRange(8, 24), reason: id);
      expect(s.px.any((c) => (c >> 24) != 0), isTrue, reason: id);
      expect(
        identical(TownDrawnItems.forItem(id), s),
        isTrue,
        reason: 'cached',
      );
    }
    expect(TownDrawnItems.forItem('item_not_drawn'), isNull);
    expect(TownDrawnItems.has('item_beans'), isTrue);
  });

  test(
    'framed pictures are 18 x 22, cached and told apart by what they show',
    () {
      expect(TownFrameArt.kindOf('item_mom'), TownFrameKind.person);
      expect(TownFrameArt.kindOf('item_morning'), TownFrameKind.sky);
      expect(TownFrameArt.kindOf('item_night'), TownFrameKind.night);
      expect(TownFrameArt.kindOf('item_rain'), TownFrameKind.rain);
      expect(TownFrameArt.kindOf('item_whatever'), TownFrameKind.landscape);
      final a = TownFrameArt.forItem('item_mom');
      expect((a.w, a.h), (TownFrameArt.w, TownFrameArt.h));
      expect(identical(a, TownFrameArt.forItem('item_mom')), isTrue);
      expect(a.px, isNot(TownFrameArt.forItem('item_dad').px));
    },
  );

  test(
    'item art: drawn before hotspot before frame, and a Meshy sprite first',
    () {
      bool none(String _) => false;
      TownItemArtChoice pick(String id) => TownItemArt.choose(id, has: none);
      expect(pick('item_beans').kind, TownItemArtKind.drawn);
      expect(pick('item_window').kind, TownItemArtKind.hotspot);
      // a building part or a drawing wins over a Meshy stand-in, even when the pack has one
      bool all(String _) => true;
      expect(
        TownItemArt.choose('item_kitchen_sink', has: all).kind,
        TownItemArtKind.hotspot,
      );
      expect(
        TownItemArt.choose('item_bun', has: all).kind,
        TownItemArtKind.drawn,
      );
      expect(pick('item_mom').kind, TownItemArtKind.frame);
      expect(pick('item_mom').drawn, isNotNull);
      expect(
        TownItemArt.choose('item_apple', has: (s) => s == 'prop_apple').kind,
        TownItemArtKind.meshy,
      );
    },
  );
}
