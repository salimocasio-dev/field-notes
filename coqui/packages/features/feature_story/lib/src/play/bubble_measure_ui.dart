import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_story/src/runner/story_view.dart';
import 'package:feature_story/src/screen/story_bubble.dart';

({double width, double height}) measureBubbleBox({
  required BubbleKind kind,
  required String text,
  required double maxWidth,
  Language? language,
}) {
  final size = measureStoryBubble(
    kind: kind,
    text: text,
    maxWidth: maxWidth,
    language: language,
  );
  return (width: size.width, height: size.height);
}
