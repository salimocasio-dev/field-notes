import 'package:coqui_ui/coqui_ui.dart';

/// Feature-local motion durations for Town street travel and sleep transitions.
abstract final class TownMotion {
  static final Duration streetTravel = NocheMotion.ms(640);
  static const Duration streetTravelReduced = NocheMotion.quick;
  static final Duration sleepTransition = NocheMotion.ms(520);
  static const Duration sleepTransitionReduced = NocheMotion.quick;
  static final Duration roomTitleDisplay = NocheMotion.ms(2000);
  static const Duration roomTitleFade = NocheMotion.quick;
  static const Duration captionFade = NocheMotion.quick;

  /// The least a line that asks for nothing stays open.
  static final Duration captionHoldFloor = NocheMotion.ms(5500);

  /// What a line stays open for before its words are counted.
  static final Duration captionHoldBase = NocheMotion.ms(3000);

  /// What each word adds to the time a line stays open.
  static final Duration captionHoldPerWord = NocheMotion.ms(550);

  /// How long the replay chip stays after the card folds.
  static final Duration captionChipDisplay = NocheMotion.ms(8000);

  /// The time a closed word bubble gives the card before it folds.
  static final Duration captionResumeExtra = NocheMotion.ms(6000);

  /// How long a line of [words] words stays open before it folds:
  /// `max(5.5 s, 3 s + 0.55 s * words)`.
  static Duration captionHold(int words) {
    final counted = captionHoldBase + captionHoldPerWord * words;
    return counted > captionHoldFloor ? counted : captionHoldFloor;
  }

  static const Duration cornerSwitchFade = NocheMotion.quick;
  static final Duration questToastDisplay = NocheMotion.ms(2500);
  static final greetingTipDelay = NocheMotion.ms(600);
  static final tipsOffDisplay = NocheMotion.ms(3000);
  static const Duration idleNudgeDelay = Duration(seconds: 10);
  static const Duration inRoomCheckDelay = Duration(seconds: 10);
  static const Duration crossRoomCheckDelay = Duration(seconds: 8);
  static const Duration guidedDoorPulse = Duration(milliseconds: 900);
  // Recorded durations for House models when a standalone Town clip has
  // no course segment metadata. A retry omits the introductory phrase.
  static const Duration houseModelWithLead = Duration(milliseconds: 3936);
  static const Duration houseModelRetry = Duration(milliseconds: 1416);
  static const Duration syllableHighlightStep = Duration(milliseconds: 450);
}
