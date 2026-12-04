// The dev entry: feature_town alone, on the fakes.
//   flutter run -d chrome -t tool/dev_main.dart        (in this package)
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_town/feature_town.dart';
import 'package:material_ui/material_ui.dart';

CefrLevel _parseDevLevel(String? raw) => switch (raw?.toLowerCase()) {
  'a2' => CefrLevel.a2,
  'b1' => CefrLevel.b1,
  'b2' => CefrLevel.b2,
  _ => CefrLevel.a1,
};

void main() {
  final basePack = FakeTownPack();
  final devItems = Map<String, TownItem>.of(basePack.items)
    ..['radio'] = TownItem(
      id: 'radio',
      lemma: 'radio',
      kind: ItemKind.word,
      level: CefrLevel.a2,
      area: NeedArea.lonely,
      tags: const {'furniture', 'home', 'radio', 'music'},
      isCore: true,
    )
    ..['ventilador'] = TownItem(
      id: 'ventilador',
      lemma: 'ventilador',
      kind: ItemKind.word,
      level: CefrLevel.a2,
      tags: const {'furniture', 'home', 'fan', 'cooling'},
      isCore: true,
    );
  final pack = FakeTownPack(items: devItems);

  var talkCycle = 0;

  TownSnapshot copyWithState(
    TownSnapshot s, {
    String? currentBuildingId,
    String? currentRoomId,
    CefrLevel? learnerLevel,
    Map<NeedArea, NeedSeverity>? areaNeeds,
    SlumpTier? slumpTier,
    TownActivePrompt? activePrompt,
    bool clearPrompt = false,
    Map<String, bool>? homeItemStates,
    List<String>? ownedHomeItems,
    int? money,
    CharacterAppearance? appearance,
    bool? quietMode,
  }) => TownSnapshot(
    currentBuildingId: currentBuildingId ?? s.currentBuildingId,
    currentRoomId: currentRoomId ?? s.currentRoomId,
    timeBlock: s.timeBlock,
    townDay: s.townDay,
    learnerLevel: learnerLevel ?? s.learnerLevel,
    areaNeeds: areaNeeds ?? s.areaNeeds,
    buildingNeeds: s.buildingNeeds,
    slumpTier: slumpTier ?? s.slumpTier,
    activePrompt: clearPrompt ? null : (activePrompt ?? s.activePrompt),
    homeItemStates: homeItemStates ?? s.homeItemStates,
    ownedHomeItems: ownedHomeItems ?? s.ownedHomeItems,
    activePlans: s.activePlans,
    money: money ?? s.money,
    appearance: appearance ?? s.appearance,
    unlockedBuildingIds: s.unlockedBuildingIds,
    quietMode: quietMode ?? s.quietMode,
  );

  final initial = TownSnapshot(
    currentBuildingId: 'home',
    currentRoomId: 'home_room',
    timeBlock: TownTimeBlock.morning,
    townDay: 1,
    learnerLevel: _parseDevLevel(Uri.base.queryParameters['level']),
    areaNeeds: const {
      NeedArea.hungry: NeedSeverity.high,
      NeedArea.tired: NeedSeverity.medium,
      NeedArea.messyHome: NeedSeverity.low,
      NeedArea.bills: NeedSeverity.low,
      NeedArea.lonely: NeedSeverity.low,
    },
    slumpTier: SlumpTier.mild,
    money: 40,
    appearance: FakeTownPack.defaultPlayerAppearance,
    unlockedBuildingIds: const {'home', 'colmado'},
  );

  final townEngine = FakeTownEngine(
    initialState: initial,
    onDispatch: (cmd, engine) {
      final s = engine.state;
      switch (cmd) {
        case UpdateAppearance(:final appearance):
          engine.emitSnapshot(copyWithState(s, appearance: appearance));
          return TownAppearanceUpdatedEvent(appearance: appearance);

        case TravelTo(:final buildingId, :final roomId):
          final building = pack.layout.buildingById(buildingId);
          final nextRoom = roomId ?? building?.entryRoomId ?? s.currentRoomId;
          engine.emitSnapshot(
            copyWithState(
              s,
              currentBuildingId: buildingId,
              currentRoomId: nextRoom,
              clearPrompt: true,
            ),
          );
          return TownTravelledEvent(
            fromBuildingId: s.currentBuildingId,
            toBuildingId: buildingId,
            roomId: nextRoom ?? '',
          );

        case TapObject(:final touchAreaId, :final itemId):
          final item = itemId != null ? pack.items[itemId] : null;
          if (item?.area != null && s.currentBuildingId == 'home') {
            final nextNeeds = Map<NeedArea, NeedSeverity>.of(s.areaNeeds)
              ..[item!.area!] = NeedSeverity.none;
            engine.emitSnapshot(
              copyWithState(s, areaNeeds: nextNeeds, slumpTier: SlumpTier.none),
            );
          }
          return TownObjectReactedEvent(
            touchAreaId: touchAreaId,
            itemId: itemId,
            label: item?.lemma,
            clipId: itemId != null ? 'fake_word_$itemId' : null,
          );

        case TapPerson(:final npcId):
          final step = talkCycle % 3;
          talkCycle++;
          if (step == 0) {
            final prompt = TownActivePrompt(
              kind: TownPromptKind.listening,
              speakerId: npcId,
              text: '¿Me pasas el pan?',
              clipId: 'fake_colmado_ask_pan',
              dueWordId: 'pan',
              options: const [
                TownPromptOption(id: 'pan', label: 'pan', itemId: 'pan'),
                TownPromptOption(id: 'agua', label: 'agua', itemId: 'agua'),
                TownPromptOption(id: 'pollo', label: 'pollo', itemId: 'pollo'),
              ],
            );
            engine.emitSnapshot(copyWithState(s, activePrompt: prompt));
            return TownDialogueEvent(
              speakerId: npcId,
              text: prompt.text,
              clipId: prompt.clipId,
              dueWordId: 'pan',
            );
          }
          if (step == 1) {
            final prompt = TownActivePrompt(
              kind: TownPromptKind.speaking,
              speakerId: npcId,
              text: '¡Buenos días! ¿Qué te pongo hoy?',
              clipId: 'fake_colmado_greet',
              dueWordId: 'pan',
              allowQuietBubbles: true,
              options: const [
                TownPromptOption(
                  id: 'q1',
                  label: 'Un pan, por favor.',
                  clipId: 'fake_quiet_1',
                ),
                TownPromptOption(
                  id: 'q2',
                  label: 'Sólo miro, gracias.',
                  clipId: 'fake_quiet_2',
                ),
              ],
            );
            engine.emitSnapshot(copyWithState(s, activePrompt: prompt));
            return TownDialogueEvent(
              speakerId: npcId,
              text: prompt.text,
              clipId: prompt.clipId,
              dueWordId: 'pan',
            );
          }
          final prompt = TownActivePrompt(
            kind: TownPromptKind.speaking,
            speakerId: npcId,
            text: '¿Qué necesitas para la casa?',
            clipId: 'fake_colmado_ask',
            allowQuietBubbles: true,
            options: const [
              TownPromptOption(
                id: 'q3',
                label: 'Gracias, Don Rafa.',
                clipId: 'fake_quiet_3',
              ),
              TownPromptOption(
                id: 'q4',
                label: 'Hasta luego.',
                clipId: 'fake_quiet_4',
              ),
            ],
          );
          engine.emitSnapshot(copyWithState(s, activePrompt: prompt));
          return TownDialogueEvent(
            speakerId: npcId,
            text: prompt.text,
            clipId: prompt.clipId,
          );

        case SubmitListeningPick(:final itemId):
          if (s.activePrompt?.kind == TownPromptKind.wrongItemConfirm) {
            if (itemId == 'retry') {
              final prompt = TownActivePrompt(
                kind: TownPromptKind.speaking,
                speakerId: s.activePrompt?.speakerId,
                text: 'Dime otra vez.',
                dueWordId: s.activePrompt?.dueWordId,
              );
              engine.emitSnapshot(copyWithState(s, activePrompt: prompt));
            } else {
              engine.emitSnapshot(copyWithState(s, clearPrompt: true));
            }
            return TownListeningOutcomeEvent(
              targetWordId: s.activePrompt?.dueWordId ?? itemId,
              pickedItemId: itemId,
              correct: true,
            );
          }
          final target = s.activePrompt?.dueWordId ?? 'pan';
          final correct = itemId == target;
          if (correct) {
            final nextNeeds = Map<NeedArea, NeedSeverity>.of(s.areaNeeds)
              ..[NeedArea.hungry] = NeedSeverity.none;
            engine.emitSnapshot(
              copyWithState(s, areaNeeds: nextNeeds, clearPrompt: true),
            );
          }
          return TownListeningOutcomeEvent(
            targetWordId: target,
            pickedItemId: itemId,
            correct: correct,
            correctionClipId: 'fake_correction_$target',
          );

        case SubmitSpeech(:final result):
          final guess = (result.topGuess ?? '').trim().toLowerCase();
          if (result.error != null || guess.isEmpty) {
            return const TownSpeechOutcomeEvent(
              targetWordId: 'pan',
              kind: TownSpeechOutcomeKind.unrecognized,
              responseText: '¿Perdón? ¿Me lo repites?',
              clipId: 'fake_colmado_pardon',
            );
          }
          if (guess == 'bollo') {
            final confirm = TownActivePrompt(
              kind: TownPromptKind.wrongItemConfirm,
              speakerId: 'don_rafa',
              text: '¿Un bollo?',
              dueWordId: 'pan',
              options: const [
                TownPromptOption(id: 'retry', label: 'No, pan'),
                TownPromptOption(id: 'keep', label: 'Sí, bollo'),
              ],
            );
            engine.emitSnapshot(copyWithState(s, activePrompt: confirm));
            return const TownSpeechOutcomeEvent(
              targetWordId: 'pan',
              kind: TownSpeechOutcomeKind.wrongValidItem,
              matchedItemId: 'bollo',
              spokenText: 'bollo',
              responseText: '¿Un bollo?',
              clipId: 'fake_confirm_bollo',
            );
          }
          engine.emitSnapshot(copyWithState(s, clearPrompt: true));
          return TownSpeechOutcomeEvent(
            targetWordId: 'pan',
            kind: TownSpeechOutcomeKind.accepted,
            matchedItemId: 'pan',
            spokenText: guess,
            responseText: '¡Aquí tienes!',
            clipId: 'fake_accepted_pan',
          );

        case SubmitQuietBubble(:final optionId):
          engine.emitSnapshot(copyWithState(s, clearPrompt: true));
          return TownQuietReplyEvent(optionId: optionId, text: optionId);

        case RepeatPrompt():
          return TownDialogueEvent(
            speakerId: s.activePrompt?.speakerId ?? 'don_rafa',
            text: s.activePrompt?.text ?? '',
            clipId: s.activePrompt?.clipId,
          );

        case WalkAway():
          engine.emitSnapshot(copyWithState(s, clearPrompt: true));
          return const TownNoOpEvent(reason: 'walked_away');

        case CompleteStop() || PayExpense() || SchedulePlan():
          return const TownNoOpEvent(reason: 'town_command_not_wired');

        case BuyItem(:final itemId):
          final nextOwned = [...s.ownedHomeItems];
          if (!nextOwned.contains(itemId)) nextOwned.add(itemId);
          final nextMoney = s.money > 0 ? s.money - 5 : 0;
          engine.emitSnapshot(
            copyWithState(s, ownedHomeItems: nextOwned, money: nextMoney),
          );
          return TownInventoryChangedEvent(
            itemId: itemId,
            money: nextMoney,
            placed: false,
          );

        case PlaceHomeItem(:final itemId, :final spotId):
          final nextStates = Map<String, bool>.of(s.homeItemStates)
            ..[itemId] = true;
          engine.emitSnapshot(copyWithState(s, homeItemStates: nextStates));
          return TownInventoryChangedEvent(
            itemId: itemId,
            money: s.money,
            placed: true,
            spotId: spotId,
          );

        case SleepAtHome():
          engine.emitSnapshot(
            copyWithState(s, areaNeeds: const {}, slumpTier: SlumpTier.none),
          );
          return TownDayAdvancedEvent(
            townDay: s.townDay + 1,
            timeBlock: TownTimeBlock.morning,
          );
        case SetQuietMode(:final enabled):
          engine.emitSnapshot(copyWithState(s, quietMode: enabled));
          return TownNoOpEvent(
            reason: enabled ? 'quiet_mode_on' : 'quiet_mode_off',
          );
      }
    },
  );

  final services = fakeServices(
    speech: FakeSpeechListener(
      results: const ['pan', 'bollo', 'none', 'pan'],
      instant: true,
    ),
    townEngine: townEngine,
    townPack: pack,
  );

  runApp(FeatureDevApp(module: const TownModule(), services: services));
}
