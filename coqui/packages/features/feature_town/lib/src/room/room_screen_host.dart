import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_town/src/room/room_audio_channel.dart';
import 'package:feature_town/src/room/room_prompt_controller.dart';

/// How a spoken reply to a local A1 prompt was heard.
typedef RoomSpeechOutcome = ({
  TownSpeechOutcomeKind kind,
  String? matchedItemId,
});

/// What a room controller needs from the screen that holds it.
abstract interface class RoomScreenHost {
  Services get services;

  /// Whether the screen is still in the tree.
  bool get mounted;

  /// How long one speaking turn may listen.
  Duration get speechTimeout;

  /// The engine's state, if there is an engine.
  TownSnapshot? get snapshot;

  RoomPromptController get prompts;

  RoomAudioChannel get audio;

  /// Touch areas of the room on screen.
  List<TownTouchArea> get roomTouchAreas;

  /// Touch areas the learner may not use yet.
  Set<String> get lockedTouchAreaIds;

  /// Changes state and rebuilds the screen.
  void update(void Function() change);

  /// Draws the room picture again.
  void render();

  void showCaption({bool scheduleFadeNow});

  void sayClip(String? clipId);

  /// The teacher's answer to a spoken reply to a local A1 prompt.
  void applyLocalA1SpeechOutcome({
    required TownPack pack,
    required String targetId,
    required RoomSpeechOutcome outcome,
  });
}
