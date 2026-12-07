import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';

/// Per-visit UI state of the room screen that more than one part of it reads
/// and writes. A plain holder: whoever changes a field redraws the screen.
final class RoomSession {
  /// Noche mic state of the speaking turn.
  NocheMicState micState = NocheMicState.ready;

  /// Line shown after a speaking turn.
  String? speechFeedbackText;

  /// Whether Quiet mode is on.
  bool quietMode = false;

  /// Item put on the counter by a speaking wrong-valid-item turn.
  String? counterPlacedItemId;

  /// Quiet reply bubble armed by the first tap.
  String? previewedQuietOptionId;

  /// The recognizer turn that is listening now.
  SpeechTurn? activeSpeechTurn;

  /// Raised to drop the results of an older speaking turn.
  int speechGeneration = 0;

  /// Remaining ticks of the sparkle reaction.
  int sparkleTicks = 0;
}
