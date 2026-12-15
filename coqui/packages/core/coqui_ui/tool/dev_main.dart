/// The coqui_ui gallery: Noche shared pieces, Noche mic states, lesson
/// direction proofs, and the script inputs.
///
///   flutter run -d chrome -t tool/dev_main.dart
///   flutter run -d chrome -t tool/dev_main.dart --web-launch-url "/?section=noche-ltr"
library;

import 'package:coqui_ui/coqui_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'gallery/lesson_direction.dart';
import 'gallery/noche_follow_deck.dart';
import 'gallery/noche_lesson.dart';
import 'gallery/noche_mic.dart';
import 'gallery/noche_pieces.dart';
import 'gallery/noche_tag.dart';
import 'gallery/package_fonts.dart';
import 'gallery/script_inputs.dart';
import 'gallery/town_hud.dart';
import 'gallery/town_ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await loadPackageFonts();
  runApp(const GalleryApp());
}

class GalleryApp extends StatelessWidget {
  const GalleryApp({super.key});

  @override
  Widget build(BuildContext context) {
    final name = Uri.base.queryParameters['section'];
    if (name == 'noche-ltr') {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'Coqui UI · Noche LTR',
        theme: coquiTheme(),
        home: const Scaffold(
          backgroundColor: NocheColors.ground,
          body: NochePiecesDevPage(textDirection: TextDirection.ltr),
        ),
      );
    }
    if (name == 'noche-rtl') {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'Coqui UI · Noche RTL',
        theme: coquiTheme(),
        home: const Scaffold(
          backgroundColor: NocheColors.ground,
          body: NochePiecesDevPage(textDirection: TextDirection.rtl),
        ),
      );
    }
    if (name == 'noche-mic') {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'Coqui UI · Noche Mic LTR',
        theme: coquiTheme(),
        home: const Scaffold(
          backgroundColor: NocheColors.ground,
          body: NocheMicDevPage(textDirection: TextDirection.ltr),
        ),
      );
    }
    if (name == 'noche-mic-rtl') {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'Coqui UI · Noche Mic RTL',
        theme: coquiTheme(),
        home: const Scaffold(
          backgroundColor: NocheColors.ground,
          body: NocheMicDevPage(textDirection: TextDirection.rtl),
        ),
      );
    }
    if (name == 'noche-lesson-ltr') {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'Coqui UI · Noche Lesson LTR',
        theme: coquiTheme(),
        home: const Scaffold(
          backgroundColor: NocheColors.lessonGround,
          body: NocheLessonGalleryPage(rtl: false),
        ),
      );
    }
    if (name == 'noche-lesson-rtl') {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'Coqui UI · Noche Lesson RTL',
        theme: coquiTheme(),
        home: const Scaffold(
          backgroundColor: NocheColors.lessonGround,
          body: NocheLessonGalleryPage(rtl: true),
        ),
      );
    }
    if (name == 'noche-follow-deck') {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'Coqui UI · Noche Follow Deck',
        theme: coquiTheme(),
        home: const Scaffold(
          backgroundColor: NocheColors.lessonGround,
          body: NocheFollowDeckGalleryPage(),
        ),
      );
    }
    if (name == 'lesson-direction-es') {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'Coqui UI · Lesson Direction ES',
        theme: coquiTheme(),
        home: Scaffold(
          backgroundColor: NocheColors.lessonGround,
          body: const LessonDirectionGalleryPage(
            sample: lessonDirectionSpanish,
          ),
        ),
      );
    }
    if (name == 'lesson-direction-ar') {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'Coqui UI · Lesson Direction AR',
        theme: coquiTheme(),
        home: Scaffold(
          backgroundColor: NocheColors.lessonGround,
          body: const LessonDirectionGalleryPage(sample: lessonDirectionArabic),
        ),
      );
    }
    if (name == 'script-inputs-ltr') {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'Coqui UI · Script Inputs LTR',
        theme: coquiTheme(),
        home: const Scaffold(
          backgroundColor: NocheColors.lessonGround,
          body: ScriptInputsGalleryPage(rtl: false),
        ),
      );
    }
    if (name == 'script-inputs-rtl') {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'Coqui UI · Script Inputs RTL',
        theme: coquiTheme(),
        home: const Scaffold(
          backgroundColor: NocheColors.lessonGround,
          body: ScriptInputsGalleryPage(rtl: true),
        ),
      );
    }
    if (name == 'town-ui-ltr') {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'Coqui UI · Town UI LTR',
        theme: coquiTheme(),
        home: const Scaffold(
          backgroundColor: NocheColors.ground,
          body: TownUiGalleryPage(rtl: false),
        ),
      );
    }
    if (name == 'town-ui-rtl') {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'Coqui UI · Town UI RTL',
        theme: coquiTheme(),
        home: const Scaffold(
          backgroundColor: NocheColors.ground,
          body: TownUiGalleryPage(rtl: true),
        ),
      );
    }
    if (name == 'noche-tag-ltr') {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'Coqui UI · Noche Tag LTR',
        theme: coquiTheme(),
        home: const Scaffold(
          backgroundColor: NocheColors.ground,
          body: SingleChildScrollView(child: NocheTagBoard(rtl: false)),
        ),
      );
    }
    if (name == 'noche-tag-rtl') {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'Coqui UI · Noche Tag RTL',
        theme: coquiTheme(),
        home: const Scaffold(
          backgroundColor: NocheColors.ground,
          body: SingleChildScrollView(child: NocheTagBoard(rtl: true)),
        ),
      );
    }
    if (name == 'town-hud-ltr') {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'Coqui UI · Town HUD LTR',
        theme: coquiTheme(),
        home: const Scaffold(
          backgroundColor: NocheColors.ground,
          body: TownHudGalleryPage(rtl: false),
        ),
      );
    }
    if (name == 'town-hud-rtl') {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'Coqui UI · Town HUD RTL',
        theme: coquiTheme(),
        home: const Scaffold(
          backgroundColor: NocheColors.ground,
          body: TownHudGalleryPage(rtl: true),
        ),
      );
    }
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Coqui UI gallery',
      theme: coquiTheme(),
      home: const _Index(),
    );
  }
}

class _Index extends StatelessWidget {
  const _Index();

  @override
  Widget build(BuildContext context) {
    final base = MediaQuery.of(context);
    return Scaffold(
      backgroundColor: NocheColors.ground,
      body: ListView(
        padding: const EdgeInsetsDirectional.all(24),
        children: [
          Text(
            'coqui_ui gallery',
            style: NocheType.pageTitle.copyWith(color: NocheColors.text),
          ),
          const SizedBox(height: 8),
          Text(
            'Noche shared pieces (?section=noche-ltr, ?section=noche-rtl), '
            'Noche mic (?section=noche-mic, ?section=noche-mic-rtl), '
            'Noche lesson (?section=noche-lesson-ltr, ?section=noche-lesson-rtl), '
            'Noche follow deck (?section=noche-follow-deck), '
            'lesson direction (?section=lesson-direction-es, ?section=lesson-direction-ar), '
            'script inputs (?section=script-inputs-ltr, ?section=script-inputs-rtl), '
            'town UI (?section=town-ui-ltr, ?section=town-ui-rtl), '
            'town HUD (?section=town-hud-ltr, ?section=town-hud-rtl), and '
            'Noche tag (?section=noche-tag-ltr, ?section=noche-tag-rtl).',
            style: NocheType.body.copyWith(color: NocheColors.label),
          ),
          for (final entry in <(String, String, Widget)>[
            (
              'noche-ltr',
              'Noche shared pieces (LTR)',
              const NochePiecesDevPage(textDirection: TextDirection.ltr),
            ),
            (
              'noche-rtl',
              'Noche shared pieces (RTL)',
              const NochePiecesDevPage(textDirection: TextDirection.rtl),
            ),
            (
              'noche-mic',
              'Noche mic · six states (LTR)',
              const NocheMicDevPage(textDirection: TextDirection.ltr),
            ),
            (
              'noche-mic-rtl',
              'Noche mic · six states (RTL)',
              const NocheMicDevPage(textDirection: TextDirection.rtl),
            ),
            (
              'noche-lesson-ltr',
              'Noche lesson pieces · Spanish (LTR)',
              const NocheLessonGalleryPage(rtl: false),
            ),
            (
              'noche-lesson-rtl',
              'Noche lesson pieces · Arabic (RTL)',
              const NocheLessonGalleryPage(rtl: true),
            ),
            (
              'noche-follow-deck',
              'Noche follow deck · three slots',
              const NocheFollowDeckGalleryPage(),
            ),
            (
              'lesson-direction-es',
              'Lesson direction · Spanish (LTR)',
              const LessonDirectionGalleryPage(sample: lessonDirectionSpanish),
            ),
            (
              'lesson-direction-ar',
              'Lesson direction · Arabic (RTL)',
              const LessonDirectionGalleryPage(sample: lessonDirectionArabic),
            ),
            (
              'script-inputs-ltr',
              'Script inputs · Spanish (LTR)',
              const ScriptInputsGalleryPage(rtl: false),
            ),
            (
              'script-inputs-rtl',
              'Script inputs · Arabic (RTL)',
              const ScriptInputsGalleryPage(rtl: true),
            ),
            (
              'town-ui-ltr',
              'Town UI · Spanish/Latin (LTR)',
              const TownUiGalleryPage(rtl: false),
            ),
            (
              'town-ui-rtl',
              'Town UI · Arabic (RTL)',
              const TownUiGalleryPage(rtl: true),
            ),
            (
              'town-hud-ltr',
              'Town HUD · Spanish/Latin (LTR)',
              const TownHudGalleryPage(rtl: false),
            ),
            (
              'town-hud-rtl',
              'Town HUD · Arabic (RTL)',
              const TownHudGalleryPage(rtl: true),
            ),
            (
              'noche-tag-ltr',
              'Noche tag · Spanish/Latin (LTR)',
              const SingleChildScrollView(child: NocheTagBoard(rtl: false)),
            ),
            (
              'noche-tag-rtl',
              'Noche tag · Arabic (RTL)',
              const SingleChildScrollView(child: NocheTagBoard(rtl: true)),
            ),
          ]) ...[
            const SizedBox(height: 32),
            Text(
              entry.$2,
              style: NocheType.sheetTitle.copyWith(color: NocheColors.text),
            ),
            Text(
              'section=${entry.$1}',
              style: NocheType.bodySmall.copyWith(color: NocheColors.label),
            ),
            const SizedBox(height: 8),
            Center(
              child: Container(
                width: 390,
                height: 844,
                decoration: BoxDecoration(
                  border: Border.all(color: NocheColors.line),
                ),
                clipBehavior: Clip.hardEdge,
                child: MediaQuery(
                  data: base.copyWith(
                    size: const Size(390, 844),
                    padding: EdgeInsets.zero,
                    viewPadding: EdgeInsets.zero,
                    viewInsets: EdgeInsets.zero,
                  ),
                  child: entry.$3,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
