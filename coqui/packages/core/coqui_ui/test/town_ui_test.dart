import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show SemanticsAction, SemanticsRole, Tristate;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../tool/gallery/town_ui.dart';

double _channelLinear(int byte) {
  final c = byte / 255.0;
  return c <= 0.04045
      ? c / 12.92
      : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
}

double _wcagLuminance(Color color) {
  final argb = color.toARGB32();
  final r = _channelLinear((argb >> 16) & 0xFF);
  final g = _channelLinear((argb >> 8) & 0xFF);
  final b = _channelLinear(argb & 0xFF);
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

double _wcagContrast(Color a, Color b) {
  final la = _wcagLuminance(a);
  final lb = _wcagLuminance(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

Widget _wrap(
  Widget child, {
  TextDirection textDirection = TextDirection.ltr,
  Size size = const Size(390, 844),
}) => Directionality(
  textDirection: textDirection,
  child: Align(
    alignment: AlignmentDirectional.topStart,
    child: SizedBox(
      width: size.width,
      height: size.height,
      child: MediaQuery(
        data: MediaQueryData(
          size: size,
          devicePixelRatio: 1,
          disableAnimations: true,
        ),
        child: Material(color: NocheColors.ground, child: child),
      ),
    ),
  ),
);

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

void main() {
  setUpAll(_loadFonts);

  group('TownIcons', () {
    test('all 11 Town icons parse cleanly via parseNocheSvgPath', () {
      expect(
        TownIcons.all.keys,
        unorderedEquals([
          'hungry',
          'tired',
          'messyHome',
          'bills',
          'lonely',
          'body',
          'hairStyle',
          'gear',
          'glasses',
          'cap',
          'backpack',
        ]),
      );
      for (final entry in TownIcons.all.entries) {
        expect(entry.value.viewBox, 24, reason: entry.key);
        expect(entry.value.strokeWidth, greaterThan(0), reason: entry.key);
        expect(entry.value.shapes, isNotEmpty, reason: entry.key);
        for (final shape in entry.value.shapes) {
          final path = parseNocheSvgPath(shape.d);
          expect(path, isNotNull, reason: 'failed to parse ${entry.key}');
        }
        // Kept strictly separate from NocheIcons.all.
        expect(
          NocheIcons.all.containsKey(entry.key),
          isFalse,
          reason: '${entry.key} must not be added to NocheIcons.all',
        );
      }
    });
  });

  group('TownSignOverlay', () {
    test(
      'townSignRectFor computes exact uniform fitted geometry across phones',
      () {
        for (final viewport in const [
          Size(360, 640),
          Size(390, 844),
          Size(412, 915),
          Size(430, 932),
        ]) {
          const sceneW = 216;
          const sceneH = 120;
          final rect = townSignRectFor(
            x: 24,
            y: 16,
            w: 112,
            h: 28,
            sceneWidth: sceneW,
            sceneHeight: sceneH,
            viewportSize: viewport,
          );
          final expectedScale = math.min(
            viewport.width / sceneW,
            viewport.height / sceneH,
          );
          final offsetX = (viewport.width - sceneW * expectedScale) / 2;
          final offsetY = (viewport.height - sceneH * expectedScale) / 2;
          expect(rect.left, closeTo(offsetX + 24 * expectedScale, 1e-6));
          expect(rect.top, closeTo(offsetY + 16 * expectedScale, 1e-6));
          expect(rect.width, closeTo(112 * expectedScale, 1e-6));
          expect(rect.height, closeTo(28 * expectedScale, 1e-6));
        }

        // Tall-letterboxed vs wide-pillarboxed scenes center along the slack axis.
        final wideRect = townSignRectFor(
          x: 10,
          y: 20,
          w: 40,
          h: 10,
          sceneWidth: 100,
          sceneHeight: 100,
          viewportSize: const Size(400, 200),
        );
        expect(wideRect, const Rect.fromLTWH(120, 40, 80, 20));
      },
    );

    test('asserts positive scene dimensions and single direction param', () {
      expect(
        () => townSignRectFor(
          x: 0,
          y: 0,
          w: 10,
          h: 10,
          sceneWidth: 0,
          sceneHeight: 100,
          viewportSize: const Size(390, 200),
        ),
        throwsAssertionError,
      );
      expect(
        () => TownSignOverlay(
          sceneWidth: 200,
          sceneHeight: 100,
          signs: const [],
          languageDirection: LanguageDirection.ltr,
          textDirection: TextDirection.ltr,
        ),
        throwsAssertionError,
      );
    });

    testWidgets(
      'unmirrored physical sign coords inside RTL shell + script typography',
      (tester) async {
        var sceneTapped = 0;
        await tester.pumpWidget(
          _wrap(
            textDirection: TextDirection.rtl,
            size: const Size(360, 640),
            Center(
              child: SizedBox(
                width: 360,
                height: 200,
                child: TownSignOverlay(
                  sceneWidth: 180,
                  sceneHeight: 100,
                  languageDirection: LanguageDirection.rtl,
                  script: 'Arab',
                  locale: const Locale('ar'),
                  signs: const [
                    TownSignPlacement(
                      id: 'left_sign',
                      text: 'البقالة الوطنية الطازجة',
                      x: 10,
                      y: 15,
                      w: 70,
                      h: 22,
                    ),
                  ],
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => sceneTapped++,
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);

        final overlayRect = tester.getRect(find.byType(TownSignOverlay));
        final signFinder = find.text('البقالة الوطنية الطازجة');
        final signText = tester.widget<Text>(signFinder);
        expect(signText.textDirection, TextDirection.rtl);
        expect(signText.locale, const Locale('ar'));
        expect(
          signText.style!.fontFamily,
          'packages/coqui_ui/$nocheFontNotoSansArabic',
        );

        // x=10 in 180-wide scene (scale=2) must stay physically on the left
        // side (center.dx < overlay center) even inside an RTL shell.
        final signCenter = tester.getCenter(signFinder);
        expect(signCenter.dx, lessThan(overlayRect.center.dx));

        // Taps on the sign pass through IgnorePointer to the scene underneath.
        await tester.tapAt(signCenter);
        expect(sceneTapped, 1);
      },
    );

    testWidgets(
      'fromAnchors filters missing/empty keys, handles Latn & Hani fallback, and zero overflow at 360x640',
      (tester) async {
        NocheType.unbundledScripts.clear();
        const anchors = [
          TownSignAnchor(
            id: 'a1',
            textKey: 'shop.bakery',
            x: 10,
            y: 10,
            w: 120,
            h: 24,
          ),
          TownSignAnchor(
            id: 'a2',
            textKey: 'shop.empty',
            x: 10,
            y: 50,
            w: 80,
            h: 24,
          ),
          TownSignAnchor(
            id: 'a3',
            textKey: 'shop.missing',
            x: 10,
            y: 90,
            w: 80,
            h: 24,
          ),
        ];

        await tester.pumpWidget(
          _wrap(
            size: const Size(360, 640),
            SizedBox(
              width: 360,
              height: 200,
              child: TownSignOverlay.fromAnchors(
                sceneWidth: 216,
                sceneHeight: 120,
                anchors: anchors,
                signTexts: const {
                  'shop.bakery':
                      'Panadería y Confitería del Barrio Antiguo San Juan',
                  'shop.empty': '',
                },
                languageDirection: LanguageDirection.ltr,
                script: 'Latn',
                locale: const Locale('es'),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        final esText = tester.widget<Text>(
          find.text('Panadería y Confitería del Barrio Antiguo San Juan'),
        );
        expect(esText.textDirection, TextDirection.ltr);
        expect(
          esText.style!.fontFamily,
          'packages/coqui_ui/$nocheFontAtkinson',
        );

        // Unbundled Hani script fallback.
        await tester.pumpWidget(
          _wrap(
            size: const Size(360, 640),
            SizedBox(
              width: 360,
              height: 200,
              child: TownSignOverlay.fromAnchors(
                sceneWidth: 216,
                sceneHeight: 120,
                anchors: anchors,
                signTexts: const {'shop.bakery': '面包店'},
                script: 'Hani',
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        final haniText = tester.widget<Text>(find.text('面包店'));
        expect(haniText.style!.fontFamily, isNull);
        expect(NocheType.unbundledScripts, contains('Hani'));
      },
    );

    testWidgets(
      'showSignPlate: false omits DecoratedBox plate and guards unbounded constraints',
      (tester) async {
        await tester.pumpWidget(
          _wrap(
            size: const Size(390, 844),
            Center(
              child: UnconstrainedBox(
                child: TownSignOverlay(
                  sceneWidth: 216,
                  sceneHeight: 120,
                  showSignPlate: false,
                  signs: const [
                    TownSignPlacement(
                      id: 'plain_sign',
                      text: 'Panadería',
                      x: 16,
                      y: 12,
                      w: 100,
                      h: 24,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        expect(
          tester.getSize(find.byType(TownSignOverlay)),
          const Size(216, 120),
        );
        expect(
          find.ancestor(
            of: find.text('Panadería'),
            matching: find.byType(DecoratedBox),
          ),
          findsNothing,
        );
      },
    );
  });

  group('TownQuietReplyBubbles', () {
    const esChoices = [
      TownQuietReplyChoice(id: 'a', text: 'Buenos días', clipId: 'clip_a'),
      TownQuietReplyChoice(id: 'b', text: 'Quiero pan', clipId: 'clip_b'),
      TownQuietReplyChoice(id: 'c', text: 'Gracias', clipId: 'clip_c'),
    ];

    test('asserts 2-3 choices and single direction parameter', () {
      expect(
        () => TownQuietReplyBubbles(
          choices: const [],
          onPreview: (_) {},
          onConfirm: (_) {},
        ),
        throwsAssertionError,
      );
      expect(
        () => TownQuietReplyBubbles(
          choices: [esChoices.first],
          onPreview: (_) {},
          onConfirm: (_) {},
        ),
        throwsAssertionError,
      );
      expect(
        () => TownQuietReplyBubbles(
          choices: [
            ...esChoices,
            const TownQuietReplyChoice(id: 'd', text: 'x'),
          ],
          onPreview: (_) {},
          onConfirm: (_) {},
        ),
        throwsAssertionError,
      );
      expect(
        () => TownQuietReplyBubbles(
          choices: esChoices,
          languageDirection: LanguageDirection.ltr,
          textDirection: TextDirection.ltr,
          onPreview: (_) {},
          onConfirm: (_) {},
        ),
        throwsAssertionError,
      );
    });

    test('fromPromptOption maps contract TownPromptOption', () {
      const option = TownPromptOption(
        id: 'opt_1',
        label: 'Agua, por favor',
        clipId: 'clip_agua',
        itemId: 'water',
      );
      final choice = TownQuietReplyChoice.fromPromptOption(option);
      expect(choice.id, 'opt_1');
      expect(choice.text, 'Agua, por favor');
      expect(choice.clipId, 'clip_agua');
    });

    testWidgets('uncontrolled 2-step preview -> switch -> confirm flow', (
      tester,
    ) async {
      final previewed = <String>[];
      final confirmed = <String>[];

      await tester.pumpWidget(
        _wrap(
          Padding(
            padding: const EdgeInsetsDirectional.all(16),
            child: TownQuietReplyBubbles(
              choices: esChoices,
              onPreview: (c) => previewed.add(c.id),
              onConfirm: (c) => confirmed.add(c.id),
            ),
          ),
        ),
      );

      // Zero English text and zero numeric credit badges.
      expect(
        tester.widgetList<Text>(find.byType(Text)).map((t) => t.data),
        equals(['Buenos días', 'Quiero pan', 'Gracias']),
      );

      // Every bubble meets >= 48x48 touch target.
      for (final c in esChoices) {
        final size = tester.getSize(
          find.byKey(TownQuietReplyBubbles.optionKey(c.id)),
        );
        expect(size.width, greaterThanOrEqualTo(48));
        expect(size.height, greaterThanOrEqualTo(48));
      }

      // 1st tap on 'a' previews only.
      await tester.tap(find.byKey(TownQuietReplyBubbles.optionKey('a')));
      await tester.pump();
      expect(previewed, ['a']);
      expect(confirmed, isEmpty);

      // Tapping 'b' switches preview to 'b' without confirming 'a'.
      await tester.tap(find.byKey(TownQuietReplyBubbles.optionKey('b')));
      await tester.pump();
      expect(previewed, ['a', 'b']);
      expect(confirmed, isEmpty);

      // 2nd tap on 'b' confirms 'b' without calling onPreview again.
      await tester.tap(find.byKey(TownQuietReplyBubbles.optionKey('b')));
      await tester.pump();
      expect(previewed, ['a', 'b']);
      expect(confirmed, ['b']);
    });

    testWidgets(
      'controlled mode obeys parent previewedId, reset, and playingId icon',
      (tester) async {
        final previewed = <String>[];
        final confirmed = <String>[];
        String? armed = 'a';
        String? playing = 'a';

        await tester.pumpWidget(
          _wrap(
            StatefulBuilder(
              builder: (context, setState) => TownQuietReplyBubbles.controlled(
                choices: esChoices,
                previewedId: armed,
                playingId: playing,
                onPreview: (c) {
                  previewed.add(c.id);
                  setState(() {
                    armed = c.id;
                    playing = c.id;
                  });
                },
                onConfirm: (c) {
                  confirmed.add(c.id);
                  setState(() {
                    armed = null;
                    playing = null;
                  });
                },
              ),
            ),
          ),
        );

        // Playing armed choice shows headphones icon.
        final iconsBefore = tester
            .widgetList<NocheIcon>(
              find.descendant(
                of: find.byKey(TownQuietReplyBubbles.optionKey('a')),
                matching: find.byType(NocheIcon),
              ),
            )
            .map((i) => i.data)
            .toList();
        expect(iconsBefore, [NocheIcons.headphones, NocheIcons.check]);

        // Tap 'a' confirms and resets armed to null.
        await tester.tap(find.byKey(TownQuietReplyBubbles.optionKey('a')));
        await tester.pump();
        expect(confirmed, ['a']);
        expect(previewed, isEmpty);

        // Now tapping 'a' again previews instead of confirming.
        await tester.tap(find.byKey(TownQuietReplyBubbles.optionKey('a')));
        await tester.pump();
        expect(previewed, ['a']);
        expect(confirmed, ['a']);
      },
    );

    testWidgets('didUpdateWidget clears missing internal previewedId', (
      tester,
    ) async {
      final previewed = <String>[];
      final confirmed = <String>[];

      Widget buildWith(List<TownQuietReplyChoice> choices) => _wrap(
        TownQuietReplyBubbles(
          choices: choices,
          onPreview: (c) => previewed.add(c.id),
          onConfirm: (c) => confirmed.add(c.id),
        ),
      );

      await tester.pumpWidget(buildWith(esChoices));
      await tester.tap(find.byKey(TownQuietReplyBubbles.optionKey('a')));
      await tester.pump();
      expect(previewed, ['a']);

      // Replace choices without 'a', then restore 'a' — 'a' must no longer be armed.
      await tester.pumpWidget(buildWith(esChoices.sublist(1)));
      await tester.pumpWidget(buildWith(esChoices));
      await tester.tap(find.byKey(TownQuietReplyBubbles.optionKey('a')));
      await tester.pump();
      expect(previewed, ['a', 'a']);
      expect(confirmed, isEmpty);
    });

    testWidgets(
      'RTL Arabic direction, font, and mirrored icon/check positions',
      (tester) async {
        await tester.pumpWidget(
          _wrap(
            textDirection: TextDirection.ltr,
            TownQuietReplyBubbles(
              choices: const [
                TownQuietReplyChoice(id: 'a', text: 'مرحباً'),
                TownQuietReplyChoice(id: 'b', text: 'شكراً'),
              ],
              initialPreviewedId: 'a',
              languageDirection: LanguageDirection.rtl,
              script: 'Arab',
              locale: const Locale('ar'),
              onPreview: (_) {},
              onConfirm: (_) {},
            ),
          ),
        );
        final arText = tester.widget<Text>(find.text('مرحباً'));
        expect(arText.textDirection, TextDirection.rtl);
        expect(arText.locale, const Locale('ar'));
        expect(
          arText.style!.fontFamily,
          'packages/coqui_ui/$nocheFontNotoSansArabic',
        );

        // In RTL, start speaker icon is physically right of the check badge (end).
        final icons = tester
            .widgetList<NocheIcon>(
              find.descendant(
                of: find.byKey(TownQuietReplyBubbles.optionKey('a')),
                matching: find.byType(NocheIcon),
              ),
            )
            .toList();
        final speakerX = tester.getCenter(find.byWidget(icons.first)).dx;
        final checkX = tester.getCenter(find.byWidget(icons.last)).dx;
        expect(speakerX, greaterThan(checkX));
      },
    );
  });

  group('TownNeedBadge', () {
    test('maps all 5 kinds to icons and calm English semantics', () {
      expect(TownNeedBadge.iconFor(TownNeedKind.hungry), TownIcons.hungry);
      expect(TownNeedBadge.iconFor(TownNeedKind.tired), TownIcons.tired);
      expect(
        TownNeedBadge.iconFor(TownNeedKind.messyHome),
        TownIcons.messyHome,
      );
      expect(TownNeedBadge.iconFor(TownNeedKind.bills), TownIcons.bills);
      expect(TownNeedBadge.iconFor(TownNeedKind.lonely), TownIcons.lonely);

      for (final kind in TownNeedKind.values) {
        expect(TownNeedBadge.defaultSemanticLabel(kind), isNotEmpty);
      }
    });

    test('forKind and the deprecated constructor agree on every getter', () {
      expect(TownNeedKind.values, hasLength(NeedArea.values.length));
      expect(TownNeedLevel.values, hasLength(NeedSeverity.values.length));
      for (var i = 0; i < NeedArea.values.length; i++) {
        for (var j = 0; j < NeedSeverity.values.length; j++) {
          final plain = TownNeedBadge.forKind(
            kind: TownNeedKind.values[i],
            level: TownNeedLevel.values[j],
          );
          final old = TownNeedBadge(
            area: NeedArea.values[i],
            severity: NeedSeverity.values[j],
          );
          for (final b in [plain, old]) {
            expect(b.kind, TownNeedKind.values[i]);
            expect(b.level, TownNeedLevel.values[j]);
            expect(b.area, NeedArea.values[i]);
            expect(b.severity, NeedSeverity.values[j]);
          }
        }
      }
      expect(
        const TownNeedBadge.forKind(kind: TownNeedKind.tired).level,
        TownNeedLevel.medium,
      );
      expect(
        const TownNeedBadge(area: NeedArea.tired).severity,
        NeedSeverity.medium,
      );
    });

    test('palettes use Noche tokens with zero red hue', () {
      for (final level in TownNeedLevel.values) {
        final p = TownNeedBadge.paletteFor(level);
        for (final c in [p.fill, p.border, p.icon]) {
          // Ensure none of the badge colors are red-dominant warning reds.
          final argb = c.toARGB32();
          final r = (argb >> 16) & 0xFF;
          final g = (argb >> 8) & 0xFF;
          final b = argb & 0xFF;
          final isRedHue = r > 180 && g < 90 && b < 90;
          expect(isRedHue, isFalse, reason: 'unexpected red in $level');
        }
      }
      expect(TownNeedBadge.paletteFor(TownNeedLevel.high).halo, isTrue);
      expect(TownNeedBadge.paletteFor(TownNeedLevel.medium).halo, isFalse);
      expect(TownNeedBadge.paletteFor(TownNeedLevel.low).halo, isFalse);
    });

    testWidgets(
      'TownNeedLevel.none shrinks; active levels have zero Text and >=48x48 target',
      (tester) async {
        await tester.pumpWidget(
          _wrap(
            const Center(
              child: TownNeedBadge.forKind(
                kind: TownNeedKind.hungry,
                level: TownNeedLevel.none,
              ),
            ),
          ),
        );
        expect(tester.getSize(find.byType(TownNeedBadge)), Size.zero);

        var taps = 0;
        await tester.pumpWidget(
          _wrap(
            Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TownNeedBadge.forKind(
                    kind: TownNeedKind.hungry,
                    level: TownNeedLevel.high,
                    selected: true,
                    onPressed: () => taps++,
                  ),
                  const TownNeedBadge.forKind(
                    kind: TownNeedKind.bills,
                    level: TownNeedLevel.low,
                  ),
                ],
              ),
            ),
          ),
        );

        expect(find.byType(Text), findsNothing);
        expect(
          tester.getSize(find.byType(TownNeedBadge).first),
          const Size(48, 48),
        );
        expect(
          tester.getSize(find.byType(TownNeedBadge).last),
          const Size(48, 48),
        );

        await tester.tap(find.bySemanticsLabel('Food need'));
        expect(taps, 1);

        // Selected high-severity badge places the crisp NocheColors.text
        // selection ring in foregroundDecoration so callHalo never occludes it.
        final highSelectedBadge = tester
            .widgetList<Container>(
              find.descendant(
                of: find.byType(TownNeedBadge).first,
                matching: find.byType(Container),
              ),
            )
            .firstWhere((c) => c.foregroundDecoration != null);
        final fg = highSelectedBadge.foregroundDecoration! as BoxDecoration;
        expect(fg.shape, BoxShape.circle);
        expect(fg.border, Border.all(color: NocheColors.text, width: 2));
        final bg = highSelectedBadge.decoration! as BoxDecoration;
        expect(bg.boxShadow, isNotEmpty);
        expect(bg.boxShadow!.first.color, NocheColors.callHalo);
      },
    );
  });

  group('CharacterSwatchBar & CharacterPartPicker', () {
    test('TownCharacterSwatches covers all 4 palette groups', () {
      expect(TownCharacterSwatches.skinTones.length, 5);
      expect(TownCharacterSwatches.hairColors.length, 5);
      expect(TownCharacterSwatches.accentColors.length, 5);
      expect(TownCharacterSwatches.primaryColors.length, 5);
    });

    test('TownCharacterSwatches.byId finds each group and returns null for unknown', () {
      expect(
        TownCharacterSwatches.byId('skin_warm')?.color,
        TownCharacterSwatches.skinTones[1].color,
      );
      expect(
        TownCharacterSwatches.byId('hair_auburn')?.color,
        TownCharacterSwatches.hairColors[3].color,
      );
      expect(
        TownCharacterSwatches.byId('accent_plum')?.color,
        TownCharacterSwatches.accentColors[3].color,
      );
      expect(
        TownCharacterSwatches.byId('shirt_teal')?.color,
        TownCharacterSwatches.primaryColors[0].color,
      );
      expect(TownCharacterSwatches.byId('unknown_swatch'), isNull);
    });

    testWidgets(
      'CharacterSwatchBar selection, semantics, 48x48 targets, and RTL',
      (tester) async {
        final handle = tester.ensureSemantics();
        try {
          var selected = 'skin_tan';
          await tester.pumpWidget(
            _wrap(
              textDirection: TextDirection.rtl,
              StatefulBuilder(
                builder: (context, setState) => Center(
                  child: CharacterSwatchBar(
                    label: 'لون البشرة',
                    script: 'Arab',
                    textDirection: TextDirection.rtl,
                    locale: const Locale('ar'),
                    options: TownCharacterSwatches.skinTones,
                    selectedId: selected,
                    onSelected: (id) => setState(() => selected = id),
                  ),
                ),
              ),
            ),
          );

          expect(
            tester
                .getSemantics(find.bySemanticsLabel('لون البشرة'))
                .getSemanticsData()
                .role,
            SemanticsRole.radioGroup,
          );

          for (final opt in TownCharacterSwatches.skinTones) {
            final finder = find.byKey(CharacterSwatchBar.optionKey(opt.id));
            expect(tester.getSize(finder), const Size(48, 48));
            final sem = tester.getSemantics(finder).getSemanticsData();
            expect(
              sem.flagsCollection.isToggled,
              opt.id == 'skin_tan' ? Tristate.isTrue : Tristate.isFalse,
            );
          }

          // In RTL, the selected corner check badge sits at bottom-end (left side).
          final selectedRect = tester.getRect(
            find.byKey(CharacterSwatchBar.optionKey('skin_tan')),
          );
          final checkIcon = find.descendant(
            of: find.byKey(CharacterSwatchBar.optionKey('skin_tan')),
            matching: find.byType(NocheIcon),
          );
          expect(
            tester.getCenter(checkIcon).dx,
            lessThan(selectedRect.center.dx),
          );

          await tester.tap(
            find.byKey(CharacterSwatchBar.optionKey('skin_light')),
          );
          await tester.pump();
          expect(selected, 'skin_light');
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets('CharacterPartPicker single-select & multi-select toggle', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      try {
        var hairId = 'short';
        final gear = <String>{'glasses'};
        await tester.pumpWidget(
          _wrap(
            StatefulBuilder(
              builder: (context, setState) => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CharacterPartPicker(
                    label: 'Hair style',
                    category: CharacterPartCategory.hairStyle,
                    selectedId: hairId,
                    options: const [
                      CharacterPartOption(
                        id: 'short',
                        label: 'Short',
                        icon: TownIcons.hairStyle,
                      ),
                      CharacterPartOption(
                        id: 'wavy',
                        label: 'Wavy',
                        icon: TownIcons.hairStyle,
                      ),
                    ],
                    onSelected: (id) => setState(() => hairId = id),
                  ),
                  CharacterPartPicker.multi(
                    label: 'Gear',
                    category: CharacterPartCategory.gear,
                    selectedIds: gear,
                    options: [
                      CharacterPartOption(
                        id: 'glasses',
                        label: 'Glasses',
                        icon: TownIcons.glasses,
                      ),
                      const CharacterPartOption(
                        id: 'cap',
                        label: 'Cap',
                        icon: TownIcons.cap,
                      ),
                    ],
                    onToggled: (id) => setState(() {
                      if (!gear.remove(id)) gear.add(id);
                    }),
                  ),
                ],
              ),
            ),
          ),
        );

        expect(find.text('HAIR STYLE'), findsOneWidget);
        expect(find.text('GEAR'), findsOneWidget);

        for (final id in ['short', 'wavy', 'glasses', 'cap']) {
          final size = tester.getSize(
            find.byKey(CharacterPartPicker.optionKey(id)),
          );
          expect(size.width, greaterThanOrEqualTo(48));
          expect(size.height, greaterThanOrEqualTo(48));
        }

        await tester.tap(find.byKey(CharacterPartPicker.optionKey('wavy')));
        await tester.tap(find.byKey(CharacterPartPicker.optionKey('cap')));
        await tester.pump();
        expect(hairId, 'wavy');
        expect(gear, {'glasses', 'cap'});

        await tester.tap(find.byKey(CharacterPartPicker.optionKey('glasses')));
        await tester.pump();
        expect(gear, {'cap'});
      } finally {
        handle.dispose();
      }
    });

    testWidgets(
      'CharacterSwatchBar showPanel default true vs false in LTR and RTL',
      (tester) async {
        final handle = tester.ensureSemantics();
        try {
          for (final (showPanel, dir, script, locale, label) in const [
            (true, TextDirection.ltr, 'Latn', Locale('es'), 'Hair color'),
            (false, TextDirection.ltr, 'Latn', Locale('es'), 'Skin tone'),
            (false, TextDirection.rtl, 'Arab', Locale('ar'), 'لون البشرة'),
          ]) {
            var selected = 'skin_tan';
            await tester.pumpWidget(
              _wrap(
                textDirection: dir,
                StatefulBuilder(
                  builder: (context, setState) => Center(
                    child: CharacterSwatchBar(
                      label: label,
                      script: script,
                      textDirection: dir,
                      locale: locale,
                      showPanel: showPanel,
                      options: TownCharacterSwatches.skinTones,
                      selectedId: selected,
                      onSelected: (id) => setState(() => selected = id),
                    ),
                  ),
                ),
              ),
            );

            final panelBox = find.descendant(
              of: find.byType(CharacterSwatchBar),
              matching: find.ancestor(
                of: find.byType(Wrap),
                matching: find.byType(DecoratedBox),
              ),
            );
            if (showPanel) {
              expect(panelBox, findsOneWidget);
              final box = tester.widget<DecoratedBox>(panelBox);
              final dec = box.decoration as BoxDecoration;
              expect(dec.color, NocheColors.panel);
            } else {
              expect(panelBox, findsNothing);
            }

            expect(
              tester
                  .getSemantics(find.bySemanticsLabel(label))
                  .getSemanticsData()
                  .role,
              SemanticsRole.radioGroup,
            );
            for (final opt in TownCharacterSwatches.skinTones) {
              expect(
                tester.getSize(
                  find.byKey(CharacterSwatchBar.optionKey(opt.id)),
                ),
                const Size(48, 48),
              );
            }
            await tester.tap(
              find.byKey(CharacterSwatchBar.optionKey('skin_deep')),
            );
            await tester.pump();
            expect(selected, 'skin_deep');
          }
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets(
      'CharacterPartPicker scrollableRow: false uses Wrap with no scroll or endFade',
      (tester) async {
        await tester.pumpWidget(
          _wrap(
            CharacterPartPicker(
              label: 'Outfit',
              selectedId: 'a',
              options: const [
                CharacterPartOption(id: 'a', label: 'Tee'),
                CharacterPartOption(id: 'b', label: 'Hoodie'),
                CharacterPartOption(id: 'c', label: 'Skirt'),
                CharacterPartOption(id: 'd', label: 'Work shirt'),
                CharacterPartOption(id: 'e', label: 'Cardigan'),
              ],
              onSelected: (_) {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.descendant(
            of: find.byType(CharacterPartPicker),
            matching: find.byType(Wrap),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(CharacterPartPicker),
            matching: find.byType(SingleChildScrollView),
          ),
          findsNothing,
        );
        expect(find.byKey(CharacterPartPicker.endFadeKey), findsNothing);
      },
    );

    testWidgets(
      'CharacterPartPicker scrollableRow: true horizontal layout, scroll-to-tap, and endFade in LTR & RTL (single & multi)',
      (tester) async {
        const longOptions = [
          CharacterPartOption(id: 'opt_1', label: 'Tee', icon: TownIcons.body),
          CharacterPartOption(
            id: 'opt_2',
            label: 'Hoodie',
            icon: TownIcons.body,
          ),
          CharacterPartOption(
            id: 'opt_3',
            label: 'Skirt',
            icon: TownIcons.body,
          ),
          CharacterPartOption(
            id: 'opt_4',
            label: 'Work shirt',
            icon: TownIcons.body,
          ),
          CharacterPartOption(
            id: 'opt_5',
            label: 'Cardigan',
            icon: TownIcons.body,
          ),
        ];

        // 1. LTR single-select overflowing row
        var selected = 'opt_1';
        await tester.pumpWidget(
          _wrap(
            size: const Size(300, 300),
            StatefulBuilder(
              builder: (context, setState) => CharacterPartPicker(
                label: 'Outfit',
                selectedId: selected,
                scrollableRow: true,
                options: longOptions,
                onSelected: (id) => setState(() => selected = id),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final scrollFinder = find.descendant(
          of: find.byType(CharacterPartPicker),
          matching: find.byType(SingleChildScrollView),
        );
        expect(scrollFinder, findsOneWidget);
        expect(
          tester.widget<SingleChildScrollView>(scrollFinder).scrollDirection,
          Axis.horizontal,
        );

        // All tiles share the same top coordinate (single horizontal row).
        final firstTop = tester
            .getTopLeft(find.byKey(CharacterPartPicker.optionKey('opt_1')))
            .dy;
        for (final opt in longOptions) {
          expect(
            tester
                .getTopLeft(find.byKey(CharacterPartPicker.optionKey(opt.id)))
                .dy,
            firstTop,
          );
        }

        // End fade present on the right edge in LTR.
        final fadeFinder = find.byKey(CharacterPartPicker.endFadeKey);
        expect(fadeFinder, findsOneWidget);
        final pickerRectLtr = tester.getRect(find.byType(CharacterPartPicker));
        final fadeRectLtr = tester.getRect(fadeFinder);
        expect(fadeRectLtr.right, closeTo(pickerRectLtr.right, 0.01));
        expect(fadeRectLtr.width, 56);

        // Taps pass through the IgnorePointer fade overlay to an option underneath.
        final scrollableState = tester.state<ScrollableState>(
          find.descendant(of: scrollFinder, matching: find.byType(Scrollable)),
        );
        scrollableState.position.jumpTo(40);
        await tester.pumpAndSettle();
        expect(fadeFinder, findsOneWidget);
        final currentFadeRect = tester.getRect(fadeFinder);
        final underFadeTile = longOptions.map((o) => o.id).firstWhere((id) {
          final r = tester.getRect(
            find.byKey(CharacterPartPicker.optionKey(id)),
          );
          return r.overlaps(currentFadeRect) &&
              r.intersect(currentFadeRect).width >= 16;
        });
        final tapPoint = tester
            .getRect(find.byKey(CharacterPartPicker.optionKey(underFadeTile)))
            .intersect(currentFadeRect)
            .center;
        await tester.tapAt(tapPoint);
        await tester.pump();
        expect(selected, underFadeTile);

        // Scrolling all the way to the end removes the fade overlay.
        scrollableState.position.jumpTo(
          scrollableState.position.maxScrollExtent,
        );
        await tester.pumpAndSettle();
        expect(fadeFinder, findsNothing);

        // Trailing option can now be tapped cleanly.
        await tester.tap(find.byKey(CharacterPartPicker.optionKey('opt_5')));
        await tester.pump();
        expect(selected, 'opt_5');

        // 2. RTL multi-select overflowing row
        final selectedIds = <String>{'opt_1'};
        await tester.pumpWidget(
          _wrap(
            textDirection: TextDirection.rtl,
            size: const Size(300, 300),
            StatefulBuilder(
              builder: (context, setState) => CharacterPartPicker.multi(
                label: 'الإكسسوارات',
                script: 'Arab',
                textDirection: TextDirection.rtl,
                locale: const Locale('ar'),
                selectedIds: selectedIds,
                scrollableRow: true,
                options: longOptions,
                onToggled: (id) => setState(() {
                  if (!selectedIds.remove(id)) selectedIds.add(id);
                }),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(fadeFinder, findsOneWidget);
        final pickerRectRtl = tester.getRect(find.byType(CharacterPartPicker));
        final fadeRectRtl = tester.getRect(fadeFinder);
        expect(fadeRectRtl.left, closeTo(pickerRectRtl.left, 0.01));

        await tester.ensureVisible(
          find.byKey(CharacterPartPicker.optionKey('opt_5')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(CharacterPartPicker.optionKey('opt_5')));
        await tester.pump();
        expect(selectedIds, {'opt_1', 'opt_5'});
      },
    );

    testWidgets(
      'CharacterPartPicker endFade hidden when options fit or showEndFade is false',
      (tester) async {
        // Fits within 390px without overflowing -> no fade.
        await tester.pumpWidget(
          _wrap(
            size: const Size(390, 300),
            CharacterPartPicker(
              label: 'Hair style',
              selectedId: 'short',
              scrollableRow: true,
              options: const [
                CharacterPartOption(id: 'short', label: 'Short'),
                CharacterPartOption(id: 'wavy', label: 'Wavy'),
              ],
              onSelected: (_) {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(CharacterPartPicker.endFadeKey), findsNothing);

        // Overflows 220px, but showEndFade: false -> no fade.
        await tester.pumpWidget(
          _wrap(
            size: const Size(220, 300),
            CharacterPartPicker.multi(
              label: 'Gear',
              selectedIds: const {},
              scrollableRow: true,
              showEndFade: false,
              options: const [
                CharacterPartOption(id: 'a', label: 'Glasses'),
                CharacterPartOption(id: 'b', label: 'Cap'),
                CharacterPartOption(id: 'c', label: 'Backpack'),
                CharacterPartOption(id: 'd', label: 'Scarf'),
              ],
              onToggled: (_) {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(CharacterPartPicker.endFadeKey), findsNothing);
      },
    );

    testWidgets(
      'CharacterPartPicker hint typography, LTR/RTL placement, semantics, null label, and narrow overflow',
      (tester) async {
        final handle = tester.ensureSemantics();
        try {
          // 1. Latn LTR on .multi
          await tester.pumpWidget(
            _wrap(
              CharacterPartPicker.multi(
                label: 'Gear',
                hint: 'Pick any',
                selectedIds: const {'glasses'},
                options: const [
                  CharacterPartOption(id: 'glasses', label: 'Glasses'),
                ],
                onToggled: (_) {},
              ),
            ),
          );

          expect(find.text('GEAR'), findsOneWidget);
          final hintFinderLtr = find.text('Pick any');
          expect(hintFinderLtr, findsOneWidget);
          final hintTextLtr = tester.widget<Text>(hintFinderLtr);
          expect(hintTextLtr.style!.fontWeight, FontWeight.w500);
          expect(hintTextLtr.style!.letterSpacing, 0);
          expect(hintTextLtr.style!.color, NocheColors.label);
          expect(
            hintTextLtr.style!.fontFamily,
            'packages/coqui_ui/$nocheFontAtkinson',
          );

          final labelRectLtr = tester.getRect(find.text('GEAR'));
          final hintRectLtr = tester.getRect(hintFinderLtr);
          expect(hintRectLtr.center.dx, greaterThan(labelRectLtr.center.dx));

          expect(find.bySemanticsLabel('Gear, Pick any'), findsOneWidget);

          // 2. Arab RTL on single-select + explicit semanticLabel override
          await tester.pumpWidget(
            _wrap(
              textDirection: TextDirection.rtl,
              CharacterPartPicker(
                label: 'الإكسسوارات',
                hint: 'اختر ما تشاء',
                semanticLabel: 'Custom gear group',
                script: 'Arab',
                textDirection: TextDirection.rtl,
                locale: const Locale('ar'),
                selectedId: 'glasses',
                options: const [
                  CharacterPartOption(id: 'glasses', label: 'نظارات'),
                ],
                onSelected: (_) {},
              ),
            ),
          );

          final hintFinderRtl = find.text('اختر ما تشاء');
          expect(hintFinderRtl, findsOneWidget);
          final hintTextRtl = tester.widget<Text>(hintFinderRtl);
          expect(hintTextRtl.style!.fontWeight, FontWeight.w500);
          expect(hintTextRtl.style!.letterSpacing, 0);
          expect(hintTextRtl.style!.color, NocheColors.label);
          expect(
            hintTextRtl.style!.fontFamily,
            'packages/coqui_ui/$nocheFontNotoSansArabic',
          );

          final labelRectRtl = tester.getRect(find.text('الإكسسوارات'));
          final hintRectRtl = tester.getRect(hintFinderRtl);
          expect(hintRectRtl.center.dx, lessThan(labelRectRtl.center.dx));
          expect(find.bySemanticsLabel('Custom gear group'), findsOneWidget);

          // 3. label: null with hint renders cleanly
          await tester.pumpWidget(
            _wrap(
              CharacterPartPicker.multi(
                hint: 'Pick any',
                selectedIds: const {},
                options: const [
                  CharacterPartOption(id: 'glasses', label: 'Glasses'),
                ],
                onToggled: (_) {},
              ),
            ),
          );
          expect(tester.takeException(), isNull);
          expect(find.text('Pick any'), findsOneWidget);
          expect(find.bySemanticsLabel('Pick any'), findsOneWidget);

          // 4. Long label + long hint at narrow 200px width -> zero overflow exception
          await tester.pumpWidget(
            _wrap(
              size: const Size(200, 200),
              CharacterPartPicker(
                label: 'Very long outfit category label',
                hint: 'Pick any option from this wide hint',
                selectedId: 'a',
                options: const [CharacterPartOption(id: 'a', label: 'Tee')],
                onSelected: (_) {},
              ),
            ),
          );
          expect(tester.takeException(), isNull);
        } finally {
          handle.dispose();
        }
      },
    );
  });

  group('WCAG 2.1 Contrast (>= 4.5:1) across all 4 Town widget families', () {
    final pairs = <(String, Color, Color)>[
      ('TownSignOverlay text on panel', NocheColors.text, NocheColors.panel),
      ('TownSignOverlay text on chip', NocheColors.text, NocheColors.chip),
      (
        'TownQuietReply resting text on panel',
        NocheColors.text,
        NocheColors.panel,
      ),
      (
        'TownQuietReply resting icon on panel',
        NocheColors.label,
        NocheColors.panel,
      ),
      (
        'TownQuietReply previewed text on listeningSoft',
        NocheColors.text,
        NocheColors.listeningSoft,
      ),
      (
        'TownQuietReply previewed icon on listeningSoft',
        NocheColors.listening,
        NocheColors.listeningSoft,
      ),
      (
        'TownQuietReply check icon on listening',
        NocheColors.onAccent,
        NocheColors.listening,
      ),
      ('TownNeedBadge low icon on panel', NocheColors.text, NocheColors.panel),
      (
        'TownNeedBadge medium icon on panel',
        NocheColors.listening,
        NocheColors.panel,
      ),
      (
        'TownNeedBadge high icon on next',
        NocheColors.onAccent,
        NocheColors.next,
      ),
      (
        'Character picker heading label on ground',
        NocheColors.label,
        NocheColors.ground,
      ),
      (
        'CharacterSwatchBar check on text',
        NocheColors.ground,
        NocheColors.text,
      ),
      (
        'CharacterPartPicker unselected text on panel',
        NocheColors.text,
        NocheColors.panel,
      ),
      (
        'CharacterPartPicker unselected icon on panel',
        NocheColors.label,
        NocheColors.panel,
      ),
      (
        'CharacterPartPicker selected text/icon on text',
        NocheColors.ground,
        NocheColors.text,
      ),
    ];

    for (final (name, fg, bg) in pairs) {
      test('$name meets WCAG AA (>= 4.5:1)', () {
        final ratio = _wcagContrast(fg, bg);
        expect(
          ratio,
          greaterThanOrEqualTo(4.5),
          reason: '$name contrast was ${ratio.toStringAsFixed(2)}:1',
        );
      });
    }
  });

  group('Static directional & token audit on Town UI files', () {
    const townFiles = [
      'lib/src/town_icons.dart',
      'lib/src/town_sign_overlay.dart',
      'lib/src/town_quiet_reply_bubbles.dart',
      'lib/src/town_need_badge.dart',
      'lib/src/town_character_pickers.dart',
      'tool/gallery/town_ui.dart',
    ];

    test('zero flutter/material.dart, non-directional APIs, or fontFamily:', () {
      final materialRe = RegExp(r'package:flutter/material\.dart');
      final nonDirRe = RegExp(
        r'EdgeInsets\.fromLTRB|EdgeInsets\.only\(|'
        r'Alignment\.(topLeft|topRight|centerLeft|centerRight|bottomLeft|bottomRight)|'
        r'TextAlign\.(left|right)|'
        r'\bPositioned\(|'
        r'\bAnimatedPositioned\(|'
        r'BorderRadius\.only\(',
      );
      final fontFamilyRe = RegExp(r'\bfontFamily\s*:');
      final rawColorRe = RegExp(r'Color\s*\(\s*0x');

      for (final path in townFiles) {
        final src = File(path).readAsStringSync();
        expect(
          materialRe.allMatches(src),
          isEmpty,
          reason: '$path imports flutter/material.dart',
        );
        expect(
          nonDirRe.allMatches(src),
          isEmpty,
          reason: '$path contains non-directional layout API',
        );
        expect(
          fontFamilyRe.allMatches(src),
          isEmpty,
          reason: '$path contains fontFamily:',
        );
        if (path != 'lib/src/town_character_pickers.dart') {
          expect(
            rawColorRe.allMatches(src),
            isEmpty,
            reason: '$path contains raw Color(0x...)',
          );
        } else {
          // Inside town_character_pickers.dart, raw Color(0x...) is allowed
          // ONLY inside TownCharacterSwatches.
          final stripped = src.replaceFirst(
            RegExp(
              r'abstract final class TownCharacterSwatches \{[\s\S]*?\n\}',
            ),
            '',
          );
          expect(
            rawColorRe.allMatches(stripped),
            isEmpty,
            reason:
                '$path contains raw Color(0x...) outside TownCharacterSwatches',
          );
        }
      }
    });
  });

  group('Town UI gallery 48x48 touch audit & goldens', () {
    Future<Finder> pumpTownGallery(
      WidgetTester tester, {
      required bool rtl,
    }) async {
      const captureHeight = 1240.0;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, captureHeight);
      addTearDown(tester.view.reset);

      final key = GlobalKey();
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(390, captureHeight),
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
                child: ColoredBox(
                  color: NocheColors.ground,
                  child: SizedBox(
                    width: 390,
                    child: SingleChildScrollView(
                      physics: const NeverScrollableScrollPhysics(),
                      child: TownUiGalleryPage(rtl: rtl, scrollable: false),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final pageSize = tester.getSize(find.byType(TownUiGalleryPage));
      expect(
        pageSize.height,
        lessThanOrEqualTo(captureHeight),
        reason: 'TownUiGalleryPage height ${pageSize.height} > $captureHeight',
      );
      return find.byKey(key);
    }

    int auditTouchTargets(WidgetTester tester, String label) {
      var checked = 0;
      for (final element in find.byType(GestureDetector).evaluate()) {
        final gd = element.widget as GestureDetector;
        if (gd.onTap == null) continue;
        final ro = element.renderObject;
        if (ro is! RenderBox || !ro.hasSize) continue;
        final s = ro.size;
        checked++;
        expect(
          s.width,
          greaterThanOrEqualTo(NocheSize.touch),
          reason: '$label GestureDetector width ${s.width} < 48',
        );
        expect(
          s.height,
          greaterThanOrEqualTo(NocheSize.touch),
          reason: '$label GestureDetector height ${s.height} < 48',
        );
      }

      final handle = tester.ensureSemantics();
      try {
        var foundRoot = false;
        void visit(SemanticsNode node) {
          final data = node.getSemanticsData();
          if (data.hasAction(SemanticsAction.tap)) {
            final rect = node.rect;
            final clip = node.parentPaintClipRect;
            final clippedHoriz =
                clip != null &&
                ((rect.left - clip.left).abs() < 0.5 ||
                    (rect.right - clip.right).abs() < 0.5);
            if (!clippedHoriz) {
              expect(
                rect.width,
                greaterThanOrEqualTo(NocheSize.touch),
                reason: '$label semantics tap width ${rect.width} < 48',
              );
            }
            expect(
              rect.height,
              greaterThanOrEqualTo(NocheSize.touch),
              reason: '$label semantics tap height ${rect.height} < 48',
            );
          }
          node.visitChildren((child) {
            visit(child);
            return true;
          });
        }

        void visitOwner(PipelineOwner owner) {
          final root = owner.semanticsOwner?.rootSemanticsNode;
          if (root != null) {
            foundRoot = true;
            visit(root);
          }
          owner.visitChildren(visitOwner);
        }

        visitOwner(tester.binding.rootPipelineOwner);
        expect(foundRoot, isTrue);
      } finally {
        handle.dispose();
      }
      expect(checked, greaterThanOrEqualTo(20));
      return checked;
    }

    for (final (rtl, name) in const [(false, 'ltr'), (true, 'rtl')]) {
      testWidgets('$name gallery passes 48x48 touch audit & matches golden', (
        tester,
      ) async {
        final page = await pumpTownGallery(tester, rtl: rtl);
        final count = auditTouchTargets(tester, name.toUpperCase());
        expect(count, 29);
        await expectLater(page, matchesGoldenFile('goldens/town_ui_$name.png'));
      });
    }
  });
}
