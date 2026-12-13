import 'dart:math' as math;

const double repasoGap = 12.0;
const double whereGap = 12.0;
const double wherePictureAspectRatio = 196 / 216;

/// Three ¿Dónde? choices each need at least this much room in logical pixels.
const double whereMinWidth = 150.0;

/// The widest each of [count] stacked choices can be in the available room.
/// When height is tight, keep up to 48 logical pixels of tappable width and
/// let the lesson scroll.
double pictureChoiceWidth({
  required int count,
  required double width,
  required double height,
  required double gap,
  required double aspectRatio,
}) {
  final heightPerChoice = (height - (count - 1) * gap) / count;
  final fittedWidth = heightPerChoice * aspectRatio;
  return math.max(0.0, math.min(width, math.max(48.0, fittedWidth)));
}

int whereChoiceCount({required double width, required double height}) {
  final threeChoiceWidth = pictureChoiceWidth(
    count: 3,
    width: width,
    height: height,
    gap: whereGap,
    aspectRatio: wherePictureAspectRatio,
  );
  return threeChoiceWidth >= whereMinWidth ? 3 : 2;
}
