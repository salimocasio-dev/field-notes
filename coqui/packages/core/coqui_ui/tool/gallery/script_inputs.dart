/// Script inputs gallery page: [WordTile], [LessonSpeechBubble] and
/// [NocheMic.custom] fed only the design-owned inputs (`textDirection`,
/// `script`, `locale`), in Spanish (left to right) and Arabic (right to left).
library;

import 'package:coqui_ui/coqui_ui.dart';
import 'package:material_ui/material_ui.dart';

typedef _Sample = ({
  TextDirection textDirection,
  String script,
  Locale locale,
  String word,
  String signWord,
  String line,
  Map<String, String> micWords,
});

// Placeholder words for the preview only; not course data.
const _Sample _spanish = (
  textDirection: TextDirection.ltr,
  script: 'Latn',
  locale: Locale('es'),
  word: 'casa',
  signWord: 'puerta',
  line: '¡Hola! ¿Quieres bizcocho?',
  micWords: {
    'ready': 'Toca y habla',
    'listening': 'Te oigo',
    'thinking': 'Un momento',
    'theySpeak': 'Escucha',
    'right': '¡Muy bien!',
    'notYet': 'Otra vez',
  },
);

// NOT CHECKED BY AN ARABIC SPEAKER. Placeholder words for the preview only; not
// course data.
const _Sample _arabic = (
  textDirection: TextDirection.rtl,
  script: 'Arab',
  locale: Locale('ar'),
  word: 'بيت',
  signWord: 'باب',
  line: 'مرحباً! هل تريد كعكة؟',
  micWords: {
    'ready': 'اضغط وتكلم',
    'listening': 'أسمعك',
    'thinking': 'لحظة',
    'theySpeak': 'استمع',
    'right': 'ممتاز',
    'notYet': 'مرة أخرى',
  },
);

/// Phone-sized preview of the widgets that take `textDirection`, `script` and
/// `locale`: Spanish, or Arabic when [rtl].
class ScriptInputsGalleryPage extends StatelessWidget {
  const ScriptInputsGalleryPage({super.key, required this.rtl});

  final bool rtl;

  _Sample get _sample => rtl ? _arabic : _spanish;

  Widget _caption(String text) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: Text(
      text,
      textDirection: TextDirection.ltr,
      style: NocheType.label.copyWith(color: NocheColors.label),
    ),
  );

  Widget _tile(String word, {bool sign = false}) => WordTile(
    word: word,
    textDirection: _sample.textDirection,
    script: _sample.script,
    locale: _sample.locale,
    sign: sign,
    onTap: () {},
  );

  Widget _bubble(BubbleTailSide tailSide, {required bool dark}) =>
      LessonSpeechBubble(
        text: _sample.line,
        textDirection: _sample.textDirection,
        script: _sample.script,
        locale: _sample.locale,
        tailSide: tailSide,
        dark: dark,
      );

  Widget _mic(NocheMicState state) => NocheMic.custom(
    state: state,
    micWords: _sample.micWords,
    script: _sample.script,
    textDirection: _sample.textDirection,
    locale: _sample.locale,
    level: 0.75,
    onPressed: () {},
  );

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: _sample.textDirection,
      child: ColoredBox(
        color: NocheColors.lessonGround,
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsetsDirectional.fromSTEB(24, 16, 24, 24),
            child: Column(
              children: [
                _caption('WORD TILE · plain, sign'),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _tile(_sample.word),
                    const SizedBox(width: 16),
                    _tile(_sample.signWord, sign: true),
                  ],
                ),
                const SizedBox(height: 16),
                _caption('SPEECH BUBBLE · start, end · light, dark'),
                for (final tailSide in const [
                  BubbleTailSide.start,
                  BubbleTailSide.end,
                ])
                  for (final dark in const [false, true]) ...[
                    const SizedBox(height: 12),
                    _bubble(tailSide, dark: dark),
                  ],
                const SizedBox(height: 16),
                _caption('MIC · ready, listening'),
                const SizedBox(height: 16),
                _mic(NocheMicState.ready),
                const SizedBox(height: 24),
                _mic(NocheMicState.listening),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
