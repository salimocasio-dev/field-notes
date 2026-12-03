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

  /// The stage exam examiner moves on after this much quiet, once an answer
  /// has been heard.
  static final Duration examQuiet = NocheMotion.ms(8000);

  /// The pause between two listening turns of one spoken answer.
  static final Duration examTurnPause = NocheMotion.ms(200);

  /// How long the end of an answer or of the paper waits for the words of the
  /// turn in flight (the recogniser gives its result within 2.5 s of its limit).
  static final Duration examLastWords = NocheMotion.ms(3000);

  /// A turn limit of [ms] milliseconds.
  static Duration millis(int ms) => NocheMotion.ms(ms);

  /// The longest one listening turn of a spoken answer may last.
  static final Duration examTurnLimit = NocheMotion.ms(10000);

  static Duration seconds(int s) => NocheMotion.ms(s * 1000);
}
