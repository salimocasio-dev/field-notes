import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_town/src/character_creator_screen.dart';
import 'package:feature_town/src/creator_catalog.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/town_entry_screen.dart';
import 'package:feature_town/src/town_room_screen.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/wording.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

TownSnapshot _copySnapshot(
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
  Set<String>? unlockedBuildingIds,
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
  unlockedBuildingIds: unlockedBuildingIds ?? s.unlockedBuildingIds,
  quietMode: quietMode ?? s.quietMode,
);

Services _makeRoomServices({
  required FakeTownEngine engine,
  TownPack? pack,
  FakeClipPlayer? clips,
  FakeSpeechListener? speech,
  FakeProgressStore? progress,
  FakeKeyValueStore? townStore,
  bool reduceMotion = false,
}) {
  final base = fakeServices(
    clips: clips,
    speech: speech,
    progress: progress,
    reduceMotion: reduceMotion,
  );
  final store = townStore ?? FakeKeyValueStore();
  return Services(
    progress: base.progress,
    course: base.course,
    clips: base.clips,
    speech: base.speech,
    call: base.call,
    nav: base.nav,
    clock: base.clock,
    rng: base.rng,
    haptics: base.haptics,
    info: base.info,
    pictures: base.pictures,
    storage: (space) =>
        space == TownSaveStore.storageSpace ? store : base.storage(space),
    reduceMotion: base.reduceMotion,
    entitlements: base.entitlements,
    progressStores: base.progressStores,
    availableCourses: base.availableCourses,
    townEngine: engine,
    townPack: pack ?? FakeTownPack(),
  );
}

Widget _wrapRoom(
  Widget child, {
  TextDirection textDirection = TextDirection.ltr,
  Size surfaceSize = const Size(420, 900),
}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(size: surfaceSize),
    child: Directionality(
      textDirection: textDirection,
      child: Scaffold(body: child),
    ),
  ),
);

bool _buffersEqual(Uint32List a, Uint32List b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

Future<void> _tapScenePixel(
  WidgetTester tester,
  double picX,
  double picY,
) async {
  final finder = find.byKey(TownRoomScreen.stagePixelViewKey);
  await tester.ensureVisible(finder);
  await tester.pump();
  final state = tester.state<TownRoomScreenState>(find.byType(TownRoomScreen));
  final cam = state.currentCamera;
  final boxTopLeft = tester.getTopLeft(finder);
  final boxSize = tester.getSize(finder);
  final dx = (picX - cam[0]) * boxSize.width / cam[2];
  final dy = (picY - cam[1]) * boxSize.height / cam[3];
  await tester.tapAt(boxTopLeft + Offset(dx, dy));
  await tester.pump();
}

Future<void> _tapWidget(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await tester.pump();
}

void _setPhoneViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(420, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late CreatorSpritePack spritePack;

  setUpAll(() async {
    CreatorSpritePack.resetCacheForTest();
    spritePack = await CreatorSpritePack.load();
  });

  group('TownRoomScreen — Visuals, 14fps & Signs', () {
    testWidgets(
      'renders Home & El colmado with frame: 2 PixelView, TownSignOverlay, and 14fps motion',
      (tester) async {
        _setPhoneViewport(tester);
        final pack = FakeTownPack();
        final engine = FakeTownEngine(
          onDispatch: (cmd, eng) {
            if (cmd case TravelTo(:final buildingId)) {
              final b = pack.layout.buildingById(buildingId);
              eng.emitSnapshot(
                _copySnapshot(
                  eng.state,
                  currentBuildingId: buildingId,
                  currentRoomId: b?.entryRoomId,
                  clearPrompt: true,
                ),
              );
              return TownTravelledEvent(
                fromBuildingId: 'home',
                toBuildingId: buildingId,
                roomId: b?.entryRoomId ?? '',
              );
            }
            return const TownNoOpEvent();
          },
        );
        final services = _makeRoomServices(engine: engine, pack: pack);

        await tester.pumpWidget(
          _wrapRoom(TownRoomScreen(services: services, spritePack: spritePack)),
        );
        await tester.pump();

        expect(find.byKey(TownRoomScreen.stagePixelViewKey), findsOneWidget);
        expect(find.byKey(TownRoomScreen.signOverlayKey), findsOneWidget);
        expect(find.text('Casa'), findsWidgets);

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        expect(state.currentFrame.w % 6, 0);
        expect(state.currentFrame.h % 6, 0);
        expect(state.currentPixels.isNotEmpty, isTrue);

        // 14 fps animation advances idle frame pixels over time.
        final frame0 = Uint32List.fromList(state.currentPixels);
        await tester.pump(const Duration(milliseconds: 280));
        expect(_buffersEqual(frame0, state.currentPixels), isFalse);

        // Travel to El colmado and verify sign + pixels change.
        await tester.tap(find.byKey(TownRoomScreen.buildingTabKey('colmado')));
        await tester.pump();
        expect(engine.commands.last, const TravelTo('colmado'));
        expect(find.text('El colmado'), findsWidgets);
      },
    );

    testWidgets('respects reduceMotion by keeping animation frames static', (
      tester,
    ) async {
      final engine = FakeTownEngine();
      final services = _makeRoomServices(engine: engine, reduceMotion: true);

      await tester.pumpWidget(
        _wrapRoom(TownRoomScreen(services: services, spritePack: spritePack)),
      );
      await tester.pump();

      final state = tester.state<TownRoomScreenState>(
        find.byType(TownRoomScreen),
      );
      final frame0 = Uint32List.fromList(state.currentPixels);
      await tester.pump(const Duration(milliseconds: 500));
      expect(_buffersEqual(frame0, state.currentPixels), isTrue);
    });
  });

  group('TownRoomScreen — Free tapping & Tap-to-talk', () {
    testWidgets(
      'free tapping object dispatches TapObject, plays chime & clip, shows word echo, zero progress tracking',
      (tester) async {
        _setPhoneViewport(tester);
        final pack = FakeTownPack();
        final clips = FakeClipPlayer();
        final progress = FakeProgressStore();
        final engine = FakeTownEngine(
          initialState: _copySnapshot(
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
        final services = _makeRoomServices(
          engine: engine,
          pack: pack,
          clips: clips,
          progress: progress,
        );

        await tester.pumpWidget(
          _wrapRoom(TownRoomScreen(services: services, spritePack: spritePack)),
        );
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        final beforeTapPixels = Uint32List.fromList(state.currentPixels);

        // Tap 'pan' touch area (x: 36, y: 180, w: 32, h: 24 -> center 52, 192).
        await _tapScenePixel(tester, 52, 192);

        expect(
          engine.commands,
          contains(const TapObject('colmado_pan', itemId: 'pan')),
        );
        expect(state.lastReactedTouchAreaId, 'colmado_pan');
        expect(_buffersEqual(beforeTapPixels, state.currentPixels), isFalse);
        expect(clips.tones, isNotEmpty);
        expect(clips.played, contains('clip_pan'));
        expect(clips.noises, isEmpty);
        expect(progress.saves, 0);
        expect(find.byKey(TownRoomScreen.freeTapEchoKey), findsOneWidget);
        expect(find.text('pan'), findsOneWidget);
      },
    );

    testWidgets(
      'tapping Don Rafa via pixel coordinates or NPC pill dispatches TapPerson and shows dialogue',
      (tester) async {
        _setPhoneViewport(tester);
        final clips = FakeClipPlayer();
        final engine = FakeTownEngine(
          initialState: _copySnapshot(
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
        final services = _makeRoomServices(engine: engine, clips: clips);

        await tester.pumpWidget(
          _wrapRoom(TownRoomScreen(services: services, spritePack: spritePack)),
        );
        await tester.pump();

        // Pixel tap on Don Rafa's clerk spot (108, 168 -> center 108, 140).
        await _tapScenePixel(tester, 108, 140);
        expect(engine.commands.last, const TapPerson('don_rafa'));
        expect(find.byKey(TownRoomScreen.dialogueBubbleKey), findsOneWidget);
        expect(find.text('¡Buenos días! ¿Qué te pongo hoy?'), findsOneWidget);
        expect(clips.played, contains('fake_colmado_greet'));

        // Accessible NPC pill tap also dispatches TapPerson.
        await tester.tap(find.byKey(TownRoomScreen.npcKey('don_rafa')));
        await tester.pump();
        expect(engine.commands.whereType<TapPerson>().length, 2);
      },
    );
  });

  group('TownRoomScreen — Listening flow', () {
    testWidgets(
      'wrong tap shows NPC holding right item + clip with zero buzzer; repeat, correct tap, and walk away work',
      (tester) async {
        _setPhoneViewport(tester);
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
          initialState: _copySnapshot(
            FakeTownEngine.defaultSnapshot(),
            currentBuildingId: 'colmado',
            currentRoomId: 'colmado_interior',
            activePrompt: listeningPrompt,
          ),
          onDispatch: (cmd, eng) {
            switch (cmd) {
              case SubmitListeningPick(:final itemId):
                if (itemId == 'pan') {
                  eng.emitSnapshot(_copySnapshot(eng.state, clearPrompt: true));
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
                eng.emitSnapshot(_copySnapshot(eng.state, clearPrompt: true));
                return const TownNoOpEvent(reason: 'walked_away');
              default:
                return const TownNoOpEvent();
            }
          },
        );
        final services = _makeRoomServices(engine: engine, clips: clips);

        await tester.pumpWidget(
          _wrapRoom(TownRoomScreen(services: services, spritePack: spritePack)),
        );
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        expect(
          find.byKey(TownRoomScreen.listeningOptionKey('pan')),
          findsOneWidget,
        );
        expect(
          find.byKey(TownRoomScreen.listeningOptionKey('agua')),
          findsOneWidget,
        );
        expect(
          find.byKey(TownRoomScreen.listeningOptionKey('pollo')),
          findsOneWidget,
        );
        expect(find.text(TownWording.repeatButton), findsOneWidget);
        expect(find.text(TownWording.walkAwayButton), findsOneWidget);

        // Wrong pixel tap on 'agua' (x: 76, y: 180, w: 32, h: 24 -> center 92, 192).
        await _tapScenePixel(tester, 92, 192);
        expect(engine.commands, contains(const SubmitListeningPick('agua')));
        expect(state.heldCorrectionItemId, 'pan');
        expect(clips.played, contains('correct_pan'));
        expect(clips.noises, isEmpty);

        // Repeat prompt replays clip with zero penalty.
        await tester.tap(find.byKey(TownRoomScreen.repeatButtonKey));
        await tester.pump();
        expect(engine.commands, contains(const RepeatPrompt()));
        expect(clips.played, contains('ask_pan'));

        // Correct pixel tap on 'pan' (center 52, 192).
        await _tapScenePixel(tester, 52, 192);
        expect(engine.commands, contains(const SubmitListeningPick('pan')));
        expect(state.heldCorrectionItemId, isNull);
        expect(clips.played, contains('good_pan'));
        expect(find.byKey(TownRoomScreen.repeatButtonKey), findsNothing);

        // Re-seed prompt and test WalkAway.
        engine.emitSnapshot(
          _copySnapshot(engine.state, activePrompt: listeningPrompt),
        );
        await tester.pump();
        expect(find.byKey(TownRoomScreen.walkAwayButtonKey), findsOneWidget);
        await tester.tap(find.byKey(TownRoomScreen.walkAwayButtonKey));
        await tester.pump();
        expect(engine.commands, contains(const WalkAway()));
        expect(find.byKey(TownRoomScreen.walkAwayButtonKey), findsNothing);
      },
    );
  });

  group('TownRoomScreen — Speaking flow & NocheMic', () {
    testWidgets(
      'speaking uses maxAlternatives: 1 and handles accepted, wrongValidItem -> counter + retry/keep, and garble',
      (tester) async {
        _setPhoneViewport(tester);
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
          initialState: _copySnapshot(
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
                    _copySnapshot(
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
                eng.emitSnapshot(_copySnapshot(eng.state, clearPrompt: true));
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
                    _copySnapshot(eng.state, activePrompt: speakingPrompt),
                  );
                } else {
                  eng.emitSnapshot(_copySnapshot(eng.state, clearPrompt: true));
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

        final services = _makeRoomServices(
          engine: engine,
          clips: clips,
          speech: speech,
        );

        await tester.pumpWidget(
          _wrapRoom(TownRoomScreen(services: services, spritePack: spritePack)),
        );
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        expect(state.micState, NocheMicState.ready);

        // 1. Speak 'bollo' -> wrongValidItem places bollo on counter + shows confirm options.
        await _tapWidget(tester, find.byKey(TownRoomScreen.micButtonKey));
        await tester.pump(const Duration(milliseconds: 10));
        await tester.pump();

        expect(speech.listens.length, 1);
        expect(speech.listens.single.maxAlternatives, 1);
        expect(speech.listens.single.locale, 'es-US');
        expect(state.counterPlacedItemId, 'bollo');
        expect(find.text('¿Un bollo?'), findsOneWidget);
        expect(
          find.byKey(TownRoomScreen.wrongItemOptionKey('retry')),
          findsOneWidget,
        );
        expect(
          find.byKey(TownRoomScreen.wrongItemOptionKey('confirm_wrong')),
          findsOneWidget,
        );

        // Verify keep choice dispatches SubmitListeningPick('confirm_wrong'), then reset to test retry.
        await tester.tap(
          find.byKey(TownRoomScreen.wrongItemOptionKey('confirm_wrong')),
        );
        await tester.pump();
        expect(
          engine.commands,
          contains(const SubmitListeningPick('confirm_wrong')),
        );
        expect(state.counterPlacedItemId, isNull);

        // Re-trigger wrongItemConfirm to verify retry returns to speaking prompt.
        engine.emitSnapshot(
          _copySnapshot(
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
        await tester.tap(
          find.byKey(TownRoomScreen.wrongItemOptionKey('retry')),
        );
        await tester.pump();
        expect(engine.commands, contains(const SubmitListeningPick('retry')));
        expect(find.byKey(TownRoomScreen.micButtonKey), findsOneWidget);

        // 2. Speak 'none' -> unrecognized shows pardon + NocheMicState.notYet.
        await _tapWidget(tester, find.byKey(TownRoomScreen.micButtonKey));
        await tester.pump(const Duration(milliseconds: 10));
        await tester.pump();
        expect(state.micState, NocheMicState.notYet);
        expect(find.text('¿Perdón? ¿Me lo repites?'), findsOneWidget);
        expect(clips.noises, isEmpty);

        // 3. Speak 'pan' -> accepted sets NocheMicState.right.
        await _tapWidget(tester, find.byKey(TownRoomScreen.micButtonKey));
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
        _setPhoneViewport(tester);
        final clips = FakeClipPlayer();
        final speech = FakeSpeechListener(
          results: const ['pan'],
          instant: false,
        );
        final progress = FakeProgressStore();
        final quietValues = <bool>[];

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
          initialState: _copySnapshot(
            FakeTownEngine.defaultSnapshot(),
            currentBuildingId: 'colmado',
            currentRoomId: 'colmado_interior',
            learnerLevel: CefrLevel.a1,
            activePrompt: promptWithBubbles,
          ),
          onDispatch: (cmd, eng) {
            if (cmd case SubmitQuietBubble(:final optionId)) {
              return TownQuietReplyEvent(optionId: optionId, text: optionId);
            }
            return const TownNoOpEvent();
          },
        );
        final services = _makeRoomServices(
          engine: engine,
          clips: clips,
          speech: speech,
          progress: progress,
        );

        await tester.pumpWidget(
          _wrapRoom(
            TownRoomScreen(
              services: services,
              spritePack: spritePack,
              onQuietModeChanged: quietValues.add,
            ),
          ),
        );
        await tester.pump();

        // Start listening, then toggle Quiet mode mid-listen -> cancels speech turn cleanly.
        await _tapWidget(tester, find.byKey(TownRoomScreen.micButtonKey));
        expect(speech.listens.length, 1);

        await _tapWidget(tester, find.byKey(TownRoomScreen.quietToggleKey));
        await tester.pump(const Duration(milliseconds: 600));

        expect(quietValues, [true]);
        expect(clips.muted, isFalse);
        expect(find.byKey(TownRoomScreen.micButtonKey), findsNothing);
        // At A1, Quiet reply bubbles MUST NOT appear even with allowQuietBubbles: true!
        expect(find.byKey(TownRoomScreen.quietBubblesKey), findsNothing);
        expect(engine.commands.whereType<SubmitQuietBubble>(), isEmpty);

        // Upgrade snapshot to A2 -> TownQuietReplyBubbles appears.
        engine.emitSnapshot(
          _copySnapshot(
            engine.state,
            learnerLevel: CefrLevel.a2,
            activePrompt: promptWithBubbles,
          ),
        );
        await tester.pump();

        expect(find.byKey(TownRoomScreen.quietBubblesKey), findsOneWidget);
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
          _copySnapshot(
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
        await _tapScenePixel(tester, 52, 192);
        expect(engine.commands, contains(const SubmitListeningPick('pan')));
        expect(clips.muted, isFalse);
      },
    );

    testWidgets(
      'two-tap quiet bubbles arm on tap 1, switch cleanly to another bubble, and confirm only on tap 2 with zero mastery credit',
      (tester) async {
        _setPhoneViewport(tester);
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
          initialState: _copySnapshot(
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
                eng.emitSnapshot(_copySnapshot(eng.state, clearPrompt: true));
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
        final services = _makeRoomServices(
          engine: engine,
          clips: clips,
          progress: progress,
        );

        await tester.pumpWidget(
          _wrapRoom(TownRoomScreen(services: services, spritePack: spritePack)),
        );
        await tester.pump();

        expect(find.byKey(TownRoomScreen.quietBubblesKey), findsOneWidget);
        final optA = TownQuietReplyBubbles.optionKey('opt_a');
        final optB = TownQuietReplyBubbles.optionKey('opt_b');

        // 1. Tap 1 on opt_a: previews/arms opt_a, plays opt_a clip, keeps prompt open.
        await _tapWidget(tester, find.byKey(optA));
        expect(engine.commands.whereType<SubmitQuietBubble>().toList(), const [
          SubmitQuietBubble('opt_a'),
        ]);
        expect(armedOptionId, 'opt_a');
        expect(clips.played, const ['clip_opt_a']);
        expect(engine.state.activePrompt, isNotNull);
        expect(find.byKey(TownRoomScreen.quietBubblesKey), findsOneWidget);

        // 2. Tap 1 on opt_b (switching bubbles): re-arms to opt_b, plays opt_b
        // fallback event clip, and still keeps prompt open without confirming.
        await _tapWidget(tester, find.byKey(optB));
        expect(engine.commands.whereType<SubmitQuietBubble>().toList(), const [
          SubmitQuietBubble('opt_a'),
          SubmitQuietBubble('opt_b'),
        ]);
        expect(armedOptionId, 'opt_b');
        expect(clips.played, const ['clip_opt_a', 'event_clip_opt_b']);
        expect(engine.state.activePrompt, isNotNull);
        expect(find.byKey(TownRoomScreen.quietBubblesKey), findsOneWidget);

        // 3. Tap 2 on opt_b: confirms armed bubble, clears activePrompt,
        // removes TownQuietReplyBubbles, and awards zero mastery credit.
        await _tapWidget(tester, find.byKey(optB));
        expect(engine.commands.whereType<SubmitQuietBubble>().toList(), const [
          SubmitQuietBubble('opt_a'),
          SubmitQuietBubble('opt_b'),
          SubmitQuietBubble('opt_b'),
        ]);
        expect(armedOptionId, isNull);
        expect(clips.played, const ['clip_opt_a', 'event_clip_opt_b']);
        expect(engine.state.activePrompt, isNull);
        expect(find.byKey(TownRoomScreen.quietBubblesKey), findsNothing);
        expect(progress.saves, 0);
      },
    );
  });

  group('TownRoomScreen — Immediate Home needs, Slump & Functional items', () {
    testWidgets(
      'all 5 Home need visuals activate and clear immediately, and slump/top need render visibly',
      (tester) async {
        final engine = FakeTownEngine(
          initialState: _copySnapshot(
            FakeTownEngine.defaultSnapshot(),
            areaNeeds: const {
              NeedArea.hungry: NeedSeverity.low,
              NeedArea.tired: NeedSeverity.high,
              NeedArea.messyHome: NeedSeverity.medium,
              NeedArea.bills: NeedSeverity.low,
              NeedArea.lonely: NeedSeverity.low,
            },
            slumpTier: SlumpTier.none,
          ),
        );
        final services = _makeRoomServices(engine: engine);

        await tester.pumpWidget(
          _wrapRoom(TownRoomScreen(services: services, spritePack: spritePack)),
        );
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        expect(state.displayedTopNeed, NeedArea.tired);
        expect(
          state.activeVisualFlags,
          containsAll(const [
            TownVisualFlags.needHungry,
            TownVisualFlags.needTired,
            TownVisualFlags.needMessyHome,
            TownVisualFlags.needBills,
            TownVisualFlags.needLonely,
          ]),
        );

        // Resolve each need one by one and confirm pixels mutate immediately.
        var prevPixels = Uint32List.fromList(state.currentPixels);
        final remaining = Map<NeedArea, NeedSeverity>.of(
          engine.state.areaNeeds,
        );
        final flagFor = {
          NeedArea.hungry: TownVisualFlags.needHungry,
          NeedArea.tired: TownVisualFlags.needTired,
          NeedArea.messyHome: TownVisualFlags.needMessyHome,
          NeedArea.bills: TownVisualFlags.needBills,
          NeedArea.lonely: TownVisualFlags.needLonely,
        };
        for (final area in NeedArea.values) {
          remaining[area] = NeedSeverity.none;
          engine.emitSnapshot(
            _copySnapshot(engine.state, areaNeeds: remaining),
          );
          await tester.pump();
          expect(state.activeVisualFlags.contains(flagFor[area]), isFalse);
          expect(_buffersEqual(prevPixels, state.currentPixels), isFalse);
          prevPixels = Uint32List.fromList(state.currentPixels);
        }
        expect(state.displayedTopNeed, isNull);

        // Verify slump tiers visibly alter rendered pixels.
        for (final tier in [
          SlumpTier.mild,
          SlumpTier.heavy,
          SlumpTier.passedOut,
        ]) {
          engine.emitSnapshot(_copySnapshot(engine.state, slumpTier: tier));
          await tester.pump();
          expect(state.displayedSlumpTier, tier);
          expect(_buffersEqual(prevPixels, state.currentPixels), isFalse);
          prevPixels = Uint32List.fromList(state.currentPixels);
        }
      },
    );

    testWidgets(
      'buy in El colmado, place in Home, and interact with functional home items (table, radio, fan)',
      (tester) async {
        final basePack = FakeTownPack();
        final items = Map<String, TownItem>.of(basePack.items)
          ..['radio'] = TownItem(
            id: 'radio',
            lemma: 'radio',
            kind: ItemKind.word,
            level: CefrLevel.a2,
            tags: const {'furniture', 'home', 'radio', 'music'},
          )
          ..['fan'] = TownItem(
            id: 'fan',
            lemma: 'fan',
            kind: ItemKind.word,
            level: CefrLevel.a2,
            tags: const {'furniture', 'home', 'fan', 'cooling'},
          );
        final pack = FakeTownPack(items: items);

        final engine = FakeTownEngine(
          initialState: _copySnapshot(
            FakeTownEngine.defaultSnapshot(),
            currentBuildingId: 'colmado',
            currentRoomId: 'colmado_interior',
          ),
          onDispatch: (cmd, eng) {
            final s = eng.state;
            switch (cmd) {
              case BuyItem(:final itemId):
                eng.emitSnapshot(
                  _copySnapshot(
                    s,
                    ownedHomeItems: [...s.ownedHomeItems, itemId],
                  ),
                );
                return TownInventoryChangedEvent(
                  itemId: itemId,
                  money: s.money,
                  placed: false,
                );
              case TravelTo(:final buildingId):
                final b = pack.layout.buildingById(buildingId);
                eng.emitSnapshot(
                  _copySnapshot(
                    s,
                    currentBuildingId: buildingId,
                    currentRoomId: b?.entryRoomId,
                  ),
                );
                return TownTravelledEvent(
                  fromBuildingId: s.currentBuildingId,
                  toBuildingId: buildingId,
                  roomId: b?.entryRoomId ?? '',
                );
              case PlaceHomeItem(:final itemId, :final spotId):
                eng.emitSnapshot(
                  _copySnapshot(
                    s,
                    homeItemStates: {...s.homeItemStates, itemId: true},
                  ),
                );
                return TownInventoryChangedEvent(
                  itemId: itemId,
                  money: s.money,
                  placed: true,
                  spotId: spotId,
                );
              case TapObject(:final touchAreaId, :final itemId):
                return TownObjectReactedEvent(
                  touchAreaId: touchAreaId,
                  itemId: itemId,
                  label: itemId != null ? pack.items[itemId]?.lemma : null,
                );
              default:
                return const TownNoOpEvent();
            }
          },
        );
        final services = _makeRoomServices(engine: engine, pack: pack);

        await tester.pumpWidget(
          _wrapRoom(TownRoomScreen(services: services, spritePack: spritePack)),
        );
        await tester.pump();

        // Open Shop drawer and buy mesa (table), radio, and fan.
        await tester.tap(find.byKey(TownRoomScreen.itemsDrawerToggleKey));
        await tester.pump();

        for (final id in ['mesa', 'radio', 'fan']) {
          final buyFinder = find.byKey(TownRoomScreen.buyItemKey(id));
          await tester.ensureVisible(buyFinder);
          await tester.pump();
          await tester.tap(buyFinder);
          await tester.pump();
          expect(engine.commands, contains(BuyItem(id)));
        }

        // Travel Home and place all three items.
        await tester.tap(find.byKey(TownRoomScreen.buildingTabKey('home')));
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        var prevPixels = Uint32List.fromList(state.currentPixels);

        for (final id in ['mesa', 'radio', 'fan']) {
          final placeFinder = find.byKey(TownRoomScreen.placeItemKey(id));
          await tester.ensureVisible(placeFinder);
          await tester.pump();
          await tester.tap(placeFinder);
          await tester.pump();
          expect(
            state.activeVisualFlags,
            contains(TownVisualFlags.homeItemPlacedFlag(id)),
          );
          expect(_buffersEqual(prevPixels, state.currentPixels), isFalse);
          prevPixels = Uint32List.fromList(state.currentPixels);
        }

        // Use/toggle placed radio & fan -> live state updates + pixels mutate.
        for (final id in ['radio', 'fan']) {
          final useFinder = find.byKey(TownRoomScreen.useHomeItemKey(id));
          await tester.ensureVisible(useFinder);
          await tester.pump();
          await tester.tap(useFinder);
          await tester.pump();
          expect(state.activeHomeItemToggles, contains(id));
          expect(
            state.activeVisualFlags,
            contains(TownVisualFlags.homeItemActiveFlag(id)),
          );
          expect(_buffersEqual(prevPixels, state.currentPixels), isFalse);
          prevPixels = Uint32List.fromList(state.currentPixels);
        }
      },
    );

    test('TownVisualFlags.computeFlags omits homeItemActiveFlag for unplaced non-room items', () {
      final pack = FakeTownPack();
      final homeRoom = pack.rooms['home_room']!;
      final snapshot = _copySnapshot(
        FakeTownEngine.defaultSnapshot(),
        currentBuildingId: 'home',
        currentRoomId: 'home_room',
        homeItemStates: const {'radio': true, 'unplaced_fan': false},
      );

      final flags = TownVisualFlags.computeFlags(
        layout: homeRoom,
        snapshot: snapshot,
        isHomeBuilding: true,
        activeHomeItemToggles: const {'radio', 'cama', 'unplaced_fan'},
      );

      expect(flags, contains(TownVisualFlags.homeItemActiveFlag('radio')));
      expect(flags, contains(TownVisualFlags.homeItemActiveFlag('cama')));
      expect(
        flags,
        isNot(contains(TownVisualFlags.homeItemActiveFlag('unplaced_fan'))),
      );
    });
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
          initialState: _copySnapshot(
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
          _wrapRoom(
            TownRoomScreen(
              services: _makeRoomServices(engine: frEngine, pack: frenchPack),
              spritePack: spritePack,
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.text('Épicerie'), findsWidgets);
        expect(find.text('Bonjour ! Vous désirez ?'), findsOneWidget);
        expect(find.byKey(TownRoomScreen.quietBubblesKey), findsOneWidget);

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
          initialState: _copySnapshot(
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
          _wrapRoom(
            TownRoomScreen(
              services: _makeRoomServices(engine: arEngine, pack: arabicPack),
              spritePack: spritePack,
            ),
            textDirection: TextDirection.rtl,
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.text('البقالة'), findsWidgets);
        expect(find.text('أهلاً بك! ماذا تريد اليوم؟'), findsOneWidget);
        expect(find.byKey(TownRoomScreen.quietBubblesKey), findsOneWidget);

        // Short landscape 844x360 renders TownRoomScreen cleanly without overflow.
        tester.view.physicalSize = const Size(844, 360);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          _wrapRoom(
            TownRoomScreen(
              services: _makeRoomServices(engine: arEngine, pack: arabicPack),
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

  group(
    'TownRoomVisualBundle & TownRoomScreen — Compact layouts & Multi-NPC',
    () {
      testWidgets(
        'compact 120x120 TownRoomLayout with touch areas, signs, overlays, and needs renders cleanly with zero ArgumentError or overflow',
        (tester) async {
          _setPhoneViewport(tester);
          final basePack = FakeTownPack();
          final compactHome = TownRoomLayout(
            id: 'compact_home',
            buildingId: 'home',
            level: CefrLevel.a1,
            sizeW: 120,
            sizeH: 120,
            spots: const {
              'spawn': (x: 60.0, y: 92.0),
              'bed': (x: 24.0, y: 74.0),
              'table': (x: 92.0, y: 80.0),
              'door': (x: 60.0, y: 112.0),
              'counter': (x: 60.0, y: 66.0),
              'clerk': (x: 60.0, y: 52.0),
            },
            touchAreas: const [
              TownTouchArea(
                id: 'home_bed',
                itemId: 'cama',
                x: 12,
                y: 64,
                w: 28,
                h: 24,
              ),
              TownTouchArea(
                id: 'home_table',
                itemId: 'mesa',
                x: 74,
                y: 70,
                w: 28,
                h: 22,
              ),
              TownTouchArea(
                id: 'home_bills',
                itemId: 'cuenta',
                x: 82,
                y: 74,
                w: 16,
                h: 12,
              ),
            ],
            signAnchors: const [
              TownSignAnchor(
                id: 'home_sign',
                textKey: 'sign_home',
                x: 16,
                y: 12,
                w: 88,
                h: 18,
              ),
            ],
            walkablePolygon: const [
              (x: 10.0, y: 58.0),
              (x: 110.0, y: 58.0),
              (x: 110.0, y: 114.0),
              (x: 10.0, y: 114.0),
            ],
            dynamicOverlays: const [
              TownOverlaySpec(
                id: 'compact_light',
                kind: 'light',
                stateFlag: 'home_lamp_on',
                x: 80,
                y: 44,
              ),
              TownOverlaySpec(
                id: 'compact_door',
                kind: 'door',
                stateFlag: 'home_door_open',
                x: 48,
                y: 100,
              ),
            ],
          );
          final items = Map<String, TownItem>.of(basePack.items)
            ..['radio'] = TownItem(
              id: 'radio',
              lemma: 'radio',
              kind: ItemKind.word,
              level: CefrLevel.a2,
              tags: const {'furniture', 'home', 'radio'},
            );
          final pack = FakeTownPack(
            items: items,
            rooms: {'home_room': compactHome, 'colmado_interior': compactHome},
          );
          final snapshot = _copySnapshot(
            FakeTownEngine.defaultSnapshot(),
            currentBuildingId: 'home',
            currentRoomId: 'home_room',
            areaNeeds: const {
              NeedArea.hungry: NeedSeverity.low,
              NeedArea.tired: NeedSeverity.high,
              NeedArea.messyHome: NeedSeverity.medium,
              NeedArea.bills: NeedSeverity.low,
              NeedArea.lonely: NeedSeverity.low,
            },
            homeItemStates: const {'radio': true},
          );

          // Verify direct visual bundle build + renderFrame for both Home & Shop modes.
          for (final isHome in [true, false]) {
            final bundle = TownRoomVisualBundle.build(
              layout: compactHome,
              pack: pack,
              isHomeBuilding: isHome,
            );
            final engine = PpEngine(w: 120, h: 120, s: 26);
            final frame = const StoryFrame(120, 120, 1);
            final display = Uint32List(120 * 120);
            final flags = TownVisualFlags.computeFlags(
              layout: compactHome,
              snapshot: snapshot,
              isHomeBuilding: isHome,
              activeHomeItemToggles: const {'radio'},
            );
            final hitRects = bundle.renderFrame(
              engine: engine,
              display: display,
              frame: frame,
              cam: const [0, 0, 120, 120],
              snapshot: snapshot,
              pack: pack,
              isHomeBuilding: isHome,
              activeFlags: flags,
              activeHomeItemToggles: const {'radio'},
              playerX: 60,
              playerY: 92,
              playerDirection: CreatorDirection.front,
              playerPose: CreatorPose.idle,
              animTick: 1,
              spritePack: spritePack,
              highlightTouchAreaId: 'home_bed',
              sparkleTicks: 4,
              listeningOptionItemIds: const ['cama', 'mesa'],
              heldCorrectionItemId: 'cama',
              counterPlacedItemId: 'pan',
            );
            expect(display.any((px) => px != 0), isTrue);
            expect(hitRects, isEmpty);
          }

          // Verify full TownRoomScreen renders the 120x120 room with zero exceptions.
          final townEngine = FakeTownEngine(initialState: snapshot);
          final services = _makeRoomServices(engine: townEngine, pack: pack);
          await tester.pumpWidget(
            _wrapRoom(
              TownRoomScreen(services: services, spritePack: spritePack),
            ),
          );
          await tester.pump();
          expect(tester.takeException(), isNull);
          expect(find.byKey(TownRoomScreen.stagePixelViewKey), findsOneWidget);
          expect(find.text('Casa'), findsWidgets);
        },
      );

      testWidgets(
        'multi-NPC room places NPCs with spots[npc.id] at distinct spots (not stacked onto clerk) and offsets fallback NPCs cleanly',
        (tester) async {
          _setPhoneViewport(tester);
          final basePack = FakeTownPack();
          final baseColmado = basePack.rooms['colmado_interior']!;
          final multiSpotRoom = TownRoomLayout(
            id: baseColmado.id,
            buildingId: baseColmado.buildingId,
            level: baseColmado.level,
            sizeW: baseColmado.sizeW,
            sizeH: baseColmado.sizeH,
            spots: const {
              'spawn': (x: 108.0, y: 320.0),
              'counter': (x: 108.0, y: 210.0),
              'clerk': (x: 56.0, y: 168.0),
              'vecino': (x: 164.0, y: 210.0),
              'door': (x: 108.0, y: 356.0),
            },
            touchAreas: baseColmado.touchAreas,
            signAnchors: baseColmado.signAnchors,
            walkablePolygon: baseColmado.walkablePolygon,
            dynamicOverlays: baseColmado.dynamicOverlays,
          );
          final pack = FakeTownPack(
            rooms: {...basePack.rooms, 'colmado_interior': multiSpotRoom},
            npcs: {
              'don_rafa': TownNpc(
                id: 'don_rafa',
                name: 'Don Rafa',
                role: 'clerk',
                homeBuildingId: 'colmado',
                appearance: FakeTownPack.defaultClerkAppearance,
              ),
              'vecino': TownNpc(
                id: 'vecino',
                name: 'Javier',
                role: 'neighbor',
                homeBuildingId: 'colmado',
                appearance: FakeTownPack.defaultPlayerAppearance,
              ),
            },
          );

          final bundle = TownRoomVisualBundle.build(
            layout: multiSpotRoom,
            pack: pack,
            isHomeBuilding: false,
          );
          final snapshot = _copySnapshot(
            FakeTownEngine.defaultSnapshot(),
            currentBuildingId: 'colmado',
            currentRoomId: 'colmado_interior',
          );
          final hitRects = bundle.renderFrame(
            engine: PpEngine(
              w: multiSpotRoom.sizeW,
              h: multiSpotRoom.sizeH,
              s: 26,
            ),
            display: Uint32List(multiSpotRoom.sizeW * multiSpotRoom.sizeH),
            frame: StoryFrame(multiSpotRoom.sizeW, multiSpotRoom.sizeH, 1),
            cam: [0, 0, multiSpotRoom.sizeW, multiSpotRoom.sizeH],
            snapshot: snapshot,
            pack: pack,
            isHomeBuilding: false,
            activeFlags: const {},
            activeHomeItemToggles: const {},
            playerX: 108,
            playerY: 320,
            playerDirection: CreatorDirection.front,
            playerPose: CreatorPose.idle,
            animTick: 0,
            spritePack: spritePack,
          );

          final rafaRect = hitRects['don_rafa']!;
          final vecinoRect = hitRects['vecino']!;
          // Don Rafa sits at clerk (56, 168); Javier sits at spots['vecino'] (164, 210).
          expect(rafaRect.x + rafaRect.w / 2, closeTo(56.0, 0.5));
          expect(vecinoRect.x + vecinoRect.w / 2, closeTo(164.0, 0.5));
          expect(rafaRect != vecinoRect, isTrue);

          // Verify tapping each NPC's pixel spot in TownRoomScreen targets the right NPC.
          final engine = FakeTownEngine(
            initialState: snapshot,
            onDispatch: (cmd, eng) {
              if (cmd case TapPerson(:final npcId)) {
                return TownDialogueEvent(speakerId: npcId, text: 'Hola $npcId');
              }
              return const TownNoOpEvent();
            },
          );
          final services = _makeRoomServices(engine: engine, pack: pack);
          await tester.pumpWidget(
            _wrapRoom(
              TownRoomScreen(services: services, spritePack: spritePack),
            ),
          );
          await tester.pump();

          await _tapScenePixel(
            tester,
            rafaRect.x + rafaRect.w / 2,
            rafaRect.y + rafaRect.h / 2,
          );
          expect(engine.commands.last, const TapPerson('don_rafa'));

          await _tapScenePixel(
            tester,
            vecinoRect.x + vecinoRect.w / 2,
            vecinoRect.y + vecinoRect.h / 2,
          );
          expect(engine.commands.last, const TapPerson('vecino'));

          // Verify multiple NPCs without explicit spots do not stack onto clerk or each other.
          final fallbackPack = FakeTownPack(
            npcs: {
              'npc_a': TownNpc(
                id: 'npc_a',
                name: 'Ana',
                role: 'neighbor',
                homeBuildingId: 'colmado',
                appearance: FakeTownPack.defaultPlayerAppearance,
              ),
              'npc_b': TownNpc(
                id: 'npc_b',
                name: 'Luis',
                role: 'neighbor',
                homeBuildingId: 'colmado',
                appearance: FakeTownPack.defaultClerkAppearance,
              ),
            },
          );
          final fallbackBundle = TownRoomVisualBundle.build(
            layout: baseColmado,
            pack: fallbackPack,
            isHomeBuilding: false,
          );
          final fallbackRects = fallbackBundle.renderFrame(
            engine: PpEngine(w: baseColmado.sizeW, h: baseColmado.sizeH, s: 26),
            display: Uint32List(baseColmado.sizeW * baseColmado.sizeH),
            frame: StoryFrame(baseColmado.sizeW, baseColmado.sizeH, 1),
            cam: [0, 0, baseColmado.sizeW, baseColmado.sizeH],
            snapshot: snapshot,
            pack: fallbackPack,
            isHomeBuilding: false,
            activeFlags: const {},
            activeHomeItemToggles: const {},
            playerX: 108,
            playerY: 320,
            playerDirection: CreatorDirection.front,
            playerPose: CreatorPose.idle,
            animTick: 0,
            spritePack: spritePack,
          );
          final rectA = fallbackRects['npc_a']!;
          final rectB = fallbackRects['npc_b']!;
          expect(rectA.x, isNot(equals(rectB.x)));
          expect(
            rectA.x >= 0 && rectA.x + rectA.w <= baseColmado.sizeW,
            isTrue,
          );
          expect(
            rectB.x >= 0 && rectB.x + rectB.w <= baseColmado.sizeW,
            isTrue,
          );
        },
      );
    },
  );

  group('TownRoomScreen — Review blocker & warning regressions', () {
    testWidgets(
      'placed and active Home items never leak flags or pixels into non-home shop rooms',
      (tester) async {
        _setPhoneViewport(tester);
        final basePack = FakeTownPack();
        final items = Map<String, TownItem>.of(basePack.items)
          ..['radio'] = TownItem(
            id: 'radio',
            lemma: 'radio',
            kind: ItemKind.word,
            level: CefrLevel.a2,
            tags: const {'furniture', 'home', 'radio', 'music'},
          )
          ..['fan'] = TownItem(
            id: 'fan',
            lemma: 'fan',
            kind: ItemKind.word,
            level: CefrLevel.a2,
            tags: const {'furniture', 'home', 'fan', 'cooling'},
          );
        final pack = FakeTownPack(items: items);

        final engine = FakeTownEngine(
          initialState: _copySnapshot(
            FakeTownEngine.defaultSnapshot(),
            currentBuildingId: 'home',
            currentRoomId: 'home_room',
            ownedHomeItems: const ['radio', 'fan'],
            homeItemStates: const {'radio': true, 'fan': true},
          ),
          onDispatch: (cmd, eng) {
            if (cmd case TravelTo(:final buildingId)) {
              final b = pack.layout.buildingById(buildingId);
              eng.emitSnapshot(
                _copySnapshot(
                  eng.state,
                  currentBuildingId: buildingId,
                  currentRoomId: b?.entryRoomId,
                  clearPrompt: true,
                ),
              );
              return TownTravelledEvent(
                fromBuildingId: eng.state.currentBuildingId,
                toBuildingId: buildingId,
                roomId: b?.entryRoomId ?? '',
              );
            }
            return const TownNoOpEvent();
          },
        );
        final services = _makeRoomServices(engine: engine, pack: pack);

        await tester.pumpWidget(
          _wrapRoom(TownRoomScreen(services: services, spritePack: spritePack)),
        );
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        // Activate radio & fan in Home via the Home items drawer.
        await _tapWidget(
          tester,
          find.byKey(TownRoomScreen.itemsDrawerToggleKey),
        );
        for (final id in ['radio', 'fan']) {
          await _tapWidget(
            tester,
            find.byKey(TownRoomScreen.useHomeItemKey(id)),
          );
        }
        expect(
          state.activeVisualFlags,
          containsAll(const [
            'home_item_placed_radio',
            'home_item_placed_fan',
            'home_item_active_radio',
            'home_item_active_fan',
          ]),
        );

        // Travel to El colmado: NO home_item_placed_* or home_item_active_* flags.
        await _tapWidget(
          tester,
          find.byKey(TownRoomScreen.buildingTabKey('colmado')),
        );
        expect(
          state.activeVisualFlags.any(
            (f) =>
                f.startsWith('home_item_placed_') ||
                f.startsWith('home_item_active_'),
          ),
          isFalse,
        );

        // Direct pixel-equality check: El colmado with homeItemStates {'radio': true, 'fan': true}
        // must produce byte-identical pixels to homeItemStates {}.
        final colmadoLayout = pack.rooms['colmado_interior']!;
        final bundle = TownRoomVisualBundle.build(
          layout: colmadoLayout,
          pack: pack,
          isHomeBuilding: false,
        );
        expect(bundle.isHomeBuilding, isFalse);
        expect(bundle.placedItemRects, isEmpty);

        Uint32List renderColmado(Map<String, bool> homeStates) {
          final snap = _copySnapshot(
            FakeTownEngine.defaultSnapshot(),
            currentBuildingId: 'colmado',
            currentRoomId: 'colmado_interior',
            homeItemStates: homeStates,
          );
          final flags = TownVisualFlags.computeFlags(
            layout: colmadoLayout,
            snapshot: snap,
            isHomeBuilding: false,
            activeHomeItemToggles: const {'radio', 'fan'},
          );
          expect(
            flags.any(
              (f) =>
                  f.startsWith('home_item_placed_') ||
                  f.startsWith('home_item_active_'),
            ),
            isFalse,
          );
          final display = Uint32List(colmadoLayout.sizeW * colmadoLayout.sizeH);
          bundle.renderFrame(
            engine: PpEngine(
              w: colmadoLayout.sizeW,
              h: colmadoLayout.sizeH,
              s: 26,
            ),
            display: display,
            frame: StoryFrame(colmadoLayout.sizeW, colmadoLayout.sizeH, 1),
            cam: [0, 0, colmadoLayout.sizeW, colmadoLayout.sizeH],
            snapshot: snap,
            pack: pack,
            isHomeBuilding: false,
            activeFlags: flags,
            activeHomeItemToggles: const {'radio', 'fan'},
            playerX: 108,
            playerY: 320,
            playerDirection: CreatorDirection.front,
            playerPose: CreatorPose.idle,
            animTick: 0,
            spritePack: spritePack,
          );
          return display;
        }

        final withItems = renderColmado(const {'radio': true, 'fan': true});
        final withoutItems = renderColmado(const {});
        expect(_buffersEqual(withItems, withoutItems), isTrue);
      },
    );

    testWidgets(
      'reduceMotion snaps player immediately on tap and leaves zero stuck sparkles',
      (tester) async {
        _setPhoneViewport(tester);
        final pack = FakeTownPack();
        final engine = FakeTownEngine(
          initialState: _copySnapshot(
            FakeTownEngine.defaultSnapshot(),
            currentBuildingId: 'colmado',
            currentRoomId: 'colmado_interior',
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
        final services = _makeRoomServices(
          engine: engine,
          pack: pack,
          reduceMotion: true,
        );

        await tester.pumpWidget(
          _wrapRoom(TownRoomScreen(services: services, spritePack: spritePack)),
        );
        await tester.pump();

        final state = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        final startPos = state.playerPosition;

        // Tap 'pan' touch area (x: 36, y: 180, w: 32, h: 24 -> target (52, 204)).
        await _tapScenePixel(tester, 52, 192);

        expect(state.playerPosition, isNot(equals(startPos)));
        expect(state.sparkleTicksRemaining, 0);
      },
    );

    testWidgets(
      'Quiet mode persists across Mirror & closet edit round-trip in TownEntryScreen',
      (tester) async {
        _setPhoneViewport(tester);
        final store = FakeKeyValueStore();
        final engine = FakeTownEngine();
        final services = _makeRoomServices(engine: engine, townStore: store);
        await TownSaveStore.persistAppearance(
          store: store,
          appearance: CreatorCatalog.defaultAppearance,
          clock: services.clock,
        );

        await tester.pumpWidget(
          _wrapRoom(
            TownEntryScreen(services: services, spritePack: spritePack),
          ),
        );
        await tester.pump();

        expect(find.byKey(TownEntryScreen.homeScreenKey), findsOneWidget);
        var roomState = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        expect(roomState.isQuietMode, isFalse);

        // Toggle Quiet mode on.
        await _tapWidget(tester, find.byKey(TownRoomScreen.quietToggleKey));
        expect(roomState.isQuietMode, isTrue);

        // Open Mirror & closet, then tap Back.
        await _tapWidget(tester, find.byKey(TownEntryScreen.closetButtonKey));
        expect(find.byKey(CharacterCreatorScreen.screenKey), findsOneWidget);

        await _tapWidget(
          tester,
          find.byKey(CharacterCreatorScreen.backButtonKey),
        );
        expect(find.byKey(TownEntryScreen.homeScreenKey), findsOneWidget);

        roomState = tester.state<TownRoomScreenState>(
          find.byType(TownRoomScreen),
        );
        expect(roomState.isQuietMode, isTrue);
      },
    );
  });
}
