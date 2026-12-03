import 'package:coqui_ui/coqui_ui.dart';

/// Named waits and timers for `feature_check`.
///
/// This is the only file under `lib/` allowed to call [NocheMotion.ms].
abstract final class CheckMotion {
  static final Duration timerTick = NocheMotion.ms(1000);
  static final Duration defaultPreRead = NocheMotion.ms(2000);
  static final Duration betweenPlays = NocheMotion.ms(3000);
  static final Duration soundTestGap = NocheMotion.ms(1500);
  static final Duration audioBarsCycle = NocheMotion.ms(1200);

  static Duration seconds(int s) => NocheMotion.ms(s * 1000);
}
