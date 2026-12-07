import 'package:coqui_ui/coqui_ui.dart';

/// Feature-local motion durations for Town street travel and sleep transitions.
abstract final class TownMotion {
  static final Duration streetTravel = NocheMotion.ms(640);
  static const Duration streetTravelReduced = NocheMotion.quick;
  static final Duration sleepTransition = NocheMotion.ms(520);
  static const Duration sleepTransitionReduced = NocheMotion.quick;
  static final Duration roomTitleDisplay = NocheMotion.ms(2000);
  static const Duration roomTitleFade = NocheMotion.quick;
  static final Duration captionAutoFadeDelay = NocheMotion.ms(2500);
  static const Duration captionFade = NocheMotion.quick;
  static const Duration cornerSwitchFade = NocheMotion.quick;
  static final Duration questToastDisplay = NocheMotion.ms(2500);
  static const Duration questToastFade = NocheMotion.quick;
  static const Duration idleNudgeDelay = Duration(seconds: 10);
}
