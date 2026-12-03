import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_check/src/logic/check_engine.dart';
import 'package:feature_check/src/logic/check_scoring.dart';
import 'package:feature_check/src/logic/exam_session.dart';

final RegExp _digitsOnly = RegExp(r'^\d+$');

double _clamp01(num v) => v.clamp(0.0, 1.0).toDouble();

/// The normalised words of every title, text, prompt, instruction, point,
/// option text, required point and sample answer of the whole [test]. It is how
/// the rules know an answer is in the course's language: no word list in code.
Set<String> examLexicon(CheckTest test, Language language) {
  final words = <String>{};
  void add(String? text) {
    if (text == null || text.trim().isEmpty) return;
    words.addAll(checkNormalizedWordList(text, language));
  }

  for (final paper in test.papers) {
    for (final task in paper.tasks) {
      add(task.title);
      add(task.instructions);
      for (final p in task.passages) {
        add(p.title);
        add(p.text);
        for (final point in p.points) {
          add(point);
        }
      }
      for (final o in task.sharedOptions) {
        add(o.text);
      }
      for (final item in task.items) {
        add(item.prompt);
        for (final o in item.options) {
          add(o.text);
        }
        for (final t in [
          ...item.answerKey.requiredPoints,
          ...item.answerKey.sampleAnswers,
        ]) {
          add(t);
        }
      }
    }
  }
  return words;
}

/// A short form field (no required points, at most five words). It has no
/// language check: names, cities and emails are not in any word list.
bool isExamFormField(CheckItem item) =>
    item.answerKey.requiredPoints.isEmpty &&
    item.answerKey.maxWords != null &&
    item.answerKey.maxWords! <= 5;

/// The card or passage a written or spoken [item] of [task] shows: its own
/// passage, the card the learner chose, or, for the unprepared talk task, the
/// examiner passage with the same index as the chosen card.
CheckPassage? examShownPassage(
  CheckPaper paper,
  CheckTask task,
  CheckItem item,
  Map<String, String> choices,
) {
  CheckPassage? byId(CheckTask t, String? id) {
    for (final p in t.passages) {
      if (p.id == id) return p;
    }
    return null;
  }

  if (item.passageId != null) return byId(task, item.passageId);
  final chosen = byId(task, choices[task.id]);
  if (chosen != null) return chosen;
  if (task.passages.isEmpty || (task.choosePromptCount ?? 0) > 0) return null;
  for (final other in paper.tasks) {
    if ((other.choosePromptCount ?? 0) > 0 &&
        other.passages.length == task.passages.length) {
      final at = other.passages.indexWhere((p) => p.id == choices[other.id]);
      if (at >= 0) return task.passages[at];
    }
  }
  return task.passages.first;
}

int _medianWordCount(List<String> samples) {
  final counts = [for (final s in samples) countCheckWords(s)]..sort();
  final mid = counts.length ~/ 2;
  return counts.length.isOdd
      ? counts[mid]
      : ((counts[mid - 1] + counts[mid]) / 2).round();
}

/// Scores one written or spoken [text] for [item] on `0.0..1.0` by the fixed,
/// deterministic rules of the stage exam. [copySources] are the texts the
/// learner could copy from (prompt, instructions, the shown passage).
double scoreExamAnswer({
  required CheckItem item,
  required String text,
  required Set<String> lexicon,
  required Language language,
  List<String> copySources = const [],
}) {
  final key = item.answerKey;
  final count = countCheckWords(text);
  if (count == 0) return 0.0;
  if (isExamFormField(item)) {
    final lo = key.minWords ?? 1;
    if (count < lo) return 0.0;
    return count <= key.maxWords! ? 1.0 : 0.5;
  }

  final w = checkNormalizedWordList(text, language);
  if (w.isEmpty) return 0.0;
  final u = w.toSet();
  final minWords =
      key.minWords ??
      (key.sampleAnswers.isEmpty
          ? 12
          : math.max(5, (0.6 * _medianWordCount(key.sampleAnswers)).round()));
  final l = _clamp01(w.length / minWords);
  final v = _clamp01(u.length / math.max(3, 0.6 * minWords));

  final reference = <String>{
    for (final t in [...key.sampleAnswers, ...key.requiredPoints])
      ...checkNormalizedWordList(t, language).where((x) => x.length >= 4),
  };
  final r = reference.isEmpty
      ? 1.0
      : _clamp01(
          u.intersection(reference).length / math.min(3, reference.length),
        );

  final words = [
    for (final x in w)
      if (!_digitsOnly.hasMatch(x)) x,
  ];
  final known = words.where(lexicon.contains).length;
  final share = words.isEmpty ? 0.0 : known / words.length;
  final g = _clamp01((share - 0.20) / 0.30);
  final d = _clamp01(u.length / w.length / 0.35);
  final score = (0.50 * l + 0.25 * v + 0.25 * r * l) * g * d;

  final source = copySources.join(' ');
  final copied = checkIsCopyPastedFromPrompt(
    text,
    source,
    wordCount: count,
    responseTokens: w,
    language: language,
  );
  return copied ? math.min(score, 0.05) : score;
}

/// How many scored items of [paper] have an answer (examples never count).
int examAnsweredCount(CheckPaper paper, Map<String, Object?> answers) {
  var n = 0;
  for (final task in paper.tasks) {
    n += countTaskAnswered(task, answers);
  }
  return n;
}

/// Reading or listening points: `round(correct / total * maxPoints)`. No early
/// stop; an unanswered question is wrong.
int examObjectivePoints(CheckPaper paper, Map<String, Object?> answers) {
  final total = paperQuestionCount(paper);
  if (total == 0) return 0;
  var correct = 0;
  for (final task in paper.tasks) {
    correct += scoreTask(task, answers).correct;
  }
  return (correct / total * paper.maxPoints).round().clamp(0, paper.maxPoints);
}

/// Writing or speaking points: `round(sum(points * score) / sum(points) *
/// maxPoints)` over every scored item.
int examOpenPoints(
  CheckTest test,
  CheckPaper paper,
  ExamPaperSession session,
  Language language,
) {
  final lexicon = examLexicon(test, language);
  var weight = 0.0;
  var got = 0.0;
  for (final task in paper.tasks) {
    for (final item in task.scoredItems) {
      final raw = session.answers[item.id];
      final text = raw is String ? raw : '';
      final shown = examShownPassage(paper, task, item, session.choices);
      final score = scoreExamAnswer(
        item: item,
        text: text,
        lexicon: lexicon,
        language: language,
        copySources: [
          item.prompt,
          task.instructions,
          ?shown?.title,
          ?shown?.text,
          ...?shown?.points,
        ],
      );
      weight += item.points.toDouble();
      got += item.points.toDouble() * score;
    }
  }
  if (weight <= 0) return 0;
  return (got / weight * paper.maxPoints).round().clamp(0, paper.maxPoints);
}

/// The result of a whole sitting, from the four papers' sessions.
StageExamResult buildStageExamResult(
  CheckTest test,
  ExamSession session,
  Language language,
  int completedAtMs,
) {
  StageExamPaperResult paperResult(CheckSkill skill) {
    final paper = test.paperFor(skill)!;
    final s = session.paper(skill);
    final points = switch (skill) {
      CheckSkill.reading ||
      CheckSkill.listening => examObjectivePoints(paper, s.answers),
      CheckSkill.writing ||
      CheckSkill.speaking => examOpenPoints(test, paper, s, language),
    };
    return StageExamPaperResult(
      skill: skill,
      points: points,
      maxPoints: paper.maxPoints,
    );
  }

  return StageExamResult(
    stage: test.stage!,
    reading: paperResult(CheckSkill.reading),
    writing: paperResult(CheckSkill.writing),
    listening: paperResult(CheckSkill.listening),
    speaking: paperResult(CheckSkill.speaking),
    completedAtMs: completedAtMs,
    testId: test.id,
  );
}
