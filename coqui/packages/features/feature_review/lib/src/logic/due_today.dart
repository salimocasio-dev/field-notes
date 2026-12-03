/// Return-date labels for the Repaso end screen.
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
