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
  _assert(decoded.papers.length == 2, 'expected 2 papers');

  final reading = decoded.paperFor(CheckSkill.reading);
  final listening = decoded.paperFor(CheckSkill.listening);
  _assert(reading != null && listening != null, 'missing reading or listening');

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

  _assert(
    sielePointsFromCorrect(sieleObjectiveItemCount) == sieleMaxSkillPoints,
    '38/38 must equal 250 SIELE points',
  );

  // Verify blind option tapping yields belowA1 under stop-when-under-half,
  // and multi-select items do not give away > half on contiguous slices.
  for (final paper in decoded.papers) {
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
    'lossless JSON round-trip and anti-guessing checks passed.',
  );
}
