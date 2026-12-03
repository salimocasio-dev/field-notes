import 'dart:async';
import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';

/// Days a learner waits to take a stage exam again after a result that did not
/// pass. The one place to tune the retake wait.
const int stageExamRetakeDays = 7;

/// How many of a talk card's points the learner speaks about (DELE: three of
/// the card's five).
const int stageExamTalkOptions = 3;

/// The four papers in the order a stage exam is sat.
const List<CheckSkill> stageExamPaperOrder = [
  CheckSkill.reading,
  CheckSkill.listening,
  CheckSkill.writing,
  CheckSkill.speaking,
];

const int _msPerDay = 24 * 60 * 60 * 1000;

Map<String, Object?> _copyAnswers(Map<String, Object?> source) => {
  for (final e in source.entries)
    e.key: switch (e.value) {
      final List<Object?> l => List<Object?>.of(l),
      final other => other,
    },
};

/// Where one paper of a stage exam stands: its own clock, where the learner is
/// and what has been answered. Immutable.
final class ExamPaperSession {
  ExamPaperSession({
    this.startedAtMs,
    this.prepStartedAtMs,
    this.prepElapsedMs = 0,
    this.elapsedMs = 0,
    this.finishedAtMs,
    this.timedOut = false,
    this.taskIndex = 0,
    this.pageIndex = 0,
    Map<String, Object?> answers = const {},
    Map<String, int> plays = const {},
    Map<String, String> choices = const {},
    Map<String, List<int>> options = const {},
    this.notes = '',
    this.stepIndex = 0,
    Map<String, int> spentMs = const {},
  }) : answers = Map.unmodifiable(_copyAnswers(answers)),
       plays = Map.unmodifiable(plays),
       spentMs = Map.unmodifiable(spentMs),
       choices = Map.unmodifiable(choices),
       options = Map.unmodifiable({
         for (final e in options.entries)
           e.key: List<int>.unmodifiable(e.value),
       });

  factory ExamPaperSession.fromJson(Map<String, dynamic> j) {
    Map<String, T> typed<T>(Object? raw) => {
      if (raw is Map)
        for (final e in raw.entries)
          if (e.key is String && e.value is T) e.key as String: e.value as T,
    };
    return ExamPaperSession(
      startedAtMs: (j['startedAtMs'] as num?)?.toInt(),
      prepStartedAtMs: (j['prepStartedAtMs'] as num?)?.toInt(),
      prepElapsedMs: (j['prepElapsedMs'] as num?)?.toInt() ?? 0,
      elapsedMs: (j['elapsedMs'] as num?)?.toInt() ?? 0,
      finishedAtMs: (j['finishedAtMs'] as num?)?.toInt(),
      timedOut: j['timedOut'] == true,
      taskIndex: (j['taskIndex'] as num?)?.toInt() ?? 0,
      pageIndex: (j['pageIndex'] as num?)?.toInt() ?? 0,
      answers: typed<Object?>(j['answers']),
      plays: {
        for (final e in typed<num>(j['plays']).entries) e.key: e.value.toInt(),
      },
      choices: typed<String>(j['choices']),
      options: {
        if (j['options'] is Map)
          for (final e in (j['options'] as Map).entries)
            if (e.key is String && e.value is List)
              e.key as String: [
                for (final v in e.value as List)
                  if (v is num) v.toInt(),
              ],
      },
      notes: j['notes'] as String? ?? '',
      stepIndex: (j['stepIndex'] as num?)?.toInt() ?? 0,
      spentMs: {
        for (final e in typed<num>(j['spentMs']).entries)
          e.key: e.value.toInt(),
      },
    );
  }

  /// When the paper's clock started (null: it has not started).
  final int? startedAtMs;

  /// When the speaking preparation started.
  final int? prepStartedAtMs;

  /// The most preparation time ever seen, so a clock set back gives none back.
  final int prepElapsedMs;

  /// The most time ever seen on the paper's clock, so a clock set back never
  /// gives time back.
  final int elapsedMs;
  final int? finishedAtMs;
  final bool timedOut;
  final int taskIndex;
  final int pageIndex;

  /// Item id to the option id chosen, or to the text written or spoken.
  final Map<String, Object?> answers;

  /// Clip key to how many plays have STARTED.
  final Map<String, int> plays;

  /// Task id to the passage (card) chosen.
  final Map<String, String> choices;

  /// Task id to the indexes of the points chosen.
  final Map<String, List<int>> options;
  final String notes;
  final int stepIndex;

  /// Speaking: item id to the ms already listened to for its answer.
  final Map<String, int> spentMs;

  bool get started => startedAtMs != null;
  bool get finished => finishedAtMs != null;

  ExamPaperSession copyWith({
    int? startedAtMs,
    int? prepStartedAtMs,
    int? prepElapsedMs,
    int? elapsedMs,
    int? finishedAtMs,
    bool? timedOut,
    int? taskIndex,
    int? pageIndex,
    Map<String, Object?>? answers,
    Map<String, int>? plays,
    Map<String, String>? choices,
    Map<String, List<int>>? options,
    String? notes,
    int? stepIndex,
    Map<String, int>? spentMs,
  }) => ExamPaperSession(
    startedAtMs: startedAtMs ?? this.startedAtMs,
    prepStartedAtMs: prepStartedAtMs ?? this.prepStartedAtMs,
    prepElapsedMs: prepElapsedMs ?? this.prepElapsedMs,
    elapsedMs: elapsedMs ?? this.elapsedMs,
    finishedAtMs: finishedAtMs ?? this.finishedAtMs,
    timedOut: timedOut ?? this.timedOut,
    taskIndex: taskIndex ?? this.taskIndex,
    pageIndex: pageIndex ?? this.pageIndex,
    answers: answers ?? this.answers,
    plays: plays ?? this.plays,
    choices: choices ?? this.choices,
    options: options ?? this.options,
    notes: notes ?? this.notes,
    stepIndex: stepIndex ?? this.stepIndex,
    spentMs: spentMs ?? this.spentMs,
  );

  Map<String, dynamic> toJson() => {
    if (startedAtMs != null) 'startedAtMs': startedAtMs,
    if (prepStartedAtMs != null) 'prepStartedAtMs': prepStartedAtMs,
    if (prepElapsedMs != 0) 'prepElapsedMs': prepElapsedMs,
    'elapsedMs': elapsedMs,
    if (finishedAtMs != null) 'finishedAtMs': finishedAtMs,
    if (timedOut) 'timedOut': true,
    'taskIndex': taskIndex,
    'pageIndex': pageIndex,
    'answers': answers,
    'plays': plays,
    'choices': choices,
    'options': options,
    if (notes.isNotEmpty) 'notes': notes,
    'stepIndex': stepIndex,
    if (spentMs.isNotEmpty) 'spentMs': spentMs,
  };
}

/// One sitting of a stage exam: the four papers' sessions.
final class ExamSession {
  ExamSession({
    required this.testId,
    required this.startedAtMs,
    Map<CheckSkill, ExamPaperSession> papers = const {},
  }) : papers = Map.unmodifiable(papers);

  factory ExamSession.fromJson(Map<String, dynamic> j) {
    final papers = <CheckSkill, ExamPaperSession>{};
    final raw = j['papers'];
    if (raw is Map) {
      for (final skill in CheckSkill.values) {
        final entry = raw[skill.name];
        if (entry is Map) {
          papers[skill] = ExamPaperSession.fromJson(
            Map<String, dynamic>.from(entry),
          );
        }
      }
    }
    return ExamSession(
      testId: j['testId'] as String,
      startedAtMs: (j['startedAtMs'] as num).toInt(),
      papers: papers,
    );
  }

  final String testId;
  final int startedAtMs;
  final Map<CheckSkill, ExamPaperSession> papers;

  /// The paper of [skill], or a fresh one when it has not been opened.
  ExamPaperSession paper(CheckSkill skill) =>
      papers[skill] ?? ExamPaperSession();

  /// The first paper, in order, that is not finished; null when all four are.
  CheckSkill? get currentPaper {
    for (final skill in stageExamPaperOrder) {
      if (!paper(skill).finished) return skill;
    }
    return null;
  }

  ExamSession withPaper(CheckSkill skill, ExamPaperSession paper) =>
      ExamSession(
        testId: testId,
        startedAtMs: startedAtMs,
        papers: {...papers, skill: paper},
      );

  Map<String, dynamic> toJson() => {
    'testId': testId,
    'startedAtMs': startedAtMs,
    'papers': {for (final e in papers.entries) e.key.name: e.value.toJson()},
  };
}

/// Keeps the exam's own session and its results.
///
/// The session lives in [storage] under `stage_exam_session_<test id>`, and in
/// memory. Results go through [CheckProgressStore] when [progress] implements
/// it, else into a JSON list in [storage].
final class StageExamStore {
  StageExamStore({
    required this.progress,
    required this.storage,
    required this.languageCode,
  });

  final ProgressStore progress;
  final KeyValueStore storage;
  final String languageCode;

  final Map<String, ExamSession?> _sessions = {};
  List<StageExamResult>? _fallbackResults;

  String _sessionKey(String testId) => 'stage_exam_session_$testId';
  String get _resultsKey => 'stage_exam_results_$languageCode';

  /// The saved session of [testId], or null (none, cleared, or malformed).
  ExamSession? session(String testId) {
    if (_sessions.containsKey(testId)) return _sessions[testId];
    ExamSession? found;
    final raw = storage.read(_sessionKey(testId));
    if (raw != null && raw.isNotEmpty) {
      try {
        final obj = jsonDecode(raw);
        if (obj is Map) {
          final s = ExamSession.fromJson(Map<String, dynamic>.from(obj));
          if (s.testId == testId) found = s;
        }
      } catch (_) {
        found = null;
      }
    }
    return _sessions[testId] = found;
  }

  void saveSession(ExamSession session) {
    _sessions[session.testId] = session;
    _write(_sessionKey(session.testId), jsonEncode(session.toJson()));
  }

  /// Clears the session by writing an empty string.
  void clearSession(String testId) {
    _sessions[testId] = null;
    _write(_sessionKey(testId), '');
  }

  void _write(String key, String value) {
    unawaited(
      Future<void>.sync(() => storage.write(key, value))
          .catchError((Object _, StackTrace _) {}),
    );
  }

  List<StageExamResult> get results {
    final p = progress;
    if (p is CheckProgressStore) {
      return List.of((p as CheckProgressStore).stageExamResults);
    }
    return _fallbackResults ??= _readFallback();
  }

  List<StageExamResult> _readFallback() {
    final raw = storage.read(_resultsKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw);
      if (list is List) {
        return [
          for (final e in list)
            if (e is Map)
              StageExamResult.fromJson(Map<String, dynamic>.from(e)),
        ];
      }
    } catch (_) {}
    return [];
  }

  /// Saves [result] once (an equal result is not saved again). A pass of the
  /// A1 exam also marks A1 done.
  void saveResult(StageExamResult result) {
    if (!results.contains(result)) {
      final p = progress;
      if (p is CheckProgressStore) {
        (p as CheckProgressStore).saveStageExamResult(result);
      } else {
        final all = [...results, result];
        _fallbackResults = all;
        _write(_resultsKey, jsonEncode([for (final r in all) r.toJson()]));
      }
    }
    if (result.passed && result.stage == CheckLevel.a1) {
      progress.markA1Done();
    }
  }

  List<StageExamResult> _of(CheckLevel stage) => [
    for (final r in results)
      if (r.stage == stage) r,
  ];

  /// The result to show for [stage]: the latest one that passed when any did
  /// (a pass is never lost to a later result), else the latest.
  StageExamResult? latestResult(CheckLevel stage) {
    final all = _of(stage);
    if (all.isEmpty) return null;
    final passed = [
      for (final r in all)
        if (r.passed) r,
    ];
    final pool = passed.isEmpty ? all : passed;
    return pool.reduce((a, b) => b.completedAtMs >= a.completedAtMs ? b : a);
  }

  bool passed(CheckLevel stage) => _of(stage).any((r) => r.passed);

  /// When the exam may be taken again: null when never taken or already
  /// passed, else the latest result's time plus [stageExamRetakeDays].
  int? retakeAtMs(CheckLevel stage) {
    if (passed(stage)) return null;
    final latest = latestResult(stage);
    if (latest == null) return null;
    return latest.completedAtMs + stageExamRetakeDays * _msPerDay;
  }
}
