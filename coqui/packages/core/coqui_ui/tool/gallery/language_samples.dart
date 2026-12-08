/// Plain language samples for the gallery and the tests: the words, script and
/// direction a language draws with, without any Coquí contract type.
library;

import 'package:coqui_ui/coqui_ui.dart';
import 'package:material_ui/material_ui.dart';

/// What `NocheMic.custom` and the script inputs need from a language.
class LanguageSample {
  const LanguageSample({
    required this.code,
    required this.englishName,
    required this.script,
    required this.textDirection,
    required this.micWords,
    this.a11yWords = const {},
  });

  final String code;
  final String englishName;
  final String script;
  final TextDirection textDirection;
  final Map<String, String> micWords;
  final Map<String, String> a11yWords;

  Locale get locale => Locale(code);
}

/// Spanish, left to right.
const LanguageSample spanishSample = LanguageSample(
  code: 'es',
  englishName: 'Spanish',
  script: 'Latn',
  textDirection: TextDirection.ltr,
  micWords: {
    'ready': 'Toca y habla',
    'listening': 'Te escucho',
    'thinking': 'Un momento',
    'theySpeak': 'Escucha',
    'right': '¡Muy bien!',
    'notYet': 'Otra vez',
  },
);

// NOT CHECKED BY AN ARABIC SPEAKER. Sample Arabic for RTL dev preview and
// tests only; not course data.
const LanguageSample nocheDevArabicSample = LanguageSample(
  code: 'ar',
  englishName: 'Arabic',
  script: 'Arab',
  textDirection: TextDirection.rtl,
  micWords: {
    'ready': 'المس وتحدث',
    'listening': 'أسمعك',
    'thinking': 'لحظة واحدة',
    'theySpeak': 'استمع',
    'right': 'أحسنت!',
    'notYet': 'مرة أخرى',
  },
);

/// A [NocheMic] drawn from a [LanguageSample].
NocheMic nocheMicFor({
  Key? key,
  required NocheMicState state,
  required LanguageSample language,
  double level = 0.0,
  VoidCallback? onPressed,
  bool compactLabel = false,
  double labelGap = 16,
  double barGroupGap = NocheMic.defaultBarGroupGap,
  String? semanticLabel,
}) => NocheMic.custom(
  key: key,
  state: state,
  micWords: language.micWords,
  script: language.script,
  textDirection: language.textDirection,
  locale: language.locale,
  a11yWords: language.a11yWords,
  level: level,
  onPressed: onPressed,
  compactLabel: compactLabel,
  labelGap: labelGap,
  barGroupGap: barGroupGap,
  semanticLabel: semanticLabel,
);
