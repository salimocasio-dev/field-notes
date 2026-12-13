// The arithmetic of ¿Dónde?'s pictures (M), and the games' instruction lines (I).
import 'package:feature_review/src/logic/repaso_plan.dart';
import 'package:feature_review/src/ui/repaso_layout.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('I: the seven instruction lines, word for word; the two picture games say the same one', () {
    expect(
      {for (final k in GameKind.values) k: gameInstruction(k)},
      {
        GameKind.hear: 'Listen. Touch the word you heard.',
        GameKind.cual: 'Listen. Touch the picture that fits.',
        GameKind.meaning: 'Listen. Touch what it means.',
        GameKind.build:
            "Listen. Touch the words in the order you hear. Two don't belong.",
        GameKind.match: 'Touch a sound, then its word.',
        GameKind.where: 'Listen. Touch the picture that fits.',
        GameKind.say: 'Listen. Say the sentence back.',
      },
    );
    expect(gameInstruction(GameKind.where), gameInstruction(GameKind.cual));
  });

  test('M: stacked pictures use fractional logical space', () {
    final heightLimited = pictureChoiceWidth(
      count: 3,
      width: 380,
      height: 520,
      gap: whereGap,
      aspectRatio: wherePictureAspectRatio,
    );
    expect(heightLimited, closeTo(150.024691358, 1e-9));
    expect(
      3 * heightLimited / wherePictureAspectRatio + 2 * whereGap,
      closeTo(520, 1e-9),
    );

    final widthLimited = pictureChoiceWidth(
      count: 2,
      width: 200.25,
      height: 600,
      gap: whereGap,
      aspectRatio: wherePictureAspectRatio,
    );
    expect(widthLimited, 200.25);
  });

  test('M: three choices require 150 logical pixels each', () {
    expect(whereChoiceCount(width: 358, height: 460), 2);
    expect(whereChoiceCount(width: 380, height: 520), 3);
    expect(whereChoiceCount(width: 380, height: 519.9), 2);
    expect(whereChoiceCount(width: 150, height: 700), 3);
    expect(whereChoiceCount(width: 149.9, height: 700), 2);
  });

  test('M: short viewports keep tappable width bounded by available width', () {
    for (final (width, expected) in [(300.0, 48.0), (36.5, 36.5), (0.0, 0.0)]) {
      for (final aspectRatio in [1.0, wherePictureAspectRatio]) {
        expect(
          pictureChoiceWidth(
            count: 2,
            width: width,
            height: -20,
            gap: repasoGap,
            aspectRatio: aspectRatio,
          ),
          expected,
        );
      }
    }
  });
}
