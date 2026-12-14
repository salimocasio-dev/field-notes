import 'dart:io';

import 'package:coqui_ui/coqui_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _tabs = {
  NocheTabs.library: CoquiLabels.library,
  NocheTabs.words: CoquiLabels.words,
  NocheTabs.map: CoquiLabels.map,
  NocheTabs.speak: CoquiLabels.speak,
  NocheTabs.me: CoquiLabels.me,
};

const _bottomKey = Key('bottom-button');

void _size(WidgetTester tester, Size size) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
}

Widget _tallColumn(VoidCallback onBottom) => Column(
  mainAxisSize: MainAxisSize.min,
  children: [
    for (var i = 0; i < 30; i++) SizedBox(height: 48, child: Text('row $i')),
    NochePrimaryButton(
      key: _bottomKey,
      label: 'Open a backup file',
      onPressed: onBottom,
    ),
  ],
);

Widget _app(Widget Function(BuildContext context) openerBuilder) => MaterialApp(
  theme: coquiTheme(),
  home: Builder(builder: (context) => Scaffold(body: openerBuilder(context))),
);

Future<void> _open(
  WidgetTester tester, {
  required Widget Function(BuildContext, VoidCallback) builder,
  bool scrim = true,
  bool dismissible = true,
  Widget Function(Widget opener)? underneath,
}) async {
  late BuildContext ctx;
  await tester.pumpWidget(
    _app((context) {
      ctx = context;
      return underneath?.call(const SizedBox()) ?? const SizedBox();
    }),
  );
  showNocheSheet<void>(
    ctx,
    title: 'Backup',
    scrim: scrim,
    dismissible: dismissible,
    builder: builder,
  );
  await tester.pumpAndSettle();
}

Rect _surface(WidgetTester tester) => tester.getRect(find.byType(NocheSheet));

Finder _sheetScrollable() => find.descendant(
  of: find.byType(NocheSheet),
  matching: find.byType(Scrollable),
);

Rect _drawn(WidgetTester tester) => tester.getRect(
  find.descendant(
    of: find.byType(NocheSheet),
    matching: find.byType(ClipRRect),
  ),
);

void main() {
  setUpAll(() async {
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
  });

  group('NocheSheet height', () {
    testWidgets('phone: a tall sheet is capped and scrolls', (tester) async {
      _size(tester, const Size(390, 844));
      var fired = 0;
      await _open(tester, builder: (c, close) => _tallColumn(() => fired++));
      expect(tester.takeException(), isNull);
      expect(_surface(tester).height, lessThanOrEqualTo(844 * 0.88 + 0.5));
      await tester.scrollUntilVisible(
        find.byKey(_bottomKey),
        100,
        scrollable: _sheetScrollable(),
      );
      await tester.pumpAndSettle();
      expect(
        tester.getRect(find.byKey(_bottomKey)).bottom,
        lessThanOrEqualTo(844),
      );
      await tester.tap(find.byKey(_bottomKey));
      expect(fired, 1);
    });

    testWidgets('phone: a short sheet stays short', (tester) async {
      _size(tester, const Size(390, 844));
      await _open(tester, builder: (c, close) => const Text('One line'));
      final r = _surface(tester);
      expect(r.height, lessThan(300));
      expect(r.bottom, 844);
    });

    testWidgets('a sheet in an unbounded parent is bounded', (tester) async {
      _size(tester, const Size(390, 844));
      var fired = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: coquiTheme(),
          home: Material(
            child: Column(
              children: [NocheSheet(child: _tallColumn(() => fired++))],
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(_surface(tester).height, lessThanOrEqualTo(844 * 0.88 + 0.5));
      await tester.scrollUntilVisible(
        find.byKey(_bottomKey),
        100,
        scrollable: _sheetScrollable(),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(_bottomKey));
      expect(fired, 1);
    });

    testWidgets('scrollable: false is bounded by the sheet', (tester) async {
      _size(tester, const Size(390, 844));
      await tester.pumpWidget(
        MaterialApp(
          theme: coquiTheme(),
          home: Material(
            child: NocheSheetOverlay(
              sheet: NocheSheet(
                scrollable: false,
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (var i = 0; i < 60; i++)
                      SizedBox(height: 48, child: Text('row $i')),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(_surface(tester).height, lessThanOrEqualTo(844));
    });
  });

  group('NocheSheet width', () {
    testWidgets('desktop: 640 wide and centred; phone: full width', (
      tester,
    ) async {
      _size(tester, const Size(1280, 800));
      await _open(tester, builder: (c, close) => const Text('Short'));
      final d = _drawn(tester);
      expect(d.width, closeTo(640, 0.5));
      expect(d.center.dx, closeTo(640, 0.5));

      _size(tester, const Size(390, 844));
      await tester.pumpAndSettle();
      expect(_drawn(tester).width, closeTo(390, 0.5));
    });

    for (final dismissible in [true, false]) {
      testWidgets('desktop scrimless, dismissible: $dismissible: a tap beside '
          'the sheet does not reach the page', (tester) async {
        _size(tester, const Size(1280, 800));
        var pageTaps = 0;
        await _open(
          tester,
          scrim: false,
          dismissible: dismissible,
          underneath: (_) => GestureDetector(
            key: const Key('page'),
            behavior: HitTestBehavior.opaque,
            onTap: () => pageTaps++,
            child: const SizedBox.expand(),
          ),
          builder: (c, close) => const Text('Short'),
        );
        expect(find.byType(NocheSheet), findsOneWidget);
        await tester.tapAt(const Offset(100, 790));
        await tester.pumpAndSettle();
        expect(pageTaps, 0);
        expect(
          find.byType(NocheSheet),
          dismissible ? findsNothing : findsOneWidget,
        );
      });
    }
  });

  group('NocheTabBar ring radius', () {
    Pressable pressableOf(WidgetTester tester, String id) =>
        tester.widget<Pressable>(
          find.descendant(
            of: find.byKey(NocheTabBar.itemKey(id)),
            matching: find.byType(Pressable),
          ),
        );

    Rect rectOf(WidgetTester tester, String id) => tester.getRect(
      find.descendant(
        of: find.byKey(NocheTabBar.itemKey(id)),
        matching: find.byType(Pressable),
      ),
    );

    testWidgets('first and last tab rings follow the bar ends', (tester) async {
      _size(tester, const Size(390, 844));
      await tester.pumpWidget(
        MaterialApp(
          theme: coquiTheme(),
          home: Material(
            color: NocheColors.ground,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: NocheTabBar(
                selectedId: NocheTabs.words,
                tabNames: _tabs,
                onTap: (_) {},
              ),
            ),
          ),
        ),
      );
      const outer = Radius.circular(NocheSize.tabBarRadius);
      const inner = Radius.circular(NocheSize.tileRadius);
      final first = pressableOf(
        tester,
        NocheTabs.order.first,
      ).rimRadius.resolve(TextDirection.ltr);
      final last = pressableOf(
        tester,
        NocheTabs.order.last,
      ).rimRadius.resolve(TextDirection.ltr);
      final mid = pressableOf(
        tester,
        NocheTabs.words,
      ).rimRadius.resolve(TextDirection.ltr);
      expect([first.topLeft, first.bottomLeft], [outer, outer]);
      expect([first.topRight, first.bottomRight], [inner, inner]);
      expect([last.topRight, last.bottomRight], [outer, outer]);
      expect([last.topLeft, last.bottomLeft], [inner, inner]);
      expect(
        [mid.topLeft, mid.topRight, mid.bottomLeft, mid.bottomRight],
        [inner, inner, inner, inner],
      );

      final bar = tester.getRect(
        find.byWidgetPredicate(
          (w) =>
              w is DecoratedBox &&
              w.decoration is BoxDecoration &&
              (w.decoration as BoxDecoration).borderRadius ==
                  BorderRadius.circular(NocheSize.tabBarRadius),
        ),
      );
      final f = rectOf(tester, NocheTabs.order.first);
      final l = rectOf(tester, NocheTabs.order.last);
      expect([f.left, f.top, f.bottom], [bar.left, bar.top, bar.bottom]);
      expect([l.right, l.top, l.bottom], [bar.right, bar.top, bar.bottom]);

      // A keyboard focus ring on the first tab draws without an error.
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional;
      addTearDown(
        () => FocusManager.instance.highlightStrategy =
            FocusHighlightStrategy.automatic,
      );
      for (var i = 0; i < 6; i++) {
        final focused = FocusManager.instance.primaryFocus;
        final node = Focus.maybeOf(
          tester.element(
            find.descendant(
              of: find.byKey(NocheTabBar.itemKey(NocheTabs.order.first)),
              matching: find.byType(Pressable),
            ),
          ),
        );
        if (focused != null && focused == node) break;
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      expect(tester.takeException(), isNull);
    });
  });
}
