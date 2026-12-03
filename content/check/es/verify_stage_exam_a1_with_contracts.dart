import 'dart:convert';
import 'dart:io';

import 'package:coqui_contracts/coqui_contracts.dart';

void _assert(bool condition, String message) {
  if (!condition) {
    throw StateError('Assertion failed: $message');
  }
}

Directory _findRepoRoot() {
  var dir = Directory.current.absolute;
  while (true) {
    final marker = File(
      '${dir.path}/content/check/es/stage_exam_a1_form1.json',
    );
    if (marker.existsSync()) {
      return dir;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError(
        'Could not locate content/check/es/stage_exam_a1_form1.json from ${Directory.current.path}',
      );
    }
    dir = parent;
  }
}

bool _jsonDeepEquals(Object? a, Object? b) {
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final key in a.keys) {
      if (!b.containsKey(key)) return false;
      if (!_jsonDeepEquals(a[key], b[key])) return false;
    }
    return true;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_jsonDeepEquals(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}

num _scoredPointsTotal(CheckPaper paper) => paper.tasks.fold<num>(
  0,
  (sum, task) =>
      sum + task.scoredItems.fold<num>(0, (s, item) => s + item.points),
);

int _exampleCount(CheckPaper paper) => paper.tasks.fold<int>(
  0,
  (sum, task) => sum + task.items.where((item) => item.isExample).length,
);

void _verifyAntiGuessing(CheckPaper paper) {
  var maxOpts = 0;
  for (final task in paper.tasks) {
    for (final item in task.scoredItems) {
      final opts = item.options.isNotEmpty ? item.options : task.sharedOptions;
      if (opts.length > maxOpts) {
        maxOpts = opts.length;
      }
    }
  }
  _assert(maxOpts > 0, '${paper.id} has no options on scored items');

  for (var optIndex = 0; optIndex < maxOpts; optIndex++) {
    var score = 0.0;
    for (final task in paper.tasks) {
      for (final item in task.scoredItems) {
        final opts = item.options.isNotEmpty
            ? item.options
            : task.sharedOptions;
        if (optIndex < opts.length &&
            opts[optIndex].id == item.answerKey.correctOptionId) {
          score += item.points;
        }
      }
    }
    _assert(
      score < 12,
      '${paper.id} blind tap index $optIndex scored $score/25 (>= 12)',
    );
  }

  var worstPaperSum = 0.0;
  for (final task in paper.tasks) {
    final keyPoints = <String, double>{};
    var taskScoredPoints = 0.0;
    for (final item in task.scoredItems) {
      final pts = item.points.toDouble();
      taskScoredPoints += pts;
      final correctId = item.answerKey.correctOptionId;
      _assert(
        correctId != null,
        '${task.id}/${item.id} missing correctOptionId',
      );
      keyPoints[correctId!] = (keyPoints[correctId] ?? 0.0) + pts;
    }
    var bestPts = 0.0;
    for (final pts in keyPoints.values) {
      if (pts > bestPts) bestPts = pts;
    }
    if (task.kind == CheckTaskKind.match ||
        task.kind == CheckTaskKind.optionBank) {
      _assert(
        bestPts <= 1.0,
        '${task.id} repeats correct key for $bestPts pts (> 1)',
      );
    } else {
      _assert(
        bestPts * 2 < taskScoredPoints,
        '${task.id} single key reaches $bestPts/$taskScoredPoints (>= half)',
      );
    }
    worstPaperSum += bestPts;
  }
  _assert(
    worstPaperSum < 12,
    '${paper.id} worst-case single-key sum $worstPaperSum/25 (>= 12)',
  );
}

void main() {
  final repoRoot = _findRepoRoot();
  final file = File(
    '${repoRoot.path}/content/check/es/stage_exam_a1_form1.json',
  );
  final rawJson = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;

  final decoded = CheckTest.fromJson(rawJson);
  final roundTrippedJson =
      jsonDecode(jsonEncode(decoded.toJson())) as Map<String, dynamic>;
  final redecoded = CheckTest.fromJson(roundTrippedJson);

  _assert(decoded == redecoded, 'CheckTest equality failed after round-trip');
  _assert(
    _jsonDeepEquals(rawJson, roundTrippedJson),
    'Canonical JSON mismatch (extra or dropped keys detected)',
  );

  _assert(decoded.id == 'dele_es_a1_form1', 'unexpected id ${decoded.id}');
  _assert(decoded.kind == CheckKind.stageExam, 'unexpected kind');
  _assert(decoded.languageCode == 'es', 'unexpected languageCode');
  _assert(decoded.stage == CheckLevel.a1, 'unexpected stage ${decoded.stage}');
  _assert(decoded.papers.length == 4, 'expected 4 papers');

  final reading = decoded.paperFor(CheckSkill.reading);
  final listening = decoded.paperFor(CheckSkill.listening);
  final writing = decoded.paperFor(CheckSkill.writing);
  final speaking = decoded.paperFor(CheckSkill.speaking);
  _assert(
    reading != null && listening != null && writing != null && speaking != null,
    'missing one of the four stage exam papers',
  );

  // Reading: 45 min, 25 pts, 4 tasks, 4 examples, 25 scored items
  _assert(reading!.timeLimitSeconds == 2700, 'reading timeLimitSeconds');
  _assert(reading.maxPoints == stageExamPaperMaxPoints, 'reading maxPoints');
  _assert(reading.allowsTaskNavigation, 'reading allowsTaskNavigation');
  _assert(reading.tasks.length == 4, 'reading task count');
  _assert(_exampleCount(reading) == 4, 'reading example count');
  _assert(reading.scoredItemCount == 25, 'reading scoredItemCount');
  _assert(_scoredPointsTotal(reading) == 25, 'reading scored points');

  const expectedReading = <(CheckTaskKind, int)>[
    (CheckTaskKind.threeOptions, 5),
    (CheckTaskKind.match, 6),
    (CheckTaskKind.match, 6),
    (CheckTaskKind.threeOptions, 8),
  ];
  for (var i = 0; i < expectedReading.length; i++) {
    final task = reading.tasks[i];
    final (kind, scoredCount) = expectedReading[i];
    _assert(task.number == i + 1, 'reading task number');
    _assert(task.kind == kind, '${task.id} kind');
    _assert(task.targetLevel == CheckLevel.a1, '${task.id} targetLevel');
    _assert(task.allowBackNavigation, '${task.id} allowBackNavigation');
    _assert(task.scoredItems.length == scoredCount, '${task.id} scored count');
  }

  // Listening: 25 min, 25 pts, 4 tasks, 4 examples, 25 scored items
  _assert(listening!.timeLimitSeconds == 1500, 'listening timeLimitSeconds');
  _assert(
    listening.maxPoints == stageExamPaperMaxPoints,
    'listening maxPoints',
  );
  _assert(listening.requiresAudioCheck, 'listening requiresAudioCheck');
  _assert(!listening.allowsTaskNavigation, 'listening allowsTaskNavigation');
  _assert(listening.tasks.length == 4, 'listening task count');
  _assert(_exampleCount(listening) == 4, 'listening example count');
  _assert(listening.scoredItemCount == 25, 'listening scoredItemCount');
  _assert(_scoredPointsTotal(listening) == 25, 'listening scored points');

  const expectedListening = <(CheckTaskKind, int)>[
    (CheckTaskKind.pictureOptions, 5),
    (CheckTaskKind.match, 5),
    (CheckTaskKind.match, 8),
    (CheckTaskKind.optionBank, 7),
  ];
  for (var i = 0; i < expectedListening.length; i++) {
    final task = listening.tasks[i];
    final (kind, scoredCount) = expectedListening[i];
    _assert(task.number == i + 1, 'listening task number');
    _assert(task.kind == kind, '${task.id} kind');
    _assert(task.targetLevel == CheckLevel.a1, '${task.id} targetLevel');
    _assert(task.maxPlays == 2, '${task.id} maxPlays');
    _assert(!task.allowBackNavigation, '${task.id} allowBackNavigation');
    _assert(task.scoredItems.length == scoredCount, '${task.id} scored count');
  }
  _assert(listening.tasks[3].preReadSeconds == 30, 'L4 preReadSeconds');

  // Writing: 25 min, 25 pts, 2 tasks, exact DELE A1 word limits
  _assert(writing!.timeLimitSeconds == 1500, 'writing timeLimitSeconds');
  _assert(writing.maxPoints == stageExamPaperMaxPoints, 'writing maxPoints');
  _assert(writing.allowsTaskNavigation, 'writing allowsTaskNavigation');
  _assert(writing.tasks.length == 2, 'writing task count');
  _assert(_scoredPointsTotal(writing) == 25, 'writing scored points');

  final w1 = writing.tasks[0];
  _assert(w1.kind == CheckTaskKind.writtenAnswer, 'w1 kind');
  _assert(w1.scoredItems.length == 9, 'w1 item count');
  for (var i = 0; i < 6; i++) {
    _assert(w1.items[i].selectCount == 0, 'w1 form field selectCount');
    _assert(w1.items[i].points == 0.5, 'w1 form field points');
    _assert(w1.items[i].answerKey.minWords == 1, 'w1 form field minWords');
    _assert(w1.items[i].answerKey.maxWords == 5, 'w1 form field maxWords');
  }
  _assert(
    w1.items[6].points == 3 &&
        w1.items[6].answerKey.minWords == 5 &&
        w1.items[6].answerKey.maxWords == 10,
    'w1_a1 limits',
  );
  _assert(
    w1.items[7].points == 3 &&
        w1.items[7].answerKey.minWords == 5 &&
        w1.items[7].answerKey.maxWords == 10,
    'w1_a2 limits',
  );
  _assert(
    w1.items[8].points == 3.5 &&
        w1.items[8].answerKey.minWords == 10 &&
        w1.items[8].answerKey.maxWords == 15,
    'w1_a3 limits',
  );

  final w2 = writing.tasks[1];
  _assert(w2.kind == CheckTaskKind.writtenAnswer, 'w2 kind');
  _assert(w2.items.length == 1, 'w2 item count');
  _assert(w2.items[0].selectCount == 0, 'w2 selectCount');
  _assert(w2.items[0].points == 12.5, 'w2 points');
  _assert(w2.items[0].answerKey.minWords == 30, 'w2 minWords');
  _assert(w2.items[0].answerKey.maxWords == 40, 'w2 maxWords');
  _assert(
    w2.items[0].answerKey.requiredPoints.length == 4,
    'w2 requiredPoints',
  );

  // Speaking: 10 min + 10 min prep, 25 pts, exactly 3 tasks (no Task 4)
  _assert(speaking!.timeLimitSeconds == 600, 'speaking timeLimitSeconds');
  _assert(speaking.prepSeconds == 600, 'speaking prepSeconds');
  _assert(speaking.maxPoints == stageExamPaperMaxPoints, 'speaking maxPoints');
  _assert(speaking.requiresAudioCheck, 'speaking requiresAudioCheck');
  _assert(speaking.tasks.length == 3, 'speaking task count must be 3');
  _assert(_scoredPointsTotal(speaking) == 25, 'speaking scored points');

  final s1 = speaking.tasks[0];
  _assert(s1.kind == CheckTaskKind.spokenAnswer, 's1 kind');
  _assert(s1.prepSeconds == 300 && s1.responseSeconds == 120, 's1 timing');
  _assert(s1.items[0].points == 8, 's1 points');

  final s2 = speaking.tasks[1];
  _assert(s2.kind == CheckTaskKind.spokenAnswer, 's2 kind');
  _assert(s2.prepSeconds == 300 && s2.responseSeconds == 180, 's2 timing');
  _assert(s2.choosePromptCount == 1, 's2 choosePromptCount');
  _assert(s2.passages.length == 2, 's2 card count');
  _assert(
    s2.passages.every((p) => p.points.length == 5),
    's2 card bullet count',
  );
  _assert(s2.items[0].points == 8, 's2 points');

  final s3 = speaking.tasks[2];
  _assert(s3.kind == CheckTaskKind.spokenAnswer, 's3 kind');
  _assert(s3.prepSeconds == null && s3.responseSeconds == 240, 's3 timing');
  _assert(s3.passages.length == 2, 's3 examiner prompt count');
  _assert(s3.items.length == 2, 's3 item count');
  _assert(s3.items[0].points == 5 && s3.items[1].points == 4, 's3 points');

  // Verify anti-guessing across all option indices and worst-case single-key frequency
  _verifyAntiGuessing(reading);
  _verifyAntiGuessing(listening);

  // Verify StageExamResult pass/fail group scoring (30/50 per group)
  final passing = StageExamResult(
    stage: decoded.stage!,
    testId: decoded.id,
    reading: StageExamPaperResult(skill: CheckSkill.reading, points: 16),
    writing: StageExamPaperResult(skill: CheckSkill.writing, points: 14),
    listening: StageExamPaperResult(skill: CheckSkill.listening, points: 15),
    speaking: StageExamPaperResult(skill: CheckSkill.speaking, points: 15),
    completedAtMs: 1735689600000,
  );
  _assert(passing.passed, '30/50 in both groups must pass');
  _assert(passing.readingWritingGroup.points == 30, 'RW group points');
  _assert(passing.listeningSpeakingGroup.points == 30, 'LS group points');

  final failing = StageExamResult(
    stage: decoded.stage!,
    testId: decoded.id,
    reading: StageExamPaperResult(skill: CheckSkill.reading, points: 25),
    writing: StageExamPaperResult(skill: CheckSkill.writing, points: 25),
    listening: StageExamPaperResult(skill: CheckSkill.listening, points: 14),
    speaking: StageExamPaperResult(skill: CheckSkill.speaking, points: 15),
    completedAtMs: 1735689600000,
  );
  _assert(!failing.passed, '50/50 + 29/50 must not pass');
  _assert(failing.readingWritingGroup.passed, 'RW group passed');
  _assert(!failing.listeningSpeakingGroup.passed, 'LS group failed');
  _assert(failing.listeningSpeakingGroup.pointsShort == 1, 'LS 1 pt short');

  stdout.writeln(
    'VERIFIED CheckTest(dele_es_a1_form1): '
    'reading ${reading.tasks.length} tasks (${reading.scoredItemCount}q), '
    'listening ${listening.tasks.length} tasks (${listening.scoredItemCount}q), '
    'writing ${writing.tasks.length} tasks (${_scoredPointsTotal(writing)}pts), '
    'speaking ${speaking.tasks.length} tasks (${_scoredPointsTotal(speaking)}pts), '
    'lossless JSON round-trip and StageExamResult 30/50 group scoring passed.',
  );
}
