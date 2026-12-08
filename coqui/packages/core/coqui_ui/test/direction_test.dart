import 'dart:io';

import 'package:coqui_contracts/coqui_contracts.dart' show LanguageDirection;
import 'package:coqui_ui/coqui_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../tool/gallery/gallery_picture.dart';
import '../tool/gallery/language_samples.dart';
import '../tool/gallery/lesson_direction.dart';

Widget _wrap(
  Widget child, {
  TextDirection textDirection = TextDirection.ltr,
  Size size = const Size(390, 844),
  EdgeInsets padding = EdgeInsets.zero,
  double dpr = 1.0,
}) => Directionality(
  textDirection: textDirection,
  child: MediaQuery(
    data: MediaQueryData(size: size, padding: padding, devicePixelRatio: dpr),
    child: Align(
      alignment: AlignmentDirectional.topStart,
      child: SizedBox(
        width: size.width,
        height: size.height,
        child: Material(color: CoquiColors.lessonBg, child: child),
      ),
    ),
  ),
);

void main() {
  setUpAll(() async {
    final roboto = FontLoader('packages/coqui_ui/Roboto');
    for (final f in coquiFontFiles.values) {
      roboto.addFont(
        Future.value(ByteData.sublistView(File(f).readAsBytesSync())),
      );
    }
    await roboto.load();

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

  group('Static directional audit across all lib/src/*.dart', () {
    test('zero non-directional layout APIs in lib/src/*.dart', () {
      final nonDirectionalRe = RegExp(
        r'EdgeInsets\.fromLTRB|EdgeInsets\.only\(|'
        r'Alignment\.(topLeft|topRight|centerLeft|centerRight|bottomLeft|bottomRight)|'
        r'TextAlign\.(left|right)|'
        r'\bPositioned\(|'
        r'\bAnimatedPositioned\(|'
        r'BorderRadius\.only\(',
      );
      final files =
          Directory('lib/src')
              .listSync()
              .whereType<File>()
              .where((f) => f.path.endsWith('.dart'))
              .toList()
            ..sort((a, b) => a.path.compareTo(b.path));
      expect(files, isNotEmpty);
      for (final file in files) {
        final src = file.readAsStringSync();
        final matches = nonDirectionalRe.allMatches(src).toList();
        expect(
          matches.map((m) => m.group(0)).toList(),
          isEmpty,
          reason: '${file.path} contains non-directional layout API',
        );
      }
    });

    test('zero left/right layout APIs or raw hex colors in new files', () {
      const files = [
        'lib/src/speech_bubble.dart',
        'tool/gallery/lesson_direction.dart',
      ];
      final rawColorRe = RegExp(r'Color\s*\(\s*0x');
      final nonDirRe = RegExp(
        r'fromLTRB|topLeft|topRight|centerLeft|centerRight|bottomLeft|bottomRight|'
        r'EdgeInsets\.only|TextAlign\.left|TextAlign\.right|BorderRadius\.only|'
        r'\bPositioned\(|\bAnimatedPositioned\(',
      );
      for (final path in files) {
        final src = File(path).readAsStringSync();
        expect(
          rawColorRe.allMatches(src),
          isEmpty,
          reason: '$path has raw Color(0x...)',
        );
        expect(
          nonDirRe.allMatches(src),
          isEmpty,
          reason: '$path has non-directional layout API',
        );
      }
    });
  });

  group('LanguageDirectionUi', () {
    test('maps both directions', () {
      expect(LanguageDirection.ltr.textDirection, TextDirection.ltr);
      expect(LanguageDirection.rtl.textDirection, TextDirection.rtl);
    });
  });

  group('LessonSpeechBubble', () {
    testWidgets('Spanish LTR vs Arabic RTL direction, locale, and font', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              LessonSpeechBubble(
                text: '¡Hola! ¿Quieres bizcocho?',
                textDirection: spanishSample.textDirection,
                script: spanishSample.script,
                locale: spanishSample.locale,
              ),
              LessonSpeechBubble(
                text: 'مرحباً! هل تريد كعكة؟',
                textDirection: lessonDirectionArabic.textDirection,
                script: lessonDirectionArabic.script,
                locale: lessonDirectionArabic.locale,
              ),
            ],
          ),
        ),
      );
      final esText = tester.widget<Text>(
        find.text('¡Hola! ¿Quieres bizcocho?'),
      );
      expect(esText.textDirection, TextDirection.ltr);
      expect(esText.locale, const Locale('es'));
      expect(esText.style!.fontFamily, 'packages/coqui_ui/Roboto');

      final arText = tester.widget<Text>(find.text('مرحباً! هل تريد كعكة؟'));
      expect(arText.textDirection, TextDirection.rtl);
      expect(arText.locale, const Locale('ar'));
      expect(
        arText.style!.fontFamily,
        'packages/coqui_ui/$nocheFontNotoSansArabic',
      );
    });

    testWidgets(
      'explicit lesson-language direction overrides opposite ambient Directionality',
      (tester) async {
        await tester.pumpWidget(
          _wrap(
            textDirection: TextDirection.ltr,
            LessonSpeechBubble(
              text: 'مرحباً',
              textDirection: lessonDirectionArabic.textDirection,
              script: lessonDirectionArabic.script,
              locale: lessonDirectionArabic.locale,
              tailSide: BubbleTailSide.start,
            ),
          ),
        );
        final dir = tester.widget<Directionality>(
          find.descendant(
            of: find.byType(LessonSpeechBubble),
            matching: find.byType(Directionality),
          ),
        );
        expect(dir.textDirection, TextDirection.rtl);
        final arText = tester.widget<Text>(find.text('مرحباً'));
        expect(arText.textDirection, TextDirection.rtl);

        // Tail on start in RTL is physically on the right edge (start > left).
        final bodyRect = tester.getRect(find.byType(Container).first);
        final tailRect = tester.getRect(
          find.descendant(
            of: find.byType(LessonSpeechBubble),
            matching: find.byType(CustomPaint),
          ),
        );
        expect(tailRect.center.dx, greaterThan(bodyRect.center.dx));

        // Now opposite: Spanish inside RTL shell.
        await tester.pumpWidget(
          _wrap(
            textDirection: TextDirection.rtl,
            LessonSpeechBubble(
              text: 'Hola',
              textDirection: spanishSample.textDirection,
              script: spanishSample.script,
              locale: spanishSample.locale,
              tailSide: BubbleTailSide.start,
            ),
          ),
        );
        final esDir = tester.widget<Directionality>(
          find.descendant(
            of: find.byType(LessonSpeechBubble),
            matching: find.byType(Directionality),
          ),
        );
        expect(esDir.textDirection, TextDirection.ltr);
        final esBodyRect = tester.getRect(find.byType(Container).first);
        final esTailRect = tester.getRect(
          find.descendant(
            of: find.byType(LessonSpeechBubble),
            matching: find.byType(CustomPaint),
          ),
        );
        expect(esTailRect.center.dx, lessThan(esBodyRect.center.dx));
      },
    );

    testWidgets('supports bottom, start, end, none tails and light/dark', (
      tester,
    ) async {
      for (final side in BubbleTailSide.values) {
        for (final dark in [false, true]) {
          await tester.pumpWidget(
            _wrap(
              LessonSpeechBubble(
                text: 'Hola',
                textDirection: spanishSample.textDirection,
                script: spanishSample.script,
                locale: spanishSample.locale,
                tailSide: side,
                dark: dark,
              ),
            ),
          );
          final paints = find.descendant(
            of: find.byType(LessonSpeechBubble),
            matching: find.byType(CustomPaint),
          );
          if (side == BubbleTailSide.none) {
            expect(paints, findsNothing);
          } else {
            expect(paints, findsOneWidget);
          }
          final container = tester.widget<Container>(
            find.descendant(
              of: find.byType(LessonSpeechBubble),
              matching: find.byType(Container),
            ),
          );
          final dec = container.decoration! as BoxDecoration;
          expect(dec.color, dark ? NocheColors.panel : CoquiColors.white);
          expect(tester.takeException(), isNull);
        }
      }
    });

    testWidgets('Cyrillic Cyrl uses platform fallback and reports unbundled', (
      tester,
    ) async {
      NocheType.unbundledScripts.clear();
      await tester.pumpWidget(
        _wrap(
          LessonSpeechBubble(
            text: 'Привет',
            textDirection: TextDirection.ltr,
            script: 'Cyrl',
            locale: Locale('ru'),
          ),
        ),
      );
      final text = tester.widget<Text>(find.text('Привет'));
      expect(text.style!.fontFamily, isNull);
      expect(NocheType.unbundledScripts, contains('Cyrl'));
    });
  });

  group('Directional LTR vs RTL widget behavior', () {
    testWidgets('PictureChoice badges sit on end edge in LTR and RTL', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          textDirection: TextDirection.ltr,
          const Center(
            child: PictureChoice(
              check: true,
              child: SizedBox(width: 120, height: 100),
            ),
          ),
        ),
      );
      final ltrBox = tester.getRect(find.byType(PictureChoice));
      final ltrBadge = tester.getRect(find.byType(CheckBadge));
      expect(
        ltrBadge.right,
        closeTo(ltrBox.right - CoquiMetrics.badgeInset, 1),
      );

      await tester.pumpWidget(
        _wrap(
          textDirection: TextDirection.rtl,
          const Center(
            child: PictureChoice(
              check: true,
              child: SizedBox(width: 120, height: 100),
            ),
          ),
        ),
      );
      final rtlBox = tester.getRect(find.byType(PictureChoice));
      final rtlBadge = tester.getRect(find.byType(CheckBadge));
      expect(rtlBadge.left, closeTo(rtlBox.left + CoquiMetrics.badgeInset, 1));
    });

    testWidgets(
      'WordTile speaker, badges, TouchSign, Arabic script/direction mirror in RTL',
      (tester) async {
        await tester.pumpWidget(
          _wrap(
            textDirection: TextDirection.rtl,
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  WordTile(
                    word: 'بيت',
                    textDirection: lessonDirectionArabic.textDirection,
                    script: lessonDirectionArabic.script,
                    locale: lessonDirectionArabic.locale,
                    onTap: () {},
                    onSpeaker: () {},
                    check: true,
                    number: 1,
                  ),
                  const SizedBox(height: 16),
                  WordTile(
                    word: 'باب',
                    textDirection: lessonDirectionArabic.textDirection,
                    script: lessonDirectionArabic.script,
                    locale: lessonDirectionArabic.locale,
                    onTap: () {},
                    sign: true,
                    still: true,
                  ),
                ],
              ),
            ),
          ),
        );
        final tiles = find.byType(WordTile);
        final firstRect = tester.getRect(tiles.at(0));
        final speakerRect = tester.getRect(
          find.bySemanticsLabel('Hear the word'),
        );
        expect(speakerRect.center.dx, lessThan(firstRect.center.dx));

        final badgeRect = tester.getRect(find.byType(CheckBadge));
        expect(badgeRect.left, lessThan(firstRect.left));

        final numRect = tester.getRect(find.byType(NumberBadge));
        expect(numRect.center.dx, lessThan(firstRect.center.dx));

        final secondRect = tester.getRect(tiles.at(1));
        final signRect = tester.getRect(find.byType(TouchSign));
        expect(signRect.center.dx, lessThan(secondRect.center.dx));

        final text = tester.widget<Text>(find.text('بيت'));
        expect(text.textDirection, TextDirection.rtl);
        expect(text.locale, const Locale('ar'));
        expect(
          text.style!.fontFamily,
          'packages/coqui_ui/$nocheFontNotoSansArabic',
        );
      },
    );

    testWidgets('TileTray(line: true) starts from start edge in RTL', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          textDirection: TextDirection.rtl,
          TileTray(
            line: true,
            children: [
              WordTile(
                word: 'بيت',
                textDirection: lessonDirectionArabic.textDirection,
                script: lessonDirectionArabic.script,
                locale: lessonDirectionArabic.locale,
              ),
            ],
          ),
        ),
      );
      final trayRect = tester.getRect(find.byType(TileTray));
      final tileRect = tester.getRect(find.byType(WordTile));
      expect(tileRect.right, closeTo(trayRect.right, 1));
    });

    testWidgets('StreakChip(reserve: true) aligns to end in LTR and RTL', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          textDirection: TextDirection.ltr,
          const Center(child: StreakChip(count: 4, reserve: true)),
        ),
      );
      final ltrBox = tester.getRect(find.byType(StreakChip));
      final ltrPill = tester.getRect(find.text('4 in a row'));
      expect(ltrPill.right, greaterThan(ltrBox.center.dx));

      await tester.pumpWidget(
        _wrap(
          textDirection: TextDirection.rtl,
          const Center(child: StreakChip(count: 4, reserve: true)),
        ),
      );
      final rtlBox = tester.getRect(find.byType(StreakChip));
      final rtlPill = tester.getRect(find.text('4 in a row'));
      expect(rtlPill.left, lessThan(rtlBox.center.dx));
    });

    testWidgets('CoquiIcon directional icons mirror in RTL', (tester) async {
      await tester.pumpWidget(
        _wrap(
          textDirection: TextDirection.ltr,
          const Row(
            children: [
              CoquiIcon(CoquiIcons.left, color: CoquiColors.lessonInk),
              CoquiIcon(CoquiIcons.right, color: CoquiColors.lessonInk),
            ],
          ),
        ),
      );
      expect(
        find.descendant(
          of: find.byType(CoquiIcon),
          matching: find.byType(Transform),
        ),
        findsNothing,
      );

      await tester.pumpWidget(
        _wrap(
          textDirection: TextDirection.rtl,
          const Row(
            children: [
              CoquiIcon(CoquiIcons.left, color: CoquiColors.lessonInk),
              CoquiIcon(CoquiIcons.right, color: CoquiColors.lessonInk),
            ],
          ),
        ),
      );
      final flips = tester.widgetList<Transform>(
        find.descendant(
          of: find.byType(CoquiIcon),
          matching: find.byType(Transform),
        ),
      );
      expect(flips.where((t) => t.transform.storage[0] == -1.0).length, 2);
    });

    testWidgets('NocheMic sets explicit RTL textDirection inside LTR shell', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          textDirection: TextDirection.ltr,
          Center(
            child: nocheMicFor(
              state: NocheMicState.ready,
              language: lessonDirectionArabic.language,
              onPressed: () {},
            ),
          ),
        ),
      );
      final statusText = tester.widget<Text>(
        find.text(lessonDirectionArabic.language.micWords['ready']!),
      );
      expect(statusText.textDirection, TextDirection.rtl);
      expect(statusText.locale, const Locale('ar'));
    });
  });

  group('LessonDirectionGalleryPage', () {
    for (final size in [const Size(390, 844), const Size(412, 915)]) {
      testWidgets(
        'renders Spanish (LTR) and Arabic (RTL) without overflow at ${size.width.toInt()}x${size.height.toInt()}',
        (tester) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = size;
          addTearDown(tester.view.reset);

          // Spanish (LTR)
          await tester.pumpWidget(
            MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: coquiTheme(),
              home: Scaffold(
                body: LessonDirectionGalleryPage(
                  sample: lessonDirectionSpanish,
                ),
              ),
            ),
          );
          await tester.pump();
          expect(tester.takeException(), isNull);
          expect(find.text('Mira la casa de abuela.'), findsOneWidget);
          expect(
            find.text('Abuela dice: ¡Hola! ¿Quieres bizcocho?'),
            findsOneWidget,
          );
          expect(find.byType(GalleryPicture), findsOneWidget);
          final esCloseX = tester.getCenter(find.bySemanticsLabel('Close')).dx;
          final esSoundX = tester.getCenter(find.bySemanticsLabel('Sound')).dx;
          expect(esCloseX, lessThan(esSoundX));

          // Arabic (RTL)
          await tester.pumpWidget(
            MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: coquiTheme(),
              home: Scaffold(
                body: LessonDirectionGalleryPage(sample: lessonDirectionArabic),
              ),
            ),
          );
          await tester.pump();
          expect(tester.takeException(), isNull);
          expect(find.text('انظر إلى بيت جدة.'), findsOneWidget);
          expect(find.text('تقول جدة: مرحباً! هل تريد كعكة؟'), findsOneWidget);
          expect(find.byType(GalleryPicture), findsOneWidget);
          final arCloseX = tester.getCenter(find.bySemanticsLabel('Close')).dx;
          final arSoundX = tester.getCenter(find.bySemanticsLabel('Sound')).dx;
          expect(arCloseX, greaterThan(arSoundX));
        },
      );
    }
  });
}
