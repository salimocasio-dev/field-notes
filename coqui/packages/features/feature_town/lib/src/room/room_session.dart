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

  /// Whether the companion is showing a warm reaction.
  bool companionWarmActive = false;

  /// Remaining ticks of the companion's warm reaction.
  int companionWarmTicks = 0;

  /// The companion's warm line.
  String? companionPokeText;

  /// Who spoke the last line.
  String? lastDialogueSpeakerId;

  /// Item the NPC holds up after a wrong listening tap.
  String? heldCorrectionItemId;

  /// Hint shown after a tap on something locked.
  String? lockedInteractionHint;

  /// Line of the NPC being talked to.
  String? dialogueText;

  /// Word echoed by a free tap.
  String? freeTapLabel;

  /// Touch area or item last reacted to.
  String? lastReactedTouchAreaId;
}
