import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_story/src/runner/story_view.dart';

({double width, double height}) measureBubbleBox({
  required BubbleKind kind,
  required String text,
  required double maxWidth,
  Language? language,
}) {
  throw UnsupportedError(
    'Measuring speech bubbles in play() requires Flutter (dart:ui).',
  );
}
