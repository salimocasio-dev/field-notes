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
    final marker = File('${dir.path}/content/check/es/level_check_form1.json');
    if (marker.existsSync()) {
      return dir;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError(
        'Could not locate content/check/es/level_check_form1.json from ${Directory.current.path}',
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

int _scoredQuestionCount(CheckPaper paper) => paper.tasks.fold<int>(
  0,
  (sum, task) =>
      sum + task.scoredItems.fold<int>(0, (s, item) => s + item.selectCount),
);

int _scoredPointsTotal(CheckPaper paper) => paper.tasks.fold<int>(
  0,
  (sum, task) =>
      sum + task.scoredItems.fold<int>(0, (s, item) => s + item.points.toInt()),
);

List<num> _taskWeights(CheckPaper paper) => [
  for (final task in paper.tasks)
    task.scoredItems.fold<num>(0, (sum, item) => sum + item.points),
];

void main() {
  final repoRoot = _findRepoRoot();
  final file = File('${repoRoot.path}/content/check/es/level_check_form1.json');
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

  _assert(decoded.id == 'siele_es_form1', 'unexpected test id ${decoded.id}');
  _assert(decoded.kind == CheckKind.levelCheck, 'unexpected kind');
  _assert(decoded.languageCode == 'es', 'unexpected languageCode');
  _assert(decoded.stage == null, 'levelCheck stage must be null');
  _assert(decoded.papers.length == 4, 'expected 4 papers');

  final reading = decoded.paperFor(CheckSkill.reading);
  final listening = decoded.paperFor(CheckSkill.listening);
  final writing = decoded.paperFor(CheckSkill.writing);
  final speaking = decoded.paperFor(CheckSkill.speaking);
  _assert(
    reading != null && listening != null && writing != null && speaking != null,
    'missing a paper',
  );
  _assert(
    decoded.papers.map((p) => p.skill.name).toList().join(',') ==
        'reading,listening,writing,speaking',
    'paper order',
  );

  _assert(reading!.timeLimitSeconds == 3600, 'reading timeLimitSeconds');
  _assert(reading.maxPoints == sieleMaxSkillPoints, 'reading maxPoints');
  _assert(!reading.allowsTaskNavigation, 'reading allowsTaskNavigation');
  _assert(reading.tasks.length == 5, 'expected 5 reading tasks');
  _assert(
    _scoredQuestionCount(reading) == sieleObjectiveItemCount,
    'expected 38 reading scored questions',
  );
  _assert(
    _scoredPointsTotal(reading) == sieleObjectiveItemCount,
    'expected 38 reading scored points',
  );

  const expectedReading = <(CheckTaskKind, CheckLevel, int)>[
    (CheckTaskKind.threeOptions, CheckLevel.a1, 5),
    (CheckTaskKind.threeOptions, CheckLevel.a2, 5),
    (CheckTaskKind.match, CheckLevel.b1, 8),
    (CheckTaskKind.fillGap, CheckLevel.b2, 8),
    (CheckTaskKind.fillGap, CheckLevel.c1, 12),
  ];
  for (var i = 0; i < expectedReading.length; i++) {
    final task = reading.tasks[i];
    final (kind, level, count) = expectedReading[i];
    _assert(task.number == i + 1, 'reading task number ${task.number}');
    _assert(task.kind == kind, '${task.id} kind ${task.kind}');
    _assert(task.targetLevel == level, '${task.id} level ${task.targetLevel}');
    _assert(task.allowBackNavigation, '${task.id} allowBackNavigation');
    _assert(task.items.length == count, '${task.id} item count');
  }

  _assert(listening!.timeLimitSeconds == 3300, 'listening timeLimitSeconds');
  _assert(listening.maxPoints == sieleMaxSkillPoints, 'listening maxPoints');
  _assert(listening.requiresAudioCheck, 'listening requiresAudioCheck');
  _assert(!listening.allowsTaskNavigation, 'listening allowsTaskNavigation');
  _assert(listening.tasks.length == 6, 'expected 6 listening tasks');
  _assert(
    _scoredQuestionCount(listening) == sieleObjectiveItemCount,
    'expected 38 listening scored questions',
  );
  _assert(
    _scoredPointsTotal(listening) == sieleObjectiveItemCount,
    'expected 38 listening scored points',
  );

  const expectedListening = <(CheckTaskKind, CheckLevel, int)>[
    (CheckTaskKind.optionBank, CheckLevel.a1, 5),
    (CheckTaskKind.threeOptions, CheckLevel.a2, 5),
    (CheckTaskKind.match, CheckLevel.b1, 8),
    (CheckTaskKind.threeOptions, CheckLevel.b2, 8),
    (CheckTaskKind.threeOptions, CheckLevel.c1, 6),
    (CheckTaskKind.optionBank, CheckLevel.c1, 1),
  ];
  for (var i = 0; i < expectedListening.length; i++) {
    final task = listening.tasks[i];
    final (kind, level, count) = expectedListening[i];
    _assert(task.number == i + 1, 'listening task number ${task.number}');
    _assert(task.kind == kind, '${task.id} kind ${task.kind}');
    _assert(task.targetLevel == level, '${task.id} level ${task.targetLevel}');
    _assert(task.maxPlays == 2, '${task.id} maxPlays');
    _assert(
      (task.clipId ?? '').isNotEmpty,
      '${task.id} clipId must be non-empty',
    );
    _assert(task.items.length == count, '${task.id} item count');
  }

  // Writing: two written tasks, free navigation, no audio check.
  _assert(writing!.timeLimitSeconds == 3000, 'writing timeLimitSeconds');
  _assert(writing.maxPoints == sieleMaxSkillPoints, 'writing maxPoints');
  _assert(writing.allowsTaskNavigation, 'writing allowsTaskNavigation');
  _assert(!writing.requiresAudioCheck, 'writing requiresAudioCheck');
  _assert(writing.tasks.length == 2, 'expected 2 writing tasks');
  const writingSpecs = <(CheckLevel, CheckLevel, int?, int, int)>[
    (CheckLevel.a1, CheckLevel.b1, null, 100, 150),
    (CheckLevel.b2, CheckLevel.c1, 1, 250, 300),
  ];
  for (var i = 0; i < writingSpecs.length; i++) {
    final task = writing.tasks[i];
    final (level, levelMax, choose, minWords, maxWords) = writingSpecs[i];
    _assert(task.number == i + 1, 'writing task number ${task.number}');
    _assert(
      task.kind == CheckTaskKind.writtenAnswer,
      '${task.id} kind ${task.kind}',
    );
    _assert(task.targetLevel == level, '${task.id} level');
    _assert(task.targetLevelMax == levelMax, '${task.id} levelMax');
    _assert(task.choosePromptCount == choose, '${task.id} choosePromptCount');
    _assert(task.items.length == 1, '${task.id} item count');
    final key = task.items.single.answerKey;
    _assert(key.minWords == minWords, '${task.id} minWords');
    _assert(key.maxWords == maxWords, '${task.id} maxWords');
    _assert(key.requiredPoints.length >= 3, '${task.id} requiredPoints');
    _assert(key.sampleAnswers.isNotEmpty, '${task.id} sampleAnswers');
  }
  _assert(writing.tasks[1].passages.length == 2, 'writing T2 headlines');
  _assert(
    writing.tasks[1].items.single.answerKey.sampleAnswers.length == 2,
    'writing T2 sample per headline',
  );
  _assert(
    _taskWeights(writing).toSet().length == 1,
    'writing tasks must carry equal weight',
  );

  // Speaking: five spoken tasks, one level each, equal weight.
  _assert(speaking!.timeLimitSeconds == 1200, 'speaking timeLimitSeconds');
  _assert(speaking.maxPoints == sieleMaxSkillPoints, 'speaking maxPoints');
  _assert(speaking.requiresAudioCheck, 'speaking requiresAudioCheck');
  _assert(!speaking.allowsTaskNavigation, 'speaking allowsTaskNavigation');
  _assert(speaking.tasks.length == 5, 'expected 5 speaking tasks');
  const speakingLevels = <CheckLevel>[
    CheckLevel.a1,
    CheckLevel.a2,
    CheckLevel.b1,
    CheckLevel.b2,
    CheckLevel.c1,
  ];
  const speakingItems = <int>[4, 1, 2, 3, 1];
  const speakingPrep = <int?>[null, 15, null, 30, null];
  const speakingChoose = <int?>[null, 1, null, 1, 1];
  const speakingMaxPlays = <int>[2, 0, 0, 2, 0];
  const speakingMinWords = <int>[8, 16, 24, 30, 40];
  final speakingClipIds = <String>[];
  for (var i = 0; i < speaking.tasks.length; i++) {
    final task = speaking.tasks[i];
    _assert(task.number == i + 1, 'speaking task number ${task.number}');
    _assert(
      task.kind == CheckTaskKind.spokenAnswer,
      '${task.id} kind ${task.kind}',
    );
    _assert(task.targetLevel == speakingLevels[i], '${task.id} level');
    _assert(task.targetLevelMax == null, '${task.id} levelMax');
    _assert(task.items.length == speakingItems[i], '${task.id} item count');
    _assert(task.responseSeconds == 30, '${task.id} responseSeconds');
    _assert(task.prepSeconds == speakingPrep[i], '${task.id} prepSeconds');
    _assert(
      task.choosePromptCount == speakingChoose[i],
      '${task.id} choosePromptCount',
    );
    _assert(task.maxPlays == speakingMaxPlays[i], '${task.id} maxPlays');
    for (final item in task.items) {
      _assert(
        item.answerKey.minWords == speakingMinWords[i],
        '${item.id} minWords',
      );
      _assert(item.answerKey.sampleAnswers.isNotEmpty, '${item.id} samples');
      final hasClip = (item.clipId ?? '').isNotEmpty;
      _assert(hasClip == (i == 0 || i == 3), '${item.id} clipId presence');
      if (hasClip) speakingClipIds.add(item.clipId!);
    }
  }
  _assert(
    speakingClipIds.length == 7 && speakingClipIds.toSet().length == 7,
    'speaking clipIds must be 7 distinct ids',
  );
  _assert(
    _taskWeights(speaking).toSet().length == 1,
    'speaking tasks must carry equal weight',
  );
  // n fully answered tasks are worth 50 * n points and land on a1..c1.
  for (var n = 1; n <= speakingLevels.length; n++) {
    _assert(
      sieleLevelForPoints(CheckSkill.speaking, 50 * n).name ==
          speakingLevels[n - 1].name,
      'speaking ladder: $n tasks (${50 * n} pts)',
    );
  }

  _assert(
    sielePointsFromCorrect(sieleObjectiveItemCount) == sieleMaxSkillPoints,
    '38/38 must equal 250 SIELE points',
  );

  // Verify blind option tapping yields belowA1 under stop-when-under-half,
  // and multi-select items do not give away > half on contiguous slices.
  for (final paper in decoded.papers) {
    if (paper.skill != CheckSkill.reading &&
        paper.skill != CheckSkill.listening) {
      continue;
    }
    for (var optIdx = 0; optIdx < 3; optIdx++) {
      var correct = 0;
      for (final task in paper.tasks) {
        var taskCorrect = 0;
        var taskTotal = 0;
        for (final item in task.scoredItems) {
          taskTotal += item.selectCount;
          final opts = item.options.isNotEmpty
              ? item.options
              : task.sharedOptions;
          if (item.answerKey.isMultiSelect) {
            if (opts.length < item.selectCount) continue;
            final pickedIds = optIdx + item.selectCount <= opts.length
                ? opts.sublist(optIdx, optIdx + item.selectCount)
                : [
                    for (var j = 0; j < item.selectCount; j++)
                      opts[(optIdx + j) % opts.length],
                  ];
            taskCorrect += item.answerKey.matchedOptionCount(
              pickedIds.map((o) => o.id),
            );
          } else {
            if (optIdx >= opts.length) continue;
            if (item.answerKey.matchesOption(opts[optIdx].id)) {
              taskCorrect += 1;
            }
          }
        }
        correct += taskCorrect;
        if (taskCorrect * 2 < taskTotal) break;
      }
      final pts = sielePointsFromCorrect(correct);
      final lvl = sieleLevelForPoints(paper.skill, pts);
      _assert(
        lvl == CheckLevel.belowA1,
        '${paper.skill.name} blind index $optIdx got $pts ($lvl)',
      );
    }

    for (final task in paper.tasks) {
      for (final item in task.scoredItems) {
        if (!item.answerKey.isMultiSelect) continue;
        final opts = item.options.isNotEmpty
            ? item.options
            : task.sharedOptions;
        _assert(
          opts.length >= item.selectCount,
          '${item.id} has fewer options than selectCount',
        );
        final firstSlice = opts.sublist(0, item.selectCount);
        final lastSlice = opts.sublist(opts.length - item.selectCount);
        final firstMatched = item.answerKey.matchedOptionCount(
          firstSlice.map((o) => o.id),
        );
        final lastMatched = item.answerKey.matchedOptionCount(
          lastSlice.map((o) => o.id),
        );
        _assert(
          firstMatched * 2 <= item.selectCount,
          '${item.id} first-${item.selectCount} slice got $firstMatched/${item.selectCount}',
        );
        _assert(
          lastMatched * 2 <= item.selectCount,
          '${item.id} last-${item.selectCount} slice got $lastMatched/${item.selectCount}',
        );
      }
    }
  }

  stdout.writeln(
    'VERIFIED CheckTest(siele_es_form1): '
    'reading ${reading.tasks.length} tasks (${_scoredQuestionCount(reading)}q), '
    'listening ${listening.tasks.length} tasks (${_scoredQuestionCount(listening)}q), '
    'writing ${writing.tasks.length} tasks, '
    'speaking ${speaking.tasks.length} tasks (${speakingClipIds.length} clips), '
    'lossless JSON round-trip, equal task weights, speaking ladder and '
    'anti-guessing checks (reading, listening) passed.',
  );
}
