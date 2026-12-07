import 'dart:math' as math;

import 'package:coqui_ui/coqui_ui.dart' show NocheMotionData;
import 'package:feature_review/src/motion.dart';

/// Pure arrival timing schedule for the review end screen.
class ReviewEndSchedule {
  ReviewEndSchedule(this.motion, List<int> groupSizes) {
    doneStart = ReviewMotion.endStartDelay;
    summaryStart = doneStart + motion.stagger;
    final headers = <Duration>[];
    final words = <List<Duration>>[];
    var lastStart = summaryStart;
    for (var g = 0; g < groupSizes.length; g++) {
      final headerStart = lastStart + motion.stagger;
      headers.add(headerStart);
      final size = groupSizes[g];
      final groupWords = <Duration>[];
      var groupLast = headerStart;
      for (var i = 0; i < size; i++) {
        final ws = headerStart + motion.stagger * (1 + math.min(i, 4));
        groupWords.add(ws);
        groupLast = ws;
      }
      words.add(groupWords);
      lastStart = groupLast;
    }
    groupHeaderStart = headers;
    wordStart = words;
    nextButtonStart = lastStart + motion.nextDelay;
  }

  final NocheMotionData motion;
  late final Duration doneStart;
  late final Duration summaryStart;
  late final List<Duration> groupHeaderStart;
  late final List<List<Duration>> wordStart;
  late final Duration nextButtonStart;
}
