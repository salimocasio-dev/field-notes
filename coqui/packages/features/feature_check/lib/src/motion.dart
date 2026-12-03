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
  static final Duration defaultPrepWait = NocheMotion.ms(15000);
  static final Duration defaultSpeakingResponse = NocheMotion.ms(30000);
  static final Duration micTestLimit = NocheMotion.ms(10000);
  static final Duration recordingProgressTick = NocheMotion.ms(250);
  static final Duration speechFinishGrace = NocheMotion.ms(350);

  static Duration seconds(int s) => NocheMotion.ms(s * 1000);
}
