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
  BandSigns({
    required super.host,
    required super.scene,
    required this.frame,
    bool Function()? inBand,
  }) : _inBand = inBand ?? _alwaysInBand;

  static bool _alwaysInBand() => true;
  final bool Function() _inBand;

  /// The side of a card, the room between two, and the rows from the band's top to a card's top (page 26, section 1).
  static const int cardSide = 56, cardGap = 6, cardRowsIntoBand = 14;

  /// One card's own picture, with its 1-pixel outline on all four sides (58 × 58).
  static const int cardPictureSide = cardSide + 2;

  /// The room round a card where a touch still counts as on it, in pixels of the display picture at every zoom: half the
  /// room between two cards, so that a touch is never on two.
  static const int cardTouch = cardGap ~/ 2;

  /// The frame the story is on now.
  final StoryFrame Function() frame;

  // while [drawCards] draws, [respBox] gives the box on the display picture
  bool _onDisplay = false;
  List<int>? _singleBox;

  bool _isCard(Object? k) {
    final resp = host.W['resp'];
    return k is String && resp is List && resp.contains(k);
  }

  /// The box `[x, y, w, h]` of card [k] on the display picture, or null when it is not up (or when cards are shown off
  /// the band in landscape). A scene's `respEn` places nothing here.
  List<int>? displayBox(String k) {
    if (_singleBox != null) return _singleBox;
    if (!_inBand()) return null;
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
    if (!_inBand() || W['resp'] == null) return;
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

  /// Draws a single answer card [k] into a [cardPictureSide] × [cardPictureSide] (`58 × 58`) context [g].
  void drawCard(String k, Ctx g, int a) {
    final W = host.W;
    final resp = W['resp'];
    if (resp is! List || !resp.contains(k)) return;
    final hadEn = W.containsKey('respEn'), en = W['respEn'];
    _onDisplay = true;
    _singleBox = const [1, 1, cardSide, cardSide];
    W['resp'] = [k];
    W['respEn'] = true;
    try {
      super.respDraw(g, a);
    } finally {
      _onDisplay = false;
      _singleBox = null;
      W['resp'] = resp;
      if (hadEn) {
        W['respEn'] = en;
      } else {
        W.remove('respEn');
      }
    }
  }

  @override
  void drawSigns(Ctx c, int a) {
    if (_inBand()) {
      super.drawSigns(c, a);
      return;
    }
    final W = host.W;
    final spotCard = _isCard(W['spot']);
    final twinkleCard = _isCard(W['twinkle']);
    if (!spotCard && !twinkleCard) {
      super.drawSigns(c, a);
      return;
    }
    final hadSpot = W.containsKey('spot'), prevSpot = W['spot'];
    final hadTwinkle = W.containsKey('twinkle'), prevTwinkle = W['twinkle'];
    if (spotCard) W['spot'] = null;
    if (twinkleCard) W['twinkle'] = null;
    try {
      super.drawSigns(c, a);
    } finally {
      if (spotCard) {
        if (hadSpot) {
          W['spot'] = prevSpot;
        } else {
          W.remove('spot');
        }
      }
      if (twinkleCard) {
        if (hadTwinkle) {
          W['twinkle'] = prevTwinkle;
        } else {
          W.remove('twinkle');
        }
      }
    }
  }

  @override
  List<num>? handPoint() {
    if (!_inBand() && _isCard(host.W['spot'])) return null;
    return super.handPoint();
  }
}
