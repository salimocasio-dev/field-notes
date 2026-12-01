@TestOn('vm')
library;

import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart' show PpEngine;
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_wiring/coqui_wiring.dart' show PixelView;
import 'package:feature_story/feature_story.dart' as pub;
import 'package:feature_story/src/play/play.dart';
import 'package:feature_story/src/runner/bubble_place.dart';
import 'package:feature_story/src/runner/story_view.dart';
import 'package:feature_story/src/screen/scene_frame.dart';
import 'package:feature_story/src/screen/story_bubble.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../tool/disk_course.dart';
import '../tool/stand_in_scene.dart';
import '../tool/tool_progress.dart';
import 'real_scene.dart';
import 'support/screen_harness.dart';

const _phoneSize = Size(390, 844);
const _phoneDpr = 3.0;

Map<String, dynamic> _markedClip(
  String text,
  String palabra,
  List<String> formas,
) => {
  'who': 'tu',
  'text': text,
  'tu_turno': [
    {'palabra': palabra, 'formas': formas},
  ],
};

class _InlineCourse extends FakeCourseCatalog {
  _InlineCourse({required this.storyId, required this.storyFile});

  final String storyId;
  final Map<String, dynamic> storyFile;

  @override
  Future<Map<String, dynamic>> story(String id) async {
    if (id == storyId) return Map<String, dynamic>.of(storyFile);
    return super.story(id);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Shared StoryBubbleBody and measureStoryBubble parity', () {
    Future<void> checkParity(
      WidgetTester tester, {
      required BubbleKind kind,
      required String text,
      required double maxWidth,
      Language? language,
      String estate = '',
      required String reason,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxWidth),
                child: StoryBubbleBody(
                  kind: kind,
                  text: text,
                  estate: estate,
                  reduceMotion: true,
                  language: language,
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull, reason: '$reason: no overflow');
      final actual = tester.getSize(find.byType(StoryBubbleBody));
      final measured = measureStoryBubble(
        kind: kind,
        text: text,
        maxWidth: maxWidth,
        language: language,
      );
      expect(actual.width, closeTo(measured.width, 1e-6), reason: reason);
      expect(actual.height, closeTo(measured.height, 1e-6), reason: reason);
    }

    testWidgets(
      'matches rendered StoryBubbleBody size across all kinds and languages',
      (tester) async {
        final stageW = storyStageSize().width;
        final cap72 = bubbleMaxWidth(stageW, null);
        const narrow = 150.0;

        await checkParity(
          tester,
          kind: BubbleKind.words,
          text: '¡Hola!',
          maxWidth: cap72,
          reason: 'short Spanish',
        );
        await checkParity(
          tester,
          kind: BubbleKind.words,
          text: '¡Uno, dos, tres! ¡Carmen, camina por el camino largo y espera junto a la puerta!',
          maxWidth: cap72,
          reason: 'long multi-line Spanish at 72%',
        );
        await checkParity(
          tester,
          kind: BubbleKind.words,
          text: '¡Hola, Coquí! ¿Vamos a caminar ahora mismo?',
          maxWidth: narrow,
          reason: 'multi-line Spanish beside frog',
        );
        await checkParity(
          tester,
          kind: BubbleKind.words,
          text: 'مرحبا كوكي! هل نمشي معا إلى الباب؟',
          maxWidth: cap72,
          language: arabicTestLanguage,
          reason: 'Arabic RTL words',
        );
        await checkParity(
          tester,
          kind: BubbleKind.mic,
          text: '',
          maxWidth: cap72,
          estate: 'ready',
          reason: 'mic bubble',
        );
        await checkParity(
          tester,
          kind: BubbleKind.dots,
          text: '',
          maxWidth: cap72,
          estate: 'processing',
          reason: 'dots bubble',
        );
        await checkParity(
          tester,
          kind: BubbleKind.tick,
          text: '',
          maxWidth: cap72,
          estate: 'ok',
          reason: 'empty tick bubble',
        );
        await checkParity(
          tester,
          kind: BubbleKind.tick,
          text: '¡Sí, gracias!',
          maxWidth: cap72,
          estate: 'ok',
          reason: 'Spanish tick bubble with text',
        );
        await checkParity(
          tester,
          kind: BubbleKind.tick,
          text: 'نعم، شكرا لك!',
          maxWidth: cap72,
          language: arabicTestLanguage,
          estate: 'ok',
          reason: 'Arabic RTL tick bubble with text',
        );
      },
    );
  });

  group('Screen vs play() geometry parity', () {
    testWidgets(
      'StoryScreen bubble+tail and card rects match play() BubbleFrame',
      (tester) async {
        final parityStory = <String, dynamic>{
          'id': 'bubble-parity',
          'title': 'Parity',
          'scene': 'prueba',
          'dots': 1,
          'clips': <String, dynamic>{
            'q_abuela': <String, dynamic>{
              'who': 'abuela',
              'habla': 'abuela',
              'text': 'Abuela: ¡Hola, Coquí!',
            },
            'fin': <String, dynamic>{'who': 'narr', 'text': 'Fin.'},
          },
          'beats': <Object?>[
            <String, dynamic>{
              'decide': 'say',
              'options': <String>['puerta', 'ventana'],
              'pick': 'puerta',
              'line': 'q_abuela',
            },
            'fin',
          ],
          'final': <Object?>[],
        };
        final course = _InlineCourse(
          storyId: 'bubble-parity',
          storyFile: parityStory,
        );
        final sceneTalk = <String, List<num>>{
          'abuela': <num>[60, 70],
        };

        // 1. Collect BubbleFrames from play() using storyStageSize().
        final frames = <BubbleFrame>[];
        final trace = await tester.runAsync(
          () => play(
            story: parityStory,
            plan: 'right',
            seed: 1,
            sceneFor: (_) => StandInScene(talk: sceneTalk),
            course: course,
            progress: ToolProgress(),
            stageSize: storyStageSize(),
            onBubble: frames.add,
          ),
        );
        expect(trace?['finished'], isTrue);
        final matching = frames
            .where((f) => f.bubble != null && f.clipId == 'q_abuela')
            .toList();
        expect(matching, isNotEmpty);
        final expectedFrame = matching.first;
        expect(expectedFrame.who, 'abuela');
        expect(expectedFrame.kind, BubbleKind.words);
        expect(expectedFrame.coversCard, isFalse);
        expect(expectedFrame.cardKeys, <String>['puerta', 'ventana']);

        // 2. Render StoryScreen at 390 x 844 @ 3x and stop while q_abuela bubble is up.
        final s = await openScreen(
          tester,
          id: 'bubble-parity',
          course: course,
          size: _phoneSize,
          ratio: _phoneDpr,
          scenes: (id, rng) async => StoryScene(
            scene: StandInScene(talk: sceneTalk),
            frame: SceneFrameSetup(
              engine: ({required still}) =>
                  PpEngine(w: 240, h: 216, s: 26, still: still),
              shadows: (_) => const [],
            ),
          ),
        );
        await tester.tap(find.byKey(const Key('story-start-disc')));
        await s.until(
          () =>
              s.runner.hasAnswerCards &&
              s.runner.view.bubbleOn &&
              s.runner.view.bubbleKind == BubbleKind.words &&
              s.runner.activeBubbleClipId == 'q_abuela',
          what: 'abuela words bubble with cards up',
        );
        await tester.pump();

        expect(find.byType(StoryBubbleBody), findsOneWidget);
        final stageTopLeft = tester.getTopLeft(find.byType(PixelView));
        final stageWidgetSize = tester.getSize(find.byType(PixelView));
        final stage = storyStageSize();
        expect(stageWidgetSize.width, closeTo(stage.width, 1e-6));
        expect(stageWidgetSize.height, closeTo(stage.height, 1e-6));

        final bodyRect = tester
            .getRect(find.byType(StoryBubbleBody))
            .shift(-stageTopLeft);
        final tailPaint = find.descendant(
          of: find.byType(StoryBubbleLayer),
          matching: find.byType(CustomPaint),
        );
        expect(tailPaint, findsOneWidget);
        final tailRect = tester.getRect(tailPaint).shift(-stageTopLeft);
        final combined = Rect.fromLTRB(
          math.min(bodyRect.left, tailRect.left),
          math.min(bodyRect.top, tailRect.top),
          math.max(bodyRect.right, tailRect.right),
          math.max(bodyRect.bottom, tailRect.bottom),
        );

        final actualBubble = <double>[
          combined.left,
          combined.top,
          combined.width,
          combined.height,
        ];
        for (var i = 0; i < 4; i++) {
          expect(actualBubble[i], closeTo(expectedFrame.bubble![i], 1e-6));
        }

        // Compare card rectangles computed on screen vs play().
        final screenCards = <List<double>>[
          for (final k in s.runner.answerCards)
            stageBoxOf(
              s.runner.respBox(k)!,
              3,
              s.runner.cam,
              stageWidgetSize.width,
              stageWidgetSize.height,
            ),
        ];
        expect(screenCards.length, expectedFrame.cards.length);
        for (var c = 0; c < screenCards.length; c++) {
          for (var i = 0; i < 4; i++) {
            expect(screenCards[c][i], closeTo(expectedFrame.cards[c][i], 1e-6));
          }
        }

        // Cleanly dispose screen and finish remaining timers.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 30));
      },
    );
  });

  group('Real uno-dos-tres wordsToCaption suppression in play()', () {
    test('c12_cf_camina_espera moves to caption and coversCard stays false throughout', () async {
      final course = DiskCourse(findRoot());
      await course.load();
      final storyFile = await course.story('uno-dos-tres');
      final sceneFor = await realSceneFor('camino');
      final frames = <BubbleFrame>[];

      final trace = await play(
        story: storyFile,
        plan: 'right',
        draws: const {'ob': 'cf', 'cb': 'camina', 'lb': 'espera'},
        seed: 1,
        sceneFor: sceneFor,
        course: course,
        progress: ToolProgress(),
        startFrog: startFrogOf,
        frogShadow: frogShadowOf,
        stageSize: storyStageSize(),
        onBubble: frames.add,
      );

      expect(trace['finished'], isTrue);
      expect(frames, isNotEmpty);
      final cardBeatFrames = frames
          .where((f) => f.clipId == 'c12_cf_camina_espera')
          .toList();
      expect(cardBeatFrames, isNotEmpty);
      expect(cardBeatFrames.every((f) => f.cards.isNotEmpty), isTrue);
      expect(cardBeatFrames.every((f) => f.cardKeys.isNotEmpty), isTrue);
      expect(cardBeatFrames.every((f) => f.bubble == null), isTrue);
      for (final f in frames) {
        expect(
          f.coversCard,
          isFalse,
          reason:
              'frame ${f.frame} (${f.clipId}, who=${f.who}, kind=${f.kind}) overlapped a card',
        );
      }
    });
  });

  group('All 4 bubble types and placements in play() with cards up', () {
    test(
      'person habla: non-overlapping draws, overlapping suppresses',
      () async {
        final storyFile = <String, dynamic>{
          'id': 'person-habla',
          'title': 'Person habla',
          'scene': 'prueba',
          'dots': 2,
          'clips': <String, dynamic>{
            'q_clear': <String, dynamic>{
              'who': 'abuela',
              'habla': 'abuela',
              'text': 'Abuela: ¡Mira la puerta!',
            },
            'q_overlap': <String, dynamic>{
              'who': 'abuela',
              'habla': 'abuela',
              'text': 'Abuela: ¡Toca una tarjeta!',
            },
            'fin': <String, dynamic>{'who': 'narr', 'text': 'Fin.'},
          },
          'beats': <Object?>[
            <String, dynamic>{
              'decide': 'say',
              'options': <String>['puerta', 'ventana'],
              'pick': 'puerta',
              'line': 'q_clear',
            },
            <String, dynamic>{
              'set': <String, dynamic>{
                // Place answer cards directly at y=40 where abuela's bubble above [100, 70] sits.
                'respEn': <num>[98, 40],
              },
            },
            <String, dynamic>{
              'decide': 'say',
              'options': <String>['puerta', 'ventana'],
              'pick': 'puerta',
              'line': 'q_overlap',
            },
            'fin',
          ],
          'final': <Object?>[],
        };
        final course = _InlineCourse(
          storyId: 'person-habla',
          storyFile: storyFile,
        );
        final frames = <BubbleFrame>[];
        await play(
          story: storyFile,
          plan: 'right',
          seed: 1,
          sceneFor: (_) => StandInScene(
            talk: const {
              'abuela': <num>[100, 70],
            },
          ),
          course: course,
          progress: ToolProgress(),
          stageSize: storyStageSize(),
          onBubble: frames.add,
        );

        final clear = frames.where((f) => f.clipId == 'q_clear').toList();
        expect(clear.any((f) => f.bubble != null), isTrue);
        final clearDrawn = clear.firstWhere((f) => f.bubble != null);
        expect(clearDrawn.who, 'abuela');
        expect(clearDrawn.kind, BubbleKind.words);
        expect(clearDrawn.coversCard, isFalse);

        final overlap = frames.where((f) => f.clipId == 'q_overlap').toList();
        expect(overlap, isNotEmpty);
        expect(overlap.every((f) => f.bubble == null), isTrue);
      },
    );

    test(
      'frog/kid words line: non-overlapping draws, overlapping suppresses',
      () async {
        final storyFile = <String, dynamic>{
          'id': 'frog-words',
          'title': 'Frog words',
          'scene': 'prueba',
          'dots': 2,
          'clips': <String, dynamic>{
            'cq_clear': <String, dynamic>{'who': 'tu', 'text': '¡Mira!'},
            'cq_overlap': <String, dynamic>{
              'who': 'tu',
              'text': '¡Aquí están las tarjetas!',
            },
            'fin': <String, dynamic>{'who': 'narr', 'text': 'Fin.'},
          },
          'beats': <Object?>[
            <String, dynamic>{
              'set': <String, dynamic>{
                // Place cards high at the top so the frog's side bubble near y=162 does not touch them.
                'respEn': <num>[100, 10],
              },
            },
            <String, dynamic>{
              'decide': 'say',
              'options': <String>['puerta', 'ventana'],
              'pick': 'puerta',
              'line': 'cq_clear',
            },
            <String, dynamic>{
              'set': <String, dynamic>{
                // Place cards directly beside the frog (frog at x=150, y=178 -> bubble sits to its left around x=0..142, y~150..200).
                'respEn': <num>[90, 150],
              },
            },
            <String, dynamic>{
              'decide': 'say',
              'options': <String>['puerta', 'ventana'],
              'pick': 'puerta',
              'line': 'cq_overlap',
            },
            'fin',
          ],
          'final': <Object?>[],
        };
        final course = _InlineCourse(
          storyId: 'frog-words',
          storyFile: storyFile,
        );
        final frames = <BubbleFrame>[];
        await play(
          story: storyFile,
          plan: 'right',
          seed: 1,
          sceneFor: (_) => StandInScene(),
          course: course,
          progress: ToolProgress(),
          stageSize: storyStageSize(),
          onBubble: frames.add,
        );

        final clear = frames.where((f) => f.clipId == 'cq_clear').toList();
        expect(clear.any((f) => f.bubble != null), isTrue);
        final clearDrawn = clear.firstWhere((f) => f.bubble != null);
        expect(clearDrawn.who, 'coqui');
        expect(clearDrawn.kind, BubbleKind.words);
        expect(clearDrawn.coversCard, isFalse);

        final overlap = frames.where((f) => f.clipId == 'cq_overlap').toList();
        expect(overlap, isNotEmpty);
        expect(overlap.every((f) => f.bubble == null), isTrue);
      },
    );

    test('speaking turn (MBUB) with cards up: frog clear reports mic/dots/tick on coqui', () async {
      final storyFile = <String, dynamic>{
        'id': 'turn-coqui',
        'title': 'Turn coqui',
        'scene': 'prueba',
        'dots': 1,
        'clips': <String, dynamic>{
          'ask_op': <String, dynamic>{'who': 'abuela', 'text': '¿Sí o no?'},
          'cq_si': _markedClip('Sí', 'sí', <String>['sí', 'si']),
          'cq_no': _markedClip('No', 'no', <String>['no']),
          'fin': <String, dynamic>{'who': 'narr', 'text': 'Fin.'},
        },
        'beats': <Object?>[
          <String, dynamic>{
            'elige': 'choice',
            'kind': 'say',
            'options': <String>['si', 'no'],
            'line': 'ask_op',
            'said': <String, String>{'si': 'cq_si', 'no': 'cq_no'},
          },
          'fin',
        ],
        'final': <Object?>[],
      };
      final course = _InlineCourse(storyId: 'turn-coqui', storyFile: storyFile);
      final frames = <BubbleFrame>[];
      await play(
        story: storyFile,
        plan: 'right',
        seed: 1,
        sceneFor: (_) => StandInScene(),
        course: course,
        progress: ToolProgress(),
        micStub: <String>['sí'],
        stageSize: storyStageSize(),
        onBubble: frames.add,
      );

      final turnFrames = frames
          .where((f) => f.clipId == 'cq_si|cq_no' && f.bubble != null)
          .toList();
      expect(turnFrames, isNotEmpty);
      expect(turnFrames.every((f) => f.who == 'coqui'), isTrue);
      expect(turnFrames.every((f) => f.coversCard == false), isTrue);
      final kinds = {for (final f in turnFrames) f.kind};
      expect(
        kinds,
        containsAll(<BubbleKind>[
          BubbleKind.mic,
          BubbleKind.dots,
          BubbleKind.tick,
        ]),
      );
    });

    test('speaking turn (MBUB) with cards up: hidden frog or _habCubre switches to mic', () async {
      final storyFile = <String, dynamic>{
        'id': 'turn-mic',
        'title': 'Turn mic',
        'scene': 'prueba',
        'dots': 2,
        'clips': <String, dynamic>{
          'ask_op': <String, dynamic>{'who': 'abuela', 'text': '¿Sí o no?'},
          'cq_si': _markedClip('Sí', 'sí', <String>['sí', 'si']),
          'cq_no': _markedClip('No', 'no', <String>['no']),
          'cq_hola': _markedClip('Hola', 'hola', <String>['hola']),
          'cq_adios': _markedClip('Adiós', 'adiós', <String>['adiós', 'adios']),
          'fin': <String, dynamic>{'who': 'narr', 'text': 'Fin.'},
        },
        'beats': <Object?>[
          // 1. Frog hidden (vis: 0) -> HAB.q becomes 'mic'.
          <String, dynamic>{
            'set': <String, dynamic>{
              'cq': <String, dynamic>{
                'x': 150,
                'y': 178,
                'dy': 0,
                's': 1,
                'vis': 0,
              },
            },
          },
          <String, dynamic>{
            'elige': 'c1',
            'kind': 'say',
            'options': <String>['si', 'no'],
            'line': 'ask_op',
            'said': <String, String>{'si': 'cq_si', 'no': 'cq_no'},
          },
          // 2. Frog visible, but answer cards overlap his side bubble -> _habCubre() switches HAB.q to 'mic'.
          <String, dynamic>{
            'set': <String, dynamic>{
              'cq': <String, dynamic>{
                'x': 150,
                'y': 178,
                'dy': 0,
                's': 1,
                'vis': 1,
              },
              'respEn': <num>[100, 175],
            },
          },
          <String, dynamic>{
            'elige': 'c2',
            'kind': 'say',
            'options': <String>['si', 'no'],
            'line': 'ask_op',
            'said': <String, String>{'si': 'cq_hola', 'no': 'cq_adios'},
          },
          'fin',
        ],
        'final': <Object?>[],
      };
      final course = _InlineCourse(storyId: 'turn-mic', storyFile: storyFile);
      final frames = <BubbleFrame>[];
      await play(
        story: storyFile,
        plan: 'right',
        seed: 1,
        sceneFor: (_) => StandInScene(),
        course: course,
        progress: ToolProgress(),
        micStub: <String>['sí', 'hola'],
        stageSize: storyStageSize(),
        onBubble: frames.add,
      );

      final hiddenTurn = frames
          .where((f) => f.clipId == 'cq_si|cq_no' && f.bubble != null)
          .toList();
      expect(hiddenTurn, isNotEmpty);
      expect(hiddenTurn.every((f) => f.who == 'mic'), isTrue);
      expect(hiddenTurn.every((f) => f.coversCard == false), isTrue);

      final cubreTurn = frames
          .where((f) => f.clipId == 'cq_hola|cq_adios' && f.bubble != null)
          .toList();
      expect(cubreTurn, isNotEmpty);
      expect(cubreTurn.every((f) => f.who == 'mic'), isTrue);
      expect(cubreTurn.every((f) => f.coversCard == false), isTrue);
    });
  });

  group('Public exports from package:feature_story/feature_story.dart', () {
    test(
      'exposes play, BubbleFrame, BubbleKind, boxesMeet, and storyStageSize',
      () {
        final stage = pub.storyStageSize();
        expect(stage.width, greaterThan(0));
        expect(stage.height, greaterThan(0));
        expect(pub.boxesMeet([0, 0, 10, 10], [5, 5, 10, 10]), isTrue);
        expect(pub.boxesMeet([0, 0, 10, 10], [10, 0, 10, 10]), isFalse);
        const sample = pub.BubbleFrame(
          frame: 1,
          cards: <List<double>>[
            <double>[0, 0, 10, 10],
          ],
          cardKeys: <String>['a'],
          bubble: <double>[2, 2, 4, 4],
          who: 'coqui',
          kind: pub.BubbleKind.words,
          clipId: 'c1',
        );
        expect(sample.coversCard, isTrue);
        expect(pub.play, isA<Function>());
      },
    );
  });
}
