import 'dart:async';
import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_check/src/logic/exam_controller.dart';
import 'package:feature_check/src/logic/exam_scoring.dart';
import 'package:feature_check/src/logic/exam_session.dart';
import 'package:feature_check/src/motion.dart';
import 'package:feature_check/src/ui/check_icons.dart';
import 'package:feature_check/src/ui/check_runner_chrome.dart';
import 'package:feature_check/src/ui/exam_common.dart';
import 'package:feature_check/src/wording.dart';
import 'package:material_ui/material_ui.dart';

enum _Phase { checkingMic, micOut, micTest, prep, talk }

enum _MicTest { listening, heard, nothing }

/// Runs the Speaking paper of a stage exam (`Etapa-Habla.dc.html`): the
/// microphone check, the preparation, then the tasks.
///
/// There is no finish button and no self-report: the examiner moves on when
/// the app has heard an answer and then [CheckMotion.examQuiet] of quiet, or
/// when the time for the answer ends. Nothing is scored without being heard.
class ExamSpeakingRunner extends StatefulWidget {
  const ExamSpeakingRunner({
    super.key,
    required this.services,
    required this.controller,
    required this.onLeave,
    required this.onFinished,
  });

  final Services services;
  final ExamController controller;
  final VoidCallback onLeave;
  final ValueChanged<bool> onFinished;

  @override
  State<ExamSpeakingRunner> createState() => _ExamSpeakingRunnerState();
}

class _ExamSpeakingRunnerState extends State<ExamSpeakingRunner> {
  static const CheckSkill _skill = CheckSkill.speaking;
  static const _fatalMicErrors = {
    'not-allowed',
    'service-not-allowed',
    'audio-capture',
  };
  static const int _maxExaminerPlays = 2;
  static const int _maxSilentTurns = 6;
  static const int _maxOtherErrors = 3;

  late final CheckPaper _paper = widget.controller.paperOf(_skill);
  late final ExamTicker _ticker = ExamTicker(
    controller: widget.controller,
    skill: _skill,
    onTick: _onTick,
  );
  final TextEditingController _notes = TextEditingController();

  _Phase _phase = _Phase.checkingMic;
  _MicTest _micTest = _MicTest.listening;
  bool _ended = false;
  bool _ending = false;
  VoidCallback? _closeSheet;

  /// Bumped by everything that must make a late result stale.
  int _token = 0;
  SpeechTurn? _turn;
  Completer<void>? _pause;
  Timer? _pauseTimer;

  // the answer being heard
  int _answerStartMs = 0;
  int _answerLimitMs = 0;
  int _quietMs = 0;
  int _silentTurns = 0;
  int _otherErrors = 0;
  bool _listening = false;
  bool _examinerPlaying = false;
  bool _examinerFailed = false;
  int _baseSpentMs = 0;
  SpeechTurn? _waiting;

  ExamController get _c => widget.controller;
  ExamPaperSession get _s => _c.sessionOf(_skill);
  Language get _language => widget.services.course.language;
  int get _taskIndex => _s.taskIndex.clamp(0, _paper.tasks.length - 1);
  CheckTask get _task => _paper.tasks[_taskIndex];
  int get _itemIndex => _s.stepIndex.clamp(0, _task.scoredItems.length - 1);
  CheckItem get _item => _task.scoredItems[_itemIndex];

  String _transcriptOf(CheckItem item) {
    final raw = _s.answers[item.id];
    return raw is String ? raw : '';
  }

  bool get _heard => _transcriptOf(_item).trim().isNotEmpty;

  @override
  void initState() {
    super.initState();
    _notes.text = _s.notes;
    _ticker.start();
    unawaited(_checkMic());
  }

  @override
  void dispose() {
    _closeSheet = null;
    if (!_ended && _phase == _Phase.talk) _saveSpent();
    _stopActivity();
    _ticker.stop();
    _notes.dispose();
    if (!_ended) unawaited(widget.services.clips.stop());
    _c.flush();
    super.dispose();
  }

  bool _live(int t) =>
      mounted && !_ended && !_ending && t == _token && _phase == _Phase.talk;

  void _stopActivity() {
    _token++;
    _pauseTimer?.cancel();
    final p = _pause;
    _pause = null;
    if (p != null && !p.isCompleted) p.complete();
    final turn = _turn;
    _turn = null;
    turn?.cancel();
    final last = _waiting;
    _waiting = null;
    last?.cancel();
  }

  /// Stops the chain of turns but leaves the turn in flight to end by itself.
  void _stopLoop() {
    _token++;
    _pauseTimer?.cancel();
    final p = _pause;
    _pause = null;
    if (p != null && !p.isCompleted) p.complete();
  }

  /// What this answer has used so far: earlier runs and this one.
  int get _usedMs =>
      _listening ? _baseSpentMs + _c.nowMs() - _answerStartMs : _baseSpentMs;

  void _markSpent(String itemId, int ms) {
    if (ms > (_s.spentMs[itemId] ?? 0)) {
      _c.update(_skill, (s) => s.copyWith(spentMs: {...s.spentMs, itemId: ms}));
    }
  }

  void _saveSpent() => _markSpent(_item.id, math.min(_usedMs, _answerLimitMs));

  // ── microphone ────────────────────────────────────────────────────────────

  Future<void> _checkMic() async {
    _stopActivity();
    final t = _token;
    if (mounted) setState(() => _phase = _Phase.checkingMic);
    final ok = await widget.services.speech.available();
    if (!mounted || _ended || t != _token) return;
    if (!ok) {
      setState(() => _phase = _Phase.micOut);
      return;
    }
    if (_s.started) {
      _enterTalk();
    } else if (_s.prepStartedAtMs != null) {
      setState(() => _phase = _Phase.prep);
      _onTick();
    } else {
      _startMicTest();
    }
  }

  void _startMicTest() {
    _stopActivity();
    final t = _token;
    setState(() {
      _phase = _Phase.micTest;
      _micTest = _MicTest.listening;
    });
    final turn = widget.services.speech.listen(
      locale: _language.recognitionLocale,
      limit: CheckMotion.micTestLimit,
    );
    _turn = turn;
    unawaited(
      turn.result.then((res) {
        if (!mounted || _ended || t != _token || _phase != _Phase.micTest) {
          return;
        }
        _turn = null;
        if (_fatalMicErrors.contains(res.error)) {
          setState(() => _phase = _Phase.micOut);
        } else {
          setState(
            () => _micTest = res.alternatives.isNotEmpty
                ? _MicTest.heard
                : _MicTest.nothing,
          );
        }
      }),
    );
  }

  void _micFailedWhileTalking() {
    _saveSpent();
    _stopActivity();
    _listening = false;
    _baseSpentMs = _s.spentMs[_item.id] ?? 0;
    _c.flush();
    setState(() => _phase = _Phase.micOut);
  }

  // ── clock ─────────────────────────────────────────────────────────────────

  void _onTick() {
    if (!mounted || _ended || _ending) return;
    setState(() {});
    if (_phase == _Phase.prep && _c.prepRemainingSeconds() == 0) {
      _startTalk();
    } else if (_s.started && !_s.finished) {
      if (_c.timeIsUp(_skill)) {
        unawaited(_endByTime());
      } else if (_phase == _Phase.talk &&
          _listening &&
          _usedMs >= _answerLimitMs) {
        unawaited(_endAnswer(collect: true));
      }
    }
  }

  Future<void> _endByTime() async {
    if (_ended || _ending) return;
    _ending = true;
    final close = _closeSheet;
    _closeSheet = null;
    close?.call();
    final item = _phase == _Phase.talk && _listening ? _item : null;
    await _lastWords(item);
    if (!mounted) return;
    _ending = false;
    _finish(timedOut: true);
  }

  void _finish({required bool timedOut}) {
    if (_ended) return;
    _ended = true;
    final sheet = _closeSheet;
    _closeSheet = null;
    sheet?.call();
    _stopActivity();
    _ticker.stop();
    unawaited(widget.services.clips.stop());
    _c.finishPaper(_skill, timedOut: timedOut);
    widget.onFinished(timedOut);
  }

  void _leave() {
    if (_ended) return;
    if (_phase == _Phase.talk) _saveSpent();
    _ended = true;
    // the turn in flight is cancelled: its unfinished words are lost
    _stopActivity();
    _ticker.stop();
    unawaited(widget.services.clips.stop());
    _c.flush();
    widget.onLeave();
  }

  // ── preparation ───────────────────────────────────────────────────────────

  List<CheckTask> get _prepTasks => [
    for (final t in _paper.tasks)
      if ((t.prepSeconds ?? 0) > 0) t,
  ];

  bool _needsChoice(CheckTask t) =>
      (t.choosePromptCount ?? 0) > 0 && t.passages.length > 1;

  int _wanted(CheckPassage p) =>
      math.min(stageExamTalkOptions, p.points.length);

  CheckPassage? _chosenCard(CheckTask t) {
    final id = _s.choices[t.id];
    for (final p in t.passages) {
      if (p.id == id) return p;
    }
    return null;
  }

  bool _complete(CheckTask t) {
    if (!_needsChoice(t)) return true;
    final card = _chosenCard(t);
    return card != null && (_s.options[t.id]?.length ?? 0) == _wanted(card);
  }

  CheckTask? get _firstIncomplete {
    for (final t in _paper.tasks) {
      if (!_complete(t)) return t;
    }
    return null;
  }

  void _chooseCard(CheckTask t, CheckPassage p) {
    _c.update(
      _skill,
      (s) => s.copyWith(
        choices: {...s.choices, t.id: p.id},
        options: {...s.options, t.id: const []},
      ),
    );
    setState(() {});
  }

  void _togglePoint(CheckTask t, CheckPassage card, int index) {
    final now = [...?_s.options[t.id]];
    if (now.contains(index)) {
      now.remove(index);
    } else if (now.length < _wanted(card)) {
      now.add(index);
    }
    now.sort();
    _c.update(_skill, (s) => s.copyWith(options: {...s.options, t.id: now}));
    setState(() {});
  }

  void _fillChoices() {
    for (final t in _paper.tasks.where(_needsChoice)) {
      final card = _chosenCard(t) ?? t.passages.first;
      final picked = [...?_s.options[t.id]];
      for (
        var i = 0;
        i < card.points.length && picked.length < _wanted(card);
        i++
      ) {
        if (!picked.contains(i)) picked.add(i);
      }
      picked.sort();
      _c.update(
        _skill,
        (s) => s.copyWith(
          choices: {...s.choices, t.id: card.id},
          options: {...s.options, t.id: picked},
        ),
      );
    }
  }

  void _startPrep() {
    if (_paper.prepSeconds <= 0 || _prepTasks.isEmpty) {
      _startTalk();
      return;
    }
    final now = _c.nowMs();
    _c.update(_skill, (s) => s.copyWith(prepStartedAtMs: now));
    setState(() => _phase = _Phase.prep);
  }

  /// Starts the talk: from the learner's tap, or by itself when the
  /// preparation time ends (the talk clock then starts at that end).
  void _startTalk() {
    if (_s.started) return;
    _fillChoices();
    final prepEnd = _s.prepStartedAtMs == null
        ? null
        : _s.prepStartedAtMs! + _paper.prepSeconds * 1000;
    final at = _c.prepRemainingSeconds() == 0 && prepEnd != null
        ? prepEnd
        : _c.nowMs();
    _c.update(_skill, (s) => s.copyWith(startedAtMs: at));
    _enterTalk();
  }

  // ── the talk ──────────────────────────────────────────────────────────────

  void _enterTalk() {
    setState(() => _phase = _Phase.talk);
    if (_c.timeIsUp(_skill)) {
      unawaited(_endByTime());
      return;
    }
    _enterItem();
  }

  // The examiner's passage of the unprepared task, for its first question.
  CheckPassage? get _examinerPassage {
    final prepared = (_task.prepSeconds ?? 0) > 0 || _needsChoice(_task);
    if (prepared || _itemIndex != 0) return null;
    return examShownPassage(_paper, _task, _item, _s.choices);
  }

  int _plays(CheckPassage p) => _s.plays[p.id] ?? 0;

  void _enterItem() {
    _stopActivity();
    if (_c.timeIsUp(_skill)) {
      unawaited(_endByTime());
      return;
    }
    final t = _token;
    final task = _task;
    final resp = (task.responseSeconds ?? 30) * 1000;
    var before = 0;
    for (var i = 0; i < _itemIndex; i++) {
      before += _s.spentMs[task.scoredItems[i].id] ?? 0;
    }
    final left = math.max(0, resp - before);
    final itemsLeft = task.scoredItems.length - _itemIndex;
    _answerLimitMs = (left / itemsLeft).round();
    _baseSpentMs = _s.spentMs[_item.id] ?? 0;
    _quietMs = 0;
    _silentTurns = 0;
    _otherErrors = 0;
    _listening = false;
    _examinerPlaying = false;
    _examinerFailed = false;
    setState(() {});
    if (_baseSpentMs >= _answerLimitMs) {
      // nothing is left of this answer's time
      unawaited(_endAnswer(collect: false));
      return;
    }
    final clip = _examinerPassage;
    if (clip?.clipId != null && _plays(clip!) == 0) {
      unawaited(_playExaminer(clip, t));
    } else {
      _beginListening(t);
    }
  }

  Future<void> _playExaminer(CheckPassage p, int t) async {
    _baseSpentMs = _usedMs;
    setState(() {
      _examinerPlaying = true;
      _listening = false;
    });
    final failed = await widget.services.clips.preload([p.clipId!]);
    if (!_live(t)) return;
    var ok = failed.isEmpty;
    if (ok) {
      final plays = _plays(p) + 1;
      _c.update(_skill, (s) => s.copyWith(plays: {...s.plays, p.id: plays}));
      ok = await widget.services.clips.play(p.clipId!);
      if (!_live(t)) return;
      if (!ok) {
        _c.update(
          _skill,
          (s) => s.copyWith(plays: {...s.plays, p.id: plays - 1}),
        );
      }
    }
    setState(() {
      _examinerPlaying = false;
      _examinerFailed = !ok;
    });
    _beginListening(t);
  }

  void _hearAgain() {
    final p = _examinerPassage;
    if (p?.clipId == null || _heard || _examinerPlaying) return;
    if (_plays(p!) >= _maxExaminerPlays) return;
    _saveSpent();
    _stopActivity();
    unawaited(_playExaminer(p, _token));
  }

  void _beginListening(int t) {
    if (!_live(t)) return;
    _answerStartMs = _c.nowMs();
    setState(() => _listening = true);
    unawaited(_listenLoop(t, _item));
  }

  Future<void> _wait(Duration d) async {
    final done = Completer<void>();
    _pause = done;
    _pauseTimer = Timer(d, () {
      if (!done.isCompleted) done.complete();
    });
    await done.future;
  }

  void _addWords(String itemId, String words) => _c.update(
    _skill,
    (s) => s.copyWith(
      answers: {
        ...s.answers,
        itemId: '${s.answers[itemId] ?? ''} $words'.trim(),
      },
    ),
  );

  /// The chain of listening turns of one answer.
  Future<void> _listenLoop(int t, CheckItem item) async {
    while (_live(t)) {
      // a turn never runs past the time left of the answer or of the paper, so
      // the recogniser gives its last words by itself when that time ends
      final paperLeft = _paper.timeLimitSeconds * 1000 - _c.elapsedMs(_skill);
      final room = math.min(_answerLimitMs - _usedMs, paperLeft);
      if (room <= 0) {
        await _wait(CheckMotion.examTurnPause);
        continue;
      }
      final startedMs = _c.nowMs();
      final turn = widget.services.speech.listen(
        locale: _language.recognitionLocale,
        limit: CheckMotion.millis(
          math.max(
            1000,
            math.min(CheckMotion.examTurnLimit.inMilliseconds, room),
          ),
        ),
      );
      _turn = turn;
      final res = await turn.result;
      if (!_live(t)) return;
      _turn = null;
      _saveSpent();
      final words = res.topGuess?.trim() ?? '';
      final error = res.error;
      if (words.isNotEmpty) {
        _addWords(item.id, words);
        _quietMs = 0;
        _silentTurns = 0;
        _otherErrors = 0;
        setState(() {});
      } else {
        _quietMs += _c.nowMs() - startedMs;
        _silentTurns++;
        if (error != null && error != 'no-speech' && error != 'aborted') {
          if (_fatalMicErrors.contains(error) ||
              ++_otherErrors >= _maxOtherErrors) {
            _micFailedWhileTalking();
            return;
          }
        } else {
          _otherErrors = 0;
        }
      }
      final heard = _transcriptOf(item).trim().isNotEmpty;
      if (heard &&
          (_quietMs >= CheckMotion.examQuiet.inMilliseconds ||
              _silentTurns >= _maxSilentTurns)) {
        unawaited(_endAnswer(collect: false));
        return;
      }
      await _wait(CheckMotion.examTurnPause);
    }
  }

  /// The answer's or the paper's time ended: the turn in flight is not
  /// cancelled, it gets [CheckMotion.examLastWords] to give its own result.
  Future<void> _lastWords(CheckItem? item) async {
    final turn = _turn;
    _turn = null;
    _stopLoop();
    if (turn == null || item == null) return;
    _waiting = turn;
    try {
      final res = await turn.result.timeout(CheckMotion.examLastWords);
      final words = res.topGuess?.trim() ?? '';
      if (words.isNotEmpty) _addWords(item.id, words);
    } on TimeoutException {
      turn.cancel();
    } finally {
      if (identical(_waiting, turn)) _waiting = null;
    }
  }

  Future<void> _endAnswer({required bool collect}) async {
    if (_ended || _ending || _phase != _Phase.talk) return;
    final item = _item;
    final task = _task;
    final used = math.min(_usedMs, _answerLimitMs);
    _ending = true;
    if (collect) {
      await _lastWords(item);
    } else {
      _stopActivity();
    }
    _ending = false;
    if (!mounted || _ended) return;
    _markSpent(item.id, used);
    if (_itemIndex + 1 < task.scoredItems.length) {
      _c.update(_skill, (s) => s.copyWith(stepIndex: _itemIndex + 1));
      _enterItem();
    } else if (_taskIndex + 1 < _paper.tasks.length) {
      _c.update(
        _skill,
        (s) => s.copyWith(taskIndex: _taskIndex + 1, stepIndex: 0),
      );
      _enterItem();
    } else {
      _finish(timedOut: false);
    }
  }

  // ── build ─────────────────────────────────────────────────────────────────

  String get _clock => switch (_phase) {
    _Phase.prep => formatCheckClock(_c.prepRemainingSeconds() ?? 0),
    _ => formatCheckClock(_c.remainingSeconds(_skill)),
  };

  @override
  Widget build(BuildContext context) {
    final tasks = _paper.tasks.length;
    final inTalk = _phase == _Phase.talk;
    final preTalk = !_s.started && _phase != _Phase.prep;
    return CheckRunnerScaffold(
      skillUpper: ExamWording.skillUpper(
        _c.test.stage!,
        CheckWording.skillName(_skill),
      ),
      subtitle: inTalk
          ? CheckWording.taskOf(_taskIndex + 1, tasks)
          : (_phase == _Phase.prep
                ? ExamWording.prepareTitle([
                    for (final t in _prepTasks) t.number,
                  ])
                : CheckWording.speakingTestSubtitle),
      clock: _clock,
      totalTasks: tasks,
      currentTask: inTalk ? _taskIndex + 1 : 0,
      onClose: preTalk
          ? _leave
          : () => showExamLeaveSheet(
              context: context,
              onLeave: _leave,
              onActiveSheetChanged: (close) => _closeSheet = close,
              currentActiveSheet: () => _closeSheet,
            ),
      child: switch (_phase) {
        _Phase.checkingMic => Center(
          child: Text(
            CheckWording.checkingMicrophone,
            style: NocheType.lessonPrompt.copyWith(color: NocheColors.label),
          ),
        ),
        _Phase.micOut => _buildMicOut(),
        _Phase.micTest => _buildMicTest(),
        _Phase.prep => _buildPrep(),
        _Phase.talk => _buildTalk(),
      },
    );
  }

  Widget _buildMicOut() {
    return CheckScrollFooterLayout(
      key: const Key('exam-mic-out'),
      padding: const EdgeInsetsDirectional.fromSTEB(16, 36, 16, 16),
      crossAxisAlignment: CrossAxisAlignment.start,
      footer: CheckPinnedLinkFooter(
        primaryLabel: CheckWording.checkMicAgain,
        primaryKey: const Key('exam-mic-retry'),
        onPrimaryPressed: () => unawaited(_checkMic()),
        quietLabel: ExamWording.backToExamPage,
        quietKey: const Key('exam-mic-back'),
        onQuietPressed: _leave,
      ),
      children: [
        Text(
          ExamWording.micNeededTitle,
          style: NocheType.placeTitle.copyWith(color: NocheColors.text),
        ),
        const SizedBox(height: 12),
        Text(
          ExamWording.micNeededBody,
          style: NocheType.lessonPrompt.copyWith(color: NocheColors.label),
        ),
      ],
    );
  }

  Widget _buildMicTest() {
    final (body, status) = switch (_micTest) {
      _MicTest.listening => (
        CheckWording.speakingMicTestBodyListening,
        CheckWording.speakingTestStatusListening,
      ),
      _MicTest.heard => (
        CheckWording.speakingMicTestBodyHeard,
        CheckWording.speakingTestStatusHeard,
      ),
      _MicTest.nothing => (
        CheckWording.speakingMicTestBodyNothing,
        CheckWording.speakingTestStatusNothing,
      ),
    };
    return CheckScrollFooterLayout(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 24, 16, 16),
      crossAxisAlignment: CrossAxisAlignment.start,
      footer: switch (_micTest) {
        _MicTest.listening => CheckPinnedPrimaryFooter(
          buttonKey: const Key('exam-mic-wait'),
          label: CheckWording.speakingTestStatusListening,
          onPressed: null,
        ),
        _MicTest.heard => CheckPinnedLinkFooter(
          primaryLabel: CheckWording.continueLabel,
          primaryKey: const Key('exam-mic-continue'),
          onPrimaryPressed: _startPrep,
          quietLabel: CheckWording.recordTestAgain,
          quietKey: const Key('exam-mic-redo'),
          onQuietPressed: _startMicTest,
        ),
        _MicTest.nothing => CheckPinnedLinkFooter(
          primaryLabel: CheckWording.recordTestAgain,
          primaryKey: const Key('exam-mic-redo'),
          onPrimaryPressed: _startMicTest,
          quietLabel: ExamWording.backToExamPage,
          quietKey: const Key('exam-mic-back'),
          onQuietPressed: _leave,
        ),
      },
      children: [
        Text(
          CheckWording.speakingMicTestTitle,
          style: NocheType.placeTitle.copyWith(color: NocheColors.text),
        ),
        const SizedBox(height: 10),
        Text(
          body,
          style: NocheType.lessonPrompt.copyWith(color: NocheColors.text),
        ),
        const SizedBox(height: 20),
        NocheCard(
          child: Row(
            children: [
              CheckAudioBars(active: _micTest == _MicTest.listening),
              const SizedBox(width: 14),
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    status,
                    style: NocheType.primarySmall.copyWith(
                      color: NocheColors.text,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPrep() {
    final waiting = _firstIncomplete;
    final tasks = _prepTasks;
    final minutes = (_paper.prepSeconds / 60).round();
    return CheckScrollFooterLayout(
      key: const Key('exam-prep'),
      footer: CheckPinnedFooter(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            NochePrimaryButton(
              key: const Key('exam-start-speaking'),
              label: CheckWording.startSpeaking,
              small: true,
              onPressed: waiting == null ? _startTalk : null,
            ),
            if (waiting != null) ...[
              const SizedBox(height: 8),
              Text(
                ExamWording.chooseFirst(
                  _wanted(waiting.passages.first),
                  waiting.number,
                ),
                key: const Key('exam-choose-first'),
                textAlign: TextAlign.center,
                style: NocheType.bodySmall.copyWith(color: NocheColors.label),
              ),
            ],
          ],
        ),
      ),
      children: [
        Text(
          ExamWording.prepIntro(
            minutes,
            [for (final t in tasks) t.number],
            [
              for (final t in _paper.tasks)
                if ((t.prepSeconds ?? 0) <= 0) t.number,
            ],
          ),
          style: NocheType.bodyLarge.copyWith(
            color: NocheColors.label,
            fontWeight: FontWeight.w600,
          ),
        ),
        for (final task in tasks) ...[
          const SizedBox(height: 14),
          _buildPrepCard(task),
        ],
        const SizedBox(height: 14),
        Text(
          ExamWording.yourNotes,
          style: NocheType.rowTitle.copyWith(color: NocheColors.text),
        ),
        const SizedBox(height: 6),
        Material(
          type: MaterialType.transparency,
          child: TextField(
            key: const Key('exam-notes'),
            controller: _notes,
            autocorrect: false,
            enableSuggestions: false,
            minLines: 3,
            maxLines: null,
            keyboardType: TextInputType.multiline,
            textDirection: _language.direction == LanguageDirection.rtl
                ? TextDirection.rtl
                : TextDirection.ltr,
            cursorColor: NocheColors.next,
            onTapOutside: (_) {},
            style: NocheType.transcript.copyWith(
              color: NocheColors.text,
              textBaseline: TextBaseline.alphabetic,
            ),
            onChanged: (v) => _c.update(_skill, (s) => s.copyWith(notes: v)),
            decoration: InputDecoration(
              filled: true,
              fillColor: NocheColors.panel,
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: const BorderSide(color: NocheColors.line),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: const BorderSide(
                  color: NocheColors.listening,
                  width: 1.5,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPrepCard(CheckTask task) {
    final eyebrow = ExamWording.taskUpTo(
      task.number,
      ((task.responseSeconds ?? 0) / 60).ceil(),
    );
    if (!_needsChoice(task)) {
      final p = task.passages.isEmpty ? null : task.passages.first;
      return ExamCard(
        eyebrow: eyebrow,
        title: task.title,
        text: p?.text,
        points: p?.points ?? const [],
      );
    }
    final card = _chosenCard(task);
    final picked = _s.options[task.id] ?? const <int>[];
    return ExamCard(
      eyebrow: eyebrow,
      title: task.title,
      text: task.instructions,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final p in task.passages)
                ExamChip(
                  key: Key('exam-card-${p.id}'),
                  label: p.title ?? p.id,
                  selected: card?.id == p.id,
                  onTap: () => _chooseCard(task, p),
                ),
            ],
          ),
          if (card != null) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < card.points.length; i++)
                  ExamChip(
                    key: Key('exam-point-$i'),
                    label: card.points[i],
                    selected: picked.contains(i),
                    onTap: () => _togglePoint(task, card, i),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              CheckWording.chosenOf(picked.length, _wanted(card)),
              key: const Key('exam-chosen-count'),
              style: NocheType.bodySmall.copyWith(color: NocheColors.label),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildTalk() {
    final task = _task;
    final item = _item;
    final card = _needsChoice(task)
        ? _chosenCard(task)
        : examShownPassage(_paper, task, item, _s.choices);
    final prepared = (task.prepSeconds ?? 0) > 0;
    final points = _needsChoice(task)
        ? [
            for (final i in _s.options[task.id] ?? const <int>[])
              if (card != null && i < card.points.length) card.points[i],
          ]
        : (prepared ? card?.points ?? const <String>[] : const <String>[]);
    final examiner = _examinerPassage;
    final elapsed = math.min(
      _answerLimitMs,
      _listening ? _usedMs : _baseSpentMs,
    );
    final canHearAgain =
        examiner?.clipId != null &&
        !_heard &&
        !_examinerPlaying &&
        !_examinerFailed &&
        _plays(examiner!) < _maxExaminerPlays;
    return Column(
      key: const Key('exam-talk'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  item.prompt,
                  style: NocheType.transcript.copyWith(color: NocheColors.text),
                ),
                const SizedBox(height: 12),
                if (prepared || _needsChoice(task))
                  ExamCard(
                    eyebrow: ExamWording.taskUpTo(
                      task.number,
                      ((task.responseSeconds ?? 0) / 60).ceil(),
                    ),
                    title: _needsChoice(task) ? card?.title : task.title,
                    points: points,
                  )
                else if (_examinerFailed && examiner != null)
                  ExamCard(
                    title: ExamWording.recordingDidNotPlay,
                    points: examiner.points,
                  )
                else if (examiner != null)
                  Text(
                    ExamWording.questionsAreHeard,
                    style: NocheType.body.copyWith(color: NocheColors.label),
                  ),
                if (_s.notes.trim().isNotEmpty) ...[
                  const SizedBox(height: 12),
                  ExamCard(eyebrow: ExamWording.yourNotes, text: _s.notes),
                ],
              ],
            ),
          ),
        ),
        DecoratedBox(
          key: const Key('exam-talk-dock'),
          decoration: const BoxDecoration(
            color: NocheColors.panel,
            border: Border(top: BorderSide(color: NocheColors.line, width: 1)),
            borderRadius: BorderRadiusDirectional.only(
              topStart: Radius.circular(24),
              topEnd: Radius.circular(24),
            ),
          ),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: _examinerPlaying
                            ? NocheColors.listening
                            : NocheColors.other,
                        shape: BoxShape.circle,
                      ),
                      alignment: AlignmentDirectional.center,
                      child: NocheIcon(
                        _examinerPlaying ? CheckIcons.ear : NocheIcons.mic,
                        size: 22,
                        color: NocheColors.onAccent,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              _examinerPlaying
                                  ? ExamWording.examinerSpeaking
                                  : ExamWording.listeningToYou,
                              style: NocheType.primarySmall.copyWith(
                                color: NocheColors.text,
                              ),
                            ),
                          ),
                          Text(
                            ExamWording.elapsedOf(
                              formatCheckClock(elapsed ~/ 1000),
                              formatCheckClock((_answerLimitMs / 1000).round()),
                            ),
                            key: const Key('exam-answer-time'),
                            style: NocheType.body.copyWith(
                              color: NocheColors.label,
                            ),
                          ),
                        ],
                      ),
                    ),
                    CheckAudioBars(
                      active: _listening || _examinerPlaying,
                      color: _examinerPlaying
                          ? NocheColors.listening
                          : NocheColors.other,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                NocheProgressBar(
                  value: _answerLimitMs <= 0
                      ? 0
                      : (elapsed / _answerLimitMs).clamp(0.0, 1.0),
                  color: NocheColors.other,
                  trackColor: NocheColors.ground,
                  height: 8,
                ),
                if (_listening && !_heard) ...[
                  const SizedBox(height: 10),
                  Text(
                    ExamWording.nothingHeardYet,
                    key: const Key('exam-nothing-heard'),
                    style: NocheType.body.copyWith(color: NocheColors.label),
                  ),
                ],
                if (canHearAgain)
                  Pressable(
                    key: const Key('exam-hear-again'),
                    onPressed: _hearAgain,
                    semanticLabel: CheckWording.hearOnceMore,
                    builder: (context, _) => ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 44),
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                          CheckWording.hearOnceMore,
                          style: NocheType.button.copyWith(
                            color: NocheColors.text,
                            decoration: TextDecoration.underline,
                            decorationColor: NocheColors.text,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
