import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_check/src/logic/check_engine.dart';
import 'package:feature_check/src/logic/exam_scoring.dart';
import 'package:feature_check/src/logic/exam_session.dart';
import 'package:flutter/foundation.dart';

/// Runs one sitting of a stage exam: the session, each paper's clock and the
/// result.
///
/// The clock of a paper is the wall clock, not a count of ticks. It keeps
/// running when the learner leaves the paper, locks the phone or switches tab.
/// `elapsed = max(saved elapsed, now - started)`, so a clock set back never
/// gives time back. There is no clock between papers.
class ExamController extends ChangeNotifier {
  ExamController({
    required this.test,
    required this.services,
    required this.store,
  }) : _session =
           store.session(test.id) ??
           ExamSession(testId: test.id, startedAtMs: services.clock.nowMs()) {
    _recover();
  }

  /// A saved sitting with all four papers finished (the app closed, or the
  /// clear failed, before the session was cleared) is not left stuck: its
  /// result is saved (an equal one is not saved twice), the session cleared,
  /// and a fresh sitting starts.
  void _recover() {
    if (_session.currentPaper != null) return;
    final at = stageExamPaperOrder
        .map((s) => _session.paper(s).finishedAtMs!)
        .reduce(math.max);
    store.saveResult(buildStageExamResult(test, _session, language, at));
    store.clearSession(test.id);
    _session = ExamSession(testId: test.id, startedAtMs: nowMs());
  }

  final CheckTest test;
  final Services services;
  final StageExamStore store;
  ExamSession _session;
  bool _resultSaved = false;

  /// The result of this sitting, once the last paper has finished.
  StageExamResult? sittingResult;

  ExamSession get session => _session;
  Language get language => services.course.language;
  int nowMs() => services.clock.nowMs();

  CheckPaper paperOf(CheckSkill skill) => test.paperFor(skill)!;
  ExamPaperSession sessionOf(CheckSkill skill) => _session.paper(skill);

  /// Replaces one paper's session. [persist] false keeps it in memory only
  /// (the clock's own high-water mark); the next saved change or [flush]
  /// writes it.
  void update(
    CheckSkill skill,
    ExamPaperSession Function(ExamPaperSession) change, {
    bool persist = true,
  }) {
    _session = _session.withPaper(skill, change(sessionOf(skill)));
    if (persist) store.saveSession(_session);
  }

  /// Writes the session now, with the clock's latest high-water marks.
  void flush() {
    tick(CheckSkill.speaking);
    for (final skill in stageExamPaperOrder) {
      final s = sessionOf(skill);
      if (s.started && !s.finished) {
        final e = elapsedMs(skill);
        if (e > s.elapsedMs) update(skill, (p) => p.copyWith(elapsedMs: e));
      }
    }
    if (!_resultSaved) store.saveSession(_session);
  }

  // ── the clock ─────────────────────────────────────────────────────────────

  /// Starts the paper's clock, once.
  void startClock(CheckSkill skill) {
    if (sessionOf(skill).started) return;
    final now = nowMs();
    update(skill, (s) => s.copyWith(startedAtMs: now));
  }

  int elapsedMs(CheckSkill skill) {
    final s = sessionOf(skill);
    if (s.finished || !s.started) return s.elapsedMs;
    return math.max(s.elapsedMs, nowMs() - s.startedAtMs!);
  }

  int _limitMs(CheckSkill skill) => paperOf(skill).timeLimitSeconds * 1000;

  int remainingSeconds(CheckSkill skill) {
    final left = _limitMs(skill) - elapsedMs(skill);
    return left <= 0 ? 0 : (left / 1000).ceil();
  }

  /// Whether a started, unfinished paper has run out of time.
  bool timeIsUp(CheckSkill skill) {
    final s = sessionOf(skill);
    return s.started && !s.finished && elapsedMs(skill) >= _limitMs(skill);
  }

  /// One second of the clock: remembers the most time seen, in memory.
  void tick(CheckSkill skill) {
    final s = sessionOf(skill);
    if (skill == CheckSkill.speaking && s.prepStartedAtMs != null) {
      final p = _prepElapsedMs();
      if (p > s.prepElapsedMs) {
        update(skill, (x) => x.copyWith(prepElapsedMs: p), persist: false);
      }
    }
    if (!s.started || s.finished) return;
    final e = elapsedMs(skill);
    if (e > s.elapsedMs) {
      update(skill, (p) => p.copyWith(elapsedMs: e), persist: false);
    }
  }

  int _prepElapsedMs() {
    final s = sessionOf(CheckSkill.speaking);
    final from = s.prepStartedAtMs;
    if (from == null) return 0;
    return math
        .max(s.prepElapsedMs, nowMs() - from)
        .clamp(0, paperOf(CheckSkill.speaking).prepSeconds * 1000);
  }

  /// Seconds left of the speaking preparation (null: not preparing). Never
  /// more than the preparation time, and a clock set back gives none back.
  int? prepRemainingSeconds() {
    if (sessionOf(CheckSkill.speaking).prepStartedAtMs == null) return null;
    final left =
        paperOf(CheckSkill.speaking).prepSeconds * 1000 - _prepElapsedMs();
    return left <= 0 ? 0 : (left / 1000).ceil();
  }

  /// Seconds left of the speaking talk when the preparation ended while the
  /// learner was away: the talk clock runs from the end of the preparation.
  /// Null when the talk has not begun (still preparing, or not started).
  int? talkRemainingSinceSeconds() {
    final s = sessionOf(CheckSkill.speaking);
    if (s.started) return remainingSeconds(CheckSkill.speaking);
    if (s.prepStartedAtMs == null || prepRemainingSeconds() != 0) return null;
    final paper = paperOf(CheckSkill.speaking);
    final end = s.prepStartedAtMs! + paper.prepSeconds * 1000;
    final left = paper.timeLimitSeconds * 1000 - math.max(0, nowMs() - end);
    return left <= 0 ? 0 : (left / 1000).ceil();
  }

  // ── papers ────────────────────────────────────────────────────────────────

  int answeredCount(CheckSkill skill) =>
      examAnsweredCount(paperOf(skill), sessionOf(skill).answers);

  int questionCount(CheckSkill skill) => paperQuestionCount(paperOf(skill));

  /// Starts a new sitting when the last one is complete.
  void startFreshIfComplete() {
    if (_session.currentPaper != null) return;
    _session = ExamSession(testId: test.id, startedAtMs: nowMs());
    _resultSaved = false;
    sittingResult = null;
  }

  /// Ends a paper by the learner or by the clock. When the fourth paper ends,
  /// the result is built and saved, and the session cleared, exactly once.
  void finishPaper(CheckSkill skill, {required bool timedOut}) {
    if (sessionOf(skill).finished) return;
    final elapsed = elapsedMs(skill);
    final now = nowMs();
    update(
      skill,
      (s) =>
          s.copyWith(finishedAtMs: now, timedOut: timedOut, elapsedMs: elapsed),
    );
    if (_session.currentPaper == null && !_resultSaved) {
      _resultSaved = true;
      final result = buildStageExamResult(test, _session, language, now);
      store.saveResult(result);
      store.clearSession(test.id);
      sittingResult = result;
    }
    notifyListeners();
  }
}
