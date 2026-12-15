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
    final marker = File('${dir.path}/content/town/ar/manifest.json');
    if (marker.existsSync()) {
      return dir;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError(
        'Could not locate content/town/ar/manifest.json from ${Directory.current.path}',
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

class _ArabicTownHarness extends StatefulWidget {
  const _ArabicTownHarness({
    required this.pack,
    required this.engine,
    required this.onEvent,
  });

  final LoadedTownPack pack;
  final TownWorldEngine engine;
  final ValueChanged<TownEvent> onEvent;

  @override
  State<_ArabicTownHarness> createState() => _ArabicTownHarnessState();
}

class _ArabicTownHarnessState extends State<_ArabicTownHarness> {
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
      textDirection: TextDirection.rtl,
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
                    locale: const Locale('ar'),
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
                        key: const ValueKey('btn_tap_window'),
                        onPressed: () =>
                            _dispatch(const TapObject('ta_home_window')),
                        child: Text(
                          'window',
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
                        key: const ValueKey('btn_speak_apple_dual'),
                        onPressed: () => _dispatch(
                          SubmitSpeech(
                            SpeechResult(
                              alternatives: const ['تفاحتان'],
                              confidence: 0.95,
                            ),
                          ),
                        ),
                        child: Text(
                          'speak_apple_dual',
                          style: NocheType.forScript(
                            NocheType.bodySmall,
                            widget.pack.language.script,
                          ),
                        ),
                      ),
                      TextButton(
                        key: const ValueKey('btn_speak_apple_3'),
                        onPressed: () => _dispatch(
                          SubmitSpeech(
                            SpeechResult(
                              alternatives: const ['٣ تفاحات'],
                              confidence: 0.95,
                            ),
                          ),
                        ),
                        child: Text(
                          'speak_apple_3',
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
                              textDirection: TextDirection.rtl,
                              locale: const Locale('ar'),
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
                      locale: const Locale('ar'),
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
                      textDirection: TextDirection.rtl,
                      locale: const Locale('ar'),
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
    pack = await TownPackLoader(diskFetch, basePath: 'content/town').load('ar');
  });

  testWidgets(
    'Arabic RTL proof-pack signs, non-mirrored anchors, free tap, listening, speaking, RTL quiet bubbles, and sleep',
    (tester) async {
      NocheType.unbundledScripts.clear();
      final clock = _FakeClock(
        DateTime.utc(2026, 12, 2, 9, 0).millisecondsSinceEpoch,
      );
      final progress = PalabrasStore(_MemKv(), clock, language: pack.language);
      String progressKeyFor(String itemId) => pack.items[itemId]!.progressKey;
      const quietOptions = <TownPromptOption>[
        TownPromptOption(
          id: 'rule_quiet_shop_staples',
          label: 'أريد خبزاً وحليباً من فضلك.',
          clipId: 'ar_quiet_staples',
        ),
        TownPromptOption(
          id: 'rule_quiet_shop_fruit',
          label: 'أريد تفاحتين وكوب شاي من فضلك.',
          clipId: 'ar_quiet_fruit',
        ),
      ];
      final engine = TownWorldEngine(
        pack: pack,
        progress: progress,
        clock: clock,
        rng: Mulberry32(543),
        interactionConfig: const TownInteractionConfig(
          quietReplyOptionsBySpeaker: {'baqqal': quietOptions},
        ),
      );

      final events = <TownEvent>[];
      await tester.pumpWidget(
        _ArabicTownHarness(pack: pack, engine: engine, onEvent: events.add),
      );
      expect(tester.takeException(), isNull);
      expect(NocheType.unbundledScripts.contains('Arab'), isFalse);

      final expectedArabicFont = NocheType.forScript(
        NocheType.rowTitle,
        'Arab',
      ).fontFamily;
      expect(expectedArabicFont, 'packages/coqui_ui/$nocheFontNotoSansArabic');

      // 1. Home sign ("البيت") renders RTL with Noto Sans Arabic and non-zero Rect.
      final homeSignFinder = find.descendant(
        of: find.byType(TownSignOverlay),
        matching: find.text('البيت'),
      );
      expect(homeSignFinder, findsOneWidget);
      final homeSignText = tester.widget<Text>(homeSignFinder);
      expect(homeSignText.textDirection, TextDirection.rtl);
      expect(homeSignText.style?.fontFamily, expectedArabicFont);
      final homeRect = tester.getRect(homeSignFinder);
      expect(homeRect.width, greaterThan(0));
      expect(homeRect.height, greaterThan(0));
      expect(find.byType(TownNeedBadge), findsOneWidget);

      // 2. Free tap at Home (item_window): triggers TownObjectReactedEvent with zero progress.
      await tester.tap(find.byKey(const ValueKey('btn_tap_window')));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(events.last, isA<TownObjectReactedEvent>());
      expect((events.last as TownObjectReactedEvent).itemId, 'item_window');
      expect(progress.isMet(progressKeyFor('item_window')), isFalse);

      // 3. Travel to Corner Shop & verify RTL signs + non-mirrored physical anchor coordinates.
      await tester.tap(find.byKey(const ValueKey('btn_travel_shop')));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(engine.state.currentBuildingId, 'corner_shop');

      final shopRoom = pack.rooms['corner_shop_interior']!;
      final overlayRect = tester.getRect(find.byType(TownSignOverlay));
      for (final anchor in shopRoom.signAnchors) {
        final signTextStr = pack.signs[anchor.textKey]!;
        final signFinder = find.descendant(
          of: find.byType(TownSignOverlay),
          matching: find.text(signTextStr),
        );
        expect(signFinder, findsOneWidget);
        final signWidget = tester.widget<Text>(signFinder);
        expect(signWidget.textDirection, TextDirection.rtl);
        expect(signWidget.style?.fontFamily, expectedArabicFont);
        final rect = tester.getRect(signFinder);
        expect(rect.width, greaterThan(0));
        expect(rect.height, greaterThan(0));

        // Verify physical scene anchor coordinates are NOT mirrored in RTL.
        final expectedSceneRect = townSignRectFor(
          x: anchor.x,
          y: anchor.y,
          w: anchor.w,
          h: anchor.h,
          sceneWidth: shopRoom.sizeW,
          sceneHeight: shopRoom.sizeH,
          viewportSize: overlayRect.size,
        );
        expect(
          rect.center.dx,
          closeTo(overlayRect.left + expectedSceneRect.center.dx, 1.0),
        );
        expect(
          rect.center.dy,
          closeTo(overlayRect.top + expectedSceneRect.center.dy, 1.0),
        );
      }
      expect(NocheType.unbundledScripts.contains('Arab'), isFalse);

      // 4. Listening interaction in UI for item_water.
      engine.startListeningChallenge(
        targetWordId: 'item_water',
        speakerId: 'baqqal',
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

      // 5. Speaking interaction in UI for item_apple ("تفاحتان" + "٣ تفاحات").
      engine.startSpeakingChallenge(
        targetWordId: 'item_apple',
        speakerId: 'baqqal',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('btn_speak_apple_dual')));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(events.last, isA<TownSpeechOutcomeEvent>());
      final dualOutcome = events.last as TownSpeechOutcomeEvent;
      expect(dualOutcome.kind, TownSpeechOutcomeKind.accepted);
      expect(dualOutcome.responseText, 'ممتاز! تفضل التفاحة.');
      expect(find.text('ممتاز! تفضل التفاحة.'), findsOneWidget);
      expect(progress.word(progressKeyFor('item_apple'))?.mouth.bien, 1);
      expect(progress.isMet('item_apple'), isFalse);

      engine.startSpeakingChallenge(
        targetWordId: 'item_apple',
        speakerId: 'baqqal',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('btn_speak_apple_3')));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(events.last, isA<TownSpeechOutcomeEvent>());
      expect(
        (events.last as TownSpeechOutcomeEvent).kind,
        TownSpeechOutcomeKind.accepted,
      );

      // 6. Quiet-mode A2 RTL bubbles: RTL direction, font, RTL row geometry, 2-tap zero credit.
      progress.presume(const [], const [], const [], cefr: 'a2');
      engine.setQuietMode(true);
      engine.dispatch(const TapPerson('baqqal'));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byType(TownQuietReplyBubbles), findsOneWidget);
      final wordsBeforeQuiet = progress.words.length;

      final firstBubble = find.byKey(
        TownQuietReplyBubbles.optionKey('rule_quiet_shop_staples'),
      );
      final bubbleTextFinder = find.descendant(
        of: firstBubble,
        matching: find.text('أريد خبزاً وحليباً من فضلك.'),
      );
      expect(bubbleTextFinder, findsOneWidget);
      final bubbleTextWidget = tester.widget<Text>(bubbleTextFinder);
      expect(bubbleTextWidget.textDirection, TextDirection.rtl);
      expect(bubbleTextWidget.style?.fontFamily, expectedArabicFont);

      final bubbleIconsBefore = tester
          .widgetList<NocheIcon>(
            find.descendant(of: firstBubble, matching: find.byType(NocheIcon)),
          )
          .toList();
      final startIconCenter = tester.getCenter(
        find.byWidget(bubbleIconsBefore.first),
      );
      final textCenter = tester.getCenter(bubbleTextFinder);
      expect(startIconCenter.dx, greaterThan(textCenter.dx));

      await tester.tap(firstBubble);
      await tester.pump();
      expect(engine.armedQuietBubbleOptionId, 'rule_quiet_shop_staples');
      expect(engine.state.activePrompt, isNotNull);

      await tester.tap(firstBubble);
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(events.last, isA<TownQuietReplyEvent>());
      expect(engine.state.activePrompt, isNull);
      expect(progress.words.length, wordsBeforeQuiet);
      expect(progress.isMet('rule_quiet_shop_staples'), isFalse);

      // 7. Travel Home & Sleep in UI -> townDay == 2, TownTimeBlock.morning.
      await tester.tap(find.byKey(const ValueKey('btn_travel_home')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('btn_sleep')));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(engine.state.townDay, 2);
      expect(engine.state.timeBlock, TownTimeBlock.morning);
      expect(find.text('البيت'), findsOneWidget);
    },
  );
}
