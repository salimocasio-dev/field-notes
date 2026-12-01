/// Why `CallSession.start` threw, and the line each reason shows (llamada.js: inicia, desconecta).
library;

import 'package:coqui_contracts/coqui_contracts.dart'
    show CallStartError, CallStartFailure;
import 'package:feature_speaking/src/call_text.dart';
import 'package:feature_speaking/src/wording.dart';

/// The ways a call can fail to start: the contract's `CallStartFailure`, the `kind` of the `CallStartError` that
/// `CallSession.start` throws.
enum CallStartReason {
  microphone,
  library,
  failed,
  unavailable,
  dailyLimit,
  authRequired,
  serviceBusy;

  /// A call-token server refusal: the error state shows the calm back button.
  bool get isServerRefusal =>
      this == dailyLimit || this == authRequired || this == serviceBusy;
}

// llamada.js, inicia: /NotAllowed|PermissionDenied|NotFound|Permission|microphone|denied/i on the error's name and message.
final RegExp _micError = RegExp(
  'NotAllowed|PermissionDenied|NotFound|Permission|microphone|denied',
  caseSensitive: false,
);

// llamada.js, desconecta: a narrower test on the text of an error that came through onError.
final RegExp _micErrorLate = RegExp(
  'microphone|permission',
  caseSensitive: false,
);

/// The one place that turns what `start` threw into a reason.
///
/// `CallSession.start` throws a `CallStartError`, and its `kind` is the reason. Anything else that comes out of a
/// start (an exception from a plugin that is not wrapped, a string) is read as llamada.js reads it: by the text,
/// whose `toString()` is `<Name>: <message>` (a refused microphone is `NotAllowedError: ...`, a library that did
/// not load `LibraryError: ...`, a build with calls off `NotAvailable: ...`).
CallStartReason callStartReason(Object error) {
  if (error is CallStartError) {
    return switch (error.kind) {
      CallStartFailure.microphone => CallStartReason.microphone,
      CallStartFailure.library => CallStartReason.library,
      CallStartFailure.failed => CallStartReason.failed,
      CallStartFailure.unavailable => CallStartReason.unavailable,
      CallStartFailure.dailyLimit => CallStartReason.dailyLimit,
      CallStartFailure.authRequired => CallStartReason.authRequired,
      CallStartFailure.serviceBusy => CallStartReason.serviceBusy,
    };
  }
  final text = '$error';
  if (_micError.hasMatch(text)) return CallStartReason.microphone;
  if (text.contains('LibraryError')) return CallStartReason.library;
  if (text.contains('NotAvailable')) return CallStartReason.unavailable;
  return CallStartReason.failed;
}

/// The one plain line a reason shows. `unavailable` has no line of its own in llamada.js (a build with no
/// voice library did not load it): it shows the generic one, like `failed`. The three call-token server refusals
/// each have a calm line that names the partner.
String callStartLine(
  CallStartReason reason, {
  required String partnerName,
}) => switch (reason) {
  CallStartReason.microphone => CallTexts.micOff,
  CallStartReason.library => CallTexts.libraryFailed,
  CallStartReason.failed || CallStartReason.unavailable => CallTexts.notStarted,
  CallStartReason.dailyLimit => SpeakWording.callsDoneToday(partnerName),
  CallStartReason.authRequired => SpeakWording.callsNotOpenForYou(partnerName),
  CallStartReason.serviceBusy => SpeakWording.partnerBusy(partnerName),
};

/// llamada.js, desconecta: the call dropped before it connected; was the microphone the cause?
String callDroppedLine(String lastError) =>
    _micErrorLate.hasMatch(lastError) ? CallTexts.micOff : CallTexts.notStarted;
