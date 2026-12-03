/// Shared due-today helper for Ear review scheduling in `feature_review`.
///
/// Mirrors `feature_words` (`words_view.dart` and `text_rules.dart`) so Repaso
/// and the Words tab agree on which words are due today, including words
/// scheduled later on the same local calendar date.
library;

import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';

const double _dayMs = 864e5;

/// Effective Ear due timestamp (in ms), accounting for parked (`aparcada`) words.
num effectiveEarDueMs(SkillRecord ear, int nowMs) {
  if (ear.aparcada > nowMs &&
      (ear.due == 0 || ear.due.isNaN || ear.aparcada > ear.due)) {
    return ear.aparcada;
  }
  return ear.due;
}

/// Whole days until [dueMs] from [nowMs], matching `feature_words`'s `daysUntilDue`:
/// `null` when unscheduled (`0` or `NaN`), `0` when due now, overdue, or later
/// on today's local calendar date, `>= 1` otherwise.
int? daysUntilDue(num dueMs, int nowMs) {
  if (dueMs == 0 || dueMs.isNaN) return null;
  if (dueMs <= nowMs) return 0;
  if (sameLocalDate(dueMs, nowMs)) return 0;
  return math.max(1, ((dueMs - nowMs) / _dayMs + 0.5).floor());
}

/// Whether [aMs] and [bMs] fall on the same local calendar date.
bool sameLocalDate(num aMs, num bMs) {
  final a = DateTime.fromMillisecondsSinceEpoch(aMs.toInt());
  final b = DateTime.fromMillisecondsSinceEpoch(bMs.toInt());
  return a.year == b.year && a.month == b.month && a.day == b.day;
}

/// Whether [ear] is scheduled for later today on the same local calendar date
/// as [nowMs] and is not parked.
bool isEarRecordDueLaterToday(SkillRecord ear, int nowMs) =>
    ear.etapa > 0 &&
    ear.due != 0 &&
    !ear.due.isNaN &&
    !(ear.aparcada > nowMs) &&
    ear.due > nowMs &&
    sameLocalDate(ear.due, nowMs);

/// Words whose Ear skill is due today: due-now words first (preserving
/// [ProgressStore.due] ordering), followed by words due later on [clock]'s
/// local calendar date ordered by `due` ascending then store order.
List<String> earWordsDueToday(ProgressStore progress, {Clock? clock}) {
  final dueNow = progress.due(Skill.ear);
  if (clock == null) return dueNow;
  final nowMs = clock.nowMs();
  final seen = dueNow.toSet();
  final laterToday = <({int index, num due, String word})>[];
  var index = 0;
  for (final r in progress.words) {
    if (!seen.contains(r.w) && isEarRecordDueLaterToday(r.ear, nowMs)) {
      laterToday.add((index: index, due: r.ear.due, word: r.w));
    }
    index++;
  }
  laterToday.sort((a, b) {
    final cmp = a.due.compareTo(b.due);
    return cmp != 0 ? cmp : a.index.compareTo(b.index);
  });
  return [...dueNow, for (final item in laterToday) item.word];
}

/// Whether [word] is due now or later today on [clock]'s local calendar date.
bool isEarWordDueToday(ProgressStore progress, String word, {Clock? clock}) {
  if (progress.due(Skill.ear).contains(word)) return true;
  if (clock == null) return false;
  final r = progress.word(word);
  return r != null && isEarRecordDueLaterToday(r.ear, clock.nowMs());
}
