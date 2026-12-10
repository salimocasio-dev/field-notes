import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/play/family_house_beats.dart';
import 'package:feature_town/src/play/family_house_state.dart';
import 'package:feature_town/src/play/room_script.dart';
import 'package:feature_town/src/play/room_views.dart';

/// Speech prompt builder and transcript matcher for [FamilyHouseScript].
abstract final class FamilyHouseSpeech {
  /// Returns the active [RoomSpeechPromptView] for [s] when standing in [roomId],
  /// or `null` when the current step does not await speech.
  static RoomSpeechPromptView? promptFor(
    FamilyHouseState s,
    String roomId,
    WordPhase Function(String itemId) phaseOf,
  ) {
    final showAfterHelp = s.helpShown || s.bubblesForced;
    switch (s.step) {
      case FamilyHouseStep.q0SayMami:
        if (roomId != FamilyHouseBeats.frontRoomId) return null;
        return RoomSpeechPromptView(
          id: s.step.name,
          targetWordId: 'item_mom',
          isCheck: false,
          isMicRevealTutorial: true,
          highlightSyllables: true,
          pulseMicLarger: s.silentCount >= 1,
          showBubblesNow: s.bubblesForced || s.silentCount >= 2,
          bubbleChoices: const [
            RoomSpeechBubbleOption(
              id: 'mama',
              itemId: 'item_mom',
              npcId: 'mama',
              isCorrect: true,
            ),
          ],
        );
      case FamilyHouseStep.q0SayHola:
        if (roomId != FamilyHouseBeats.frontRoomId) return null;
        return RoomSpeechPromptView(
          id: s.step.name,
          targetWordId: 'phrase_hello',
          isCheck: false,
          isMicRevealTutorial: true,
          highlightSyllables: true,
          pulseMicLarger: s.silentCount >= 1,
          showBubblesNow: s.bubblesForced || s.silentCount >= 2,
          bubbleChoices: const [
            RoomSpeechBubbleOption(
              id: 'phrase_hello',
              itemId: 'phrase_hello',
              isCorrect: true,
            ),
          ],
        );
      case FamilyHouseStep.q1SayHolaAbuela:
        if (roomId != FamilyHouseBeats.frontRoomId) return null;
        return _teachPrompt(
          s.step.name,
          'phrase_hello',
          showBubblesNow: s.bubblesForced,
        );
      case FamilyHouseStep.q2SayBien:
        if (roomId != FamilyHouseBeats.frontRoomId) return null;
        return _teachPrompt(
          s.step.name,
          'adv_well',
          highlightSyllables: true,
          showBubblesNow: s.bubblesForced,
        );
      case FamilyHouseStep.q3SayDeNada1:
      case FamilyHouseStep.q3SayDeNada2:
        if (roomId != FamilyHouseBeats.frontRoomId) return null;
        return _teachPrompt(
          s.step.name,
          'phrase_youre_welcome',
          highlightSyllables: true,
          showBubblesNow: s.bubblesForced,
        );
      case FamilyHouseStep.q4CheckBien:
        if (roomId != FamilyHouseBeats.frontRoomId) return null;
        return _checkPrompt(
          s.step.name,
          'adv_well',
          'phrase_goodbye',
          showBubblesNow: showAfterHelp,
        );
      case FamilyHouseStep.q4SayDeNada:
        if (roomId != FamilyHouseBeats.frontRoomId) return null;
        return _teachPrompt(
          s.step.name,
          'phrase_youre_welcome',
          showBubblesNow: s.bubblesForced,
        );
      case FamilyHouseStep.q6SayPorFavor1:
        if (roomId != FamilyHouseBeats.frontRoomId) return null;
        return _teachPrompt(
          s.step.name,
          'phrase_please',
          highlightSyllables: true,
          showBubblesNow: s.bubblesForced,
        );
      case FamilyHouseStep.q6SayGracias1:
        if (roomId != FamilyHouseBeats.frontRoomId) return null;
        return _teachPrompt(
          s.step.name,
          'phrase_thank_you',
          highlightSyllables: true,
          showBubblesNow: s.bubblesForced,
        );
      case FamilyHouseStep.q6SayPorFavor2:
        if (roomId != FamilyHouseBeats.frontRoomId) return null;
        return RoomSpeechPromptView(
          id: s.step.name,
          targetWordId: 'phrase_please',
          isCheck: false,
          showBubblesNow: s.bubblesForced,
          bubbleChoices: const [
            RoomSpeechBubbleOption(
              id: 'phrase_please',
              itemId: 'phrase_please',
              isCorrect: true,
            ),
            RoomSpeechBubbleOption(
              id: 'phrase_thank_you',
              itemId: 'phrase_thank_you',
              isCorrect: false,
            ),
          ],
        );
      case FamilyHouseStep.q6SayGracias2:
        if (roomId != FamilyHouseBeats.frontRoomId) return null;
        return RoomSpeechPromptView(
          id: s.step.name,
          targetWordId: 'phrase_thank_you',
          isCheck: false,
          showBubblesNow: s.bubblesForced,
          bubbleChoices: const [
            RoomSpeechBubbleOption(
              id: 'phrase_please',
              itemId: 'phrase_please',
              isCorrect: false,
            ),
            RoomSpeechBubbleOption(
              id: 'phrase_thank_you',
              itemId: 'phrase_thank_you',
              isCorrect: true,
            ),
          ],
        );
      case FamilyHouseStep.q7SayAdios:
        if (roomId != FamilyHouseBeats.frontRoomId) return null;
        return _teachPrompt(
          s.step.name,
          'phrase_goodbye',
          highlightSyllables: true,
          showBubblesNow: s.bubblesForced,
        );
      case FamilyHouseStep.q8CheckHolaPapi:
        if (roomId != FamilyHouseBeats.frontRoomId) return null;
        return _checkPrompt(
          s.step.name,
          'phrase_hello',
          'phrase_goodbye',
          showBubblesNow: showAfterHelp,
        );
      case FamilyHouseStep.q9SaySi:
        if (roomId != FamilyHouseBeats.kitchenRoomId) return null;
        return _teachPrompt(
          s.step.name,
          'adv_yes',
          highlightSyllables: true,
          showBubblesNow: s.bubblesForced,
        );
      case FamilyHouseStep.q9CheckPorFavor:
        if (roomId != FamilyHouseBeats.kitchenRoomId) return null;
        return _checkPrompt(
          s.step.name,
          'phrase_please',
          'phrase_youre_welcome',
          showBubblesNow: showAfterHelp,
        );
      case FamilyHouseStep.q9CheckGracias:
        if (roomId != FamilyHouseBeats.kitchenRoomId) return null;
        return _checkPrompt(
          s.step.name,
          'phrase_thank_you',
          'phrase_please',
          showBubblesNow: showAfterHelp,
        );
      case FamilyHouseStep.q9SayNo:
        if (roomId != FamilyHouseBeats.kitchenRoomId) return null;
        return _teachPrompt(
          s.step.name,
          'adv_no',
          highlightSyllables: true,
          showBubblesNow: s.bubblesForced,
        );
      case FamilyHouseStep.q10CheckDeNada:
        if (roomId != FamilyHouseBeats.livingRoomId) return null;
        return _checkPrompt(
          s.step.name,
          'phrase_youre_welcome',
          'phrase_please',
          showBubblesNow: showAfterHelp,
        );
      case FamilyHouseStep.q10SayDeNadaFinal:
        if (roomId != FamilyHouseBeats.livingRoomId) return null;
        final isCheck = phaseOf('phrase_youre_welcome') == WordPhase.check;
        return isCheck
            ? _checkPrompt(
                s.step.name,
                'phrase_youre_welcome',
                'phrase_please',
                showBubblesNow: showAfterHelp,
              )
            : _teachPrompt(
                s.step.name,
                'phrase_youre_welcome',
                showBubblesNow: showAfterHelp,
              );
      case FamilyHouseStep.q12SayHolaSofia:
        if (roomId != FamilyHouseBeats.patioRoomId) return null;
        final isCheck = phaseOf('phrase_hello') == WordPhase.check;
        return isCheck
            ? _checkPrompt(
                s.step.name,
                'phrase_hello',
                'phrase_goodbye',
                showBubblesNow: showAfterHelp,
              )
            : _teachPrompt(
                s.step.name,
                'phrase_hello',
                showBubblesNow: showAfterHelp,
              );
      case FamilyHouseStep.q12CheckSi:
        if (roomId != FamilyHouseBeats.patioRoomId) return null;
        return _checkPrompt(
          s.step.name,
          'adv_yes',
          'adv_no',
          showBubblesNow: showAfterHelp,
        );
      case FamilyHouseStep.q12CheckNo:
        if (roomId != FamilyHouseBeats.patioRoomId) return null;
        return RoomSpeechPromptView(
          id: s.step.name,
          targetWordId: 'adv_no',
          isCheck: true,
          showBubblesNow: showAfterHelp,
          bubbleChoices: const [
            RoomSpeechBubbleOption(
              id: 'adv_yes',
              itemId: 'adv_yes',
              isCorrect: false,
            ),
            RoomSpeechBubbleOption(
              id: 'adv_no',
              itemId: 'adv_no',
              isCorrect: true,
            ),
          ],
        );
      case FamilyHouseStep.q12CheckAdios:
        if (roomId != FamilyHouseBeats.patioRoomId) return null;
        return _checkPrompt(
          s.step.name,
          'phrase_goodbye',
          'phrase_hello',
          showBubblesNow: showAfterHelp,
        );
      default:
        return null;
    }
  }

  static RoomSpeechPromptView _teachPrompt(
    String id,
    String itemId, {
    bool highlightSyllables = false,
    bool showBubblesNow = false,
  }) => RoomSpeechPromptView(
    id: id,
    targetWordId: itemId,
    isCheck: false,
    highlightSyllables: highlightSyllables,
    showBubblesNow: showBubblesNow,
    bubbleChoices: [
      RoomSpeechBubbleOption(id: itemId, itemId: itemId, isCorrect: true),
    ],
  );

  static RoomSpeechPromptView _checkPrompt(
    String id,
    String correctId,
    String distractorId, {
    bool showBubblesNow = false,
  }) => RoomSpeechPromptView(
    id: id,
    targetWordId: correctId,
    isCheck: true,
    showBubblesNow: showBubblesNow,
    bubbleChoices: [
      RoomSpeechBubbleOption(id: correctId, itemId: correctId, isCorrect: true),
      RoomSpeechBubbleOption(
        id: distractorId,
        itemId: distractorId,
        isCorrect: false,
      ),
    ],
  );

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
