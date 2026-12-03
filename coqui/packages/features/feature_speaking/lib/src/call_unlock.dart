/// Direct-route unlock threshold enforcement for speaking calls.
library;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_speaking/src/call_catalog.dart';
import 'package:feature_speaking/src/wording.dart';

/// Result of checking whether a call [CallBrief] has met its place story threshold.
class CallUnlockCheck {
  const CallUnlockCheck({
    required this.unlocked,
    required this.unlockAfter,
    this.reason,
  });

  final bool unlocked;
  final int unlockAfter;
  final String? reason;
}

/// Checks whether [brief] in [place] is unlocked under [progress] and [course],
/// returning a calm user-facing [CallUnlockCheck.reason] when locked.
CallUnlockCheck checkCallUnlock({
  required CourseCatalog course,
  required ProgressStore progress,
  required Place place,
  required CallBrief brief,
}) {
  final totalStories = place.stories.length;
  final playedCount = place.stories.where(progress.played).length;
  final int unlockAfter;
  if (brief.isMain) {
    unlockAfter = totalStories;
  } else {
    final smalls = [
      for (final c in course.callsFor(place.id))
        if (!c.isMain) c,
    ];
    final smallIndex = smalls.indexWhere((c) => c.id == brief.id);
    final smallCount = smalls.length;
    unlockAfter = (totalStories == 0 || smallIndex < 0)
        ? totalStories
        : (((smallIndex + 1) * totalStories) / (smallCount + 1)).ceil().clamp(
            1,
            totalStories,
          );
  }

  final unlocked = totalStories > 0 && playedCount >= unlockAfter;
  if (unlocked) {
    return CallUnlockCheck(unlocked: true, unlockAfter: unlockAfter);
  }

  final isSpanish = course.language.code == Language.spanish.code;
  HablarCallSpec? fallback;
  for (final spec in callsForPlace(place.id)) {
    if (spec.id == brief.id) {
      fallback = spec;
      break;
    }
  }
  fallback ??= brief.isMain ? mainCallForPlace(place.id) : null;
  final title = brief.title.trim().isNotEmpty
      ? brief.title
      : (isSpanish ? (fallback?.titleEs ?? place.name) : place.name);

  final String reason;
  if (unlockAfter > 0 && unlockAfter < totalStories) {
    final storyTitle = course
        .meta(place.stories[unlockAfter - 1])
        ?.title
        .trim();
    reason = storyTitle != null && storyTitle.isNotEmpty
        ? SpeakWording.callOpensAfterStoryTitled(
            title,
            unlockAfter,
            storyTitle,
            place.name,
          )
        : SpeakWording.callOpensAfterStoryInPlace(
            title,
            unlockAfter,
            place.name,
          );
  } else {
    reason = SpeakWording.callOpensWhenYouFinish(title, place.name);
  }

  return CallUnlockCheck(
    unlocked: false,
    unlockAfter: unlockAfter,
    reason: reason,
  );
}
