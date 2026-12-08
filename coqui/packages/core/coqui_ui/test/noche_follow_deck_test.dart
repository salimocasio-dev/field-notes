import 'dart:io';

import 'package:coqui_ui/coqui_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../tool/gallery/noche_follow_deck.dart';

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

/// What the probes tell: `init:<id>` and `dispose:<id>` counts, and taps.
class _Log {
  final Map<String, int> counts = {};
  void add(String what) => counts[what] = (counts[what] ?? 0) + 1;
  int of(String what) => counts[what] ?? 0;
}

class _Probe extends StatefulWidget {
  const _Probe(this.id, this.log) : super(key: null);

  final String id;
  final _Log log;

  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> {
  int count = 0;

  @override
  void initState() {
    super.initState();
    widget.log.add('init:${widget.id}');
  }

  @override
  void dispose() {
    widget.log.add('dispose:${widget.id}');
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: () {
      widget.log.add('tap:${widget.id}');
      setState(() => count++);
    },
    child: SizedBox(width: 120, height: 60, child: Text('${widget.id}$count')),
  );
}

Finder _probe(String id) => find.descendant(
  of: find.byKey(NocheFollowDeck.slotKey(id), skipOffstage: false),
  matching: find.byType(_Probe, skipOffstage: false),
  skipOffstage: false,
);

Finder _slot(String id) =>
    find.byKey(NocheFollowDeck.slotKey(id), skipOffstage: false);

_ProbeState _state(WidgetTester tester, String id) => tester.state<_ProbeState>(
  find.descendant(
    of: _slot(id),
    matching: find.byType(_Probe, skipOffstage: false),
    skipOffstage: false,
  ),
);

Widget _deck(
  _Log log, {
  required String current,
  List<String> ids = const ['a', 'b', 'c'],
  NocheFollowSide? side,
  bool offstage = false,
  bool tickerEnabled = true,
  bool rtl = false,
  bool reduced = false,
}) => Directionality(
  textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
  child: MediaQuery(
    data: MediaQueryData(disableAnimations: reduced),
    child: Material(
      child: Align(
        alignment: AlignmentDirectional.topStart,
        child: NocheFollowDeck<String>(
          current: current,
          side: side,
          offstage: offstage,
          tickerEnabled: tickerEnabled,
          children: {for (final id in ids) id: _Probe(id, log)},
        ),
      ),
    ),
  ),
);

double _dx(WidgetTester tester, String id) => tester
    .widget<Transform>(
      find.byKey(NocheFollowDeck.motionKey(id), skipOffstage: false),
    )
    .transform
    .getTranslation()
    .x;

double _opacity(WidgetTester tester, String id) => tester
    .widget<Opacity>(
      find.byKey(NocheFollowDeck.opacityKey(id), skipOffstage: false),
    )
    .opacity;

bool _offstage(WidgetTester tester, String id) => tester
    .widget<Offstage>(
      find
          .descendant(
            of: _slot(id),
            matching: find.byType(Offstage, skipOffstage: false),
            skipOffstage: false,
          )
          .first,
    )
    .offstage;

bool _tickers(WidgetTester tester, String id) =>
    TickerMode.valuesOf(tester.element(_probe(id))).enabled;

bool _ignoring(WidgetTester tester, String id) => tester
    .widget<IgnorePointer>(
      find
          .descendant(
            of: _slot(id),
            matching: find.byType(IgnorePointer, skipOffstage: false),
            skipOffstage: false,
          )
          .first,
    )
    .ignoring;

bool _semanticsExcluded(WidgetTester tester, String id) => tester
    .widget<ExcludeSemantics>(
      find
          .descendant(
            of: _slot(id),
            matching: find.byType(ExcludeSemantics, skipOffstage: false),
            skipOffstage: false,
          )
          .first,
    )
    .excluding;

bool _focusExcluded(WidgetTester tester, String id) => tester
    .widget<ExcludeFocus>(
      find
          .descendant(
            of: _slot(id),
            matching: find.byType(ExcludeFocus, skipOffstage: false),
            skipOffstage: false,
          )
          .first,
    )
    .excluding;

NocheMotionData get _m => NocheMotion.normal;

void main() {
  setUpAll(_loadFonts);

  group('NocheFollowDeck keys', () {
    test('slot, motion and opacity keys are record keys by id', () {
      expect(
        NocheFollowDeck.slotKey('a'),
        const ValueKey<Object>(('noche_follow_deck_slot', 'a')),
      );
      expect(
        NocheFollowDeck.motionKey('a'),
        const ValueKey<Object>(('noche_follow_deck_motion', 'a')),
      );
      expect(
        NocheFollowDeck.opacityKey('a'),
        const ValueKey<Object>(('noche_follow_deck_opacity', 'a')),
      );
    });
  });

  group('NocheFollowDeck keep-alive', () {
    testWidgets('only visited ids are built, and they stay', (tester) async {
      final log = _Log();
      await tester.pumpWidget(_deck(log, current: 'a'));
      expect(_slot('a'), findsOneWidget);
      expect(_slot('b'), findsNothing);
      expect(_slot('c'), findsNothing);
      await tester.pumpWidget(_deck(log, current: 'b'));
      await tester.pumpAndSettle();
      expect(_slot('a'), findsOneWidget);
      expect(_slot('b'), findsOneWidget);
      expect(_slot('c'), findsNothing);
      expect(log.of('init:c'), 0);
    });

    testWidgets('a child keeps its State across A to B to A', (tester) async {
      final log = _Log();
      await tester.pumpWidget(_deck(log, current: 'a'));
      await tester.tap(_probe('a'));
      await tester.tap(_probe('a'));
      expect(_state(tester, 'a').count, 2);
      await tester.pumpWidget(_deck(log, current: 'b'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(_deck(log, current: 'a'));
      await tester.pumpAndSettle();
      expect(log.of('init:a'), 1);
      expect(log.of('init:b'), 1);
      expect(log.of('dispose:a'), 0);
      expect(_state(tester, 'a').count, 2);
      expect(find.text('a2'), findsOneWidget);
    });

    testWidgets('the outgoing child is mounted after press and at the end', (
      tester,
    ) async {
      final log = _Log();
      await tester.pumpWidget(_deck(log, current: 'a'));
      await tester.pumpWidget(_deck(log, current: 'b'));
      await tester.pump(_m.press ~/ 2);
      expect(_offstage(tester, 'a'), isFalse);
      expect(_opacity(tester, 'a'), inExclusiveRange(0, 1));
      await tester.pump(_m.press);
      expect(_slot('a'), findsOneWidget);
      expect(_offstage(tester, 'a'), isTrue);
      await tester.pumpAndSettle();
      expect(_slot('a'), findsOneWidget);
      expect(_offstage(tester, 'a'), isTrue);
      expect(log.of('dispose:a'), 0);
    });

    testWidgets('tickers run only in the current child', (tester) async {
      final log = _Log();
      await tester.pumpWidget(_deck(log, current: 'a'));
      expect(_tickers(tester, 'a'), isTrue);
      await tester.pumpWidget(_deck(log, current: 'b'));
      await tester.pump(_m.press ~/ 2);
      expect(_tickers(tester, 'a'), isFalse, reason: 'outgoing');
      expect(_tickers(tester, 'b'), isTrue);
      await tester.pumpAndSettle();
      expect(_tickers(tester, 'a'), isFalse, reason: 'idle');
      expect(_tickers(tester, 'b'), isTrue);
      await tester.pumpWidget(_deck(log, current: 'b', tickerEnabled: false));
      expect(_tickers(tester, 'b'), isFalse);
    });

    testWidgets('outgoing and idle slots are passive; touches are ignored', (
      tester,
    ) async {
      final log = _Log();
      await tester.pumpWidget(_deck(log, current: 'a'));
      expect(_ignoring(tester, 'a'), isFalse);
      expect(_semanticsExcluded(tester, 'a'), isFalse);
      expect(_focusExcluded(tester, 'a'), isFalse);
      await tester.pumpWidget(_deck(log, current: 'b'));
      await tester.pump(_m.press ~/ 2);
      for (final f in [_ignoring, _semanticsExcluded, _focusExcluded]) {
        expect(f(tester, 'a'), isTrue, reason: 'outgoing');
        expect(f(tester, 'b'), isFalse, reason: 'incoming');
      }
      await tester.pump(_m.followAfter + _m.move);
      await tester.tap(_probe('b'));
      expect(log.of('tap:a'), 0);
      expect(log.of('tap:b'), 1);
      await tester.pumpAndSettle();
      for (final f in [_ignoring, _semanticsExcluded, _focusExcluded]) {
        expect(f(tester, 'a'), isTrue, reason: 'idle');
      }
    });

    testWidgets('removing an id unmounts and forgets it', (tester) async {
      final log = _Log();
      await tester.pumpWidget(_deck(log, current: 'a'));
      await tester.pumpWidget(_deck(log, current: 'b'));
      await tester.pumpAndSettle();
      expect(_slot('a'), findsOneWidget);
      await tester.pumpWidget(_deck(log, current: 'b', ids: ['b', 'c']));
      await tester.pumpAndSettle();
      expect(_slot('a'), findsNothing);
      expect(log.of('dispose:a'), 1);
      // Put it back: it was forgotten, so it is not built until it shows.
      await tester.pumpWidget(_deck(log, current: 'b'));
      await tester.pumpAndSettle();
      expect(_slot('a'), findsNothing);
      await tester.pumpWidget(_deck(log, current: 'a'));
      await tester.pumpAndSettle();
      expect(log.of('init:a'), 2);
      expect(_state(tester, 'a').count, 0);
    });

    testWidgets('offstage keeps every visited child mounted and passive', (
      tester,
    ) async {
      final log = _Log();
      await tester.pumpWidget(_deck(log, current: 'a'));
      await tester.pumpWidget(_deck(log, current: 'b'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(_deck(log, current: 'b', offstage: true));
      for (final id in ['a', 'b']) {
        expect(_slot(id), findsOneWidget);
        expect(_offstage(tester, id), isTrue, reason: id);
        expect(_tickers(tester, id), isFalse, reason: id);
        expect(_ignoring(tester, id), isTrue, reason: id);
        expect(_semanticsExcluded(tester, id), isTrue, reason: id);
      }
      expect(log.of('dispose:a') + log.of('dispose:b'), 0);
      await tester.pumpWidget(_deck(log, current: 'b'));
      expect(_offstage(tester, 'b'), isFalse);
      expect(_tickers(tester, 'b'), isTrue);
      expect(log.of('init:b'), 1);
    });

    testWidgets('a current id that is not a child asserts', (tester) async {
      await tester.pumpWidget(_deck(_Log(), current: 'z'));
      expect(tester.takeException(), isAssertionError);
    });
  });

  group('NocheFollowDeck motion', () {
    /// Pumps to [at] after the change a to [to] began.
    Future<void> follow(
      WidgetTester tester, {
      String from = 'a',
      required String to,
      NocheFollowSide? side,
      bool rtl = false,
      bool reduced = false,
      Duration at = Duration.zero,
    }) async {
      final log = _Log();
      await tester.pumpWidget(
        _deck(log, current: from, rtl: rtl, reduced: reduced),
      );
      await tester.pumpWidget(
        _deck(log, current: to, side: side, rtl: rtl, reduced: reduced),
      );
      await tester.pump(at);
    }

    final at = _m.followAfter + const Duration(milliseconds: 20);

    testWidgets('incoming waits followAfter, then slides in from the end', (
      tester,
    ) async {
      await follow(tester, to: 'b', side: NocheFollowSide.end);
      expect(_opacity(tester, 'b'), 0);
      expect(_dx(tester, 'b'), NocheMotion.tab);
      await tester.pump(_m.followAfter ~/ 2);
      expect(_opacity(tester, 'b'), 0);
      await tester.pump(_m.followAfter ~/ 2 + const Duration(milliseconds: 20));
      expect(_opacity(tester, 'b'), greaterThan(0));
      expect(_dx(tester, 'b'), inExclusiveRange(0, NocheMotion.tab));
      await tester.pumpAndSettle();
      expect(_opacity(tester, 'b'), 1);
      expect(_dx(tester, 'b'), 0);
    });

    testWidgets('side start slides in from the start', (tester) async {
      await follow(tester, to: 'b', side: NocheFollowSide.start, at: at);
      expect(_dx(tester, 'b'), inExclusiveRange(-NocheMotion.tab, 0));
    });

    testWidgets('RTL mirrors both sides', (tester) async {
      await follow(
        tester,
        to: 'b',
        side: NocheFollowSide.end,
        rtl: true,
        at: at,
      );
      expect(_dx(tester, 'b'), inExclusiveRange(-NocheMotion.tab, 0));
      await follow(
        tester,
        to: 'b',
        side: NocheFollowSide.start,
        rtl: true,
        at: at,
      );
      expect(_dx(tester, 'b'), inExclusiveRange(0, NocheMotion.tab));
    });

    testWidgets('side is derived from the deck order', (tester) async {
      await follow(tester, from: 'a', to: 'c', at: at);
      expect(_dx(tester, 'c'), greaterThan(0), reason: 'a to c goes forward');
      await follow(tester, from: 'c', to: 'a', at: at);
      expect(_dx(tester, 'a'), lessThan(0), reason: 'c to a goes back');
    });

    testWidgets('a given side wins over the deck order', (tester) async {
      await follow(
        tester,
        from: 'a',
        to: 'c',
        side: NocheFollowSide.start,
        at: at,
      );
      expect(_dx(tester, 'c'), lessThan(0));
    });

    testWidgets('reduced motion: no distance, same timing', (tester) async {
      final r = NocheMotion.reduced;
      await follow(tester, to: 'b', reduced: true);
      expect(_dx(tester, 'b'), 0);
      expect(_opacity(tester, 'b'), 0);
      await tester.pump(r.followAfter + r.move ~/ 2);
      expect(_dx(tester, 'b'), 0);
      expect(_opacity(tester, 'b'), inExclusiveRange(0, 1));
      await tester.pumpAndSettle();
      expect(_opacity(tester, 'b'), 1);
      expect(_offstage(tester, 'a'), isTrue);
    });

    testWidgets('platform disableAnimations does not shorten the follow '
        '(AnimationBehavior.preserve)', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final r = NocheMotion.reduced;
      await follow(tester, to: 'b', reduced: true);
      expect(_dx(tester, 'b'), 0);
      expect(_opacity(tester, 'b'), 0);
      await tester.pump(r.followAfter + r.quick ~/ 2);
      expect(_dx(tester, 'b'), 0);
      expect(
        _opacity(tester, 'b'),
        moreOrLessEquals(NocheMotion.enter.transform(0.5), epsilon: 1e-6),
      );
      await tester.pump(r.quick ~/ 2);
      expect(_dx(tester, 'b'), 0);
      expect(_opacity(tester, 'b'), 1);
      expect(_offstage(tester, 'a'), isTrue);
      await tester.pumpAndSettle();
      expect(_opacity(tester, 'b'), 1);
      expect(_offstage(tester, 'a'), isTrue);
    });

    testWidgets('a change in the middle of a follow restarts it', (
      tester,
    ) async {
      final log = _Log();
      await tester.pumpWidget(_deck(log, current: 'a'));
      await tester.pumpWidget(_deck(log, current: 'b'));
      await tester.pump(const Duration(milliseconds: 20));
      await tester.pumpWidget(_deck(log, current: 'c'));
      // B is the outgoing one now, A went straight to idle.
      expect(_offstage(tester, 'a'), isTrue);
      expect(_offstage(tester, 'b'), isFalse);
      expect(_ignoring(tester, 'b'), isTrue);
      expect(_opacity(tester, 'c'), 0);
      await tester.pump(_m.press ~/ 2);
      expect(_opacity(tester, 'b'), inExclusiveRange(0, 1));
      await tester.pump(_m.press);
      expect(_offstage(tester, 'b'), isTrue);
      await tester.pumpAndSettle();
      expect(_opacity(tester, 'c'), 1);
      expect(_dx(tester, 'c'), 0);
      for (final id in ['a', 'b', 'c']) {
        expect(log.of('init:$id'), 1);
        expect(log.of('dispose:$id'), 0);
      }
    });

    testWidgets('disposes its controller with the deck', (tester) async {
      final log = _Log();
      await tester.pumpWidget(_deck(log, current: 'a'));
      await tester.pumpWidget(_deck(log, current: 'b'));
      await tester.pump(const Duration(milliseconds: 20));
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
      expect(tester.binding.transientCallbackCount, 0);
      expect(log.of('dispose:a'), 1);
      expect(log.of('dispose:b'), 1);
    });
  });

  group('NocheFollowDeck source', () {
    test('uses no GlobalKey', () {
      expect(
        File('lib/src/noche_follow_deck.dart').readAsStringSync(),
        isNot(contains('GlobalKey')),
      );
    });
  });

  group('NocheFollowDeck gallery golden', () {
    testWidgets('the deck settled on its second slot', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 300);
      addTearDown(tester.view.reset);
      final key = GlobalKey();
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(390, 300),
            devicePixelRatio: 1,
            disableAnimations: true,
          ),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: coquiTheme(),
            home: Align(
              alignment: AlignmentDirectional.topCenter,
              child: RepaintBoundary(
                key: key,
                child: const SizedBox(
                  width: 390,
                  height: 300,
                  child: NocheFollowDeckGalleryPage(),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(NocheFollowDeckGalleryPage.switchKey('one')));
      await tester.tap(find.text('+1'));
      await tester.pump();
      expect(find.text('count 1'), findsOneWidget);
      await tester.tap(find.byKey(NocheFollowDeckGalleryPage.switchKey('two')));
      await tester.pumpAndSettle();
      // The first slot keeps its count while it is away.
      await tester.tap(find.byKey(NocheFollowDeckGalleryPage.switchKey('one')));
      await tester.pumpAndSettle();
      expect(find.text('count 1'), findsOneWidget);
      await tester.tap(find.byKey(NocheFollowDeckGalleryPage.switchKey('two')));
      await tester.pumpAndSettle();
      expect(find.text('slot two'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byKey(key),
        matchesGoldenFile('goldens/noche_follow_deck.png'),
      );
    });
  });
}
