import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/play/family_house_beats.dart';
import 'package:feature_town/src/play/family_house_state.dart';
import 'package:feature_town/src/play/family_house_turns.dart';
import 'package:feature_town/src/play/room_views.dart';

/// Speech prompt builder and transcript matcher for [FamilyHouseScript].
///
/// Holds ZERO Spanish text and ZERO clip IDs (`coqui/AGENTS.md` rule 9).
abstract final class FamilyHouseSpeech {
  /// Returns the active [RoomSpeechPromptView] for [s] when standing in [roomId],
  /// or `null` when no live speaking turn is awaiting voice input.
  static RoomSpeechPromptView? promptFor(
    FamilyHouseState s,
    String roomId,
    TownPack pack,
  ) {
    if (!s.turnActive || s.turnModelPlaying) return null;

    if (s.step == FamilyHouseStep.q0SayMami) {
      if (roomId != FamilyHouseBeats.frontRoomId || !s.q00MicTutorialStarted) {
        return null;
      }
      return RoomSpeechPromptView(
        id: s.step.name,
        targetWordId: 'item_mom',
        isCheck: false,
        isMicRevealTutorial: true,
        highlightSyllables: true,
        pulseMicLarger: s.turnMissCount >= 1,
        showBubblesNow: false,
        bubbleChoices: const [],
      );
    }

    final slot = FamilyHouseTurns.slotForStep(pack, s.step);
    if (slot == null) return null;
    if (_owningRoomForStep(s.step) != roomId) return null;

    if (slot.shape == HouseTurnShape.elige) {
      return RoomSpeechPromptView(
        id: s.step.name,
        targetWordId: slot.options.first.coreItemId,
        isCheck: false,
        showBubblesNow: false,
        showEmptyKidMicBubble: false,
        bubbleChoices: const [],
      );
    }

    return RoomSpeechPromptView(
      id: s.step.name,
      targetWordId: slot.options.first.coreItemId,
      isCheck: false,
      showBubblesNow: false,
      showEmptyKidMicBubble: true,
      bubbleChoices: const [],
    );
  }

  static String? _owningRoomForStep(FamilyHouseStep step) => switch (step) {
    FamilyHouseStep.q1MeetAbuela ||
    FamilyHouseStep.q2HowAreYou ||
    FamilyHouseStep.q5WaterSmall ||
    FamilyHouseStep.q6AskWater ||
    FamilyHouseStep.q6JuiceOffer ||
    FamilyHouseStep.q7Goodbye ||
    FamilyHouseStep.q8GreetPapi ||
    FamilyHouseStep.q14HelloAbuela => FamilyHouseBeats.frontRoomId,
    FamilyHouseStep.q9HungryChoice => FamilyHouseBeats.kitchenRoomId,
    FamilyHouseStep.q10GivePapaGuineo => FamilyHouseBeats.livingRoomId,
    FamilyHouseStep.q12MeetSofia ||
    FamilyHouseStep.q12WantPlay ||
    FamilyHouseStep.q12Goodbye => FamilyHouseBeats.patioRoomId,
    FamilyHouseStep.q13TakeEat => FamilyHouseBeats.kitchenRoomId,
    _ => null,
  };

  /// Whether [transcript] matches [targetItemId] (or [npcId] name) in [pack].
  static bool matchesTranscript(
    TownPack pack,
    String transcript,
    String targetItemId, {
    String? npcId,
  }) {
    final norm = pack.language.normalize(transcript).trim();
    if (norm.isEmpty) return false;
    final candidates = <String>{};
    if (npcId != null) {
      final rawNpcName = pack.npcs[npcId]?.name ?? '';
      final shortName = rawNpcName.split(' (').first.trim();
      final normNpc = pack.language.normalize(shortName).trim();
      if (normNpc.isNotEmpty) candidates.add(normNpc);
    }
    final item = pack.items[targetItemId];
    if (item != null) {
      final normLemma = pack.language.normalize(item.lemma).trim();
      if (normLemma.isNotEmpty) candidates.add(normLemma);
      for (final e in item.forms.entries) {
        if (e.key == 'gender' || e.key == 'article' || e.key == 'clipId') {
          continue;
        }
        final nf = pack.language.normalize(e.value).trim();
        if (nf.isNotEmpty) candidates.add(nf);
      }
      for (final syn in item.synonyms) {
        final ns = pack.language.normalize(syn).trim();
        if (ns.isNotEmpty) candidates.add(ns);
      }
    }
    final padded = ' $norm ';
    for (final cand in candidates) {
      if (norm == cand || padded.contains(' $cand ')) return true;
    }
    return false;
  }
}
