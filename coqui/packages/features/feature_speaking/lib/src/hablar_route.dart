import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_speaking/src/call_controller.dart';

/// One conversation, never a topic picker. Prefer the two beginner house
/// tasks when authored. With legacy house data, conversationBrief replaces
/// the main task with a greeting using the same live opening.
CallRoute? nextConversation(
  CourseCatalog course,
  ProgressStore progress, {
  required bool shortCallsEnabled,
  required Set<String> completed,
}) {
  bool done(CallBrief b) => completed.contains(b.id) || progress.callDone(b.id);
  CallRoute route(CallBrief b) =>
      CallRoute(b.placeId, callId: b.isMain ? null : b.id);
  CallRoute? fallback;
  for (final place in course.places) {
    final live = course.callsFor(place.id).where(isCallBriefLive).toList();
    final main = resolveCallBrief(course, place.id);
    final short = shortCallsEnabled
        ? live.where((b) => !b.isMain).toList()
        : <CallBrief>[];
    if (place.id == 'casa' && course.language.code == Language.spanish.code) {
      final beginner = [
        for (final id in ['casa_saludo', 'casa_agua'])
          for (final b in short)
            if (b.id == id) b,
      ];
      for (final brief in beginner) {
        if (!done(brief)) return route(brief);
      }
      if (main != null) return route(main);
      if (beginner.isNotEmpty) return route(beginner.first);
    }
    fallback ??= short.isNotEmpty
        ? route(short.first)
        : main == null
        ? null
        : route(main);
  }
  return fallback;
}
