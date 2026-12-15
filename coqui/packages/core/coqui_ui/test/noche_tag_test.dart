import 'dart:io';

import 'package:coqui_ui/coqui_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../tool/gallery/noche_tag.dart';

const _icon = NocheIconData([
  NocheIconShape('M4 10H20V16H4Z'),
  NocheIconShape('M6 16V19M18 16V19'),
]);

const _name = 'La sala';
const _long = 'La habitación de los abuelos y de las abuelas de la casa';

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
  bool disableAnimations = true,
}) => Directionality(
  textDirection: textDirection,
  child: MediaQuery(
    data: MediaQueryData(
      size: const Size(600, 400),
      disableAnimations: disableAnimations,
    ),
    child: Material(
      color: NocheColors.ground,
      child: Align(alignment: AlignmentDirectional.topStart, child: child),
    ),
  ),
);

NocheTag _tag({
  NocheTagState state = NocheTagState.named,
  NocheIconData? icon = _icon,
  String? name = _name,
  String script = 'Latn',
  Locale? locale,
  NocheTagGrow grow = NocheTagGrow.end,
  VoidCallback? onPressed,
  String? semanticLabel,
}) => NocheTag(
  state: state,
  icon: icon,
  name: name,
  script: script,
  locale: locale,
  growToward: grow,
  onPressed: onPressed,
  semanticLabel: semanticLabel,
);

Rect _rect(WidgetTester tester, Finder finder) => tester.getRect(finder);

Rect _touch(WidgetTester tester) => _rect(tester, find.byType(NocheTag));

Rect _chip(WidgetTester tester) => _rect(tester, find.byKey(NocheTag.chipKey));

double _nameWidth(WidgetTester tester) =>
    tester.getSize(find.byKey(NocheTag.nameKey)).width;

BoxDecoration _decoration(WidgetTester tester) =>
    tester.widget<DecoratedBox>(find.byKey(NocheTag.chipKey)).decoration
        as BoxDecoration;

Color _iconColour(WidgetTester tester) {
  final paint = tester.widget<CustomPaint>(
    find.descendant(
      of: find.byKey(NocheTag.iconKey),
      matching: find.byType(CustomPaint),
    ),
  );
  // The painter's colour is what draws the glyph.
  return (paint.painter! as dynamic).color as Color;
}

Color _nameColour(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(NocheTag.nameKey)).style!.color!;

void main() {
  setUpAll(_loadFonts);

  group('sizes', () {
    testWidgets('rest with an icon is a 32 disc in a 48 touch box', (
      tester,
    ) async {
      await tester.pumpWidget(_host(_tag(state: NocheTagState.rest)));
      expect(_touch(tester).size, const Size(48, 48));
      expect(_chip(tester).size, const Size(32, 32));
      expect(find.byKey(NocheTag.nameKey), findsNothing);
      expect(_decoration(tester).borderRadius, BorderRadius.circular(16));
    });

    testWidgets('named with an icon is 8 + 16 + 8 + name + 12', (tester) async {
      await tester.pumpWidget(_host(_tag()));
      final text = _nameWidth(tester);
      expect(text, greaterThan(20));
      expect(_chip(tester).width, 8 + 16 + 8 + text + 12);
      expect(_chip(tester).height, 32);
      expect(_touch(tester).width, _chip(tester).width + 16);
      expect(_touch(tester).height, 48);
      // The chip sits 8 in from every side of the touch box.
      expect(_chip(tester).left - _touch(tester).left, 8);
      expect(_chip(tester).top - _touch(tester).top, 8);
    });

    testWidgets('named with growToward start is the same size', (tester) async {
      await tester.pumpWidget(_host(_tag(grow: NocheTagGrow.start)));
      expect(_chip(tester).width, 8 + 16 + 8 + _nameWidth(tester) + 12);
    });

    testWidgets('text only named is 12 + name + 12; at rest an empty disc', (
      tester,
    ) async {
      await tester.pumpWidget(_host(_tag(icon: null)));
      expect(_chip(tester).width, 12 + _nameWidth(tester) + 12);
      expect(find.byKey(NocheTag.iconKey), findsNothing);

      await tester.pumpWidget(
        _host(_tag(icon: null, state: NocheTagState.rest)),
      );
      expect(_chip(tester).size, const Size(32, 32));
      expect(find.byKey(NocheTag.iconKey), findsNothing);
      expect(find.byKey(NocheTag.nameKey), findsNothing);
    });

    testWidgets('icon only is a 32 disc in every state', (tester) async {
      for (final state in NocheTagState.values) {
        await tester.pumpWidget(_host(_tag(state: state, name: null)));
        expect(_chip(tester).size, const Size(32, 32), reason: '$state');
        expect(_touch(tester).size, const Size(48, 48), reason: '$state');
      }
    });

    testWidgets('a text-only chip is never narrower than 32', (tester) async {
      for (final state in NocheTagState.values) {
        for (final pressable in [true, false]) {
          await tester.pumpWidget(
            _host(
              _tag(
                state: state,
                icon: null,
                name: 'I',
                onPressed: pressable ? () {} : null,
              ),
            ),
          );
          final reason = '$state pressable $pressable';
          expect(_chip(tester).width, greaterThanOrEqualTo(32), reason: reason);
          expect(_chip(tester).height, 32, reason: reason);
          expect(
            _touch(tester).width,
            greaterThanOrEqualTo(48),
            reason: reason,
          );
          expect(_touch(tester).height, 48, reason: reason);
        }
      }
      // Named, the short name sits in the middle of the 32.
      await tester.pumpWidget(_host(_tag(icon: null, name: 'I')));
      expect(_chip(tester).width, 32);
      expect(
        tester.getRect(find.byKey(NocheTag.nameKey)).center.dx,
        closeTo(_chip(tester).center.dx, 0.001),
      );
    });

    testWidgets('a short text-only name taps at the edge of its box', (
      tester,
    ) async {
      var taps = 0;
      await tester.pumpWidget(
        _host(_tag(icon: null, name: 'I', onPressed: () => taps++)),
      );
      final box = _touch(tester);
      expect(box.size.width, greaterThanOrEqualTo(48));
      expect(box.size.height, 48);
      for (final point in [
        box.topLeft + const Offset(1, 1),
        box.bottomRight - const Offset(1, 1),
      ]) {
        await tester.tapAt(point);
      }
      expect(taps, 2);
    });

    testWidgets('a long name stops at 176 with an ellipsis on one line', (
      tester,
    ) async {
      for (final icon in [_icon, null]) {
        await tester.pumpWidget(_host(_tag(name: _long, icon: icon)));
        expect(_chip(tester).width, 176, reason: 'icon $icon');
        final text = tester.widget<Text>(find.byKey(NocheTag.nameKey));
        expect(text.overflow, TextOverflow.ellipsis);
        expect(text.maxLines, 1);
        expect(text.softWrap, isFalse);
      }
      // The touch box stays 16 wider than the chip.
      expect(_touch(tester).width, 176 + 16);
    });

    testWidgets('the touch box is 48 x 48 or more in every state', (
      tester,
    ) async {
      for (final state in NocheTagState.values) {
        for (final icon in [_icon, null]) {
          for (final name in [_name, null]) {
            for (final pressable in [true, false]) {
              await tester.pumpWidget(
                _host(
                  _tag(
                    state: state,
                    icon: icon,
                    name: name,
                    onPressed: pressable ? () {} : null,
                  ),
                ),
              );
              final size = _touch(tester).size;
              final reason =
                  '$state icon $icon name $name pressable $pressable';
              expect(size.height, 48, reason: reason);
              expect(size.width, greaterThanOrEqualTo(48), reason: reason);
              if (pressable) {
                final hit = tester.getSize(
                  find.descendant(
                    of: find.byType(NocheTag),
                    matching: find.byType(GestureDetector),
                  ),
                );
                expect(hit, size, reason: reason);
              }
            }
          }
        }
      }
    });
  });

  group('colours', () {
    final table = <NocheTagState, (Color, Color)>{
      NocheTagState.rest: (
        NocheColors.panel.withValues(alpha: 0.72),
        NocheColors.text.withValues(alpha: 0.90),
      ),
      NocheTagState.named: (
        NocheColors.panel.withValues(alpha: 0.92),
        NocheColors.text,
      ),
      NocheTagState.next: (NocheColors.next, NocheColors.onAccent),
      NocheTagState.here: (NocheColors.chip, NocheColors.text),
      NocheTagState.locked: (
        NocheColors.panel.withValues(alpha: 0.92),
        NocheColors.label,
      ),
    };

    for (final entry in table.entries) {
      testWidgets(
        '${entry.key.name}: fill, icon and name, no border or shadow',
        (tester) async {
          final (fill, foreground) = entry.value;
          await tester.pumpWidget(_host(_tag(state: entry.key)));
          final decoration = _decoration(tester);
          expect(decoration.color, fill);
          expect(decoration.border, isNull);
          expect(decoration.boxShadow, isNull);
          expect(decoration.gradient, isNull);
          expect(
            _iconColour(tester),
            entry.key == NocheTagState.locked ? NocheColors.label : foreground,
          );
          if (entry.key != NocheTagState.rest) {
            expect(_nameColour(tester), foreground);
          }
        },
      );
    }

    testWidgets('locked draws the lock, with or without a given icon', (
      tester,
    ) async {
      for (final icon in [_icon, null]) {
        for (final name in [_name, null]) {
          await tester.pumpWidget(
            _host(_tag(state: NocheTagState.locked, icon: icon, name: name)),
          );
          final painted = tester.widget<NocheIcon>(
            find.byKey(NocheTag.iconKey),
          );
          expect(painted.data, same(NocheIcons.lock));
          expect(painted.color, NocheColors.label);
          expect(painted.size, 16);
          if (name != null) {
            expect(_nameColour(tester), NocheColors.label);
          }
        }
      }
    });

    testWidgets('the fill change takes NocheMotion.quick', (tester) async {
      await tester.pumpWidget(
        _host(_tag(state: NocheTagState.here), disableAnimations: false),
      );
      await tester.pumpWidget(
        _host(_tag(state: NocheTagState.next), disableAnimations: false),
      );
      await tester.pump(NocheMotion.quick ~/ 2);
      final mid = _decoration(tester).color!;
      expect(mid, isNot(NocheColors.chip));
      expect(mid, isNot(NocheColors.next));
      await tester.pump(NocheMotion.quick ~/ 2);
      expect(_decoration(tester).color, NocheColors.next);
    });
  });

  group('the icon never shifts', () {
    for (final dir in TextDirection.values) {
      for (final grow in [NocheTagGrow.end, NocheTagGrow.start]) {
        testWidgets('${grow.name} in ${dir.name}', (tester) async {
          const hostKey = ValueKey('guide');
          Widget tag(NocheTagState state) => _host(
            Center(
              child: SizedBox(
                key: hostKey,
                width: 400,
                height: 48,
                child: Align(
                  alignment: NocheTag.anchorFor(grow),
                  child: _tag(state: state, grow: grow),
                ),
              ),
            ),
            textDirection: dir,
            disableAnimations: false,
          );

          await tester.pumpWidget(tag(NocheTagState.rest));
          final rest = _rect(tester, find.byKey(NocheTag.iconKey));
          await tester.pumpWidget(tag(NocheTagState.named));
          await tester.pumpAndSettle();
          final named = _rect(tester, find.byKey(NocheTag.iconKey));
          expect(named, rest);
          // Part way, too.
          await tester.pumpWidget(tag(NocheTagState.rest));
          await tester.pump(const Duration(milliseconds: 100));
          await tester.pumpWidget(tag(NocheTagState.named));
          await tester.pump(const Duration(milliseconds: 100));
          expect(_rect(tester, find.byKey(NocheTag.iconKey)), rest);
          await tester.pumpAndSettle();

          // The icon's centre is 24 from the anchored edge of the guide.
          final guide = _rect(tester, find.byKey(hostKey));
          final fromStart = dir == TextDirection.ltr
              ? named.center.dx - guide.left
              : guide.right - named.center.dx;
          final fromEnd = dir == TextDirection.ltr
              ? guide.right - named.center.dx
              : named.center.dx - guide.left;
          expect(
            grow == NocheTagGrow.end ? fromStart : fromEnd,
            NocheTag.iconCentreInset,
          );
          expect(
            _rect(tester, find.byKey(NocheTag.iconKey)).size,
            const Size(16, 16),
          );
        });
      }
    }

    testWidgets('center keeps the chip centred', (tester) async {
      Widget tag(NocheTagState state) => _host(
        Center(
          child: SizedBox(
            width: 400,
            height: 48,
            child: Align(
              alignment: NocheTag.anchorFor(NocheTagGrow.center),
              child: _tag(state: state, grow: NocheTagGrow.center),
            ),
          ),
        ),
      );
      await tester.pumpWidget(tag(NocheTagState.rest));
      final rest = _chip(tester).center;
      await tester.pumpWidget(tag(NocheTagState.named));
      expect(_chip(tester).center.dx, closeTo(rest.dx, 0.001));
    });

    test('anchorFor', () {
      expect(
        NocheTag.anchorFor(NocheTagGrow.end),
        AlignmentDirectional.centerStart,
      );
      expect(
        NocheTag.anchorFor(NocheTagGrow.start),
        AlignmentDirectional.centerEnd,
      );
      expect(NocheTag.anchorFor(NocheTagGrow.center), Alignment.center);
    });
  });

  group('motion', () {
    testWidgets('the name opens over NocheMotion.move', (tester) async {
      await tester.pumpWidget(
        _host(_tag(state: NocheTagState.rest), disableAnimations: false),
      );
      expect(_chip(tester).width, 32);
      await tester.pumpWidget(
        _host(_tag(state: NocheTagState.named), disableAnimations: false),
      );
      await tester.pump(NocheMotion.move ~/ 2);
      final mid = _chip(tester).width;
      expect(mid, greaterThan(32));
      await tester.pump(NocheMotion.move ~/ 2);
      final full = _chip(tester).width;
      expect(full, greaterThan(mid));
      expect(full, 8 + 16 + 8 + _nameWidth(tester) + 12);
      await tester.pump(const Duration(milliseconds: 500));
      expect(_chip(tester).width, full);
    });

    testWidgets('the name closes over NocheMotion.move', (tester) async {
      await tester.pumpWidget(
        _host(_tag(state: NocheTagState.named), disableAnimations: false),
      );
      final full = _chip(tester).width;
      await tester.pumpWidget(
        _host(_tag(state: NocheTagState.rest), disableAnimations: false),
      );
      await tester.pump(NocheMotion.move ~/ 2);
      final mid = _chip(tester).width;
      expect(mid, lessThan(full));
      expect(mid, greaterThan(32));
      await tester.pump(NocheMotion.move ~/ 2);
      expect(_chip(tester).width, 32);
    });

    group('text only', () {
      Future<void> pumpState(
        WidgetTester tester,
        NocheTagState state, {
        NocheTagGrow grow = NocheTagGrow.end,
        bool animate = true,
      }) => tester.pumpWidget(
        _host(
          _tag(icon: null, state: state, grow: grow),
          disableAnimations: !animate,
        ),
      );

      testWidgets('rest to named opens from the disc over move', (
        tester,
      ) async {
        await pumpState(tester, NocheTagState.rest);
        expect(_chip(tester).width, 32);
        await pumpState(tester, NocheTagState.named);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 110));
        final mid = _chip(tester).width;
        await tester.pump(const Duration(milliseconds: 110));
        final full = _chip(tester).width;
        expect(mid, greaterThan(32));
        expect(mid, lessThan(full));
        expect(full, 12 + _nameWidth(tester) + 12);
        await tester.pump(const Duration(milliseconds: 500));
        expect(_chip(tester).width, full);
      });

      testWidgets('named to rest closes to the 32 disc', (tester) async {
        await pumpState(tester, NocheTagState.named);
        final full = _chip(tester).width;
        expect(full, 12 + _nameWidth(tester) + 12);
        await pumpState(tester, NocheTagState.rest);
        await tester.pump();
        // Sample the whole close: it only narrows, is strictly between the
        // open width and 32 at some point, and ends at 32.
        var last = full;
        var between = false;
        for (var ms = 0; ms < 220; ms += 10) {
          await tester.pump(const Duration(milliseconds: 10));
          final width = _chip(tester).width;
          expect(width, lessThanOrEqualTo(last), reason: '$ms ms');
          expect(width, greaterThanOrEqualTo(32), reason: '$ms ms');
          between |= width > 32 && width < full;
          last = width;
        }
        expect(between, isTrue);
        await tester.pump(const Duration(milliseconds: 500));
        expect(_chip(tester).width, 32);
        expect(find.byKey(NocheTag.nameKey), findsNothing);
      });

      testWidgets('the name keeps its anchored edge while it opens', (
        tester,
      ) async {
        for (final grow in [NocheTagGrow.end, NocheTagGrow.start]) {
          await pumpState(tester, NocheTagState.rest, grow: grow);
          await pumpState(tester, NocheTagState.named, grow: grow);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 110));
          final chip = _chip(tester);
          final name = tester.getRect(find.byKey(NocheTag.nameKey));
          if (grow == NocheTagGrow.end) {
            expect(name.left - chip.left, closeTo(12, 0.001), reason: '$grow');
          } else {
            expect(
              chip.right - name.right,
              closeTo(12, 0.001),
              reason: '$grow',
            );
          }
          await tester.pumpAndSettle();
        }
      });

      testWidgets('reduced motion is instant', (tester) async {
        await pumpState(tester, NocheTagState.rest, animate: false);
        await pumpState(tester, NocheTagState.named, animate: false);
        await tester.pump();
        expect(_chip(tester).width, 12 + _nameWidth(tester) + 12);
        await pumpState(tester, NocheTagState.rest, animate: false);
        await tester.pump();
        expect(_chip(tester).width, 32);
        expect(tester.hasRunningAnimations, isFalse);
      });

      testWidgets('built open, nothing animates on mount', (tester) async {
        await pumpState(tester, NocheTagState.named);
        expect(_chip(tester).width, 12 + _nameWidth(tester) + 12);
      });

      testWidgets('no name at any state is the empty disc', (tester) async {
        for (final state in NocheTagState.values) {
          if (state == NocheTagState.locked) continue;
          await tester.pumpWidget(
            _host(_tag(icon: null, name: null, state: state)),
          );
          expect(_chip(tester).size, const Size(32, 32), reason: '$state');
        }
      });
    });

    testWidgets('nothing animates on mount', (tester) async {
      await tester.pumpWidget(
        _host(_tag(state: NocheTagState.named), disableAnimations: false),
      );
      expect(_chip(tester).width, 8 + 16 + 8 + _nameWidth(tester) + 12);
    });

    testWidgets('reduced motion is instant', (tester) async {
      await tester.pumpWidget(_host(_tag(state: NocheTagState.rest)));
      expect(_chip(tester).width, 32);
      await tester.pumpWidget(_host(_tag(state: NocheTagState.next)));
      await tester.pump();
      expect(_chip(tester).width, 8 + 16 + 8 + _nameWidth(tester) + 12);
      expect(_decoration(tester).color, NocheColors.next);
      await tester.pumpWidget(_host(_tag(state: NocheTagState.rest)));
      await tester.pump();
      expect(_chip(tester).width, 32);
      expect(tester.hasRunningAnimations, isFalse);
    });
  });

  group('text', () {
    for (final (script, locale) in const [
      ('Latn', Locale('es')),
      ('Arab', Locale('ar')),
    ]) {
      testWidgets('$script uses the button style of its script', (
        tester,
      ) async {
        await tester.pumpWidget(
          _host(
            _tag(
              name: script == 'Arab' ? 'الصالة' : _name,
              script: script,
              locale: locale,
            ),
            textDirection: script == 'Arab'
                ? TextDirection.rtl
                : TextDirection.ltr,
          ),
        );
        final text = tester.widget<Text>(find.byKey(NocheTag.nameKey));
        final want = NocheType.forScript(NocheType.buttonStrong, script);
        expect(text.style!.fontFamily, want.fontFamily);
        expect(text.style!.fontSize, want.fontSize);
        expect(text.style!.fontWeight, want.fontWeight);
        expect(text.style!.height, want.height);
        expect(text.locale, locale);
      });
    }

    testWidgets('textDirection sets the direction of the whole tag', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          NocheTag(
            state: NocheTagState.named,
            icon: _icon,
            name: _name,
            textDirection: TextDirection.rtl,
          ),
        ),
      );
      final box = _touch(tester);
      // The icon is at the end edge of the chip: the chip's left in rtl.
      expect(
        _rect(tester, find.byKey(NocheTag.iconKey)).center.dx,
        greaterThan(_chip(tester).center.dx),
      );
      expect(box.left, 0);
    });
  });

  group('touch and semantics', () {
    testWidgets('the label is the name, once', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_host(_tag(onPressed: () {})));
      expect(find.bySemanticsLabel(_name), findsOneWidget);
      await tester.pumpWidget(_host(_tag()));
      expect(find.bySemanticsLabel(_name), findsOneWidget);
      handle.dispose();
    });

    testWidgets('semanticLabel wins', (tester) async {
      final handle = tester.ensureSemantics();
      for (final onPressed in <VoidCallback?>[() {}, null]) {
        await tester.pumpWidget(
          _host(_tag(semanticLabel: 'Salón', onPressed: onPressed)),
        );
        expect(find.bySemanticsLabel('Salón'), findsOneWidget);
        expect(find.bySemanticsLabel(_name), findsNothing);
      }
      handle.dispose();
    });

    testWidgets('an icon-only tag has no label unless given', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_host(_tag(name: null, semanticLabel: 'Sala')));
      expect(find.bySemanticsLabel('Sala'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('a tap in the ear, outside the chip, presses', (tester) async {
      var taps = 0;
      await tester.pumpWidget(_host(_tag(onPressed: () => taps++)));
      final box = _touch(tester);
      final chip = _chip(tester);
      for (final point in [
        box.topLeft + const Offset(1, 1),
        box.bottomRight - const Offset(1, 1),
        Offset(box.center.dx, box.top + 1),
        Offset(box.center.dx, box.bottom - 1),
      ]) {
        expect(chip.contains(point), isFalse, reason: '$point');
        await tester.tapAt(point);
      }
      expect(taps, 4);
      await tester.tapAt(chip.center);
      expect(taps, 5);
      // Past the ear it does not press.
      await tester.tapAt(box.topLeft - const Offset(2, 2));
      expect(taps, 5);
    });

    testWidgets('no onPressed takes no tap', (tester) async {
      await tester.pumpWidget(_host(_tag()));
      expect(
        find.descendant(
          of: find.byType(NocheTag),
          matching: find.byType(GestureDetector),
        ),
        findsNothing,
      );
    });
  });

  group('review fixes', () {
    group('constrained slot', () {
      for (final (dir, grow) in [
        (TextDirection.ltr, NocheTagGrow.end),
        (TextDirection.rtl, NocheTagGrow.start),
        (TextDirection.ltr, NocheTagGrow.start),
        (TextDirection.rtl, NocheTagGrow.end),
      ]) {
        for (final withIcon in [true, false]) {
          testWidgets(
            '${withIcon ? 'icon' : 'text only'} ${grow.name} in ${dir.name}',
            (tester) async {
              const slot = ValueKey('slot');
              await tester.pumpWidget(
                _host(
                  Align(
                    key: slot,
                    alignment: NocheTag.anchorFor(grow),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 120),
                      child: _tag(
                        name: _long,
                        icon: withIcon ? _icon : null,
                        grow: grow,
                      ),
                    ),
                  ),
                  textDirection: dir,
                ),
              );
              expect(tester.takeException(), isNull);
              expect(_chip(tester).width, 104);
              expect(_touch(tester).width, 120);
              expect(
                tester.widget<Text>(find.byKey(NocheTag.nameKey)).overflow,
                TextOverflow.ellipsis,
              );
              final touch = _touch(tester);
              final chip = _chip(tester);
              expect(chip.left, greaterThanOrEqualTo(touch.left));
              expect(chip.right, lessThanOrEqualTo(touch.right));
              final name = _rect(tester, find.byKey(NocheTag.nameKey));
              expect(name.left, greaterThanOrEqualTo(chip.left));
              expect(name.right, lessThanOrEqualTo(chip.right));
              if (withIcon) {
                final c = _rect(tester, find.byKey(NocheTag.iconKey)).center;
                final ltr = dir == TextDirection.ltr;
                final fromStart = ltr ? c.dx - touch.left : touch.right - c.dx;
                final fromEnd = ltr ? touch.right - c.dx : c.dx - touch.left;
                expect(
                  grow == NocheTagGrow.end ? fromStart : fromEnd,
                  NocheTag.iconCentreInset,
                );
              }
            },
          );
        }
      }

      testWidgets('an unconstrained tag stays 176 at most', (tester) async {
        await tester.pumpWidget(_host(_tag(name: _long)));
        expect(_chip(tester).width, 176);
      });
    });

    group('narrow slots under 60 px', () {
      for (final w in [48.0, 56.0, 59.0, 60.0]) {
        for (final (dir, grow) in [
          (TextDirection.ltr, NocheTagGrow.end),
          (TextDirection.rtl, NocheTagGrow.start),
          (TextDirection.ltr, NocheTagGrow.start),
          (TextDirection.rtl, NocheTagGrow.end),
        ]) {
          testWidgets('icon tag in $w px, ${grow.name} in ${dir.name}', (
            tester,
          ) async {
            Widget tag(NocheTagState s) => _host(
              Align(
                alignment: NocheTag.anchorFor(grow),
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: w),
                  child: _tag(state: s, name: _long, grow: grow),
                ),
              ),
              textDirection: dir,
              disableAnimations: false,
            );
            double fromAnchor() {
              final touch = _touch(tester);
              final c = _rect(tester, find.byKey(NocheTag.iconKey)).center;
              final ltr = dir == TextDirection.ltr;
              final fromStart = ltr ? c.dx - touch.left : touch.right - c.dx;
              final fromEnd = ltr ? touch.right - c.dx : c.dx - touch.left;
              return grow == NocheTagGrow.end ? fromStart : fromEnd;
            }

            await tester.pumpWidget(tag(NocheTagState.rest));
            expect(tester.takeException(), isNull);
            expect(fromAnchor(), NocheTag.iconCentreInset);
            await tester.pumpWidget(tag(NocheTagState.named));
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
            expect(fromAnchor(), NocheTag.iconCentreInset);
            if (w < 60) {
              expect(_chip(tester).width, 32);
              expect(find.byKey(NocheTag.nameKey), findsNothing);
            }
          });
        }
      }

      testWidgets('a text-only tag with no room for a name has no name', (
        tester,
      ) async {
        await tester.pumpWidget(
          _host(
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 40),
                child: _tag(name: _long, icon: null),
              ),
            ),
          ),
        );
        // The parent allows 40 px, under the 48 px touch box: the chip is
        // what the parent leaves, and no name is drawn or overflows.
        expect(tester.takeException(), isNull);
        expect(find.byKey(NocheTag.nameKey), findsNothing);
      });
    });

    group('a tag with no press and no label', () {
      Widget tag(NocheTagState s, String? name) =>
          _host(_tag(state: s, name: name), disableAnimations: false);

      testWidgets('rest to next blends the colours over 140 ms', (
        tester,
      ) async {
        await tester.pumpWidget(tag(NocheTagState.rest, null));
        final rest = _decoration(tester).color;
        await tester.pumpWidget(tag(NocheTagState.next, 'Test'));
        await tester.pump(const Duration(milliseconds: 40));
        final mid = _decoration(tester).color;
        expect(mid, isNot(rest));
        expect(mid, isNot(NocheColors.next));
        await tester.pump(const Duration(milliseconds: 140));
        expect(_decoration(tester).color, NocheColors.next);
      });

      testWidgets('next to rest blends the colours over 140 ms', (
        tester,
      ) async {
        await tester.pumpWidget(tag(NocheTagState.next, 'Test'));
        await tester.pumpWidget(tag(NocheTagState.rest, null));
        await tester.pump(const Duration(milliseconds: 40));
        final mid = _decoration(tester).color;
        expect(mid, isNot(NocheColors.next));
        await tester.pump(const Duration(milliseconds: 140));
        final settled = _decoration(tester).color;
        expect(mid, isNot(settled));
        await tester.pumpAndSettle();
        expect(_decoration(tester).color, settled);
        expect(settled, isNot(NocheColors.next));
      });
    });

    group('the outgoing name', () {
      testWidgets('icon tag keeps its name through the exit', (tester) async {
        Widget tag(NocheTagState s, String? name) =>
            _host(_tag(state: s, name: name), disableAnimations: false);
        await tester.pumpWidget(tag(NocheTagState.named, _long));
        final open = _chip(tester).width;
        expect(open, 176);
        await tester.pumpWidget(tag(NocheTagState.rest, null));
        await tester.pump(const Duration(milliseconds: 110));
        final mid = _chip(tester).width;
        expect(mid, greaterThan(32));
        expect(mid, lessThan(open));
        expect(find.byKey(NocheTag.nameKey), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 110));
        expect(_chip(tester).width, 32);
        expect(find.byKey(NocheTag.nameKey), findsNothing);
      });

      for (final (name, strict) in [
        ('La sala', false),
        ('La habitación de los abuelos', true),
      ]) {
        testWidgets('text-only tag keeps "$name" through the exit', (
          tester,
        ) async {
          Widget tag(NocheTagState s, String? n) => _host(
            _tag(state: s, name: n, icon: null),
            disableAnimations: false,
          );
          await tester.pumpWidget(tag(NocheTagState.named, name));
          final open = _chip(tester).width;
          expect(open, greaterThan(32));
          await tester.pumpWidget(tag(NocheTagState.rest, null));
          await tester.pump(const Duration(milliseconds: 110));
          final mid = _chip(tester).width;
          // A short name's half-closed reveal can be under the 32 px disc.
          if (strict) expect(mid, greaterThan(32));
          expect(mid, greaterThanOrEqualTo(32));
          expect(mid, lessThan(open));
          expect(find.byKey(NocheTag.nameKey), findsOneWidget);
          await tester.pump(const Duration(milliseconds: 110));
          expect(_chip(tester).width, 32);
          expect(find.byKey(NocheTag.nameKey), findsNothing);
        });
      }

      testWidgets('the outgoing name is not read', (tester) async {
        final handle = tester.ensureSemantics();
        Widget tag(String? name) => _host(
          _tag(state: NocheTagState.named, name: name, onPressed: () {}),
          disableAnimations: false,
        );
        await tester.pumpWidget(tag('La sala'));
        await tester.pumpWidget(tag(null));
        await tester.pump(const Duration(milliseconds: 110));
        expect(find.byKey(NocheTag.nameKey), findsOneWidget);
        expect(find.bySemanticsLabel('La sala'), findsNothing);
        await tester.pumpAndSettle();
        handle.dispose();
      });

      testWidgets('reduced motion drops the name at once', (tester) async {
        Widget tag(NocheTagState s, String? name) =>
            _host(_tag(state: s, name: name));
        await tester.pumpWidget(tag(NocheTagState.named, _long));
        await tester.pumpWidget(tag(NocheTagState.rest, null));
        await tester.pump();
        expect(_chip(tester).width, 32);
        expect(find.byKey(NocheTag.nameKey), findsNothing);
      });

      testWidgets('a new name while open shows at once', (tester) async {
        Widget tag(String name) =>
            _host(_tag(name: name), disableAnimations: false);
        await tester.pumpWidget(tag('La sala'));
        await tester.pumpWidget(tag('El patio'));
        expect(find.text('El patio'), findsOneWidget);
        expect(find.text('La sala'), findsNothing);
      });
    });

    testWidgets('reduced motion finishes colours in the middle of a change', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(_tag(state: NocheTagState.rest), disableAnimations: false),
      );
      await tester.pumpWidget(
        _host(_tag(state: NocheTagState.next), disableAnimations: false),
      );
      await tester.pump(const Duration(milliseconds: 40));
      expect(_decoration(tester).color, isNot(NocheColors.next));
      await tester.pumpWidget(
        _host(_tag(state: NocheTagState.next), disableAnimations: true),
      );
      await tester.pump();
      expect(_decoration(tester).color, NocheColors.next);
      expect(_iconColour(tester), NocheColors.onAccent);
    });
  });

  group('goldens', () {
    Future<Finder> pumpBoard(WidgetTester tester, {required bool rtl}) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 1500);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(390, 1500),
            devicePixelRatio: 1,
            disableAnimations: true,
          ),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: coquiTheme(),
            home: Align(
              alignment: AlignmentDirectional.topCenter,
              child: NocheTagBoard(rtl: rtl),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byKey(NocheTagBoard.boardKey)).width, 390);
      expect(
        tester.getSize(find.byKey(NocheTagBoard.boardKey)).height,
        lessThan(1500),
      );
      return find.byKey(NocheTagBoard.boardKey);
    }

    for (final (rtl, name) in const [(false, 'ltr'), (true, 'rtl')]) {
      testWidgets('$name board matches its golden', (tester) async {
        final board = await pumpBoard(tester, rtl: rtl);
        await expectLater(
          board,
          matchesGoldenFile('goldens/noche_tag_$name.png'),
        );
      });
    }
  });
}
