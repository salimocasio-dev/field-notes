import 'package:feature_review/src/logic/repaso_plan.dart';
import 'package:feature_review/src/logic/repaso_session.dart';
import 'package:feature_review/src/logic/review_options.dart' show OptionRing;
import 'package:feature_review/src/ui/noche_lesson_parts.dart'
    show NocheItemTransition;
import 'package:material_ui/material_ui.dart' show ImageProvider;

/// Immutable snapshot of a [Choice] captured when building a game view so
/// outgoing [NocheItemTransition] layers stay frozen while fading out.
class ChoiceSnap {
  ChoiceSnap.from(Choice c)
    : label = c.label,
      clip = c.clip,
      right = c.right,
      pre = c.pre,
      dim = c.dim,
      ring = c.ring,
      check = c.check,
      cross = c.cross,
      number = c.number,
      sign = c.sign,
      done = c.done;

  final String label;
  final String? clip;
  final bool right;
  final bool pre;
  final bool dim;
  final OptionRing ring;
  final bool check;
  final bool cross;
  final int? number;
  final bool sign;
  final bool done;
}

/// Immutable snapshot of the active item in [RepasoSession].
class GameSnap {
  GameSnap.from(RepasoSession s, Map<String, ImageProvider> pictureProviders)
    : entry = s.entry!,
      item = s.item!,
      pictureProviders = Map.unmodifiable(pictureProviders),
      picturesReady = s.picturesReady,
      streak = s.streak,
      sentencePlaying = s.sentencePlaying,
      canReplay = s.canReplay,
      added = s.item is MeaningItem && s.planner.isAdded(s.item!.word),
      replayCount = s.replayCount,
      showText = s.showText,
      choices = List.unmodifiable(s.choices.map(ChoiceSnap.from)),
      speakers = List.unmodifiable(s.speakers.map(ChoiceSnap.from)),
      selectedSpeaker = s.selectedSpeaker,
      placed = List.unmodifiable(s.placed),
      mic = s.mic,
      heard = s.heard,
      heardRight = s.heardRight,
      notHeard = s.notHeard;

  final QueueEntry entry;
  final Map<String, ImageProvider> pictureProviders;
  final bool picturesReady;
  final GameItem item;
  final int streak;
  final bool sentencePlaying;
  final bool canReplay;

  /// ¿Qué significa? of a word he added. Not said in the games where it would point at the answer.
  final bool added;
  final int replayCount;
  final bool showText;
  final List<ChoiceSnap> choices;
  final List<ChoiceSnap> speakers;
  final int? selectedSpeaker;
  final List<int> placed;
  final MicState mic;
  final String heard;
  final bool heardRight;
  final bool notHeard;
}
