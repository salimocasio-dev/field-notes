/// The signs of a frame-2 scene (page 26, section 1): the game's signs of coqui_pixel, with the answer cards in the band
/// at the foot of the frame instead of in the picture.
library;

import 'package:coqui_pixel/coqui_pixel.dart';

/// [Signs] for a frame-2 scene, one per run.
///
/// The cards are laid out in the pixels of the display picture: 56 × 56, 6 apart, centred, 14 rows into the band.
/// [respBox] gives the picture box those pixels show through the view, so a touch, the "touch this" frame, the hand and
/// the bubbles find a card as they find anything in the picture. [drawSigns] draws no card on the picture; [drawCards]
/// draws them on the display picture, over the view.
class BandSigns extends Signs {
  BandSigns({required super.host, required super.scene, required this.frame});

  /// The side of a card, the room between two, and the rows from the band's top to a card's top (page 26, section 1).
  static const int cardSide = 56, cardGap = 6, cardRowsIntoBand = 14;

  /// The room round a card where a touch still counts as on it, in pixels of the display picture at every zoom: half the
  /// room between two cards, so that a touch is never on two.
  static const int cardTouch = cardGap ~/ 2;

  /// The frame the story is on now.
  final StoryFrame Function() frame;

  // while [drawCards] draws, [respBox] gives the box on the display picture
  bool _onDisplay = false;

  /// The box `[x, y, w, h]` of card [k] on the display picture, or null when it is not up. A scene's `respEn` places
  /// nothing here.
  List<int>? displayBox(String k) {
    final resp = host.W['resp'] as List<dynamic>?;
    if (resp == null || !resp.contains(k)) return null;
    final f = frame(),
        n = resp.length,
        left = (f.w - (n * cardSide + (n - 1) * cardGap)) ~/ 2;
    return [
      left + resp.indexOf(k) * (cardSide + cardGap),
      f.h - bandH + cardRowsIntoBand,
      cardSide,
      cardSide,
    ];
  }

  @override
  List<num>? respBox(String k) {
    final d = displayBox(k);
    if (d == null || _onDisplay) return d;
    final f = frame(),
        cam = host.cam,
        z = zoomOf(cam, frameW: f.w, frameH: f.h),
        at = displayToPicture(cam, d[0], d[1], frameW: f.w, frameH: f.h);
    return [at.x, at.y, d[2] / z, d[3] / z];
  }

  /// Whether a touch at ([x], [y]) of the picture is on card [k], [cardTouch] display pixels round it included.
  bool touches(String k, num x, num y) {
    final b = respBox(k);
    if (b == null) return false;
    final f = frame(),
        s = cardTouch / zoomOf(host.cam, frameW: f.w, frameH: f.h);
    return x >= b[0] - s &&
        x < b[0] + b[2] + s &&
        y >= b[1] - s &&
        y < b[1] + b[3] + s;
  }

  @override
  void respDraw(Ctx g, int a) {}

  /// The cards, on the display picture [dc]: the old drawing of an answer bubble, in the card's own box and with no
  /// tail (the old code draws none when a scene places the bubbles, `respEn`).
  void drawCards(Ctx dc, int a) {
    final W = host.W;
    if (W['resp'] == null) return;
    final had = W.containsKey('respEn'), en = W['respEn'];
    _onDisplay = true;
    W['respEn'] = true;
    try {
      super.respDraw(dc, a);
    } finally {
      _onDisplay = false;
      if (had) {
        W['respEn'] = en;
      } else {
        W.remove('respEn');
      }
    }
  }
}
