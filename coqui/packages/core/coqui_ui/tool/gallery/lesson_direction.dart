/// Lesson direction gallery page: Spanish (LTR) and Arabic (RTL)
/// side-by-side proof of Noche lesson chrome, LessonSpeechBubble, and an
/// unmirrored picture.
library;

import 'package:coqui_ui/coqui_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'gallery_picture.dart';
import 'language_samples.dart';
import 'sample_art.dart';

/// The words, script and direction one lesson direction page draws with.
class LessonDirectionSample {
  const LessonDirectionSample({
    required this.language,
    required this.caption,
    required this.bubbleText,
  });

  final LanguageSample language;
  final String caption;
  final String bubbleText;

  TextDirection get textDirection => language.textDirection;
  String get script => language.script;
  Locale get locale => language.locale;
}

/// Spanish (LTR) sample page.
const LessonDirectionSample lessonDirectionSpanish = LessonDirectionSample(
  language: spanishSample,
  caption: 'Mira la casa de abuela.',
  bubbleText: 'Abuela dice: ¡Hola! ¿Quieres bizcocho?',
);

// NOT CHECKED BY AN ARABIC SPEAKER. Test-only Arabic fixture.
/// Arabic (RTL) sample page.
const LessonDirectionSample lessonDirectionArabic = LessonDirectionSample(
  language: LanguageSample(
    code: 'ar',
    englishName: 'Arabic',
    script: 'Arab',
    textDirection: TextDirection.rtl,
    micWords: {
      'ready': 'اضغط وتكلم',
      'listening': 'أسمعك',
      'thinking': 'لحظة',
      'theySpeak': 'استمع',
      'right': 'ممتاز',
      'notYet': 'مرة أخرى',
    },
  ),
  caption: 'انظر إلى بيت جدة.',
  bubbleText: 'تقول جدة: مرحباً! هل تريد كعكة؟',
);

/// Renders a Noche dark lesson layout with a [LessonSpeechBubble] over an
/// unmirrored picture scene for [sample].
class LessonDirectionGalleryPage extends StatelessWidget {
  const LessonDirectionGalleryPage({super.key, required this.sample});

  final LessonDirectionSample sample;

  @override
  Widget build(BuildContext context) {
    final caption = sample.caption;
    final bubbleText = sample.bubbleText;

    return Directionality(
      textDirection: sample.textDirection,
      child: ColoredBox(
        color: NocheColors.lessonGround,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 24),
            child: Column(
              children: [
                SizedBox(
                  height: 56,
                  child: Row(
                    children: [
                      Pressable(
                        onPressed: () {},
                        semanticLabel: 'Close',
                        builder: (context, _) => const SizedBox.square(
                          dimension: NocheSize.touch,
                          child: Center(
                            child: NocheIcon(
                              NocheIcons.close,
                              size: 24,
                              color: NocheColors.text,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                      const Expanded(
                        child: NocheDashes(
                          states: [
                            NocheDashState.done,
                            NocheDashState.done,
                            NocheDashState.current,
                            NocheDashState.notYet,
                            NocheDashState.notYet,
                          ],
                        ),
                      ),
                      const SizedBox(width: 16),
                      Pressable(
                        onPressed: () {},
                        semanticLabel: 'Sound',
                        builder: (context, _) => const SizedBox.square(
                          dimension: NocheSize.touch,
                          child: Center(
                            child: NocheIcon(
                              NocheIcons.speaker,
                              size: 24,
                              color: NocheColors.text,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Stack(
                          clipBehavior: Clip.none,
                          children: [
                            PictureFrame(
                              child: GalleryPicture(
                                pixels: sampleScene(196, 216),
                                width: 196,
                                height: 216,
                              ),
                            ),
                            PositionedDirectional(
                              top: 10,
                              start: 12,
                              end: 12,
                              child: Align(
                                alignment: AlignmentDirectional.topCenter,
                                child: LessonSpeechBubble(
                                  text: bubbleText,
                                  textDirection: sample.textDirection,
                                  script: sample.script,
                                  locale: sample.locale,
                                  tailSide: BubbleTailSide.bottom,
                                  maxWidth: 230,
                                  dark: true,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text(
                          caption,
                          textAlign: TextAlign.center,
                          textDirection: sample.textDirection,
                          locale: sample.locale,
                          style: NocheType.forScript(
                            NocheType.lessonPrompt.copyWith(
                              color: NocheColors.text,
                            ),
                            sample.script,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                NochePlayDisc(onPressed: () {}, semanticLabel: 'Start'),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
