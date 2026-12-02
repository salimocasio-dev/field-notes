import 'package:coqui_ui/coqui_ui.dart';

/// Feature-local motion durations for Town street travel and sleep transitions.
abstract final class TownMotion {
  static final Duration streetTravel = NocheMotion.ms(640);
  static const Duration streetTravelReduced = NocheMotion.quick;
  static final Duration sleepTransition = NocheMotion.ms(520);
  static const Duration sleepTransitionReduced = NocheMotion.quick;
}
