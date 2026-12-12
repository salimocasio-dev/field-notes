import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/room/room_screen_host.dart';
import 'package:feature_town/src/room/room_session.dart';

/// Device-side deadlines and permissions, separate from lesson grading.
abstract final class RoomCapture {
  static const permanent = {
    'not-allowed',
    'service-not-allowed',
    'permission-denied',
    'no-microphone',
    'language-not-supported',
  };

  static Future<bool?> probe(SpeechListener listener) async {
    try {
      const limit = Duration(seconds: 3); // non-motion
      return await listener.available().timeout(limit);
    } on Object {
      return null;
    }
  }

  static Future<SpeechResult> listen(
    RoomScreenHost host,
    RoomSession session,
    TownPack pack,
    int gen,
  ) async {
    host.update(() {
      session.micState = NocheMicState.listening;
      session.speechFeedbackText = null;
    });
    final turn = host.services.speech.listen(
      locale: pack.language.recognitionLocale,
      limit: host.speechTimeout,
      maxAlternatives: 1,
    );
    session.activeSpeechTurn = turn;
    unawaited(
      turn.speechEnd.then((_) {
        if (host.mounted &&
            gen == session.speechGeneration &&
            session.micState == NocheMicState.listening) {
          host.update(() => session.micState = NocheMicState.thinking);
        }
      }, onError: (Object _) {}),
    );
    // RecognizerSpeechListener starts the limit at audio start. The phone
    // can restart once without on-device recognition, resetting both timers.
    // Leave its 2.5s final-result watchdog time to return a saved transcript.
    const startup = Duration(seconds: 12); // non-motion
    const completion = Duration(seconds: 3); // non-motion
    final attempt = startup + host.speechTimeout;
    return turn.result.timeout(attempt * 2 + completion);
  }
}
