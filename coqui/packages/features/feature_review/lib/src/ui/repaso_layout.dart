import 'dart:math' as math;

const double repasoGap = 12.0;
const double whereGap = 12.0;
const double wherePictureAspectRatio = 196 / 216;
const double repasoWideBreakpoint = 900.0;
const double repasoWideColumn = 760.0;

/// Three ¿Dónde? choices each need at least this much room in logical pixels.
const double whereMinWidth = 150.0;

/// The widest each of [count] choices can be in the available room.
/// When height is tight, keep up to 48 logical pixels of tappable width and
/// let the lesson scroll.
double pictureChoiceWidth({
  required int count,
  required double width,
  required double height,
  required double gap,
  required double aspectRatio,
  bool sideBySide = false,
}) {
  final gaps = (count - 1) * gap;
  final widthPerChoice = sideBySide ? (width - gaps) / count : width;
  final heightPerChoice = sideBySide ? height : (height - gaps) / count;
  final fittedWidth = heightPerChoice * aspectRatio;
  return math.max(0.0, math.min(widthPerChoice, math.max(48.0, fittedWidth)));
}

int whereChoiceCount({
  required double width,
  required double height,
  bool sideBySide = false,
}) {
  final threeChoiceWidth = pictureChoiceWidth(
    count: 3,
    width: width,
    height: height,
    gap: whereGap,
    aspectRatio: wherePictureAspectRatio,
    sideBySide: sideBySide,
  );
  return threeChoiceWidth >= whereMinWidth ? 3 : 2;
}
