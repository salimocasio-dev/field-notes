import 'package:coqui_contracts/coqui_contracts.dart' show TownTimeBlock;

/// A colour as `[r, g, b]`.
typedef TownRgb = List<num>;

/// The light of one time block: `c' = c * m + a` per channel.
final class TownLight {
  const TownLight(this.m, this.a);

  final List<double> m;
  final List<double> a;

  /// The same light on one `0xAABBGGRR` pixel.
  int apply(int c) {
    int ch(int v, int i) => (v * m[i] + a[i]).round().clamp(0, 255);
    return 0xFF000000 |
        (ch((c >> 16) & 255, 2) << 16) |
        (ch((c >> 8) & 255, 1) << 8) |
        ch(c & 255, 0);
  }

  /// Returns the lighting transform for [b].
  static TownLight of(TownTimeBlock b) => switch (b) {
    TownTimeBlock.morning => const TownLight([1, 0.98, 0.94], [4, 2, -2]),
    TownTimeBlock.midday => const TownLight([1.02, 1.01, 0.99], [0, 0, 0]),
    TownTimeBlock.afternoon => const TownLight([1.04, 0.95, 0.82], [6, 2, -4]),
    TownTimeBlock.evening => const TownLight([0.80, 0.70, 0.78], [8, 2, 10]),
    TownTimeBlock.night => const TownLight([0.50, 0.54, 0.76], [0, 2, 14]),
  };
}

/// A rectangle of the picture a character walks through to reach another room.
final class TownDoorway {
  const TownDoorway(this.id, this.x, this.y, this.w, this.h);

  final String id;
  final int x;
  final int y;
  final int w;
  final int h;
}
