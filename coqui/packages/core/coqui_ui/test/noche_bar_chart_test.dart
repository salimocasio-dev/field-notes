import 'package:coqui_ui/coqui_ui.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const _topOnly = BorderRadius.vertical(top: Radius.circular(8));

Widget _harness(
  Widget chart, {
  TextDirection dir = TextDirection.ltr,
  bool reduced = false,
}) => Directionality(
  textDirection: dir,
  child: MediaQuery(
    data: MediaQueryData(
      size: const Size(390, 844),
      devicePixelRatio: 1,
      disableAnimations: reduced,
    ),
    child: Align(
      alignment: AlignmentDirectional.topStart,
      child: SizedBox(width: 300, child: chart),
    ),
  ),
);

Finder _bar(int i) => find.byKey(ValueKey('noche_bar_$i'));
Finder _clip(int i) => find.byKey(ValueKey('noche_bar_clip_$i'));

double _barH(WidgetTester t, int i) => t.getSize(_bar(i)).height;
double _barBottom(WidgetTester t, int i) => t.getRect(_bar(i)).bottom;

double _clipFrac(WidgetTester t, int i) =>
    t.widget<ClipRRect>(_clip(i)).clipper!.getClip(const Size(20, 100)).height /
    100.0;

BoxDecoration _decoration(WidgetTester t, int i) =>
    t
            .widget<DecoratedBox>(
              find.descendant(of: _bar(i), matching: find.byType(DecoratedBox)),
            )
            .decoration
        as BoxDecoration;

/// Baseline of the plot: the chart's bottom less the label line (16) and gap (8).
double _baseline(WidgetTester t) =>
    t.getRect(find.byType(NocheBarChart)).bottom - 16 - 8;

Future<void> _settled(
  WidgetTester t,
  Widget chart, {
  bool reduced = false,
}) async {
  await t.pumpWidget(_harness(chart, reduced: reduced));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('top-only corners and flat bottoms on one baseline', (t) async {
    await _settled(
      t,
      const NocheBarChart(
        items: [
          NocheBarItem(label: 'a', value: 10),
          NocheBarItem(label: 'b', value: 40, highlighted: true),
          NocheBarItem(label: 'c', value: 25),
        ],
      ),
    );
    final baseline = _baseline(t);
    for (var i = 0; i < 3; i++) {
      expect(_decoration(t, i).borderRadius, _topOnly);
      expect(_barBottom(t, i), baseline);
      final rr = t
          .widget<ClipRRect>(_clip(i))
          .clipper!
          .getClip(const Size(20, 100));
      expect(rr.tlRadius, const Radius.circular(8));
      expect(rr.trRadius, const Radius.circular(8));
      expect(rr.blRadius, Radius.zero);
      expect(rr.brRadius, Radius.zero);
      expect(t.widget<ClipRRect>(_clip(i)).clipBehavior, Clip.none);
    }
    expect(NocheBarChart.minBarHeight, 12);
    expect(NocheBarChart.barTopRadius, 8);
  });

  group('minimum height', () {
    testWidgets('goal 120, value 12 is 12 + 0.1 * 52 = 17.2', (t) async {
      await _settled(
        t,
        const NocheBarChart(
          showValues: false,
          goal: 120,
          items: [
            NocheBarItem(label: 'a', value: 12),
            NocheBarItem(label: 'b', value: 41),
          ],
        ),
      );
      expect(_barH(t, 0), closeTo(17.2, 0.001));
      expect(_barH(t, 1), closeTo(12 + 41 / 120 * 52, 0.001));
    });

    testWidgets('no goal, max 180, value 12 is 12 + 12/180 * 52', (t) async {
      await _settled(
        t,
        const NocheBarChart(
          showValues: false,
          items: [
            NocheBarItem(label: 'a', value: 12),
            NocheBarItem(label: 'b', value: 180),
          ],
        ),
      );
      expect(_barH(t, 0), closeTo(12 + 12 / 180 * 52, 0.001));
      expect(_barH(t, 1), 64);
    });

    testWidgets('value 1 against 1000 is 12 + 0.001 * 52', (t) async {
      await _settled(
        t,
        const NocheBarChart(
          showValues: false,
          items: [
            NocheBarItem(label: 'a', value: 1),
            NocheBarItem(label: 'b', value: 1000),
          ],
        ),
      );
      expect(_barH(t, 0), closeTo(12.052, 0.001));
    });

    testWidgets('floor is clamped to a plot of 10', (t) async {
      await _settled(
        t,
        const NocheBarChart(
          showValues: false,
          barAreaHeight: 10,
          items: [
            NocheBarItem(label: 'a', value: 0.01),
            NocheBarItem(label: 'b', value: 1000),
          ],
        ),
      );
      expect(_barH(t, 0), 10);
      expect(_barH(t, 1), 10);
    });

    testWidgets('the goal line keeps its true proportional place', (t) async {
      await _settled(
        t,
        const NocheBarChart(
          showValues: false,
          goal: 120,
          items: [
            NocheBarItem(label: 'a', value: 12),
            NocheBarItem(label: 'b', value: 120),
          ],
        ),
      );
      final chart = t.getRect(find.byType(NocheBarChart));
      final line = t.getRect(
        find
            .descendant(
              of: find.byType(NocheBarChart),
              matching: find.byType(CustomPaint),
            )
            .first,
      );
      // 16 label line + 8 gap + 64 (goal is the max, full plot height).
      expect(chart.bottom - line.bottom, 16 + 8 + 64);
      expect(line.height, 1);
    });
  });

  testWidgets('a value below the goal stays below the goal line', (t) async {
    await _settled(
      t,
      const NocheBarChart(
        showValues: false,
        goal: 30,
        items: [
          NocheBarItem(label: 'a', value: 12),
          NocheBarItem(label: 'b', value: 30),
          NocheBarItem(label: 'c', value: 180),
        ],
      ),
    );
    final line = t.getRect(
      find
          .descendant(
            of: find.byType(NocheBarChart),
            matching: find.byType(CustomPaint),
          )
          .first,
    );
    final top0 = t.getRect(_bar(0)).top;
    final top1 = t.getRect(_bar(1)).top;
    expect(_barH(t, 0), closeTo(12 + 12 / 180 * 52, 0.001));
    expect(_barH(t, 1), closeTo(12 + 30 / 180 * 52, 0.001));
    expect(_barH(t, 2), 64);
    // The line's bottom edge is the goal height.
    expect(top0, greaterThan(line.bottom + 3));
    expect(top1, closeTo(line.bottom, 0.5));
  });

  testWidgets('zero and negative values draw no bar', (t) async {
    await _settled(
      t,
      const NocheBarChart(
        showValues: false,
        items: [
          NocheBarItem(label: 'a', value: 0),
          NocheBarItem(label: 'b', value: -5),
          NocheBarItem(label: 'c', value: 10),
        ],
      ),
    );
    expect(_barH(t, 0), 0);
    expect(_barH(t, 1), 0);
    expect(_barH(t, 2), 64);
  });

  group('growth animation', () {
    testWidgets('bars grow in height from the baseline, nothing else moves', (
      t,
    ) async {
      const items = [
        NocheBarItem(label: 'a', value: 100),
        NocheBarItem(label: 'b', value: 60),
        NocheBarItem(label: 'c', value: 1),
      ];
      const chart = NocheBarChart(items: items);
      await t.pumpWidget(_harness(chart));
      await t.pump(const Duration(milliseconds: 150));

      final finalH = [96.0, 12 + 0.6 * 84, 12 + 0.01 * 84];
      final baseline = _baseline(t);
      final valueY = [
        for (final v in ['100', '60', '1']) t.getTopLeft(find.text(v)).dy,
      ];
      var checked = 0;
      for (var i = 0; i < 3; i++) {
        final f = _clipFrac(t, i);
        if (f <= 0 || f >= 1) continue;
        checked++;
        expect(_barBottom(t, i), baseline);
        expect(_barH(t, i), closeTo(finalH[i] * f, 0.01));
        expect(_barH(t, i), greaterThan(0));
        expect(_barH(t, i), lessThan(finalH[i]));
        expect(t.getSize(_clip(i)).height, closeTo(finalH[i], 0.001));
        expect(_decoration(t, i).borderRadius, _topOnly);
      }
      expect(checked, greaterThan(0));
      final floored = _clipFrac(t, 2);
      if (floored > 0 && floored < 1) {
        expect(_barH(t, 2), closeTo(finalH[2] * floored, 0.01));
      }

      await t.pumpAndSettle();
      for (var i = 0; i < 3; i++) {
        expect(_barH(t, i), closeTo(finalH[i], 0.001));
      }
      final settledY = [
        for (final v in ['100', '60', '1']) t.getTopLeft(find.text(v)).dy,
      ];
      expect(valueY, settledY);
    });

    testWidgets(
      'a floored bar is its final height times the fraction mid-animation',
      (t) async {
        await t.pumpWidget(
          _harness(
            const NocheBarChart(
              items: [
                NocheBarItem(label: 'a', value: 100),
                NocheBarItem(label: 'b', value: 1),
              ],
            ),
          ),
        );
        await t.pump(const Duration(milliseconds: 100));
        final f = _clipFrac(t, 0);
        expect(f, inExclusiveRange(0, 1));
        expect(_barH(t, 0), closeTo(96 * f, 0.01));
        final f1 = _clipFrac(t, 1);
        expect(f1, inExclusiveRange(0, 1));
        expect(_barH(t, 1), closeTo((12 + 0.01 * 84) * f1, 0.01));
        await t.pumpAndSettle();
      },
    );

    testWidgets('reduced motion: full height from frame 0, opacity fades', (
      t,
    ) async {
      await t.pumpWidget(
        _harness(
          reduced: true,
          const NocheBarChart(
            showValues: false,
            items: [NocheBarItem(label: 'a', value: 10)],
          ),
        ),
      );
      expect(_barH(t, 0), 64);
      expect(_clipFrac(t, 0), 1.0);
      final opacity = t
          .widget<Opacity>(
            find.ancestor(of: _clip(0), matching: find.byType(Opacity)).first,
          )
          .opacity;
      expect(opacity, lessThan(1.0));
      await t.pumpAndSettle();
      expect(
        t
            .widget<Opacity>(
              find.ancestor(of: _clip(0), matching: find.byType(Opacity)).first,
            )
            .opacity,
        1.0,
      );
      expect(_barH(t, 0), 64);
    });
  });

  testWidgets('RTL: bars bottom-aligned with top-only corners', (t) async {
    await t.pumpWidget(
      _harness(
        dir: TextDirection.rtl,
        const NocheBarChart(
          showValues: false,
          items: [
            NocheBarItem(label: 'a', value: 5),
            NocheBarItem(label: 'b', value: 40),
          ],
        ),
      ),
    );
    await t.pumpAndSettle();
    final baseline = _baseline(t);
    for (var i = 0; i < 2; i++) {
      expect(_barBottom(t, i), baseline);
      expect(_decoration(t, i).borderRadius, _topOnly);
    }
    expect(_barH(t, 1), 64);
  });
}
