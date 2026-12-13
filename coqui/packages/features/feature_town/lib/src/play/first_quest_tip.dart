import 'package:feature_town/src/play/family_house_beats.dart';
import 'package:feature_town/src/play/family_house_state.dart';

/// These are opportunities, not a sequence. A line must also finish and its
/// target must actually be drawn before the room can show the corresponding tip.
enum FirstQuestTip {
  greeting(FamilyHouseStep.q0SayMami),
  microphone(FamilyHouseStep.q0SayMami, 'q00_1_u2'),
  word(FamilyHouseStep.q1TapWindow, 'q01_2_u1'),
  wordRetry(FamilyHouseStep.q1TapWindowAgain, 'q01_4_u3'),
  need(FamilyHouseStep.q3PickWater1, 'q03_1_u2'),
  ring(FamilyHouseStep.q4PickJuice, 'q04_1_u2'),
  ownNeed(FamilyHouseStep.q6NeedThirst),
  useHeld(FamilyHouseStep.q6DrinkWater),
  cleanup(FamilyHouseStep.q7PickGlass, 'q07_1_u1'),
  bed(FamilyHouseStep.q15SleepBed, 'q15_5_u1');

  const FirstQuestTip(this.step, [this.line]);
  final FamilyHouseStep step;
  final String? line;
  bool get isWord => this == word || this == wordRetry;

  static FirstQuestTip? at(FamilyHouseState s, String room) {
    if (room == FamilyHouseBeats.bedroomRoomId) {
      return s.step == bed.step && s.bedroomBed != 'tucked_in' ? bed : null;
    }
    if (room != FamilyHouseBeats.frontRoomId) return null;
    return switch (s.step) {
      FamilyHouseStep.q0SayMami => s.introSpokenForStep ? microphone : greeting,
      FamilyHouseStep.q1TapWindow => word,
      FamilyHouseStep.q1TapWindowAgain when s.porchShutters != 'open' =>
        wordRetry,
      FamilyHouseStep.q3PickWater1 => need,
      FamilyHouseStep.q4PickJuice => ring,
      // This step is entered by completion of q05_5_u3, including on resume.
      FamilyHouseStep.q6NeedThirst when !s.helpShown => ownNeed,
      FamilyHouseStep.q6DrinkWater
          when s.heldItemId == 'item_water' && s.heldCanDrink =>
        useHeld,
      FamilyHouseStep.q7PickGlass when s.porchChairEmptyGlass == 'on_chair' =>
        cleanup,
      _ => null,
    };
  }
}
