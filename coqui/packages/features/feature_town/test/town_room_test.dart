import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/character_creator_screen.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/motion.dart';
import 'package:feature_town/src/rooms/town_3d_canvas_painter.dart';
import 'package:feature_town/src/town_room_chrome.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';

import 'package:feature_town/src/town_entry_screen.dart';
import 'package:feature_town/src/town_room_art.dart';
import 'package:feature_town/src/town_room_screen.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/wording.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'town_room_test_helpers.dart';
import 'town_shots_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late CreatorSpritePack spritePack;

  setUpAll(() async {
    CreatorSpritePack.resetCacheForTest();
    spritePack = await CreatorSpritePack.load();
    TownWorldSpritePack.resetCacheForTest();
    await TownWorldSpritePack.load();
  });

  group('TownRoomScreen — Free tapping & Tap-to-talk', () {
    testWidgets(
      'free tapping object dispatches TapObject, plays soft prop tone, bounces & rings, zero bare-noun voice or progress tracking',
      (tester) async {
        setPhoneViewport(tester);
        final pack = FakeTownPack();
        final clips = FakeClipPlayer();
        final progress = FakeProgressStore();
        final engine = FakeTownEngine(
          initialState: copyTownSnapshot(
            FakeTownEngine.defaultSnapshot(),
            currentBuildingId: 'colmado',
            currentRoomId: 'colmado_interior',
          ),
          onDispatch: (cmd, eng) {
            if (cmd case TapObject(:final touchAreaId, :final itemId)) {
              return TownObjectReactedEvent(
                touchAreaId: touchAreaId,
                itemId: itemId,
                clipId: 'clip_${itemId ?? touchAreaId}',
                label: itemId != null ? pack.items[itemId]?.lemma : null,
              );
            }
            return const TownNoOpEvent();
          },
        );
        final services = makeRoomServices(
          engine: engine,
          pack: pack,
          clips: clips,
          progress: progress,
        );

        await tester.pumpWidget(
          wrapRoom(TownRoomScreen(services: services, spritePack: spritePack)),
        );
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        if (state.currentVisualBundle!.is3dRoom) {
          state.setCameraZoom(1);
          await tester.pump();
        }
        final beforeTapPixels = state.currentFrame3d != null
            ? (await tester.runAsync(
                () => rasterize3dFrameForTest(
                  state.currentFrame3d!,
                  width: state.currentFrame.w,
                  height: state.currentFrame.h,
                  cam: state.currentCamera,
                ),
              ))!
            : Uint32List.fromList(state.currentPixels);

        // Tap 'pan' touch area.
        await tapScenePixel(tester, 52, 192, area: 'colmado_pan');

        expect(
          engine.commands,
          contains(const TapObject('colmado_pan', itemId: 'pan')),
        );
        expect(state.lastReactedTouchAreaId, 'colmado_pan');
        final afterTapPixels = state.currentFrame3d != null
            ? (await tester.runAsync(
                () => rasterize3dFrameForTest(
                  state.currentFrame3d!,
                  width: state.currentFrame.w,
                  height: state.currentFrame.h,
                  cam: state.currentCamera,
                ),
              ))!
            : Uint32List.fromList(state.currentPixels);
        expect(buffersEqual(beforeTapPixels, afterTapPixels), isFalse);
        expect(clips.tones, isNotEmpty);
        expect(clips.played, isEmpty);
        expect(clips.noises, isEmpty);
        expect(progress.saves, 0);
        expect(find.byKey(TownRoomKeys.freeTapEchoKey), findsNothing);
      },
    );

    testWidgets(
      'tapping Don Rafa via pixel coordinates or NPC pill dispatches TapPerson and shows dialogue',
      (tester) async {
        setPhoneViewport(tester);
        final clips = FakeClipPlayer();
        final engine = FakeTownEngine(
          initialState: copyTownSnapshot(
            FakeTownEngine.defaultSnapshot(),
            currentBuildingId: 'colmado',
            currentRoomId: 'colmado_interior',
          ),
          onDispatch: (cmd, eng) {
            if (cmd case TapPerson(:final npcId)) {
              return TownDialogueEvent(
                speakerId: npcId,
                text: '¡Buenos días! ¿Qué te pongo hoy?',
                clipId: 'fake_colmado_greet',
              );
            }
            return const TownNoOpEvent();
          },
        );
        final services = makeRoomServices(engine: engine, clips: clips);

        await tester.pumpWidget(
          wrapRoom(TownRoomScreen(services: services, spritePack: spritePack)),
        );
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        if (state.currentVisualBundle!.is3dRoom) {
          state.setCameraZoom(1);
          await tester.pump();
        }

        // Pixel tap on Don Rafa's clerk spot.
        await tapScenePixel(tester, 108, 140, npc: 'don_rafa');
        expect(engine.commands.last, const TapPerson('don_rafa'));
        expect(find.byKey(TownRoomKeys.dialogueBubbleKey), findsOneWidget);
        for (final w in const [
          '¡Buenos',
          'días!',
          '¿Qué',
          'te',
          'pongo',
          'hoy?',
        ]) {
          expect(find.text(w), findsOneWidget);
        }
        expect(clips.played, contains('fake_colmado_greet'));

        // Accessible NPC pill tap also dispatches TapPerson.
        await tester.tap(find.byKey(TownRoomKeys.npcKey('don_rafa')));
        await tester.pump();
        expect(engine.commands.whereType<TapPerson>().length, 2);
      },
    );
  });

  group('TownRoomScreen — Listening flow', () {
    testWidgets(
      'wrong tap shows NPC holding right item + clip with zero buzzer; repeat, correct tap, and walk away work',
      (tester) async {
        setPhoneViewport(tester);
        final clips = FakeClipPlayer();
        final listeningPrompt = TownActivePrompt(
          kind: TownPromptKind.listening,
          speakerId: 'don_rafa',
          text: '¿Me pasas el pan?',
          clipId: 'ask_pan',
          dueWordId: 'pan',
          options: const [
            TownPromptOption(id: 'pan', label: 'pan', itemId: 'pan'),
            TownPromptOption(id: 'agua', label: 'agua', itemId: 'agua'),
            TownPromptOption(id: 'pollo', label: 'pollo', itemId: 'pollo'),
          ],
        );
        final engine = FakeTownEngine(
          initialState: copyTownSnapshot(
            FakeTownEngine.defaultSnapshot(),
            currentBuildingId: 'colmado',
            currentRoomId: 'colmado_interior',
            activePrompt: listeningPrompt,
          ),
          onDispatch: (cmd, eng) {
            switch (cmd) {
              case SubmitListeningPick(:final itemId):
                if (itemId == 'pan') {
                  eng.emitSnapshot(
                    copyTownSnapshot(eng.state, clearPrompt: true),
                  );
                  return const TownListeningOutcomeEvent(
                    targetWordId: 'pan',
                    pickedItemId: 'pan',
                    correct: true,
                    correctionClipId: 'good_pan',
                  );
                }
                return TownListeningOutcomeEvent(
                  targetWordId: 'pan',
                  pickedItemId: itemId,
                  correct: false,
                  correctionClipId: 'correct_pan',
                );
              case RepeatPrompt():
                return const TownDialogueEvent(
                  speakerId: 'don_rafa',
                  text: '¿Me pasas el pan?',
                  clipId: 'ask_pan',
                );
              case WalkAway():
                eng.emitSnapshot(
                  copyTownSnapshot(eng.state, clearPrompt: true),
                );
                return const TownNoOpEvent(reason: 'walked_away');
              default:
                return const TownNoOpEvent();
            }
          },
        );
        final services = makeRoomServices(engine: engine, clips: clips);

        await tester.pumpWidget(
          wrapRoom(TownRoomScreen(services: services, spritePack: spritePack)),
        );
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        // Real rooms with in-world touchAreas have zero listening-pill clutter.
        expect(
          find.byKey(TownRoomKeys.listeningOptionKey('pan')),
          findsNothing,
        );
        expect(
          find.byKey(TownRoomKeys.listeningOptionKey('agua')),
          findsNothing,
        );
        expect(
          find.byKey(TownRoomKeys.listeningOptionKey('pollo')),
          findsNothing,
        );
        expect(find.byKey(TownRoomKeys.repeatButtonKey), findsNothing);
        expect(find.byKey(TownRoomKeys.walkAwayButtonKey), findsOneWidget);

        // Wrong pixel tap on 'agua' (x: 76, y: 180, w: 32, h: 24 -> center 92, 192).
        await tapScenePixel(tester, 92, 192, area: 'colmado_agua');
        expect(engine.commands, contains(const SubmitListeningPick('agua')));
        expect(state.heldCorrectionItemId, 'pan');
        expect(clips.played, contains('correct_pan'));
        expect(clips.noises, isEmpty);

        // Tapping Don Rafa replays prompt clip with zero penalty.
        await tapScenePixel(tester, 0, 0, npc: 'don_rafa');
        expect(engine.commands, contains(const RepeatPrompt()));
        expect(clips.played, contains('ask_pan'));

        // Correct pixel tap on 'pan' (center 52, 192).
        await tapScenePixel(tester, 52, 192, area: 'colmado_pan');
        expect(engine.commands, contains(const SubmitListeningPick('pan')));
        expect(state.heldCorrectionItemId, isNull);
        expect(clips.played, contains('good_pan'));
        expect(find.byKey(TownRoomKeys.repeatButtonKey), findsNothing);

        // Re-seed prompt and test WalkAway.
        engine.emitSnapshot(
          copyTownSnapshot(engine.state, activePrompt: listeningPrompt),
        );
        await tester.pump();
        expect(find.byKey(TownRoomKeys.walkAwayButtonKey), findsOneWidget);
        await tester.tap(find.byKey(TownRoomKeys.walkAwayButtonKey));
        await tester.pump();
        expect(engine.commands, contains(const WalkAway()));
        expect(find.byKey(TownRoomKeys.walkAwayButtonKey), findsNothing);
      },
    );
  });

  group('TownRoomScreen — Speaking flow & NocheMic', () {
    testWidgets(
      'speaking uses maxAlternatives: 1 and handles accepted, wrongValidItem -> counter + retry/keep, and garble',
      (tester) async {
        setPhoneViewport(tester);
        final clips = FakeClipPlayer();
        final speech = FakeSpeechListener(
          results: const ['bollo', 'none', 'pan'],
          instant: true,
        );

        final speakingPrompt = TownActivePrompt(
          kind: TownPromptKind.speaking,
          speakerId: 'don_rafa',
          text: '¿Qué quieres hoy?',
          clipId: 'ask_what',
          dueWordId: 'pan',
        );

        final engine = FakeTownEngine(
          initialState: copyTownSnapshot(
            FakeTownEngine.defaultSnapshot(),
            currentBuildingId: 'colmado',
            currentRoomId: 'colmado_interior',
            activePrompt: speakingPrompt,
          ),
          onDispatch: (cmd, eng) {
            switch (cmd) {
              case SubmitSpeech(:final result):
                final guess = result.topGuess ?? '';
                if (result.error != null || guess.isEmpty) {
                  return const TownSpeechOutcomeEvent(
                    targetWordId: 'pan',
                    kind: TownSpeechOutcomeKind.unrecognized,
                    responseText: '¿Perdón? ¿Me lo repites?',
                    clipId: 'clip_pardon',
                  );
                }
                if (guess == 'bollo') {
                  eng.emitSnapshot(
                    copyTownSnapshot(
                      eng.state,
                      activePrompt: TownActivePrompt(
                        kind: TownPromptKind.wrongItemConfirm,
                        speakerId: 'don_rafa',
                        text: '¿Un bollo?',
                        dueWordId: 'pan',
                        options: const [
                          TownPromptOption(id: 'retry', label: 'No, pan'),
                          TownPromptOption(
                            id: 'confirm_wrong',
                            label: 'Sí, bollo',
                          ),
                        ],
                      ),
                    ),
                  );
                  return const TownSpeechOutcomeEvent(
                    targetWordId: 'pan',
                    kind: TownSpeechOutcomeKind.wrongValidItem,
                    matchedItemId: 'bollo',
                    spokenText: 'bollo',
                    responseText: '¿Un bollo?',
                    clipId: 'clip_confirm_bollo',
                  );
                }
                eng.emitSnapshot(
                  copyTownSnapshot(eng.state, clearPrompt: true),
                );
                return const TownSpeechOutcomeEvent(
                  targetWordId: 'pan',
                  kind: TownSpeechOutcomeKind.accepted,
                  matchedItemId: 'pan',
                  spokenText: 'pan',
                  responseText: '¡Aquí tienes!',
                  clipId: 'clip_pan_ok',
                );
              case SubmitListeningPick(:final itemId):
                if (itemId == 'retry') {
                  eng.emitSnapshot(
                    copyTownSnapshot(eng.state, activePrompt: speakingPrompt),
                  );
                } else {
                  eng.emitSnapshot(
                    copyTownSnapshot(eng.state, clearPrompt: true),
                  );
                }
                return TownListeningOutcomeEvent(
                  targetWordId: 'pan',
                  pickedItemId: itemId,
                  correct: true,
                );
              default:
                return const TownNoOpEvent();
            }
          },
        );

        final services = makeRoomServices(
          engine: engine,
          clips: clips,
          speech: speech,
        );

        await tester.pumpWidget(
          wrapRoom(TownRoomScreen(services: services, spritePack: spritePack)),
        );
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        expect(state.micState, NocheMicState.ready);

        // 1. Speak 'bollo' -> wrongValidItem places bollo on counter + shows confirm options.
        await tapWidget(tester, find.byKey(TownRoomKeys.micButtonKey));
        await tester.pump(const Duration(milliseconds: 10));
        await tester.pump();

        expect(speech.listens.length, 1);
        expect(speech.listens.single.maxAlternatives, 1);
        expect(speech.listens.single.locale, 'es-US');
        expect(state.counterPlacedItemId, 'bollo');
        expect(find.text('¿Un'), findsOneWidget);
        expect(find.text('bollo?'), findsOneWidget);
        expect(
          find.byKey(TownRoomKeys.wrongItemOptionKey('retry')),
          findsOneWidget,
        );
        expect(
          find.byKey(TownRoomKeys.wrongItemOptionKey('confirm_wrong')),
          findsOneWidget,
        );

        // Verify keep choice dispatches SubmitListeningPick('confirm_wrong'), then reset to test retry.
        await tester.tap(
          find.byKey(TownRoomKeys.wrongItemOptionKey('confirm_wrong')),
        );
        await tester.pump();
        expect(
          engine.commands,
          contains(const SubmitListeningPick('confirm_wrong')),
        );
        expect(state.counterPlacedItemId, isNull);

        // Re-trigger wrongItemConfirm to verify retry returns to speaking prompt.
        engine.emitSnapshot(
          copyTownSnapshot(
            engine.state,
            activePrompt: TownActivePrompt(
              kind: TownPromptKind.wrongItemConfirm,
              speakerId: 'don_rafa',
              text: '¿Un bollo?',
              dueWordId: 'pan',
              options: const [
                TownPromptOption(id: 'retry', label: 'No, pan'),
                TownPromptOption(id: 'confirm_wrong', label: 'Sí, bollo'),
              ],
            ),
          ),
        );
        await tester.pump();
        await tester.tap(find.byKey(TownRoomKeys.wrongItemOptionKey('retry')));
        await tester.pump();
        expect(engine.commands, contains(const SubmitListeningPick('retry')));
        expect(find.byKey(TownRoomKeys.micButtonKey), findsOneWidget);

        // 2. Speak 'none' -> unrecognized shows pardon + NocheMicState.notYet.
        await tapWidget(tester, find.byKey(TownRoomKeys.micButtonKey));
        await tester.pump(const Duration(milliseconds: 10));
        await tester.pump();
        expect(state.micState, NocheMicState.notYet);
        for (final w in const ['¿Perdón?', '¿Me', 'lo', 'repites?']) {
          expect(find.text(w), findsOneWidget);
        }
        expect(clips.noises, isEmpty);

        // 3. Speak 'pan' -> accepted sets NocheMicState.right.
        await tapWidget(tester, find.byKey(TownRoomKeys.micButtonKey));
        await tester.pump(const Duration(milliseconds: 10));
        await tester.pump();
        expect(state.micState, NocheMicState.right);
        expect(clips.played, contains('clip_pan_ok'));
      },
    );
  });

  group('TownRoomScreen — Quiet mode (A1 vs A2+)', () {
    testWidgets(
      'Quiet mode mutes mic ONLY (audio stays on), cancels mid-listen, never shows bubbles at A1, two-step bubbles at A2+',
      (tester) async {
        setPhoneViewport(tester);
        final clips = FakeClipPlayer();
        final speech = FakeSpeechListener(
          results: const ['pan'],
          instant: false,
        );
        final progress = FakeProgressStore();

        final promptWithBubbles = TownActivePrompt(
          kind: TownPromptKind.speaking,
          speakerId: 'don_rafa',
          text: '¿Algo más?',
          clipId: 'ask_more',
          allowQuietBubbles: true,
          options: const [
            TownPromptOption(
              id: 'opt_1',
              label: 'Nada más, gracias.',
              clipId: 'clip_opt_1',
            ),
            TownPromptOption(
              id: 'opt_2',
              label: 'Sí, un café.',
              clipId: 'clip_opt_2',
            ),
          ],
        );

        final engine = FakeTownEngine(
          initialState: copyTownSnapshot(
            FakeTownEngine.defaultSnapshot(),
            currentBuildingId: 'colmado',
            currentRoomId: 'colmado_interior',
            learnerLevel: CefrLevel.a1,
            activePrompt: promptWithBubbles,
          ),
          onDispatch: (cmd, eng) {
            switch (cmd) {
              case SetQuietMode(:final enabled):
                eng.emitSnapshot(
                  copyTownSnapshot(eng.state, quietMode: enabled),
                );
                return TownNoOpEvent(
                  reason: enabled ? 'quiet_mode_on' : 'quiet_mode_off',
                );
              case SubmitQuietBubble(:final optionId):
                return TownQuietReplyEvent(optionId: optionId, text: optionId);
              default:
                return const TownNoOpEvent();
            }
          },
        );
        final services = makeRoomServices(
          engine: engine,
          clips: clips,
          speech: speech,
          progress: progress,
        );

        await tester.pumpWidget(
          wrapRoom(TownRoomScreen(services: services, spritePack: spritePack)),
        );
        await tester.pump();

        // Start listening, then toggle Quiet mode mid-listen -> cancels speech turn cleanly.
        await tapWidget(tester, find.byKey(TownRoomKeys.micButtonKey));
        expect(speech.listens.length, 1);

        await tapWidget(tester, find.byKey(TownRoomKeys.quietToggleKey));
        await tester.pump(const Duration(milliseconds: 600));

        expect(engine.commands, contains(const SetQuietMode(true)));
        expect(engine.state.quietMode, isTrue);
        expect(clips.muted, isFalse);
        expect(find.byKey(TownRoomKeys.micButtonKey), findsNothing);
        // At A1, Quiet reply bubbles MUST NOT appear even with allowQuietBubbles: true!
        expect(find.byKey(TownRoomKeys.quietBubblesKey), findsNothing);
        expect(engine.commands.whereType<SubmitQuietBubble>(), isEmpty);

        // Upgrade snapshot to A2 -> TownQuietReplyBubbles appears.
        engine.emitSnapshot(
          copyTownSnapshot(
            engine.state,
            learnerLevel: CefrLevel.a2,
            activePrompt: promptWithBubbles,
          ),
        );
        await tester.pump();

        expect(find.byKey(TownRoomKeys.quietBubblesKey), findsOneWidget);
        final opt1 = TownQuietReplyBubbles.optionKey('opt_1');

        // First tap previews audio and arms; second tap confirms; zero progress credit.
        await tester.tap(find.byKey(opt1));
        await tester.pump();
        expect(clips.played, contains('clip_opt_1'));
        expect(engine.commands.last, const SubmitQuietBubble('opt_1'));

        await tester.tap(find.byKey(opt1));
        await tester.pump();
        expect(engine.commands.whereType<SubmitQuietBubble>().length, 2);
        expect(progress.saves, 0);

        // Room-object taps still work for listening in Quiet mode, with audio on.
        engine.emitSnapshot(
          copyTownSnapshot(
            engine.state,
            activePrompt: TownActivePrompt(
              kind: TownPromptKind.listening,
              speakerId: 'don_rafa',
              text: '¿Me pasas el pan?',
              clipId: 'ask_pan_quiet',
              dueWordId: 'pan',
              options: const [
                TownPromptOption(id: 'pan', label: 'pan', itemId: 'pan'),
                TownPromptOption(id: 'agua', label: 'agua', itemId: 'agua'),
              ],
            ),
          ),
        );
        await tester.pump();
        await tapScenePixel(tester, 52, 192, area: 'colmado_pan');
        expect(engine.commands, contains(const SubmitListeningPick('pan')));
        expect(clips.muted, isFalse);
      },
    );

    testWidgets(
      'two-tap quiet bubbles arm on tap 1, switch cleanly to another bubble, and confirm only on tap 2 with zero mastery credit',
      (tester) async {
        setPhoneViewport(tester);
        final clips = FakeClipPlayer();
        final progress = FakeProgressStore();
        String? armedOptionId;

        final quietPrompt = TownActivePrompt(
          kind: TownPromptKind.quietChoice,
          speakerId: 'don_rafa',
          text: '¿Qué deseas llevar?',
          clipId: 'ask_carry',
          allowQuietBubbles: true,
          options: const [
            TownPromptOption(
              id: 'opt_a',
              label: 'Pan fresco, por favor.',
              clipId: 'clip_opt_a',
            ),
            TownPromptOption(
              id: 'opt_b',
              label: 'Solo agua, gracias.',
              // Intentionally omit option clipId to verify TownQuietReplyEvent.clipId fallback.
            ),
            TownPromptOption(
              id: 'opt_c',
              label: 'Café con leche.',
              clipId: 'clip_opt_c',
            ),
          ],
        );

        late final FakeTownEngine engine;
        engine = FakeTownEngine(
          initialState: copyTownSnapshot(
            FakeTownEngine.defaultSnapshot(),
            currentBuildingId: 'colmado',
            currentRoomId: 'colmado_interior',
            learnerLevel: CefrLevel.a2,
            quietMode: true,
            activePrompt: quietPrompt,
          ),
          onDispatch: (cmd, eng) {
            if (cmd case SubmitQuietBubble(:final optionId)) {
              final prompt = eng.state.activePrompt;
              if (prompt == null ||
                  prompt.kind != TownPromptKind.quietChoice ||
                  !prompt.allowQuietBubbles) {
                return const TownNoOpEvent(reason: 'no_quiet_prompt');
              }
              final opt = prompt.options
                  .where((o) => o.id == optionId)
                  .firstOrNull;
              if (opt == null) {
                return const TownNoOpEvent(reason: 'invalid_option');
              }
              final resolvedClipId = opt.clipId ?? 'event_clip_${opt.id}';
              if (armedOptionId != opt.id) {
                armedOptionId = opt.id;
              } else {
                armedOptionId = null;
                eng.emitSnapshot(
                  copyTownSnapshot(eng.state, clearPrompt: true),
                );
              }
              return TownQuietReplyEvent(
                optionId: opt.id,
                text: opt.label,
                clipId: resolvedClipId,
              );
            }
            return const TownNoOpEvent();
          },
        );
        final services = makeRoomServices(
          engine: engine,
          clips: clips,
          progress: progress,
        );

        await tester.pumpWidget(
          wrapRoom(TownRoomScreen(services: services, spritePack: spritePack)),
        );
        await tester.pump();

        expect(find.byKey(TownRoomKeys.quietBubblesKey), findsOneWidget);
        final optA = TownQuietReplyBubbles.optionKey('opt_a');
        final optB = TownQuietReplyBubbles.optionKey('opt_b');

        // 1. Tap 1 on opt_a: previews/arms opt_a, plays opt_a clip, keeps prompt open.
        await tapWidget(tester, find.byKey(optA));
        expect(engine.commands.whereType<SubmitQuietBubble>().toList(), const [
          SubmitQuietBubble('opt_a'),
        ]);
        expect(armedOptionId, 'opt_a');
        expect(clips.played, const ['clip_opt_a']);
        expect(engine.state.activePrompt, isNotNull);
        expect(find.byKey(TownRoomKeys.quietBubblesKey), findsOneWidget);

        // 2. Tap 1 on opt_b (switching bubbles): re-arms to opt_b, plays opt_b
        // fallback event clip, and still keeps prompt open without confirming.
        await tapWidget(tester, find.byKey(optB));
        expect(engine.commands.whereType<SubmitQuietBubble>().toList(), const [
          SubmitQuietBubble('opt_a'),
          SubmitQuietBubble('opt_b'),
        ]);
        expect(armedOptionId, 'opt_b');
        expect(clips.played, const ['clip_opt_a', 'event_clip_opt_b']);
        expect(engine.state.activePrompt, isNotNull);
        expect(find.byKey(TownRoomKeys.quietBubblesKey), findsOneWidget);

        // 3. Tap 2 on opt_b: confirms armed bubble, clears activePrompt,
        // removes TownQuietReplyBubbles, and awards zero mastery credit.
        await tapWidget(tester, find.byKey(optB));
        expect(engine.commands.whereType<SubmitQuietBubble>().toList(), const [
          SubmitQuietBubble('opt_a'),
          SubmitQuietBubble('opt_b'),
          SubmitQuietBubble('opt_b'),
        ]);
        expect(armedOptionId, isNull);
        expect(clips.played, const ['clip_opt_a', 'event_clip_opt_b']);
        expect(engine.state.activePrompt, isNull);
        expect(find.byKey(TownRoomKeys.quietBubblesKey), findsNothing);
        expect(progress.saves, 0);
      },
    );

    testWidgets(
      'Quiet mode persists across Mirror & closet edit round-trip in TownEntryScreen',
      (tester) async {
        setPhoneViewport(tester);
        final store = FakeKeyValueStore();
        final engine = FakeTownEngine(
          onDispatch: (cmd, eng) {
            if (cmd case SetQuietMode(:final enabled)) {
              eng.emitSnapshot(copyTownSnapshot(eng.state, quietMode: enabled));
              return TownNoOpEvent(
                reason: enabled ? 'quiet_mode_on' : 'quiet_mode_off',
              );
            }
            return const TownNoOpEvent();
          },
        );
        final basePack = FakeTownPack();
        final homeRoom = basePack.rooms['home_room']!;
        final mirrorPack = FakeTownPack(
          rooms: {
            ...basePack.rooms,
            'home_room': TownRoomLayout(
              id: homeRoom.id,
              buildingId: homeRoom.buildingId,
              level: homeRoom.level,
              sizeW: homeRoom.sizeW,
              sizeH: homeRoom.sizeH,
              spots: homeRoom.spots,
              touchAreas: [
                ...homeRoom.touchAreas,
                const TownTouchArea(
                  id: 'ta_home_mirror',
                  itemId: 'item_mirror',
                  x: 60,
                  y: 170,
                  w: 30,
                  h: 40,
                ),
              ],
              signAnchors: homeRoom.signAnchors,
              walkablePolygon: homeRoom.walkablePolygon,
              dynamicOverlays: homeRoom.dynamicOverlays,
              doorways: homeRoom.doorways,
            ),
          },
          items: {
            ...basePack.items,
            'item_mirror': TownItem(
              id: 'item_mirror',
              lemma: 'espejo',
              kind: ItemKind.word,
              level: CefrLevel.a1,
              tags: const {'mirror'},
            ),
          },
        );
        final services = makeRoomServices(
          engine: engine,
          pack: mirrorPack,
          townStore: store,
        );
        await TownSaveStore.persistAppearance(
          store: store,
          appearance: CreatorCatalog.defaultAppearance,
          clock: services.clock,
        );

        await tester.pumpWidget(
          wrapRoom(TownEntryScreen(services: services, spritePack: spritePack)),
        );
        await tester.pump();

        expect(find.byKey(TownEntryScreen.homeScreenKey), findsOneWidget);
        var roomState = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        expect(roomState.isQuietMode, isFalse);
        expect(find.byKey(TownRoomKeys.quietToggleKey), findsNothing);

        // Emit a speaking prompt to surface Quiet toggle beside mic, then toggle Quiet mode on.
        final speakingPrompt = TownActivePrompt(
          kind: TownPromptKind.speaking,
          speakerId: 'don_rafa',
          text: '¿Qué quieres?',
          dueWordId: 'bed',
        );
        engine.emitSnapshot(
          copyTownSnapshot(engine.state, activePrompt: speakingPrompt),
        );
        await tester.pump();
        await tapWidget(tester, find.byKey(TownRoomKeys.quietToggleKey));
        expect(roomState.isQuietMode, isTrue);
        expect(engine.commands, contains(const SetQuietMode(true)));
        expect(engine.state.quietMode, isTrue);

        // Clear prompt, tap in-world mirror prop to open Mirror & closet, then tap Back.
        engine.emitSnapshot(copyTownSnapshot(engine.state, clearPrompt: true));
        await tester.pump();
        await tapScenePixel(tester, 0, 0, area: 'ta_home_mirror');
        await tapWidget(tester, find.byKey(TownEntryScreen.closetButtonKey));
        expect(find.byKey(CharacterCreatorScreen.screenKey), findsOneWidget);

        await tapWidget(
          tester,
          find.byKey(CharacterCreatorScreen.backButtonKey),
        );
        expect(find.byKey(TownEntryScreen.homeScreenKey), findsOneWidget);

        roomState = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        expect(roomState.isQuietMode, isTrue);

        // Emit speaking prompt again and toggle Quiet mode back off.
        engine.emitSnapshot(
          copyTownSnapshot(engine.state, activePrompt: speakingPrompt),
        );
        await tester.pump();
        await tapWidget(tester, find.byKey(TownRoomKeys.quietToggleKey));
        expect(roomState.isQuietMode, isFalse);
        expect(engine.commands, contains(const SetQuietMode(false)));
        expect(engine.state.quietMode, isFalse);
      },
    );
  });

  group('TownRoomScreen — Multi-language & RTL proof check', () {
    testWidgets(
      'renders custom French (LTR) and Arabic (RTL) packs cleanly without overflow',
      (tester) async {
        final frenchLanguage = Language(
          code: 'fr',
          englishName: 'French',
          nativeName: 'Français',
          recognitionLocale: 'fr-FR',
          direction: LanguageDirection.ltr,
          script: 'Latn',
          partnerName: 'Camille',
          callAgentId: 'agent_fr',
          micWords: const {
            'ready': 'Parler',
            'listening': 'Écoute',
            'thinking': 'Patience',
            'theySpeak': 'Écouter',
            'right': 'Bien',
            'notYet': 'Encore',
          },
          tabNames: const {
            'library': 'Livres',
            'words': 'Mots',
            'map': 'Carte',
            'speak': 'Parler',
            'me': 'Moi',
          },
        );
        final frenchPack = FakeTownPack(
          language: frenchLanguage,
          signs: const {'sign_home': 'Maison', 'sign_colmado': 'Épicerie'},
          npcs: {
            'don_rafa': TownNpc(
              id: 'don_rafa',
              name: 'M. Luc',
              role: 'clerk',
              homeBuildingId: 'colmado',
              appearance: FakeTownPack.defaultClerkAppearance,
            ),
          },
        );
        final frEngine = FakeTownEngine(
          initialState: copyTownSnapshot(
            FakeTownEngine.defaultSnapshot(),
            currentBuildingId: 'colmado',
            currentRoomId: 'colmado_interior',
            activePrompt: TownActivePrompt(
              kind: TownPromptKind.speaking,
              speakerId: 'don_rafa',
              text: 'Bonjour ! Vous désirez ?',
              allowQuietBubbles: true,
              options: const [
                TownPromptOption(id: 'fr1', label: 'Du pain, merci.'),
                TownPromptOption(id: 'fr2', label: 'Juste un café.'),
              ],
            ),
            learnerLevel: CefrLevel.a2,
            quietMode: true,
          ),
        );

        await tester.pumpWidget(
          wrapRoom(
            TownRoomScreen(
              services: makeRoomServices(engine: frEngine, pack: frenchPack),
              spritePack: spritePack,
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(
          find.byKey(TownRoomKeys.buildingTabKey('colmado')),
          findsNothing,
        );
        expect(find.byKey(TownRoomKeys.dialogueBubbleKey), findsOneWidget);
        for (final w in const ['Bonjour', '!', 'Vous', 'désirez', '?']) {
          expect(find.text(w), findsOneWidget);
        }
        expect(find.byKey(TownRoomKeys.quietBubblesKey), findsOneWidget);

        // Arabic RTL pack on the exact same TownRoomScreen.
        final arabicLanguage = Language(
          code: 'ar',
          englishName: 'Arabic',
          nativeName: 'العربية',
          recognitionLocale: 'ar-EG',
          direction: LanguageDirection.rtl,
          script: 'Arab',
          partnerName: 'Nadia',
          callAgentId: 'agent_ar',
          micWords: const {
            'ready': 'تحدث',
            'listening': 'استمع',
            'thinking': 'لحظة',
            'theySpeak': 'يستمع',
            'right': 'صحيح',
            'notYet': 'حاول',
          },
          tabNames: const {
            'library': 'مكتبة',
            'words': 'كلمات',
            'map': 'خريطة',
            'speak': 'تحدث',
            'me': 'أنا',
          },
        );
        final arabicPack = FakeTownPack(
          language: arabicLanguage,
          signs: const {'sign_home': 'البيت', 'sign_colmado': 'البقالة'},
          npcs: {
            'don_rafa': TownNpc(
              id: 'don_rafa',
              name: 'عم طارق',
              role: 'clerk',
              homeBuildingId: 'colmado',
              appearance: FakeTownPack.defaultClerkAppearance,
            ),
          },
        );
        final arEngine = FakeTownEngine(
          initialState: copyTownSnapshot(
            FakeTownEngine.defaultSnapshot(),
            currentBuildingId: 'colmado',
            currentRoomId: 'colmado_interior',
            activePrompt: TownActivePrompt(
              kind: TownPromptKind.speaking,
              speakerId: 'don_rafa',
              text: 'أهلاً بك! ماذا تريد اليوم؟',
              allowQuietBubbles: true,
              options: const [
                TownPromptOption(id: 'ar1', label: 'خبز من فضلك.'),
                TownPromptOption(id: 'ar2', label: 'قهوة فقط.'),
              ],
            ),
            learnerLevel: CefrLevel.a2,
            quietMode: true,
          ),
        );

        await tester.pumpWidget(
          wrapRoom(
            TownRoomScreen(
              services: makeRoomServices(engine: arEngine, pack: arabicPack),
              spritePack: spritePack,
            ),
            textDirection: TextDirection.rtl,
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(
          find.byKey(TownRoomKeys.buildingTabKey('colmado')),
          findsNothing,
        );
        expect(find.byKey(TownRoomKeys.dialogueBubbleKey), findsOneWidget);
        for (final w in const ['أهلاً', 'بك!', 'ماذا', 'تريد', 'اليوم؟']) {
          expect(find.text(w), findsOneWidget);
        }
        expect(find.byKey(TownRoomKeys.quietBubblesKey), findsOneWidget);

        // Short landscape 844x360 renders TownRoomScreen cleanly without overflow.
        tester.view.physicalSize = const Size(844, 360);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          wrapRoom(
            TownRoomScreen(
              services: makeRoomServices(engine: arEngine, pack: arabicPack),
              spritePack: spritePack,
            ),
            textDirection: TextDirection.rtl,
            surfaceSize: const Size(844, 360),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('TownRoomScreen — Day-1 playability regressions', () {
    test('isSleepInteractionProp ignores NeedArea.tired and bedroom prefix while keeping explicit beds', () {
      final content = TownShotContent.load('es');
      final items = content.pack.items;

      expect(
        TownRoomArt.isSleepInteractionProp(
          id: 'ta_fh_front_chair',
          itemId: 'item_chair',
          item: items['item_chair'],
        ),
        isFalse,
      );
      expect(
        TownRoomArt.isSleepInteractionProp(
          id: 'ta_fh_bedroom_bedroom',
          itemId: 'item_bedroom',
          item: items['item_bedroom'],
        ),
        isFalse,
      );
      expect(
        TownRoomArt.isSleepInteractionProp(
          id: 'ta_fh_bedroom_pillow',
          itemId: 'item_pillow',
          item: items['item_pillow'],
        ),
        isFalse,
      );
      expect(
        TownRoomArt.isSleepInteractionProp(
          id: 'ta_fh_bedroom_sleep',
          itemId: 'verb_sleep',
          item: TownItem(
            id: 'verb_sleep',
            lemma: 'sleep',
            kind: ItemKind.verbForm,
            level: CefrLevel.a1,
            area: NeedArea.tired,
          ),
        ),
        isFalse,
      );
      expect(
        TownRoomArt.isSleepInteractionProp(
          id: 'ta_phrase_bed',
          itemId: 'phrase_bed',
          item: TownItem(
            id: 'phrase_bed',
            lemma: 'go to bed',
            kind: ItemKind.word,
            level: CefrLevel.a1,
          ),
        ),
        isFalse,
      );
      expect(
        TownRoomArt.isSleepInteractionProp(
          id: 'ta_fh_bedroom_bed',
          itemId: 'item_bed',
          item: items['item_bed'],
        ),
        isTrue,
      );
      expect(
        TownRoomArt.isSleepInteractionProp(
          id: 'home_bed',
          itemId: 'cama',
          item: FakeTownPack().items['cama'],
        ),
        isTrue,
      );
      expect(
        TownRoomArt.isSleepInteractionProp(
          id: 'custom_rest_mat',
          itemId: 'mat',
          item: TownItem(
            id: 'mat',
            lemma: 'mat',
            kind: ItemKind.word,
            level: CefrLevel.a1,
            tags: const {'enables:rest'},
          ),
        ),
        isTrue,
      );
    });

    testWidgets(
      'porch chair and bedroom non-beds dispatch TapObject (never SleepAtHome) while explicit beds still sleep',
      (tester) async {
        setPhoneViewport(tester);
        final content = TownShotContent.load('es');
        final pack = content.pack;
        final clips = FakeClipPlayer();

        final frontEngine = FakeTownEngine(
          initialState: TownSnapshot(
            currentBuildingId: 'family_house',
            currentRoomId: 'family_house_front',
            timeBlock: TownTimeBlock.morning,
            townDay: 1,
            learnerLevel: CefrLevel.a1,
            money: 10,
            appearance: CreatorCatalog.defaultKidAppearance,
            unlockedBuildingIds: const {'family_house', 'grocery_store'},
          ),
          onDispatch: (cmd, eng) {
            if (cmd case TapObject(:final touchAreaId, :final itemId)) {
              return TownObjectReactedEvent(
                touchAreaId: touchAreaId,
                itemId: itemId,
                label: itemId != null ? pack.items[itemId]?.lemma : null,
              );
            }
            return const TownNoOpEvent();
          },
        );

        await tester.pumpWidget(
          wrapRoom(
            TownRoomScreen(
              services: makeRoomServices(
                engine: frontEngine,
                pack: pack,
                clips: clips,
                reduceMotion: true,
              ),
              spritePack: spritePack,
            ),
          ),
        );
        await tester.pump();

        final frontState = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        frontState.setCameraZoom(1, pin: true);
        await tester.pump();

        await tapScenePixel(tester, 0, 0, area: 'ta_fh_front_chair');
        expect(
          frontEngine.commands,
          contains(const TapObject('ta_fh_front_chair', itemId: 'item_chair')),
        );
        expect(frontEngine.commands.whereType<SleepAtHome>(), isEmpty);
        expect(find.byKey(TownRoomKeys.freeTapEchoKey), findsNothing);

        // Now test family_house_bedroom with stages up to a1_9 unlocked.
        final bedroomProgress = FakeProgressStore();
        for (final entry in pack.items.values) {
          if (entry.level != CefrLevel.a1) continue;
          final hasStage9 = entry.tags.contains('stage:a1_9');
          if (!hasStage9 && entry.tags.any((t) => t.startsWith('stage:a1_'))) {
            bedroomProgress.answer(entry.id, Skill.ear, ok: true, intro: true);
          }
        }
        final bedroomEngine = FakeTownEngine(
          initialState: TownSnapshot(
            currentBuildingId: 'family_house',
            currentRoomId: 'family_house_bedroom',
            timeBlock: TownTimeBlock.night,
            townDay: 1,
            learnerLevel: CefrLevel.a1,
            money: 10,
            appearance: CreatorCatalog.defaultKidAppearance,
            unlockedBuildingIds: const {'family_house', 'grocery_store'},
          ),
          onDispatch: (cmd, eng) {
            switch (cmd) {
              case TapObject(:final touchAreaId, :final itemId):
                return TownObjectReactedEvent(
                  touchAreaId: touchAreaId,
                  itemId: itemId,
                  label: itemId != null ? pack.items[itemId]?.lemma : null,
                );
              case SleepAtHome():
                final next = copyTownSnapshot(eng.state);
                eng.emitSnapshot(next);
                return const TownDayAdvancedEvent(
                  townDay: 2,
                  timeBlock: TownTimeBlock.morning,
                );
              default:
                return const TownNoOpEvent();
            }
          },
        );

        await tester.pumpWidget(
          wrapRoom(
            TownRoomScreen(
              services: makeRoomServices(
                engine: bedroomEngine,
                pack: pack,
                clips: clips,
                progress: bedroomProgress,
                reduceMotion: true,
              ),
              spritePack: spritePack,
            ),
          ),
        );
        await tester.pump();
        tester
            .state<TownRoomScreenState>(find.byType(TownRoomScreen))
            .setCameraZoom(1, pin: true);
        await tester.pump();

        expect(
          TownRoomArt.isSleepInteractionProp(
            id: 'ta_fh_bedroom_bedroom',
            itemId: 'item_bedroom',
            item: pack.items['item_bedroom'],
          ),
          isFalse,
        );
        await tapScenePixel(tester, 0, 0, area: 'ta_fh_bedroom_clothes');
        expect(
          bedroomEngine.commands,
          contains(
            const TapObject('ta_fh_bedroom_clothes', itemId: 'item_clothes'),
          ),
        );
        expect(bedroomEngine.commands.whereType<SleepAtHome>(), isEmpty);
        expect(find.byKey(TownRoomKeys.freeTapEchoKey), findsNothing);

        await tapScenePixel(tester, 0, 0, area: 'ta_fh_bedroom_pillow');
        expect(
          bedroomEngine.commands,
          contains(
            const TapObject('ta_fh_bedroom_pillow', itemId: 'item_pillow'),
          ),
        );
        expect(bedroomEngine.commands.whereType<SleepAtHome>(), isEmpty);
        expect(find.byKey(TownRoomKeys.freeTapEchoKey), findsNothing);

        // First tap on explicit bed (not tired) names it without sleeping; second tap sleeps.
        await tapScenePixel(tester, 0, 0, area: 'ta_fh_bedroom_bed');
        expect(bedroomEngine.commands.whereType<SleepAtHome>(), isEmpty);
        await tapScenePixel(tester, 0, 0, area: 'ta_fh_bedroom_bed');
        expect(bedroomEngine.commands, contains(const SleepAtHome()));
        await tester.pump(TownMotion.sleepTransitionReduced);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();

        // Verify FakeTownPack home_bed names on first tap and dispatches SleepAtHome on second tap.
        final homeEngine = FakeTownEngine(
          initialState: copyTownSnapshot(
            FakeTownEngine.defaultSnapshot(),
            currentBuildingId: 'home',
            currentRoomId: 'home_room',
          ),
        );
        await tester.pumpWidget(
          wrapRoom(
            TownRoomScreen(
              services: makeRoomServices(
                engine: homeEngine,
                pack: FakeTownPack(),
                clips: clips,
                reduceMotion: true,
              ),
              spritePack: spritePack,
            ),
          ),
        );
        await tester.pump();
        await tapScenePixel(tester, 0, 0, area: 'home_bed');
        expect(homeEngine.commands.whereType<SleepAtHome>(), isEmpty);
        await tapScenePixel(tester, 0, 0, area: 'home_bed');
        expect(homeEngine.commands, contains(const SleepAtHome()));
        await tester.pump(TownMotion.sleepTransitionReduced);
      },
    );

    testWidgets(
      'Spanish colmado_interior lists A1 buyables without overflow and shows calm shop feedback on BuyItem failure',
      (tester) async {
        setPhoneViewport(tester);
        final content = TownShotContent.load('es');
        final pack = content.pack;
        final clips = FakeClipPlayer();
        var nextNoOpReason = 'insufficient_funds';
        var shouldFailBuy = true;

        final engine = FakeTownEngine(
          initialState: TownSnapshot(
            currentBuildingId: 'grocery_store',
            currentRoomId: 'colmado_interior',
            timeBlock: TownTimeBlock.morning,
            townDay: 1,
            learnerLevel: CefrLevel.a1,
            money: 0,
            appearance: CreatorCatalog.defaultKidAppearance,
            unlockedBuildingIds: const {'family_house', 'grocery_store'},
          ),
          onDispatch: (cmd, eng) {
            if (cmd case BuyItem(:final itemId)) {
              if (shouldFailBuy) {
                return TownNoOpEvent(reason: nextNoOpReason);
              }
              eng.emitSnapshot(
                copyTownSnapshot(
                  eng.state,
                  ownedHomeItems: [...eng.state.ownedHomeItems, itemId],
                ),
              );
              return TownInventoryChangedEvent(
                itemId: itemId,
                money: eng.state.money,
                placed: false,
              );
            }
            return const TownNoOpEvent();
          },
        );

        await tester.pumpWidget(
          wrapRoom(
            TownRoomScreen(
              services: makeRoomServices(
                engine: engine,
                pack: pack,
                clips: clips,
                reduceMotion: true,
              ),
              spritePack: spritePack,
            ),
          ),
        );
        await tester.pump();

        await tapWidget(tester, find.byKey(TownRoomKeys.itemsDrawerToggleKey));
        expect(tester.takeException(), isNull);

        expect(
          find.byKey(TownRoomKeys.buyItemKey('item_bread')),
          findsOneWidget,
        );
        expect(
          find.byKey(TownRoomKeys.buyItemKey('item_water')),
          findsOneWidget,
        );
        expect(find.byKey(TownRoomKeys.buyItemKey('item_beer')), findsNothing);
        expect(find.text(TownWording.shopEmpty), findsNothing);

        // Failed BuyItem (insufficient_funds): zero chime tones + feedback banner.
        await tapWidget(
          tester,
          find.byKey(TownRoomKeys.buyItemKey('item_bread')),
        );
        expect(clips.tones, isEmpty);
        expect(find.byKey(TownRoomKeys.shopFeedbackKey), findsOneWidget);
        expect(
          find.text(TownWording.buyFailedMessage('insufficient_funds')),
          findsOneWidget,
        );

        // Failed BuyItem (out_of_stock): zero chime tones + updated feedback banner.
        nextNoOpReason = 'out_of_stock';
        await tapWidget(
          tester,
          find.byKey(TownRoomKeys.buyItemKey('item_bread')),
        );
        expect(clips.tones, isEmpty);
        expect(
          find.text(TownWording.buyFailedMessage('out_of_stock')),
          findsOneWidget,
        );

        // Successful BuyItem: chime plays and shop feedback clears.
        shouldFailBuy = false;
        await tapWidget(
          tester,
          find.byKey(TownRoomKeys.buyItemKey('item_bread')),
        );
        expect(clips.tones, isNotEmpty);
        expect(find.byKey(TownRoomKeys.shopFeedbackKey), findsNothing);
        expect(find.byKey(TownRoomKeys.buyItemKey('item_bread')), findsNothing);
      },
    );
  });
}
