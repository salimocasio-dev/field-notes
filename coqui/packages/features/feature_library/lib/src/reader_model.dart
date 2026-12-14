import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui show lerpDouble;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_library/src/reading.dart';
import 'package:material_ui/material_ui.dart';

export 'package:feature_library/src/reading.dart'
    show ReaderParagraph, ReaderSentence;

enum ReaderPageTheme { night, sepia, day }

enum ReaderFont { literata, atkinson, lexend }

enum ReaderLineSpacing {
  tight(0.88),
  normal(1.0),
  loose(1.15);

  const ReaderLineSpacing(this.multiplier);
  final double multiplier;
}

class ReaderPalette {
  const ReaderPalette({
    required this.ground,
    required this.body,
    required this.heading,
    required this.label,
    required this.rule,
    required this.lit,
    required this.litText,
    required this.track,
    required this.chromeIcon,
    required this.bubbleFill,
    required this.bubbleText,
    required this.bubbleShadowColor,
    required this.bubbleShadowAlpha,
  });

  final Color ground;
  final Color body;
  final Color heading;
  final Color label;
  final Color rule;
  final Color lit;
  final Color litText;
  final Color track;
  final Color chromeIcon;
  final Color bubbleFill;
  final Color bubbleText;
  final Color bubbleShadowColor;
  final double bubbleShadowAlpha;

  static const night = ReaderPalette(
    ground: NocheColors.lessonGround,
    body: NocheColors.nightText,
    heading: NocheColors.text,
    label: NocheColors.lessonLabel,
    rule: NocheColors.lessonBorder,
    lit: NocheColors.litSentence,
    litText: NocheColors.text,
    track: NocheColors.lessonLine,
    chromeIcon: NocheColors.nightText,
    bubbleFill: NocheColors.text,
    bubbleText: NocheColors.lessonGround,
    bubbleShadowColor: NocheColors.lessonGround,
    bubbleShadowAlpha: 0.45,
  );

  static const sepia = ReaderPalette(
    ground: NocheColors.sepiaPage,
    body: NocheColors.sepiaText,
    heading: NocheColors.sepiaText,
    label: NocheColors.sepiaLabel,
    rule: NocheColors.sepiaRule,
    lit: NocheColors.sepiaLit,
    litText: NocheColors.sepiaText,
    track: NocheColors.sepiaRule,
    chromeIcon: NocheColors.sepiaText,
    bubbleFill: NocheColors.sepiaText,
    bubbleText: NocheColors.sepiaPage,
    bubbleShadowColor: NocheColors.sepiaText,
    bubbleShadowAlpha: 0.25,
  );

  static const day = ReaderPalette(
    ground: NocheColors.dayPage,
    body: NocheColors.dayText,
    heading: NocheColors.dayText,
    label: NocheColors.dayLabel,
    rule: NocheColors.dayRule,
    lit: NocheColors.dayLit,
    litText: NocheColors.dayText,
    track: NocheColors.dayRule,
    chromeIcon: NocheColors.dayText,
    bubbleFill: NocheColors.dayText,
    bubbleText: NocheColors.dayPage,
    bubbleShadowColor: NocheColors.dayText,
    bubbleShadowAlpha: 0.20,
  );

  static ReaderPalette of(ReaderPageTheme theme) => switch (theme) {
    ReaderPageTheme.night => night,
    ReaderPageTheme.sepia => sepia,
    ReaderPageTheme.day => day,
  };

  static ReaderPalette lerp(ReaderPalette a, ReaderPalette b, double t) =>
      ReaderPalette(
        ground: Color.lerp(a.ground, b.ground, t)!,
        body: Color.lerp(a.body, b.body, t)!,
        heading: Color.lerp(a.heading, b.heading, t)!,
        label: Color.lerp(a.label, b.label, t)!,
        rule: Color.lerp(a.rule, b.rule, t)!,
        lit: Color.lerp(a.lit, b.lit, t)!,
        litText: Color.lerp(a.litText, b.litText, t)!,
        track: Color.lerp(a.track, b.track, t)!,
        chromeIcon: Color.lerp(a.chromeIcon, b.chromeIcon, t)!,
        bubbleFill: Color.lerp(a.bubbleFill, b.bubbleFill, t)!,
        bubbleText: Color.lerp(a.bubbleText, b.bubbleText, t)!,
        bubbleShadowColor: Color.lerp(
          a.bubbleShadowColor,
          b.bubbleShadowColor,
          t,
        )!,
        bubbleShadowAlpha: ui.lerpDouble(
          a.bubbleShadowAlpha,
          b.bubbleShadowAlpha,
          t,
        )!,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ReaderPalette &&
          other.ground == ground &&
          other.body == body &&
          other.heading == heading &&
          other.label == label &&
          other.rule == rule &&
          other.lit == lit &&
          other.litText == litText &&
          other.track == track &&
          other.chromeIcon == chromeIcon &&
          other.bubbleFill == bubbleFill &&
          other.bubbleText == bubbleText &&
          other.bubbleShadowColor == bubbleShadowColor &&
          other.bubbleShadowAlpha == bubbleShadowAlpha;

  @override
  int get hashCode => Object.hash(
    ReaderPalette,
    ground,
    body,
    heading,
    label,
    rule,
    lit,
    litText,
    track,
    chromeIcon,
    bubbleFill,
    bubbleText,
    bubbleShadowColor,
    bubbleShadowAlpha,
  );
}

class ReaderSettings {
  const ReaderSettings({
    this.step = 4,
    this.page = ReaderPageTheme.night,
    this.font = ReaderFont.literata,
    this.spacing = ReaderLineSpacing.normal,
    this.underlineWords = true,
    this.lightUpSentence = true,
    this.speed = 0.9,
  }) : assert(step >= 1 && step <= 7);

  static const List<(double size, double line)> _sizeSteps = [
    (15, 25),
    (16, 26),
    (17, 28),
    (19, 31),
    (21, 34),
    (23, 38),
    (26, 42),
  ];

  static const List<double> speedValues = [0.75, 0.9, 1.0];

  final int step;
  final ReaderPageTheme page;
  final ReaderFont font;
  final ReaderLineSpacing spacing;
  final bool underlineWords;
  final bool lightUpSentence;
  final double speed;

  double get bodyFontSize => _sizeSteps[(step - 1).clamp(0, 6)].$1;

  double get bodyLineHeight =>
      _sizeSteps[(step - 1).clamp(0, 6)].$2 * spacing.multiplier;

  double get dropCapFontSize => 60.0 * (bodyFontSize / 19.0);

  double get dropCapLineHeight => 52.0 * (bodyFontSize / 19.0);

  String get speedLabel {
    if ((speed - 0.75).abs() < 0.01) return '0.75×';
    if ((speed - 0.9).abs() < 0.01) return '0.9×';
    return '1×';
  }

  ReaderPalette get palette => ReaderPalette.of(page);

  ReaderSettings copyWith({
    int? step,
    ReaderPageTheme? page,
    ReaderFont? font,
    ReaderLineSpacing? spacing,
    bool? underlineWords,
    bool? lightUpSentence,
    double? speed,
  }) => ReaderSettings(
    step: (step ?? this.step).clamp(1, 7),
    page: page ?? this.page,
    font: font ?? this.font,
    spacing: spacing ?? this.spacing,
    underlineWords: underlineWords ?? this.underlineWords,
    lightUpSentence: lightUpSentence ?? this.lightUpSentence,
    speed: speed ?? this.speed,
  );

  ReaderSettings cycleSpeed() {
    if ((speed - 0.75).abs() < 0.01) return copyWith(speed: 0.9);
    if ((speed - 0.9).abs() < 0.01) return copyWith(speed: 1.0);
    return copyWith(speed: 0.75);
  }

  /// Whether `coqui_ui` exposes `NocheType.bookBodyLexend`.
  static const bool lexendAvailable = true;

  ReaderFont get effectiveFont => font == ReaderFont.lexend && !lexendAvailable
      ? ReaderFont.literata
      : font;

  bool samePaginationAs(ReaderSettings other) =>
      step == other.step &&
      effectiveFont == other.effectiveFont &&
      spacing == other.spacing;

  static TextStyle previewStyleFor(ReaderFont font, Color color) {
    final base = switch (font) {
      ReaderFont.literata => NocheType.bookTitle,
      ReaderFont.atkinson => NocheType.body,
      ReaderFont.lexend => NocheType.bookBodyLexend,
    };
    final weight = switch (font) {
      ReaderFont.literata => FontWeight.w500,
      ReaderFont.atkinson => FontWeight.w500,
      ReaderFont.lexend => FontWeight.w500,
    };
    return base.copyWith(
      fontWeight: weight,
      fontSize: 26,
      height: 1,
      color: color,
    );
  }

  TextStyle bodyStyle(Language language, Color color) {
    final activeFont = effectiveFont;
    final base = switch (activeFont) {
      ReaderFont.literata => NocheType.bookBody,
      ReaderFont.atkinson => NocheType.body,
      ReaderFont.lexend => NocheType.bookBodyLexend,
    };
    final adapted = NocheType.forScript(base, language.script);
    final fontSize = language.script == 'Arab'
        ? bodyFontSize + 2
        : bodyFontSize;
    final lineHeight = language.script == 'Arab'
        ? ((fontSize * 1.7) / 4).round() * 4.0 * spacing.multiplier
        : bodyLineHeight;
    final weight =
        activeFont == ReaderFont.literata && language.script != 'Arab'
        ? FontWeight.w400
        : adapted.fontWeight;
    return adapted.copyWith(
      fontSize: fontSize,
      height: lineHeight / fontSize,
      fontWeight: weight,
      color: color,
    );
  }

  Map<String, Object> toJson() => {
    'step': step,
    'page': page.name,
    'font': font.name,
    'spacing': spacing.name,
    'underlineWords': underlineWords,
    'lightUpSentence': lightUpSentence,
    'speed': speed,
  };

  static ReaderSettings fromJson(Object? value) {
    if (value is! Map) return const ReaderSettings();
    final rawStep = value['step'];
    final step = rawStep is num && rawStep.isFinite
        ? rawStep.round().clamp(1, 7)
        : 4;
    final page = ReaderPageTheme.values.firstWhere(
      (e) => e.name == value['page'],
      orElse: () => ReaderPageTheme.night,
    );
    final font = ReaderFont.values.firstWhere(
      (e) => e.name == value['font'],
      orElse: () => ReaderFont.literata,
    );
    final spacing = ReaderLineSpacing.values.firstWhere(
      (e) => e.name == value['spacing'],
      orElse: () => ReaderLineSpacing.normal,
    );
    final underlineWords = value['underlineWords'] is bool
        ? value['underlineWords'] as bool
        : true;
    final lightUpSentence = value['lightUpSentence'] is bool
        ? value['lightUpSentence'] as bool
        : true;
    final rawSpeed = value['speed'];
    var speed = 0.9;
    if (rawSpeed is num) {
      final s = rawSpeed.toDouble();
      if ((s - 0.75).abs() < 0.05) {
        speed = 0.75;
      } else if ((s - 1.0).abs() < 0.05) {
        speed = 1.0;
      }
    }
    return ReaderSettings(
      step: step,
      page: page,
      font: font,
      spacing: spacing,
      underlineWords: underlineWords,
      lightUpSentence: lightUpSentence,
      speed: speed,
    );
  }

  static ReaderSettings loadFrom(KeyValueStore storage) {
    final raw = storage.read('settings');
    if (raw != null) {
      try {
        return fromJson(jsonDecode(raw));
      } on FormatException {
        return const ReaderSettings();
      }
    }
    if (storage.read('tam') == '24') {
      return const ReaderSettings(step: 6);
    }
    return const ReaderSettings();
  }

  Future<void> saveTo(KeyValueStore storage) =>
      storage.write('settings', jsonEncode(toJson()));

  @override
  bool operator ==(Object other) =>
      other is ReaderSettings &&
      other.step == step &&
      other.page == page &&
      other.font == font &&
      other.spacing == spacing &&
      other.underlineWords == underlineWords &&
      other.lightUpSentence == lightUpSentence &&
      other.speed == speed;

  @override
  int get hashCode => Object.hash(
    ReaderSettings,
    step,
    page,
    font,
    spacing,
    underlineWords,
    lightUpSentence,
    speed,
  );
}

class ReaderChapterDoc {
  const ReaderChapterDoc({
    this.label,
    required this.title,
    required this.paragraphs,
  });

  final String? label;
  final String title;
  final List<ReaderParagraph> paragraphs;
}

class ReaderDocument {
  const ReaderDocument({
    required this.id,
    required this.title,
    required this.chapters,
    required this.hasAudio,
  });

  final String id;
  final String title;
  final List<ReaderChapterDoc> chapters;
  final bool hasAudio;

  static List<ReaderParagraph> _personalParagraphs(List<String> rawParagraphs) {
    final out = <ReaderParagraph>[];
    for (var i = 0; i < rawParagraphs.length; i++) {
      final trimmed = rawParagraphs[i].trim();
      if (trimmed.isEmpty) continue;
      out.add(
        ReaderParagraph([
          ReaderSentence(id: 'p${out.length}_s0', text: trimmed, clipId: null),
        ]),
      );
    }
    return out;
  }

  factory ReaderDocument.fromPersonal(ReadingText saved) {
    final rawChapters = saved.chapters;
    if (rawChapters != null && rawChapters.isNotEmpty) {
      final docs = <ReaderChapterDoc>[];
      for (final chapter in rawChapters) {
        final paragraphs = _personalParagraphs(chapter.paragraphs);
        if (paragraphs.isEmpty && chapter.title.trim().isEmpty) continue;
        docs.add(
          ReaderChapterDoc(
            label: chapter.label,
            title: chapter.title,
            paragraphs: paragraphs,
          ),
        );
      }
      return ReaderDocument(
        id: saved.id,
        title: saved.title,
        chapters: docs,
        hasAudio: false,
      );
    }

    final normalizedBody = saved.body.trim();
    final List<String> parts;
    if (normalizedBody.isEmpty) {
      parts = const [];
    } else if (RegExp(r'\r?\n\s*\r?\n').hasMatch(normalizedBody)) {
      parts = normalizedBody.split(RegExp(r'\r?\n\s*\r?\n'));
    } else if (normalizedBody.contains('\n')) {
      parts = normalizedBody.split(RegExp(r'\r?\n'));
    } else {
      parts = [normalizedBody];
    }

    return ReaderDocument(
      id: saved.id,
      title: saved.title,
      chapters: [
        ReaderChapterDoc(
          label: null,
          title: saved.title,
          paragraphs: _personalParagraphs(parts),
        ),
      ],
      hasAudio: false,
    );
  }

  factory ReaderDocument.fromCourseBook(
    Book book,
    Map<String, dynamic> story,
    CourseCatalog course,
  ) {
    final storyClips = story['clips'];
    final paragraphs = <ReaderParagraph>[];
    if (storyClips is Map) {
      for (final page in book.pages) {
        final sentences = <ReaderSentence>[];
        for (final clipId in page.clips) {
          if (storyClips[clipId] case {'text': final String text}
              when text.trim().isNotEmpty) {
            sentences.add(
              ReaderSentence(
                id: clipId,
                text: text.trim(),
                clipId: course.clip(clipId) != null ? clipId : null,
              ),
            );
          }
        }
        if (sentences.isNotEmpty) {
          paragraphs.add(ReaderParagraph(sentences));
        }
      }
    }
    final hasAudio = paragraphs.any(
      (p) => p.sentences.any((s) => s.clipId != null),
    );
    return ReaderDocument(
      id: book.id,
      title: book.title,
      chapters: [
        ReaderChapterDoc(
          label: null,
          title: book.title,
          paragraphs: paragraphs,
        ),
      ],
      hasAudio: hasAudio,
    );
  }
}

enum WordMarkKind { neverHeard, learning, known, none }

class ReaderEarIndex {
  ReaderEarIndex(
    Iterable<WordRecord> records,
    this.language, {
    this.stageMax = defaultStageMax,
    Iterable<AddedWord> addedWords = const [],
  }) {
    for (final record in records) {
      final key = language.normalize(record.w).trim();
      if (key.isEmpty) continue;
      var stage = math.max(
        record.ear.etapa,
        math.max(record.mouth.etapa, record.read?.etapa ?? 0),
      );
      if (stage == 0 &&
          (record.oida > 0 ||
              record.ear.bien > 0 ||
              record.mouth.bien > 0 ||
              (record.read?.bien ?? 0) > 0)) {
        stage = 1;
      }
      _recordStage(key, stage);
    }
    for (final added in addedWords) {
      final key = language.normalize(added.word).trim();
      if (key.isEmpty) continue;
      _recordStage(key, 1);
    }
  }

  final Language language;
  final int stageMax;
  final Map<String, int> _stages = {};
  final Map<String, List<({List<String> words, int stage})>>
  _phrasesByFirstWord = {};
  int _maxPhraseLength = 1;

  static final RegExp _digitsOnly = RegExp(r'^[\p{N}]+$', unicode: true);

  static bool _sameWordList(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  void _recordStage(String normalizedKey, int stage) {
    final prev = _stages[normalizedKey] ?? 0;
    if (stage > prev) {
      _stages[normalizedKey] = stage;
    }
    if (stage <= 0) return;
    final words = normalizedKey.split(' ');
    if (words.length > 1) {
      final list = _phrasesByFirstWord[words.first] ??= [];
      final existingIdx = list.indexWhere((p) => _sameWordList(p.words, words));
      if (existingIdx >= 0) {
        if (stage > list[existingIdx].stage) {
          list[existingIdx] = (words: words, stage: stage);
        }
      } else {
        list.add((words: words, stage: stage));
      }
      if (words.length > _maxPhraseLength) {
        _maxPhraseLength = words.length;
      }
    }
  }

  int stageOf(String rawWord) {
    final key = language.normalize(rawWord).trim();
    if (key.isEmpty) return 0;
    return _stages[key] ?? 0;
  }

  WordMarkKind _kindForStage(int stage) {
    if (stage <= 0) return WordMarkKind.neverHeard;
    if (stage < stageMax) return WordMarkKind.learning;
    return WordMarkKind.known;
  }

  WordMarkKind markFor(String rawWord) {
    final key = language.normalize(rawWord).trim();
    if (key.isEmpty || _digitsOnly.hasMatch(key)) {
      return WordMarkKind.none;
    }
    return _kindForStage(_stages[key] ?? 0);
  }

  WordMarkKind markForTokenAt(List<WordToken> fullTokens, int index) {
    if (index < 0 || index >= fullTokens.length) return WordMarkKind.none;
    final key = language.normalize(fullTokens[index].text).trim();
    if (key.isEmpty || _digitsOnly.hasMatch(key)) {
      return WordMarkKind.none;
    }
    var bestStage = _stages[key] ?? 0;
    if (_phrasesByFirstWord.isNotEmpty) {
      final normCache = <int, String>{index: key};
      String normAt(int i) =>
          normCache[i] ??= language.normalize(fullTokens[i].text).trim();

      final minStart = math.max(0, index - _maxPhraseLength + 1);
      for (var start = minStart; start <= index; start++) {
        final candidates = _phrasesByFirstWord[normAt(start)];
        if (candidates == null) continue;
        for (final phrase in candidates) {
          if (start + phrase.words.length <= index ||
              start + phrase.words.length > fullTokens.length) {
            continue;
          }
          var matches = true;
          for (var k = 1; k < phrase.words.length; k++) {
            if (normAt(start + k) != phrase.words[k]) {
              matches = false;
              break;
            }
          }
          if (matches && phrase.stage > bestStage) {
            bestStage = phrase.stage;
          }
        }
      }
    }
    return _kindForStage(bestStage);
  }
}

class ReaderWordMeanings {
  ReaderWordMeanings(
    CourseCatalog course, {
    ProgressStore? progress,
    WordDictionary? dictionary,
  }) : _language = course.language,
       _progressStore = progress,
       _wordDictionary = dictionary {
    final catalog = course as Object;
    final review = catalog is RepasoCatalog ? catalog.repaso : null;
    final useNormalized = _language.script != 'Latn';
    for (final word in review?.words ?? const <RepasoWord>[]) {
      final meaning = word.meaning?.trim();
      if (meaning == null || meaning.isEmpty) continue;
      final exactKey = readingExactKey(word.word, language: _language);
      if (exactKey.isNotEmpty) {
        _exact.putIfAbsent(exactKey, () => meaning);
      }
      if (useNormalized) {
        final normKey = _language.normalize(word.word).trim();
        if (normKey.isNotEmpty) {
          _normalized.putIfAbsent(normKey, () => meaning);
        }
      }
    }
  }

  static final RegExp _edgeNonWordRe = RegExp(
    r'^[^\p{L}\p{M}\p{N}]+|[^\p{L}\p{M}\p{N}]+$',
    unicode: true,
  );

  final Language _language;
  final ProgressStore? _progressStore;
  final WordDictionary? _wordDictionary;
  final _exact = <String, String>{};
  final _normalized = <String, String>{};

  bool get hasDictionary =>
      _wordDictionary != null && _wordDictionary.languageCode == _language.code;

  String? meaningOf(String rawWord) {
    final exactKey = readingExactKey(rawWord, language: _language);
    if (exactKey.isNotEmpty) {
      final exact = _exact[exactKey];
      if (exact != null) return exact;
    }
    if (_language.script == 'Latn') return null;
    final normKey = _language.normalize(rawWord).trim();
    if (normKey.isEmpty) return null;
    return _normalized[normKey];
  }

  String? syncMeaningOf(String rawWord) {
    final courseMeaning = meaningOf(rawWord);
    if (courseMeaning != null) return courseMeaning;
    final progress = _progressStore;
    if (progress == null) return null;
    final direct = progress.addedWord(rawWord)?.meaning?.trim();
    if (direct != null && direct.isNotEmpty) return direct;
    final exactKey = readingExactKey(rawWord, language: _language);
    if (exactKey.isNotEmpty && exactKey != rawWord) {
      final byKey = progress.addedWord(exactKey)?.meaning?.trim();
      if (byKey != null && byKey.isNotEmpty) return byKey;
    }
    return null;
  }

  Future<String?> lookupMeaning(String rawWord) async {
    final sync = syncMeaningOf(rawWord);
    if (sync != null) return sync;
    if (!hasDictionary) return null;
    final List<DictionaryMeaning> results;
    try {
      results = await _wordDictionary!.lookup(rawWord);
    } on Object {
      return null;
    }
    final cleaned = rawWord.replaceAll(_edgeNonWordRe, '');
    final typedKey = addedWordKey(cleaned.isEmpty ? rawWord : cleaned);
    final parts = <String>[];
    for (final m in results) {
      final meaning = m.meaning.trim();
      if (meaning.isEmpty) continue;
      final headword = m.headword.trim();
      if (headword.isEmpty || addedWordKey(headword) == typedKey) {
        parts.add(meaning);
      } else {
        parts.add('$headword: $meaning');
      }
    }
    return parts.isEmpty ? null : parts.join(' / ');
  }
}
