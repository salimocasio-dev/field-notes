import 'dart:async';
import 'dart:io';

import 'package:coqui_content/coqui_content.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/coqui_progress.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:coqui_world/coqui_world.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final class _MemKv implements KeyValueStore {
  final Map<String, String> _values = {};

  @override
  String? read(String key) => _values[key];

  @override
  Future<void> write(String key, String value) async {
    _values[key] = value;
  }
}

final class _FakeClock implements Clock {
  _FakeClock(this._nowMs);

  final int _nowMs;

  @override
  int nowMs() => _nowMs;
}

Directory _findRepoRoot() {
  var dir = Directory.current.absolute;
  while (true) {
    final marker = File('${dir.path}/content/town/fr/manifest.json');
    if (marker.existsSync()) {
      return dir;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError(
        'Could not locate content/town/fr/manifest.json from ${Directory.current.path}',
      );
    }
    dir = parent;
  }
}

Future<void> _loadFonts(Directory repoRoot) async {
  final uiDir = '${repoRoot.path}/coqui/packages/core/coqui_ui';
  for (final entry in nocheFontFiles.entries) {
    for (final prefix in ['', 'packages/coqui_ui/']) {
      final loader = FontLoader('$prefix${entry.key}');
      for (final relPath in entry.value.values) {
        final file = File('$uiDir/$relPath');
        if (file.existsSync()) {
          loader.addFont(
            Future.value(ByteData.sublistView(file.readAsBytesSync())),
          );
        }
      }
      await loader.load();
    }
  }
}

class _FrenchTownHarness extends StatefulWidget {
  const _FrenchTownHarness({
    required this.pack,
    required this.engine,
    required this.onEvent,
  });

  final LoadedTownPack pack;
  final TownWorldEngine engine;
  final ValueChanged<TownEvent> onEvent;

  @override
  State<_FrenchTownHarness> createState() => _FrenchTownHarnessState();
}

class _FrenchTownHarnessState extends State<_FrenchTownHarness> {
  TownEvent? _lastEvent;
  StreamSubscription<TownSnapshot>? _sub;

  @override
  void initState() {
    super.initState();
    _sub = widget.engine.changes.listen((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  void _dispatch(TownCommand cmd) {
    final ev = widget.engine.dispatch(cmd);
    widget.onEvent(ev);
    setState(() {
      _lastEvent = ev;
    });
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = widget.engine.state;
    final room = widget.pack.rooms[snapshot.currentRoomId]!;
    final prompt = snapshot.activePrompt;

    return Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(
          size: Size(390, 844),
          devicePixelRatio: 1,
          disableAnimations: true,
        ),
        child: Material(
          color: NocheColors.ground,
          child: SizedBox(
            width: 390,
            height: 844,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 300,
                  child: TownSignOverlay(
                    sceneWidth: room.sizeW,
                    sceneHeight: room.sizeH,
                    signs: [
                      for (final anchor in room.signAnchors)
                        if (widget.pack.signs[anchor.textKey] case final text?)
                          TownSignPlacement(
                            id: anchor.id,
                            text: text,
                            x: anchor.x,
                            y: anchor.y,
                            w: anchor.w,
                            h: anchor.h,
                          ),
                    ],
                    textDirection: widget.pack.language.uiTextDirection,
                    script: widget.pack.language.script,
                    locale: const Locale('fr', 'FR'),
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: NocheColors.panel),
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      TownNeedBadge.forKind(
                        kind: NeedArea.hungry.uiNeedKind,
                        level: NeedSeverity.medium.uiNeedLevel,
                      ),
                      TextButton(
                        key: const ValueKey('btn_tap_clock'),
                        onPressed: () =>
                            _dispatch(const TapObject('ta_home_clock')),
                        child: Text(
                          'clock',
                          style: NocheType.forScript(
                            NocheType.bodySmall,
                            widget.pack.language.script,
                          ),
                        ),
                      ),
                      TextButton(
                        key: const ValueKey('btn_travel_shop'),
                        onPressed: () =>
                            _dispatch(const TravelTo('corner_shop')),
                        child: Text(
                          'shop',
                          style: NocheType.forScript(
                            NocheType.bodySmall,
                            widget.pack.language.script,
                          ),
                        ),
                      ),
                      TextButton(
                        key: const ValueKey('btn_travel_home'),
                        onPressed: () => _dispatch(const TravelTo('home')),
                        child: Text(
                          'home',
                          style: NocheType.forScript(
                            NocheType.bodySmall,
                            widget.pack.language.script,
                          ),
                        ),
                      ),
                      TextButton(
                        key: const ValueKey('btn_sleep'),
                        onPressed: () => _dispatch(const SleepAtHome()),
                        child: Text(
                          'sleep',
                          style: NocheType.forScript(
                            NocheType.bodySmall,
                            widget.pack.language.script,
                          ),
                        ),
                      ),
                      TextButton(
                        key: const ValueKey('btn_speak_jam'),
                        onPressed: () => _dispatch(
                          SubmitSpeech(
                            SpeechResult(
                              alternatives: const ['de la confiture'],
                              confidence: 0.95,
                            ),
                          ),
                        ),
                        child: Text(
                          'speak_jam',
                          style: NocheType.forScript(
                            NocheType.bodySmall,
                            widget.pack.language.script,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (prompt != null && prompt.kind == TownPromptKind.listening)
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final opt in prompt.options)
                          TextButton(
                            key: ValueKey('listen_${opt.id}'),
                            onPressed: () => _dispatch(
                              SubmitListeningPick(opt.itemId ?? opt.id),
                            ),
                            child: Text(
                              opt.label,
                              style: NocheType.forScript(
                                NocheType.body,
                                widget.pack.language.script,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                if (prompt != null &&
                    prompt.kind == TownPromptKind.quietChoice &&
                    prompt.options.length >= 2)
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: TownQuietReplyBubbles.controlled(
                      choices: [
                        for (final opt in prompt.options)
                          TownQuietReplyChoice(
                            id: opt.id,
                            text: opt.label,
                            clipId: opt.clipId,
                          ),
                      ],
                      previewedId: widget.engine.armedQuietBubbleOptionId,
                      textDirection: widget.pack.language.uiTextDirection,
                      script: widget.pack.language.script,
                      locale: const Locale('fr', 'FR'),
                      onPreview: (c) => _dispatch(SubmitQuietBubble(c.id)),
                      onConfirm: (c) => _dispatch(SubmitQuietBubble(c.id)),
                    ),
                  ),
                if (_lastEvent case TownSpeechOutcomeEvent(
                  :final responseText?,
                ))
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(
                      responseText,
                      key: const ValueKey('speech_response'),
                      style: NocheType.forScript(
                        NocheType.body,
                        widget.pack.language.script,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

void main() {
  late Directory repoRoot;
  late LoadedTownPack pack;

  setUpAll(() async {
    repoRoot = _findRepoRoot();
    await _loadFonts(repoRoot);
    Future<String> diskFetch(String path) async =>
        File('${repoRoot.path}/$path').readAsString();
    pack = await TownPackLoader(diskFetch, basePath: 'content/town').load('fr');
  });

  testWidgets(
    'French proof-pack signs, free tap, listening, speaking, quiet bubbles, and sleep',
    (tester) async {
      final clock = _FakeClock(
        DateTime.utc(2026, 12, 2, 9, 0).millisecondsSinceEpoch,
      );
      final progress = PalabrasStore(_MemKv(), clock, language: pack.language);
      String progressKeyFor(String itemId) => pack.items[itemId]!.progressKey;
      const quietOptions = <TownPromptOption>[
        TownPromptOption(
          id: 'rule_quiet_shop_partitive',
          label: 'Je voudrais du pain et de la confiture, s\'il vous plaît.',
          clipId: 'fr_quiet_partitive',
        ),
        TownPromptOption(
          id: 'rule_quiet_shop_elision',
          label: 'Je prends de l\'eau et une orange, s\'il vous plaît.',
          clipId: 'fr_quiet_elision',
        ),
      ];
      final engine = TownWorldEngine(
        pack: pack,
        progress: progress,
        clock: clock,
        rng: Mulberry32(542),
        interactionConfig: const TownInteractionConfig(
          quietReplyOptionsBySpeaker: {'epicier': quietOptions},
        ),
      );

      final events = <TownEvent>[];
      await tester.pumpWidget(
        _FrenchTownHarness(pack: pack, engine: engine, onEvent: events.add),
      );
      expect(tester.takeException(), isNull);

      // 1. Crisp sign rendering at Home ("Chez moi").
      final homeSignFinder = find.descendant(
        of: find.byType(TownSignOverlay),
        matching: find.text('Chez moi'),
      );
      expect(homeSignFinder, findsOneWidget);
      final homeSignText = tester.widget<Text>(homeSignFinder);
      expect(homeSignText.textDirection, TextDirection.ltr);
      final homeRect = tester.getRect(homeSignFinder);
      expect(homeRect.width, greaterThan(0));
      expect(homeRect.height, greaterThan(0));
      expect(find.byType(TownNeedBadge), findsOneWidget);

      // 2. Free tap at Home: triggers TownObjectReactedEvent with zero progress.
      await tester.tap(find.byKey(const ValueKey('btn_tap_clock')));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(events.last, isA<TownObjectReactedEvent>());
      expect((events.last as TownObjectReactedEvent).itemId, 'item_clock');
      expect(progress.isMet(progressKeyFor('item_clock')), isFalse);

      // 3. Travel to Corner Shop & verify crisp accented/elided signs.
      await tester.tap(find.byKey(const ValueKey('btn_travel_shop')));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(engine.state.currentBuildingId, 'corner_shop');

      for (final signTextStr in const ["L'Épicerie du Coin", 'Frais du jour']) {
        final signFinder = find.descendant(
          of: find.byType(TownSignOverlay),
          matching: find.text(signTextStr),
        );
        expect(signFinder, findsOneWidget);
        final signWidget = tester.widget<Text>(signFinder);
        expect(signWidget.textDirection, TextDirection.ltr);
        expect(
          signWidget.style?.fontFamily,
          NocheType.forScript(NocheType.rowTitle, 'Latn').fontFamily,
        );
        final rect = tester.getRect(signFinder);
        expect(rect.width, greaterThan(0));
        expect(rect.height, greaterThan(0));
      }

      // 4. Listening interaction in UI for item_water ("eau").
      engine.startListeningChallenge(
        targetWordId: 'item_water',
        speakerId: 'epicier',
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const ValueKey('listen_item_water')));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(events.last, isA<TownListeningOutcomeEvent>());
      expect((events.last as TownListeningOutcomeEvent).correct, isTrue);
      expect(engine.state.activePrompt, isNull);
      expect(progress.isMet(progressKeyFor('item_water')), isTrue);
      expect(progress.word(progressKeyFor('item_water'))?.ear.bien, 1);
      expect(progress.isMet('item_water'), isFalse);

      // 5. Speaking interaction in UI for item_jam ("de la confiture").
      engine.startSpeakingChallenge(
        targetWordId: 'item_jam',
        speakerId: 'epicier',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('btn_speak_jam')));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(events.last, isA<TownSpeechOutcomeEvent>());
      final speechOutcome = events.last as TownSpeechOutcomeEvent;
      expect(speechOutcome.kind, TownSpeechOutcomeKind.accepted);
      expect(speechOutcome.responseText, 'Parfait ! Voici la confiture.');
      expect(find.text('Parfait ! Voici la confiture.'), findsOneWidget);
      expect(progress.word(progressKeyFor('item_jam'))?.mouth.bien, 1);
      expect(progress.isMet('item_jam'), isFalse);

      // 6. Quiet-mode French bubbles (two-tap preview -> select, zero credit).
      progress.presume(const [], const [], const [], cefr: 'a2');
      engine.setQuietMode(true);
      engine.dispatch(const TapPerson('epicier'));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byType(TownQuietReplyBubbles), findsOneWidget);
      final wordsBeforeQuiet = progress.words.length;

      final firstBubble = find.byKey(
        TownQuietReplyBubbles.optionKey('rule_quiet_shop_partitive'),
      );
      await tester.tap(firstBubble);
      await tester.pump();
      expect(engine.armedQuietBubbleOptionId, 'rule_quiet_shop_partitive');
      expect(engine.state.activePrompt, isNotNull);

      await tester.tap(firstBubble);
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(events.last, isA<TownQuietReplyEvent>());
      expect(engine.state.activePrompt, isNull);
      expect(progress.words.length, wordsBeforeQuiet);
      expect(progress.isMet('rule_quiet_shop_partitive'), isFalse);

      // 7. Travel Home & Sleep in UI.
      await tester.tap(find.byKey(const ValueKey('btn_travel_home')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('btn_sleep')));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(engine.state.townDay, 2);
      expect(find.text('Chez moi'), findsOneWidget);
    },
  );
}
