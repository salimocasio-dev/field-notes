import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:coqui_ui/coqui_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../tool/gallery/noche_lesson.dart';

Future<void> _loadFonts() async {
  for (final entry in nocheFontFiles.entries) {
    for (final prefix in ['', 'packages/coqui_ui/']) {
      final loader = FontLoader('$prefix${entry.key}');
      for (final path in entry.value.values) {
        loader.addFont(
          Future.value(ByteData.sublistView(File(path).readAsBytesSync())),
        );
      }
      await loader.load();
    }
  }
}

Widget _host(
  Widget child, {
  TextDirection textDirection = TextDirection.ltr,
  bool reduced = true,
  Size size = const Size(390, 844),
}) => Directionality(
  textDirection: textDirection,
  child: MediaQuery(
    data: MediaQueryData(
      size: size,
      devicePixelRatio: 1,
      disableAnimations: reduced,
    ),
    child: Material(
      color: NocheColors.lessonGround,
      child: Align(alignment: AlignmentDirectional.topStart, child: child),
    ),
  ),
);

/// The decorations drawn by the [DecoratedBox]es under [finder].
List<BoxDecoration> _decorations(WidgetTester tester, Finder finder) => [
  for (final box in tester.widgetList<DecoratedBox>(
    find.descendant(of: finder, matching: find.byType(DecoratedBox)),
  ))
    if (box.decoration is BoxDecoration) box.decoration as BoxDecoration,
];

/// Every colour a [BoxDecoration] paints.
Iterable<Color> _colorsOf(BoxDecoration d) sync* {
  if (d.color != null) yield d.color!;
  final border = d.border;
  if (border is Border) {
    yield border.top.color;
    yield border.bottom.color;
  }
  for (final s in d.boxShadow ?? const <BoxShadow>[]) {
    yield s.color;
  }
}

bool _isRed(Color c) => c.r > 0.6 && c.g < 0.45 && c.b < 0.45;

void main() {
  setUpAll(_loadFonts);

  group('NocheReviewDashes', () {
    Future<void> pumpDashes(
      WidgetTester tester, {
      required List<DashMark> marks,
      int? current,
      bool dense = false,
    }) => tester.pumpWidget(
      _host(
        SizedBox(
          width: 342,
          child: NocheReviewDashes(
            segments: marks.length,
            marks: marks,
            current: current,
            dense: dense,
          ),
        ),
      ),
    );

    BoxDecoration dash(WidgetTester tester, int i) =>
        _decorations(tester, find.byKey(NocheReviewDashes.dashKey(i))).first;

    testWidgets('each mark has its colour and outline', (tester) async {
      await pumpDashes(
        tester,
        marks: const [
          DashMark.none,
          DashMark.right,
          DashMark.wrong,
          DashMark.skipped,
        ],
        current: 0,
      );
      await tester.pumpAndSettle();
      final none = dash(tester, 0);
      final right = dash(tester, 1);
      final wrong = dash(tester, 2);
      final skipped = dash(tester, 3);
      expect(none.color, NocheColors.lessonLine);
      expect(none.border, isNull);
      expect(right.color, NocheColors.right);
      expect(right.border, isNull);
      expect(wrong.color, NocheColors.lessonGround);
      final border = wrong.border! as Border;
      expect(border.top.color, NocheColors.text);
      expect(border.top.width, 1.5);
      expect(skipped.color, NocheColors.lessonBorder);
      expect(skipped.border, isNull);
      for (final d in [none, right, wrong, skipped]) {
        for (final c in _colorsOf(d)) {
          expect(_isRed(c), isFalse, reason: '$c is red');
        }
      }
    });

    testWidgets('the current dash has an outer ring and the others do not', (
      tester,
    ) async {
      await pumpDashes(
        tester,
        marks: const [DashMark.none, DashMark.none, DashMark.none],
        current: 1,
      );
      await tester.pumpAndSettle();
      expect(dash(tester, 1).boxShadow, isNotNull);
      expect(dash(tester, 1).boxShadow!.single.color, NocheColors.listening);
      expect(dash(tester, 1).boxShadow!.single.spreadRadius, 1.5);
      expect(dash(tester, 0).boxShadow, isNull);
      expect(dash(tester, 2).boxShadow, isNull);
    });

    testWidgets('dense dashes are tighter', (tester) async {
      await pumpDashes(
        tester,
        marks: const [DashMark.none, DashMark.none],
        current: 0,
        dense: true,
      );
      await tester.pumpAndSettle();
      expect(dash(tester, 0).boxShadow!.single.spreadRadius, 1);
      expect(dash(tester, 0).borderRadius, BorderRadius.circular(1.5));
    });

    testWidgets('a right answer fills its dash after fillDelay', (
      tester,
    ) async {
      expect(NocheReviewDashes.fillDelay, const Duration(milliseconds: 300));
      await tester.pumpWidget(
        _host(
          const SizedBox(
            width: 342,
            child: NocheReviewDashes(segments: 2, marks: [DashMark.none]),
          ),
          reduced: false,
        ),
      );
      expect(find.byKey(NocheReviewDashes.fillKey(0)), findsNothing);
      await tester.pumpWidget(
        _host(
          const SizedBox(
            width: 342,
            child: NocheReviewDashes(segments: 2, marks: [DashMark.right]),
          ),
          reduced: false,
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(NocheReviewDashes.fillKey(0)), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.byKey(NocheReviewDashes.fillKey(0)), findsNothing);
    });

    testWidgets('keys are noche-prefixed statics', (tester) async {
      expect(NocheReviewDashes.dashKey(3), const ValueKey('noche_dash_3'));
      expect(NocheReviewDashes.fillKey(3), const ValueKey('noche_dash_fill_3'));
      await pumpDashes(tester, marks: const [DashMark.none, DashMark.none]);
      expect(find.byKey(NocheReviewDashes.dashKey(1)), findsOneWidget);
    });
  });

  group('NocheLessonFrame', () {
    testWidgets('statics hold the lesson measures', (tester) async {
      expect(NocheLessonFrame.topBar, 56);
      expect(NocheLessonFrame.columnMax, 480);
      expect(NocheLessonFrame.footReserve, 112);
      expect(NocheLessonFrame.startDisc, 72);
      expect(NocheLessonFrame.border, 1.5);
      expect(NocheLessonFrame.closeKey, const Key('noche-lesson-close'));
    });

    testWidgets('caption takes direction, script and locale as plain inputs', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          const SizedBox(
            width: 390,
            height: 600,
            child: NocheLessonFrame(
              caption: 'أين البيت؟',
              textDirection: TextDirection.rtl,
              script: 'Arab',
              locale: Locale('ar'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final text = tester.widget<Text>(find.text('أين البيت؟'));
      expect(text.textDirection, TextDirection.rtl);
      expect(text.locale, const Locale('ar'));
      expect(
        text.style!.fontFamily,
        NocheType.forScript(NocheType.lessonPrompt, 'Arab').fontFamily,
      );
    });

    testWidgets('close and sound call back and have 48x48 targets', (
      tester,
    ) async {
      var closed = 0;
      var sounded = 0;
      await tester.pumpWidget(
        _host(
          SizedBox(
            width: 390,
            height: 600,
            child: NocheLessonFrame(
              onClose: () => closed++,
              onSound: () => sounded++,
            ),
          ),
        ),
      );
      expect(find.byKey(NocheLessonFrame.closeKey), findsOneWidget);
      for (final finder in [
        find.byKey(NocheLessonFrame.closeKey),
        find.byType(NocheLessonSoundButton),
      ]) {
        expect(tester.getSize(finder), const Size(48, 48));
      }
      await tester.tap(find.byKey(NocheLessonFrame.closeKey));
      await tester.tap(find.byType(NocheLessonSoundButton));
      expect((closed, sounded), (1, 1));
    });

    testWidgets('muted sound button draws one more stroke: the slash', (
      tester,
    ) async {
      int paints() => tester
          .widgetList<CustomPaint>(
            find.descendant(
              of: find.byType(NocheLessonSoundButton),
              matching: find.byType(CustomPaint),
            ),
          )
          .length;
      await tester.pumpWidget(_host(NocheLessonSoundButton(onPressed: () {})));
      final on = paints();
      await tester.pumpWidget(
        _host(NocheLessonSoundButton(onPressed: () {}, muted: true)),
      );
      expect(paints(), on + 1);
    });

    testWidgets('small level bars use noche keys and stand still', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(const NocheSmallLevelBars(playing: true, still: true)),
      );
      expect(find.byKey(NocheSmallLevelBars.defaultKey), findsOneWidget);
      for (var i = 0; i < 3; i++) {
        expect(find.byKey(NocheSmallLevelBars.barKey(i)), findsOneWidget);
      }
      expect(
        NocheSmallLevelBars.barKey(2),
        const ValueKey('noche_level_bar_2'),
      );
    });
  });

  group('NochePictureChoice', () {
    Widget choice({
      ChoiceRing ring = ChoiceRing.none,
      bool check = false,
      bool cross = false,
      bool reduced = false,
    }) => _host(
      NochePictureChoice(
        ring: ring,
        check: check,
        cross: cross,
        onTap: () {},
        child: const SizedBox(width: 96, height: 106),
      ),
      reduced: reduced,
    );

    testWidgets('wrong is a white ring, never red, and never moves', (
      tester,
    ) async {
      await tester.pumpWidget(choice());
      await tester.pumpWidget(choice(ring: ChoiceRing.wrong));
      final root = find.byType(NochePictureChoice);
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 40));
        for (final d in _decorations(tester, root)) {
          for (final c in _colorsOf(d)) {
            expect(_isRed(c), isFalse, reason: '$c is red at step $i');
          }
        }
        for (final t in tester.widgetList<Transform>(
          find.descendant(of: root, matching: find.byType(Transform)),
        )) {
          final tr = t.transform.getTranslation();
          expect(tr.x, 0, reason: 'translated sideways at step $i');
          expect(tr.y, 0, reason: 'translated up or down at step $i');
        }
      }
      await tester.pumpAndSettle();
      final ring = _decorations(
        tester,
        root,
      ).expand((d) => d.boxShadow ?? const <BoxShadow>[]).toList();
      expect(ring.single.color, NocheColors.text);
      expect(ring.single.spreadRadius, 3);
      // A wrong choice carries the calm wrong badge, not a red one.
      expect(find.byType(NocheWrongBadge), findsOneWidget);
      expect(find.byType(NocheCheckBadge), findsNothing);
    });

    testWidgets('right ring is green and spreads once, with its key', (
      tester,
    ) async {
      await tester.pumpWidget(choice());
      await tester.pumpWidget(choice(ring: ChoiceRing.right));
      await tester.pump(const Duration(milliseconds: 40));
      expect(find.byKey(NochePictureChoice.rightRingKey), findsOneWidget);
      expect(
        NochePictureChoice.rightRingKey,
        const ValueKey('noche_choice_right_ring'),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(NochePictureChoice.rightRingKey), findsNothing);
      final ring = _decorations(
        tester,
        find.byType(NochePictureChoice),
      ).expand((d) => d.boxShadow ?? const <BoxShadow>[]).toList();
      expect(ring.single.color, NocheColors.right);
    });

    testWidgets('selected is a plain white ring', (tester) async {
      await tester.pumpWidget(choice(ring: ChoiceRing.selected));
      await tester.pumpAndSettle();
      final ring = _decorations(
        tester,
        find.byType(NochePictureChoice),
      ).expand((d) => d.boxShadow ?? const <BoxShadow>[]).toList();
      expect(ring.single.color, NocheColors.text);
      expect(find.byType(NocheWrongBadge), findsNothing);
      expect(find.byType(NocheCheckBadge), findsNothing);
    });

    testWidgets('badges sit NocheBadge.inset from the top end corner', (
      tester,
    ) async {
      for (final dir in TextDirection.values) {
        await tester.pumpWidget(
          _host(
            NochePictureChoice(
              check: true,
              onTap: () {},
              child: const SizedBox(width: 96, height: 106),
            ),
            textDirection: dir,
          ),
        );
        await tester.pumpAndSettle();
        final box = tester.getRect(find.byType(NochePictureChoice));
        final badge = tester.getRect(find.byType(NocheCheckBadge));
        expect(badge.size, const Size.square(NocheBadge.size));
        expect(badge.top - box.top, NocheBadge.inset);
        if (dir == TextDirection.ltr) {
          expect(box.right - badge.right, NocheBadge.inset);
        } else {
          expect(badge.left - box.left, NocheBadge.inset);
        }
      }
    });
  });

  group('badges', () {
    testWidgets('sizes come from NocheBadge', (tester) async {
      expect(NocheBadge.size, 28);
      expect(NocheBadge.inset, 8);
      expect(NocheBadge.ring, 2);
      await tester.pumpWidget(
        _host(
          const Row(
            children: [
              NocheCheckBadge(),
              NocheWrongBadge(),
              NocheNumberBadge(number: 2),
            ],
          ),
        ),
      );
      expect(
        tester.getSize(find.byType(NocheCheckBadge)),
        const Size.square(NocheBadge.size),
      );
      expect(
        tester.getSize(find.byType(NocheWrongBadge)),
        const Size.square(NocheBadge.size),
      );
      expect(
        tester.getSize(find.byType(NocheNumberBadge)),
        const Size.square(NocheNumberBadge.size),
      );
    });

    testWidgets('wrong badge is a white outline on the panel, not red', (
      tester,
    ) async {
      await tester.pumpWidget(_host(const NocheWrongBadge()));
      final d = _decorations(tester, find.byType(NocheWrongBadge)).first;
      expect(d.color, NocheColors.lessonPanel);
      final border = d.border! as Border;
      expect(border.top.color, NocheColors.text);
      expect(border.top.width, NocheBadge.ring);
      for (final c in _colorsOf(d)) {
        expect(_isRed(c), isFalse);
      }
    });

    testWidgets('check badge is green with a white ring', (tester) async {
      await tester.pumpWidget(_host(const NocheCheckBadge()));
      final d = _decorations(tester, find.byType(NocheCheckBadge)).first;
      expect(d.color, NocheColors.right);
      expect(d.boxShadow!.single.color, NocheColors.text);
      expect(d.boxShadow!.single.spreadRadius, NocheBadge.ring);
    });
  });

  group('NocheWordTile', () {
    testWidgets('Arabic script uses the Arabic family, direction and locale', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          NocheWordTile(
            word: 'بيت',
            textDirection: TextDirection.rtl,
            script: 'Arab',
            locale: const Locale('ar'),
            onTap: () {},
          ),
          textDirection: TextDirection.rtl,
        ),
      );
      final text = tester.widget<Text>(find.text('بيت'));
      expect(
        text.style!.fontFamily,
        NocheType.forScript(NocheType.row, 'Arab').fontFamily,
      );
      expect(text.textDirection, TextDirection.rtl);
      expect(text.locale, const Locale('ar'));
    });

    testWidgets('Latin by default, with the direction around it', (
      tester,
    ) async {
      await tester.pumpWidget(_host(NocheWordTile(word: 'casa', onTap: () {})));
      final text = tester.widget<Text>(find.text('casa'));
      expect(
        text.style!.fontFamily,
        NocheType.forScript(NocheType.row, 'Latn').fontFamily,
      );
      expect(text.textDirection, isNull);
      expect(text.locale, isNull);
    });

    testWidgets('has no shake input and keeps still while wrong', (
      tester,
    ) async {
      Widget tile(ChoiceRing ring) => _host(
        NocheWordTile(word: 'casa', ring: ring, cross: true, onTap: () {}),
        reduced: false,
      );
      await tester.pumpWidget(tile(ChoiceRing.none));
      final start = tester.getTopLeft(find.byType(NocheWordTile));
      await tester.pumpWidget(tile(ChoiceRing.wrong));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 30));
        expect(tester.getTopLeft(find.byType(NocheWordTile)), start);
      }
      await tester.pumpAndSettle();
      expect(find.byType(NocheWrongBadge), findsOneWidget);
    });

    testWidgets('speaker and sign give the word room and hear works', (
      tester,
    ) async {
      var heard = 0;
      await tester.pumpWidget(
        _host(NocheWordTile(word: 'casa', onSpeaker: () => heard++)),
      );
      final speaker = find.byWidgetPredicate(
        (w) => w is Pressable && w.semanticLabel == 'Hear the word',
      );
      expect(tester.getSize(speaker), const Size(48, 48));
      await tester.tap(speaker);
      expect(heard, 1);
    });
  });

  group('NocheTouchSign', () {
    testWidgets('draws NocheIcons.touchApp', (tester) async {
      await tester.pumpWidget(_host(const NocheTouchSign(still: true)));
      final icon = tester.widget<NocheIcon>(
        find.descendant(
          of: find.byType(NocheTouchSign),
          matching: find.byType(NocheIcon),
        ),
      );
      expect(identical(icon.data, NocheIcons.touchApp), isTrue);
      expect(
        tester.getSize(find.byType(NocheTouchSign)),
        const Size.square(NocheTouchSign.size),
      );
      expect(NocheTouchSign.cycle, const Duration(milliseconds: 700));
    });

    double dy(WidgetTester tester) => tester
        .widget<Transform>(
          find
              .descendant(
                of: find.byType(NocheTouchSign),
                matching: find.byType(Transform),
              )
              .first,
        )
        .transform
        .getTranslation()
        .y;

    testWidgets('stays still under reduced motion', (tester) async {
      await tester.pumpWidget(_host(const NocheTouchSign()));
      for (final ms in [0, 175, 350, 700]) {
        await tester.pump(Duration(milliseconds: ms));
        expect(dy(tester), 0, reason: 'moved at +${ms}ms');
      }
      expect(tester.binding.transientCallbackCount, 0);
    });

    testWidgets('bounces gently with motion and is still when told', (
      tester,
    ) async {
      await tester.pumpWidget(_host(const NocheTouchSign(), reduced: false));
      await tester.pump(const Duration(milliseconds: 350));
      expect(dy(tester), lessThan(0));
      expect(dy(tester), greaterThanOrEqualTo(-NocheTouchSign.bounce));
      await tester.pumpWidget(
        _host(const NocheTouchSign(still: true), reduced: false),
      );
      await tester.pump(const Duration(milliseconds: 350));
      expect(dy(tester), 0);
      expect(tester.binding.transientCallbackCount, 0);
    });
  });

  group('tiles, tray, chip and speakers', () {
    testWidgets('speaker tile and round speaker have 48x48 or larger targets', (
      tester,
    ) async {
      var taps = 0;
      await tester.pumpWidget(
        _host(
          Column(
            children: [
              NocheSpeakerTile(onTap: () => taps++),
              NocheRoundSpeaker(onTap: () => taps++, still: true),
            ],
          ),
        ),
      );
      final tile = tester.getSize(find.byType(NocheSpeakerTile));
      expect(tile.width, greaterThanOrEqualTo(48));
      expect(tile.height, greaterThanOrEqualTo(48));
      final round = tester.getSize(
        find.byWidgetPredicate(
          (w) => w is Pressable && w.semanticLabel == 'Hear it again',
        ),
      );
      expect(round, const Size.square(NocheRoundSpeaker.size));
      await tester.tap(find.byType(NocheSpeakerTile));
      await tester.tap(find.byType(NocheRoundSpeaker));
      expect(taps, 2);
    });

    testWidgets('round speaker statics and keys', (tester) async {
      expect(NocheRoundSpeaker.pulseCycle, const Duration(milliseconds: 900));
      expect(
        NocheRoundSpeaker.replayArrowKey,
        const ValueKey('noche_replay_arrow'),
      );
      await tester.pumpWidget(
        _host(NocheRoundSpeaker(onTap: () {}, still: true)),
      );
      expect(find.byKey(NocheRoundSpeaker.replayArrowKey), findsOneWidget);
    });

    testWidgets('tile tray line mode keeps its rows and baseline', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          const SizedBox(
            width: 342,
            child: Column(
              children: [NocheTileTray(line: true, lineRows: 2, children: [])],
            ),
          ),
        ),
      );
      expect(
        tester.getSize(find.byType(NocheTileTray)).height,
        NocheTileTray.lineHeight(2),
      );
    });

    testWidgets('streak chip shows from three and can keep its place', (
      tester,
    ) async {
      await tester.pumpWidget(_host(const NocheStreakChip(count: 2)));
      expect(find.text('2 in a row'), findsNothing);
      await tester.pumpWidget(
        _host(const NocheStreakChip(count: 2, reserve: true)),
      );
      expect(
        tester.getSize(find.byType(NocheStreakChip)).width,
        NocheStreakChip.reservedWidth,
      );
      await tester.pumpWidget(_host(const NocheStreakChip(count: 3)));
      expect(find.text('3 in a row'), findsOneWidget);
    });
  });

  group('source audit', () {
    const files = [
      'lib/src/noche_lesson_frame.dart',
      'lib/src/noche_game_pieces.dart',
      'lib/src/noche_follow_deck.dart',
      'tool/gallery/noche_lesson.dart',
      'tool/gallery/noche_follow_deck.dart',
    ];
    const libFiles = [
      'lib/src/noche_lesson_frame.dart',
      'lib/src/noche_game_pieces.dart',
      'lib/src/noche_follow_deck.dart',
    ];

    test('no legacy tokens, raw colours, contracts, wiring or GlobalKey', () {
      final banned = RegExp(
        r'CoquiColors|CoquiText|CoquiIcons|Color\s*\(\s*0x|coqui_wiring|'
        r'coqui_contracts|GlobalKey|fontFamily|Colors\.red',
      );
      for (final path in libFiles) {
        expect(
          banned.allMatches(File(path).readAsStringSync()).map((m) => m[0]),
          isEmpty,
          reason: path,
        );
      }
    });

    test('directional layout only', () {
      final nonDirectional = RegExp(
        r'fromLTRB|topLeft|topRight|centerLeft|centerRight|bottomLeft|'
        r'bottomRight|EdgeInsets\.only|TextAlign\.(left|right)|'
        r'BorderRadius\.only|\bPositioned\(|\bAnimatedPositioned\(',
      );
      for (final path in files) {
        expect(
          nonDirectional.allMatches(File(path).readAsStringSync()),
          isEmpty,
          reason: path,
        );
      }
    });

    test('no top-level noche constants, no review keys, no Language type', () {
      final topLevel = RegExp(
        r'^(const|final)\s+[\w<>?]+\s+noche[A-Z]',
        multiLine: true,
      );
      final review = RegExp(r"'review[-_]");
      final language = RegExp(r'\bLanguage\b|this\.shake|\bshake\s*[:=]');
      for (final path in libFiles) {
        final src = File(path).readAsStringSync();
        expect(topLevel.allMatches(src), isEmpty, reason: '$path top level');
        expect(review.allMatches(src), isEmpty, reason: '$path review key');
        expect(language.allMatches(src), isEmpty, reason: '$path language');
      }
    });
  });

  group('gallery goldens', () {
    Future<Finder> pumpGallery(WidgetTester tester, {required bool rtl}) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 4000);
      addTearDown(tester.view.reset);
      final key = GlobalKey();
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(390, 4000),
            devicePixelRatio: 1,
            disableAnimations: true,
          ),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: coquiTheme(),
            home: Align(
              alignment: AlignmentDirectional.topCenter,
              child: SingleChildScrollView(
                physics: const NeverScrollableScrollPhysics(),
                child: RepaintBoundary(
                  key: key,
                  child: SizedBox(
                    width: 390,
                    child: NocheLessonGalleryPage(rtl: rtl, scrollable: false),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // The stand-in pictures decode off the frame loop.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      return find.byKey(key);
    }

    for (final (rtl, name) in const [(false, 'ltr'), (true, 'rtl')]) {
      testWidgets('$name page matches its golden', (tester) async {
        final page = await pumpGallery(tester, rtl: rtl);
        expect(tester.getSize(page).height, lessThan(4000));
        autoUpdateGoldenFiles = true;
        await expectLater(
          page,
          matchesGoldenFile('goldens/noche_lesson_$name.png'),
        );
        final b64 = base64Encode(
          File('test/goldens/noche_lesson_$name.png').readAsBytesSync(),
        );
        final total = (b64.length / 3000).ceil();
        for (var i = 0; i < total; i++) {
          stdout.writeln(
            'GOLDEN_DUMP noche_lesson_$name.png ${i + 1}/$total '
            '${b64.substring(i * 3000, min((i + 1) * 3000, b64.length))}',
          );
        }
        await tester.runAsync(() => stdout.flush());
        autoUpdateGoldenFiles = false;
      });
    }
  });
}
