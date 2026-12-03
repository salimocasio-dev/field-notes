import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_check/src/logic/check_engine.dart';

/// Result of scoring one Speaking [CheckTask].
typedef SpeakingTaskScore = ({double score, bool shouldStopEarly});

final RegExp _whitespaceRegex = RegExp(r'\s+');
final RegExp _wordCharRegex = RegExp(r'[\p{L}\p{N}]', unicode: true);
final RegExp _nonWordFallbackRegex = RegExp(r'[^\p{L}\p{N}]+', unicode: true);
final RegExp _sentenceSplitRegex = RegExp(r'[.!?¡¿؟\n]+');
final RegExp _digitsOnlyRegex = RegExp(r'^\d+$');
final RegExp _repeatedCharRegex = RegExp(r'(.)\1{3,}', unicode: true);
final RegExp _latinVowelRegex = RegExp(r'[aeiouy]');
final RegExp _latinConsonantClusterRegex = RegExp(
  r'[bcdfghjklmnpqrstvwxz]{5,}',
);

/// Returns the accent/diacritic quick-insert keys for [language], or an empty
/// list when [language] has no accent bar in the Writing runner.
List<String> accentKeysForLanguage(Language language) {
  final base = language.code.toLowerCase().split(RegExp(r'[-_]')).first;
  return switch (base) {
    'es' => const ['á', 'é', 'í', 'ó', 'ú', 'ü', 'ñ', '¿', '¡'],
    'fr' => const [
      'é',
      'è',
      'ê',
      'ë',
      'à',
      'â',
      'ç',
      'ù',
      'û',
      'ô',
      'î',
      'ï',
      'œ',
    ],
    _ => const <String>[],
  };
}

/// Counts whitespace-delimited chunks containing at least one Unicode letter
/// or digit. Works for Latin and Arabic scripts and ignores pure punctuation.
int countCheckWords(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return 0;
  var count = 0;
  for (final chunk in trimmed.split(_whitespaceRegex)) {
    if (_wordCharRegex.hasMatch(chunk)) {
      count++;
    }
  }
  return count;
}

/// Computes the `0.0..1.0` fill fraction for the Writing word-range bar where
/// the recommended `[minWords, maxWords]` band sits from `0.50` to `0.75`.
double writingRangeBarFraction(int words, int minWords, int maxWords) {
  if (words <= 0) return 0.0;
  if (words <= minWords) {
    if (minWords <= 0) return 0.50;
    return (words / minWords) * 0.50;
  }
  if (words <= maxWords) {
    if (maxWords <= minWords) return 0.75;
    return 0.50 + ((words - minWords) / (maxWords - minWords)) * 0.25;
  }
  if (maxWords <= 0) return 1.0;
  return math.min(1.0, 0.75 + ((words - maxWords) / maxWords) * 0.50);
}

String _normalizeForCheck(String text, Language language) {
  try {
    return language.normalize(text).trim();
  } on UnsupportedError {
    return text.toLowerCase().replaceAll(_nonWordFallbackRegex, ' ').trim();
  }
}

List<String> checkNormalizedWordList(String text, Language language) {
  final normalized = _normalizeForCheck(text, language);
  if (normalized.isEmpty) return const [];
  return [
    for (final chunk in normalized.split(_whitespaceRegex))
      if (chunk.isNotEmpty) chunk,
  ];
}

bool _isPlausibleWord(String normalizedWord, Language language) {
  if (normalizedWord.isEmpty || normalizedWord.length > 24) return false;
  if (_digitsOnlyRegex.hasMatch(normalizedWord)) return false;
  if (_repeatedCharRegex.hasMatch(normalizedWord)) return false;
  if (language.script == 'Latn' && normalizedWord.length >= 4) {
    if (!_latinVowelRegex.hasMatch(normalizedWord)) return false;
    if (_latinConsonantClusterRegex.hasMatch(normalizedWord)) return false;
  }
  return true;
}

typedef _WordAnalysis = ({
  List<String> normalizedWords,
  Set<String> uniqueWords,
  int uniqueCount,
  int longWords,
  double diversityMultiplier,
  double plausibilityMultiplier,
});

_WordAnalysis _analyzeWords(String text, int wordCount, Language language) {
  final normalizedWords = checkNormalizedWordList(text, language);
  final plausibleWords = [
    for (final w in normalizedWords)
      if (_isPlausibleWord(w, language)) w,
  ];
  final plausibleRatio = normalizedWords.isEmpty
      ? 0.0
      : plausibleWords.length / normalizedWords.length;
  final plausibilityMultiplier = plausibleRatio >= 0.70
      ? 1.0
      : (plausibleRatio / 0.70).clamp(0.0, 1.0) *
            (plausibleRatio / 0.70).clamp(0.0, 1.0);
  final uniqueWords = plausibleWords.toSet();
  final uniqueCount = uniqueWords.length;
  final longWords = uniqueWords.where((w) => w.length >= 5).length;
  final diversityMultiplier = (uniqueCount / wordCount / 0.35).clamp(0.0, 1.0);
  return (
    normalizedWords: normalizedWords,
    uniqueWords: uniqueWords,
    uniqueCount: uniqueCount,
    longWords: longWords,
    diversityMultiplier: diversityMultiplier,
    plausibilityMultiplier: plausibilityMultiplier,
  );
}

Set<String> _referenceKeywords(
  Language language, {
  List<String> texts = const [],
}) {
  final keywords = <String>{};
  for (final raw in texts) {
    if (raw.trim().isEmpty) continue;
    for (final token in checkNormalizedWordList(raw, language)) {
      if (token.length >= 4) {
        keywords.add(token);
      }
    }
  }
  return keywords;
}

bool checkIsCopyPastedFromPrompt(
  String responseText,
  String? promptText, {
  required int wordCount,
  required List<String> responseTokens,
  required Language language,
}) {
  if (wordCount < 6 || promptText == null || promptText.trim().isEmpty) {
    return false;
  }
  final promptNorm = _normalizeForCheck(promptText, language);
  final respNorm = _normalizeForCheck(responseText, language);
  if (promptNorm.isEmpty || respNorm.isEmpty) return false;
  if (promptNorm.contains(respNorm)) return true;

  return _matchesPromptTrigrams(
    checkNormalizedWordList(promptText, language),
    responseTokens,
  );
}

bool _matchesPromptTrigrams(
  List<String> promptTokens,
  List<String> responseTokens,
) {
  if (promptTokens.length < 3 || responseTokens.length < 3) return false;

  final promptTrigrams = <String>{};
  for (var i = 0; i <= promptTokens.length - 3; i++) {
    promptTrigrams.add(
      '${promptTokens[i]} ${promptTokens[i + 1]} ${promptTokens[i + 2]}',
    );
  }

  final matched = List<bool>.filled(responseTokens.length, false);
  for (var i = 0; i <= responseTokens.length - 3; i++) {
    final trigram =
        '${responseTokens[i]} ${responseTokens[i + 1]} ${responseTokens[i + 2]}';
    if (promptTrigrams.contains(trigram)) {
      matched[i] = true;
      matched[i + 1] = true;
      matched[i + 2] = true;
    }
  }
  var matchedCount = 0;
  for (final m in matched) {
    if (m) matchedCount++;
  }
  return matchedCount / responseTokens.length >= 0.85;
}

/// Scores a single Writing [task] response on a `0.0..1.0` scale using fixed,
/// deterministic lexical, structural, anti-spam, and copy-paste rules.
double scoreWritingTask(
  CheckTask task,
  String text, {
  required Language language,
  CheckPassage? selectedPassage,
}) {
  final wordCount = countCheckWords(text);
  if (wordCount == 0) return 0.0;

  final words = _analyzeWords(text, wordCount, language);
  final isChoiceTask =
      task.choosePromptCount != null &&
      task.choosePromptCount! > 0 &&
      task.passages.length > 1;
  final List<CheckPassage> passagesToCheck;
  if (selectedPassage != null) {
    passagesToCheck = [selectedPassage];
  } else if (isChoiceTask) {
    passagesToCheck = task.passages;
  } else {
    passagesToCheck = task.passages.isEmpty ? const [] : [task.passages.first];
  }

  for (final source in [
    task.instructions,
    for (final passage in passagesToCheck) passage.text,
  ]) {
    if (checkIsCopyPastedFromPrompt(
      text,
      source,
      wordCount: wordCount,
      responseTokens: words.normalizedWords,
      language: language,
    )) {
      return 0.05;
    }
  }

  final item = task.scoredItems.isEmpty ? null : task.scoredItems.first;
  final minWords = item?.answerKey.minWords ?? (task.number == 1 ? 100 : 250);

  final lengthScore = (wordCount / math.max(1, minWords)).clamp(0.0, 1.0);

  final targetUnique = math.max(12, (minWords * 0.55).round());
  final breadthScore = (words.uniqueCount / targetUnique).clamp(0.0, 1.0);

  final longTarget = math.max(5, (minWords * 0.22).round());
  final longScore = (words.longWords / longTarget).clamp(0.0, 1.0);
  final vocabScore = 0.65 * breadthScore + 0.35 * longScore;

  var sentenceCount = 0;
  for (final seg in text.split(_sentenceSplitRegex)) {
    if (countCheckWords(seg) >= 2) {
      sentenceCount++;
    }
  }
  final targetSentences = math.max(2, (minWords / 18).round());
  var sentenceScore = (sentenceCount / targetSentences).clamp(0.0, 1.0);
  if (wordCount >= 25 && sentenceCount <= 1) {
    sentenceScore = math.min(sentenceScore, 0.35);
  }

  final refKeywords = _referenceKeywords(
    language,
    texts: [
      if (item != null) ...item.answerKey.requiredPoints,
      if (item != null) ...item.answerKey.sampleAnswers,
      for (final passage in passagesToCheck) ...[
        if (passage.title != null) passage.title!,
        if (passage.text != null) passage.text!,
      ],
      task.instructions,
    ],
  );
  double relevanceScore;
  if (refKeywords.isEmpty) {
    relevanceScore = 1.0;
  } else {
    final overlap = words.uniqueWords.intersection(refKeywords).length;
    relevanceScore = (overlap / math.min(4, refKeywords.length)).clamp(
      0.0,
      1.0,
    );
  }

  final raw =
      0.35 * lengthScore +
      0.25 * vocabScore +
      0.15 * sentenceScore +
      0.25 * relevanceScore;
  var score = (raw * words.diversityMultiplier * words.plausibilityMultiplier)
      .clamp(0.0, 1.0);
  if (words.uniqueCount < 3) {
    score = math.min(score, 0.05);
  }
  return score;
}

double _taskWeight(CheckTask task) {
  final sum = task.scoredItems.fold<double>(
    0.0,
    (acc, item) => acc + item.points.toDouble(),
  );
  return sum > 0 ? sum : 1.0;
}

CheckPassage? _resolvePassage(
  CheckTask task,
  Map<String, String> selectedPassageByTaskId,
) {
  final chosenId = selectedPassageByTaskId[task.id];
  if (chosenId != null) {
    for (final p in task.passages) {
      if (p.id == chosenId) return p;
    }
  }
  if (task.choosePromptCount == null && task.passages.isNotEmpty) {
    return task.passages.first;
  }
  return null;
}

/// Scores a full Writing [paper] into a SIELE-scale [SkillCheckResult].
SkillCheckResult scoreWritingPaper(
  CheckPaper paper, {
  required Map<String, Object?> answers,
  required Map<String, String> selectedPassageByTaskId,
  required Language language,
  required int completedAtMs,
  String? testId,
}) {
  var totalWeight = 0.0;
  var weightedScore = 0.0;

  for (final task in paper.tasks) {
    final weight = _taskWeight(task);
    totalWeight += weight;

    final key = task.scoredItems.isEmpty ? task.id : task.scoredItems.first.id;
    final rawText = answers[key];
    final text = rawText is String ? rawText : '';
    final passage = _resolvePassage(task, selectedPassageByTaskId);
    final score = scoreWritingTask(
      task,
      text,
      language: language,
      selectedPassage: passage,
    );
    weightedScore += weight * score;
  }

  final points = totalWeight <= 0
      ? 0
      : (weightedScore / totalWeight * paper.maxPoints).round().clamp(
          0,
          paper.maxPoints,
        );
  return SkillCheckResult.fromSielePoints(
    skill: paper.skill,
    points: points,
    completedAtMs: completedAtMs,
    testId: testId,
  );
}

int _defaultSpeakingMinWords(CheckTask task) => switch (task.targetLevel) {
  CheckLevel.a1 => 8,
  CheckLevel.a2 => 16,
  CheckLevel.b1 => 24,
  CheckLevel.b2 => 30,
  CheckLevel.c1 || CheckLevel.c2 => 40,
  _ => 12,
};

bool _isSpeakingEcho(
  String source,
  List<String> responseTokens, {
  required int wordCount,
  required Language language,
}) {
  if (responseTokens.isEmpty) return false;
  final promptTokens = checkNormalizedWordList(source, language);
  final prompt = promptTokens.join(' ');
  final response = responseTokens.join(' ');
  if (prompt == response) return true;
  if (wordCount < 6 || responseTokens.length < 6) return false;
  return ' $prompt '.contains(' $response ') ||
      _matchesPromptTrigrams(promptTokens, responseTokens);
}

/// Scores a single Speaking [item] transcript on `0.0..1.0`.
double scoreSpeakingItem(
  CheckTask task,
  CheckItem item,
  String transcript, {
  required Language language,
  double? confidence,
  CheckPassage? selectedPassage,
  CheckOption? selectedOption,
}) {
  final wordCount = countCheckWords(transcript);
  if (wordCount == 0) return 0.0;

  final words = _analyzeWords(transcript, wordCount, language);

  final passage =
      selectedPassage ??
      (item.passageId != null
          ? task.passages.where((p) => p.id == item.passageId).firstOrNull
          : (task.passages.isEmpty ? null : task.passages.first));

  final options = selectedOption == null ? item.options : [selectedOption];
  final passageTitle = passage?.title;
  final passageText = passage?.text;
  final isPassageChoice = (task.choosePromptCount ?? 0) > 0;
  final copySources = [
    item.prompt,
    task.instructions,
    ?passageText,
    if (isPassageChoice && passageTitle != null) passageTitle,
    if (isPassageChoice && passageTitle != null && passageText != null)
      '$passageTitle $passageText',
    for (final option in options) option.text ?? option.label ?? '',
  ];
  for (final source in copySources) {
    if (_isSpeakingEcho(
      source,
      words.normalizedWords,
      wordCount: wordCount,
      language: language,
    )) {
      return 0.05;
    }
  }

  final minWords = item.answerKey.minWords ?? _defaultSpeakingMinWords(task);
  final lengthScore = (wordCount / math.max(1, minWords)).clamp(0.0, 1.0);

  final targetUnique = math.max(4, (minWords * 0.65).round());
  final longTarget = math.max(2, (minWords * 0.25).round());
  final vocabScore =
      0.70 * (words.uniqueCount / targetUnique).clamp(0.0, 1.0) +
      0.30 * (words.longWords / longTarget).clamp(0.0, 1.0);

  final refKeywords = _referenceKeywords(
    language,
    texts: [
      ...item.answerKey.requiredPoints,
      ...item.answerKey.sampleAnswers,
      item.prompt,
      if (passage?.title != null) passage!.title!,
      if (passage?.text != null) passage!.text!,
      task.instructions,
    ],
  );

  double relevanceScore;
  if (refKeywords.isEmpty) {
    relevanceScore = 1.0;
  } else {
    final overlap = words.uniqueWords.intersection(refKeywords).length;
    relevanceScore = (overlap / math.min(4, refKeywords.length)).clamp(
      0.0,
      1.0,
    );
  }

  final effectiveConfidence = (confidence != null && confidence.isFinite)
      ? confidence.clamp(0.0, 1.0)
      : 0.65;
  final clarityScore = 0.5 * effectiveConfidence + 0.5 * relevanceScore;

  final raw = 0.45 * lengthScore + 0.35 * vocabScore + 0.20 * clarityScore;
  var score = (raw * words.diversityMultiplier * words.plausibilityMultiplier)
      .clamp(0.0, 1.0);
  if (words.uniqueCount < 2 && wordCount >= 3) {
    score = math.min(score, 0.10);
  }
  return score;
}

/// Scores a single Speaking [task] by averaging item scores, setting
/// `shouldStopEarly` when `score < 0.40`.
SpeakingTaskScore scoreSpeakingTask(
  CheckTask task, {
  required Map<String, Object?> answers,
  required Map<String, double> confidences,
  required Language language,
  CheckPassage? selectedPassage,
}) {
  final items = task.scoredItems;
  if (items.isEmpty) {
    return (score: 0.0, shouldStopEarly: false);
  }

  final choices = answers[checkSpeakingChoicesKey];
  var total = 0.0;
  for (final item in items) {
    final raw = answers[item.id];
    final transcript = raw is String ? raw : '';
    final itemPassage = item.passageId != null
        ? (task.passages.where((p) => p.id == item.passageId).firstOrNull ??
              selectedPassage)
        : selectedPassage;
    final optionId = choices is Map ? choices[item.id] : null;
    final selectedOption = optionId is String
        ? item.options.where((option) => option.id == optionId).firstOrNull
        : null;
    total += scoreSpeakingItem(
      task,
      item,
      transcript,
      language: language,
      confidence: confidences[item.id],
      selectedPassage: itemPassage,
      selectedOption: selectedOption,
    );
  }
  final score = total / items.length;
  return (score: score, shouldStopEarly: score < 0.40);
}

/// Scores a Speaking [paper] up through [completedUpToTaskIndex], dividing by
/// total weight across all tasks in [paper] so early-stopped tasks score 0.
SkillCheckResult scoreSpeakingPaper(
  CheckPaper paper, {
  required Map<String, Object?> answers,
  required Map<String, double> confidences,
  required Map<String, String> selectedPassageByTaskId,
  required int completedUpToTaskIndex,
  required Language language,
  required int completedAtMs,
  String? testId,
}) {
  if (paper.tasks.isEmpty) {
    return SkillCheckResult.fromSielePoints(
      skill: paper.skill,
      points: 0,
      completedAtMs: completedAtMs,
      testId: testId,
    );
  }

  var totalWeight = 0.0;
  var weightedScore = 0.0;
  final limit = math.min(completedUpToTaskIndex, paper.tasks.length - 1);

  for (var i = 0; i < paper.tasks.length; i++) {
    final task = paper.tasks[i];
    if (task.scoredItems.isEmpty) continue;
    final weight = _taskWeight(task);
    totalWeight += weight;

    if (i <= limit) {
      final passage = _resolvePassage(task, selectedPassageByTaskId);
      final taskScore = scoreSpeakingTask(
        task,
        answers: answers,
        confidences: confidences,
        language: language,
        selectedPassage: passage,
      );
      weightedScore += weight * taskScore.score;
    }
  }

  final points = totalWeight <= 0
      ? 0
      : (weightedScore / totalWeight * paper.maxPoints).round().clamp(
          0,
          paper.maxPoints,
        );
  return SkillCheckResult.fromSielePoints(
    skill: paper.skill,
    points: points,
    completedAtMs: completedAtMs,
    testId: testId,
  );
}
