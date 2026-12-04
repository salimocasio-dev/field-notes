import 'dart:async';
import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_check/src/logic/check_engine.dart';
import 'package:feature_check/src/logic/check_scoring.dart';
import 'package:feature_check/src/logic/check_store.dart';
import 'package:feature_check/src/motion.dart';
import 'package:feature_check/src/ui/check_runner_chrome.dart';
import 'package:feature_check/src/wording.dart';
import 'package:material_ui/material_ui.dart';

enum _SpeakingPhase { checkingMic, micUnavailable, micTest, run, end }

enum _MicTestState { playing, listening, heard, nothingHeard }

enum _StepKind { choosePassage, chooseOption, prep, listen, record }

final class _SpeakingStep {
  const _SpeakingStep(
    this.kind,
    this.task, {
    this.item,
    this.questionIndex = 0,
    this.totalQuestions = 0,
  });

  final _StepKind kind;
  final CheckTask task;
  final CheckItem? item;
  final int questionIndex;
  final int totalQuestions;
}

typedef _ChoiceItem = ({String id, String? picture, String text});

bool canResumeSpeaking(
  SkillCheckInProgress? existing,
  CheckTest test,
  CheckPaper paper,
) =>
    existing != null &&
    existing.testId == test.id &&
    existing.taskIndex < paper.tasks.length;

Future<bool> unlockSpeakingSoundTest(ClipPlayer clips) async {
  try {
    await clips.unlock();
    return true;
  } catch (_) {
    return false;
  }
}

/// Runs a Speaking [CheckPaper] through microphone gating, sound/recording
/// test, task-by-task prompt choices, prep, audio questions, live speech
/// recognition via [Services.speech], and adaptive early stopping
/// (`Noche-Nivel-Habla.dc.html`).
class SpeakingRunnerScreen extends StatefulWidget {
  const SpeakingRunnerScreen({
    super.key,
    required this.services,
    required this.test,
    required this.paper,
    required this.store,
    required this.soundTestClipId,
    this.soundTestUnlock,
    required this.onLeave,
    required this.onSkillFinished,
    required this.onGoNextSkill,
    required this.onOpenResults,
  });

  final Services services;
  final CheckTest test;
  final CheckPaper paper;
  final CheckStateStore store;
  final String? soundTestClipId;
  final Future<bool>? soundTestUnlock;
  final VoidCallback onLeave;
  final ValueChanged<SkillAttemptOutcome> onSkillFinished;
  final ValueChanged<CheckSkill> onGoNextSkill;
  final VoidCallback onOpenResults;

  @override
  State<SpeakingRunnerScreen> createState() => _SpeakingRunnerScreenState();
}

class _SpeakingRunnerScreenState extends State<SpeakingRunnerScreen> {
  static const _fatalMicErrors = {
    'not-allowed',
    'service-not-allowed',
    'audio-capture',
  };

  late _SpeakingPhase _phase;
  late int _taskIndex;
  late int _stepIndex;
  late int _elapsedSeconds;
  late int _startedAtMs;
  late Map<String, Object?> _answers;
  late Map<String, String> _choices;
  late Map<String, double> _confidences;
  late bool _hasValidResume;

  bool _stoppedEarly = false;
  _MicTestState _micTestState = _MicTestState.listening;

  Timer? _skillTimer;
  Timer? _prepTimer;
  Timer? _recordTimer;
  SpeechTurn? _activeTurn;
  VoidCallback? _closeActiveSheet;

  int _sessionToken = 0;
  int _micCheckToken = 0;
  int _micTestToken = 0;
  int _audioToken = 0;
  int _recordToken = 0;
  int _prepToken = 0;

  int _prepRemainingSeconds = 0;
  int _listenPlays = 0;
  bool _listenPlaying = false;
  bool _listenFailed = false;
  int _recordTotalSeconds = 30;
  int _recordRemainingSeconds = 30;
  String _currentTranscript = '';
  double? _currentConfidence;
  bool _recordNoSpeech = false;
  bool _finishingRecord = false;
  bool _finishingMicTest = false;

  @override
  void initState() {
    super.initState();
    _initSession(soundTestUnlock: widget.soundTestUnlock);
  }

  void _initSession({Future<bool>? soundTestUnlock}) {
    _sessionToken++;
    _finishingRecord = false;
    _finishingMicTest = false;
    final existing = widget.store.inProgressFor(CheckSkill.speaking);
    _hasValidResume = canResumeSpeaking(existing, widget.test, widget.paper);

    if (_hasValidResume) {
      _taskIndex = existing!.taskIndex;
      _elapsedSeconds = existing.elapsedSeconds;
      _startedAtMs = existing.startedAtMs;
      _answers = cloneAnswersMap(existing.answers);
      final savedStep = _answers[checkSpeakingStepKey];
      _stepIndex = savedStep is int ? savedStep : existing.itemIndex;
    } else {
      _taskIndex = 0;
      _stepIndex = 0;
      _elapsedSeconds = 0;
      _startedAtMs = widget.services.clock.nowMs();
      _answers = <String, Object?>{};
    }

    _choices = readStringMap(_answers[checkSpeakingChoicesKey]);
    _confidences = _readDoubleMap(_answers[checkSpeakingConfidencesKey]);
    _syncMapsIntoAnswers();

    if (widget.paper.tasks.isEmpty) {
      _phase = _SpeakingPhase.end;
      return;
    }

    final steps = _stepsForTask(widget.paper.tasks[_taskIndex]);
    _stepIndex = steps.isEmpty ? 0 : _stepIndex.clamp(0, steps.length - 1);
    _phase = _SpeakingPhase.checkingMic;
    unawaited(_checkMicAvailability(soundTestUnlock: soundTestUnlock));
  }

  Map<String, double> _readDoubleMap(Object? raw) {
    if (raw is! Map) return {};
    return {
      for (final e in raw.entries)
        if (e.key is String && e.value is num && (e.value as num).isFinite)
          e.key as String: (e.value as num).toDouble(),
    };
  }

  void _syncMapsIntoAnswers() {
    if (_choices.isNotEmpty) {
      _answers[checkSpeakingChoicesKey] = Map<String, String>.from(_choices);
    }
    if (_confidences.isNotEmpty) {
      _answers[checkSpeakingConfidencesKey] = Map<String, double>.from(
        _confidences,
      );
    }
  }

  List<_SpeakingStep> _stepsForTask(CheckTask task) {
    final steps = <_SpeakingStep>[];
    if (task.choosePromptCount != null &&
        task.choosePromptCount! > 0 &&
        task.passages.length > 1) {
      steps.add(_SpeakingStep(_StepKind.choosePassage, task));
    }
    if (task.prepSeconds != null && task.prepSeconds! > 0) {
      steps.add(_SpeakingStep(_StepKind.prep, task));
    }
    final scored = task.scoredItems;
    for (var i = 0; i < scored.length; i++) {
      final item = scored[i];
      if (item.options.length > 1 && !item.answerKey.isObjective) {
        steps.add(_SpeakingStep(_StepKind.chooseOption, task, item: item));
      }
      if (item.clipId != null && item.clipId!.isNotEmpty) {
        steps.add(
          _SpeakingStep(
            _StepKind.listen,
            task,
            item: item,
            questionIndex: i + 1,
            totalQuestions: scored.length,
          ),
        );
      }
      steps.add(
        _SpeakingStep(
          _StepKind.record,
          task,
          item: item,
          questionIndex: i + 1,
          totalQuestions: scored.length,
        ),
      );
    }
    return steps;
  }

  @override
  void didUpdateWidget(SpeakingRunnerScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.paper.id != widget.paper.id ||
        oldWidget.test.id != widget.test.id) {
      _closeActiveSheet = null;
      _stopAllActivity();
      _stoppedEarly = false;
      _initSession();
    }
  }

  @override
  void dispose() {
    _closeActiveSheet = null;
    if (_phase == _SpeakingPhase.run) _persistProgress();
    _stopAllActivity(fromDispose: true);
    super.dispose();
  }

  bool _isLivePhase(
    int session,
    int token,
    int activeToken,
    _SpeakingPhase p,
  ) =>
      mounted &&
      session == _sessionToken &&
      token == activeToken &&
      _phase == p;

  void _stopAllActivity({bool fromDispose = false}) {
    _micCheckToken++;
    _skillTimer?.cancel();
    _skillTimer = null;
    _cancelStepActivity(stopClipPlayer: !fromDispose);
    if (fromDispose) unawaited(widget.services.clips.stop());
  }

  void _cancelStepActivity({bool stopClipPlayer = true}) {
    _prepToken++;
    _audioToken++;
    _recordToken++;
    _micTestToken++;
    _finishingRecord = false;
    _finishingMicTest = false;
    _prepTimer?.cancel();
    _prepTimer = null;
    _recordTimer?.cancel();
    _recordTimer = null;
    final turn = _activeTurn;
    _activeTurn = null;
    turn?.cancel();
    if (stopClipPlayer) unawaited(widget.services.clips.stop());
  }

  Future<void> _checkMicAvailability({Future<bool>? soundTestUnlock}) async {
    final session = _sessionToken;
    final token = ++_micCheckToken;
    if (mounted) setState(() => _phase = _SpeakingPhase.checkingMic);
    final available = await widget.services.speech.available();
    if (!mounted || session != _sessionToken || token != _micCheckToken) return;
    if (!available) {
      setState(() => _phase = _SpeakingPhase.micUnavailable);
      return;
    }
    if (_hasValidResume) {
      setState(() => _phase = _SpeakingPhase.run);
      _startSkillTimer();
      _enterCurrentStep();
    } else {
      setState(() => _phase = _SpeakingPhase.micTest);
      unawaited(_runMicTest(soundTestUnlock: soundTestUnlock));
    }
  }

  void _retryMicAvailability() {
    final clipId = widget.soundTestClipId;
    final unlock = !_hasValidResume && clipId != null && clipId.isNotEmpty
        ? unlockSpeakingSoundTest(widget.services.clips)
        : null;
    unawaited(_checkMicAvailability(soundTestUnlock: unlock));
  }

  Timer? _startCountdown(
    int token,
    int Function() getActiveToken,
    int Function() getRemaining,
    VoidCallback onTick,
    VoidCallback onExpired,
  ) {
    return Timer.periodic(CheckMotion.timerTick, (_) {
      if (!mounted ||
          token != getActiveToken() ||
          _phase != _SpeakingPhase.run) {
        return;
      }
      if (getRemaining() <= 1) {
        onExpired();
      } else {
        setState(onTick);
      }
    });
  }

  SpeechTurn _beginSpeechTurn(Duration limit) {
    final oldTurn = _activeTurn;
    _activeTurn = null;
    oldTurn?.cancel();
    final turn = widget.services.speech.listen(
      locale: widget.services.course.language.recognitionLocale,
      limit: limit,
    );
    _activeTurn = turn;
    return turn;
  }

  Future<void> _runMicTest({Future<bool>? soundTestUnlock}) async {
    _cancelStepActivity(stopClipPlayer: false);
    final token = ++_micTestToken;
    final session = _sessionToken;
    bool isLive() =>
        _isLivePhase(session, token, _micTestToken, _SpeakingPhase.micTest);

    final clipId = widget.soundTestClipId;
    if (clipId != null && clipId.isNotEmpty) {
      setState(() => _micTestState = _MicTestState.playing);
      final clips = widget.services.clips;
      try {
        final unlocked =
            await (soundTestUnlock ?? unlockSpeakingSoundTest(clips));
        if (!isLive()) return;
        if (unlocked) {
          final failed = await clips.preload([clipId]);
          if (!isLive()) return;
          if (failed.isEmpty) await clips.play(clipId);
        }
      } catch (_) {
        // A speaker test failure should still allow a microphone check.
      }
      if (!isLive()) return;
    }

    setState(() => _micTestState = _MicTestState.listening);
    final turn = _beginSpeechTurn(CheckMotion.micTestLimit);
    unawaited(_handleMicTestTurn(turn, token, session));
  }

  void _applyMicTestResult(SpeechResult? res) {
    if (res != null && _fatalMicErrors.contains(res.error)) {
      setState(() => _phase = _SpeakingPhase.micUnavailable);
    } else if (res != null && res.alternatives.isNotEmpty) {
      setState(() => _micTestState = _MicTestState.heard);
    } else {
      setState(() => _micTestState = _MicTestState.nothingHeard);
    }
  }

  Future<void> _handleMicTestTurn(
    SpeechTurn turn,
    int token,
    int session,
  ) async {
    final res = await turn.result;
    if (!_isLivePhase(session, token, _micTestToken, _SpeakingPhase.micTest)) {
      return;
    }
    if (identical(_activeTurn, turn)) _activeTurn = null;
    _applyMicTestResult(res);
  }

  Future<SpeechResult?> _awaitTurnResult(SpeechTurn turn) async {
    try {
      return await turn.result
          .then<SpeechResult?>((res) => res)
          .timeout(CheckMotion.speechFinishGrace, onTimeout: () => null);
    } catch (_) {
      return null;
    }
  }

  Future<void> _finishMicTestEarly() async {
    if (_finishingMicTest ||
        !mounted ||
        _phase != _SpeakingPhase.micTest ||
        _micTestState != _MicTestState.listening) {
      return;
    }
    final turn = _activeTurn;
    _activeTurn = null;
    if (turn == null) {
      _micTestToken++;
      setState(() => _micTestState = _MicTestState.nothingHeard);
      return;
    }

    setState(() => _finishingMicTest = true);
    final session = _sessionToken;
    final token = _micTestToken;
    turn.cancel();
    final res = await _awaitTurnResult(turn);
    if (!_isLivePhase(session, token, _micTestToken, _SpeakingPhase.micTest)) {
      _finishingMicTest = false;
      return;
    }
    _micTestToken++;
    _finishingMicTest = false;
    _applyMicTestResult(res);
  }

  void _startFromMicTest() {
    if (_micTestState != _MicTestState.heard) return;
    _cancelStepActivity(stopClipPlayer: true);
    setState(() {
      _phase = _SpeakingPhase.run;
      _hasValidResume = true;
      _taskIndex = 0;
      _stepIndex = 0;
      _answers[checkSpeakingStepKey] = 0;
    });
    _persistProgress();
    _startSkillTimer();
    _enterCurrentStep();
  }

  void _startSkillTimer() {
    _skillTimer?.cancel();
    _skillTimer = Timer.periodic(CheckMotion.timerTick, (_) {
      if (!mounted || _phase != _SpeakingPhase.run) return;
      setState(() => _elapsedSeconds++);
      if (_elapsedSeconds >= widget.paper.timeLimitSeconds) {
        _handleTimeExpired();
      }
    });
  }

  void _persistProgress() {
    _answers[checkSpeakingStepKey] = _stepIndex;
    _syncMapsIntoAnswers();
    widget.store.saveInProgress(
      SkillCheckInProgress(
        skill: CheckSkill.speaking,
        testId: widget.test.id,
        taskIndex: _taskIndex,
        itemIndex: _stepIndex,
        answers: _answers,
        elapsedSeconds: _elapsedSeconds,
        startedAtMs: _startedAtMs,
        updatedAtMs: widget.services.clock.nowMs(),
      ),
    );
  }

  void _enterCurrentStep() {
    if (!mounted || _phase != _SpeakingPhase.run) return;
    _cancelStepActivity(stopClipPlayer: true);
    if (_taskIndex < 0 || _taskIndex >= widget.paper.tasks.length) return;
    final steps = _stepsForTask(widget.paper.tasks[_taskIndex]);
    if (steps.isEmpty || _stepIndex >= steps.length) {
      _completeCurrentTask();
      return;
    }

    final step = steps[_stepIndex];
    switch (step.kind) {
      case _StepKind.choosePassage || _StepKind.chooseOption:
        break;
      case _StepKind.prep:
        final token = ++_prepToken;
        setState(() => _prepRemainingSeconds = step.task.prepSeconds ?? 15);
        _prepTimer = _startCountdown(
          token,
          () => _prepToken,
          () => _prepRemainingSeconds,
          () => _prepRemainingSeconds--,
          () {
            _prepTimer?.cancel();
            _prepTimer = null;
            _advanceStep();
          },
        );
      case _StepKind.listen:
        setState(() {
          _listenPlays = 0;
          _listenPlaying = false;
          _listenFailed = false;
        });
        unawaited(_playListenStepClip(step));
      case _StepKind.record:
        final item = step.item!;
        final responseSeconds = step.task.responseSeconds ?? 30;
        final token = ++_recordToken;
        setState(() {
          _recordTotalSeconds = responseSeconds;
          _recordRemainingSeconds = responseSeconds;
          _currentTranscript = '';
          _currentConfidence = null;
          _recordNoSpeech = false;
        });
        _startRecordingTurn(item, responseSeconds, token);
        _startRecordTimer(item, token);
    }
  }

  Future<void> _playListenStepClip(_SpeakingStep step) async {
    final clipId = step.item?.clipId;
    if (clipId == null || clipId.isEmpty) return;
    final session = _sessionToken;
    final token = ++_audioToken;
    setState(() {
      _listenPlaying = true;
      _listenFailed = false;
    });

    final failed = await widget.services.clips.preload([clipId]);
    if (!_isLivePhase(session, token, _audioToken, _SpeakingPhase.run)) return;
    final ok = failed.isEmpty && await widget.services.clips.play(clipId);
    if (!_isLivePhase(session, token, _audioToken, _SpeakingPhase.run)) return;
    setState(() {
      _listenPlaying = false;
      _listenFailed = !ok;
      if (ok) _listenPlays++;
    });
  }

  void _startRecordingTurn(CheckItem item, int responseSeconds, int token) {
    final session = _sessionToken;
    final turn = _beginSpeechTurn(CheckMotion.seconds(responseSeconds));
    unawaited(_handleRecordTurn(turn, item, token, session));
  }

  void _startRecordTimer(CheckItem item, int token) {
    _recordTimer?.cancel();
    _recordTimer = _startCountdown(
      token,
      () => _recordToken,
      () => _recordRemainingSeconds,
      () => _recordRemainingSeconds--,
      () => unawaited(_finishRecordStep(item, fromTimer: true)),
    );
  }

  void _retryMicDuringRecord(CheckItem item) {
    if (_finishingRecord || _phase != _SpeakingPhase.run) return;
    final token = ++_recordToken;
    setState(() => _recordNoSpeech = false);
    _startRecordingTurn(item, math.max(1, _recordRemainingSeconds), token);
    _startRecordTimer(item, token);
  }

  void _enterFatalMicGate() {
    _recordTimer?.cancel();
    _recordTimer = null;
    _skillTimer?.cancel();
    _skillTimer = null;
    _persistProgress();
    _finishingRecord = false;
    setState(() => _phase = _SpeakingPhase.micUnavailable);
  }

  Future<void> _handleRecordTurn(
    SpeechTurn turn,
    CheckItem item,
    int token,
    int session,
  ) async {
    final res = await turn.result;
    if (!_isLivePhase(session, token, _recordToken, _SpeakingPhase.run)) return;
    if (identical(_activeTurn, turn)) _activeTurn = null;
    if (_fatalMicErrors.contains(res.error)) {
      _enterFatalMicGate();
      return;
    }
    if (res.alternatives.isNotEmpty) {
      setState(() {
        _currentTranscript = res.topGuess ?? '';
        _currentConfidence = res.confidence;
        _recordNoSpeech = false;
      });
    } else if (res.error == 'no-speech') {
      setState(() => _recordNoSpeech = true);
    }
  }

  Future<void> _finishRecordStep(
    CheckItem item, {
    bool fromTimer = false,
  }) async {
    if (_finishingRecord || !mounted || _phase != _SpeakingPhase.run) return;
    setState(() => _finishingRecord = true);
    _recordTimer?.cancel();
    _recordTimer = null;

    final session = _sessionToken;
    final token = _recordToken;
    final turn = _activeTurn;
    _activeTurn = null;

    if (turn != null) {
      if (_currentTranscript.isEmpty) {
        if (!fromTimer) turn.cancel();
        var res = await _awaitTurnResult(turn);
        if (fromTimer &&
            res == null &&
            _isLivePhase(session, token, _recordToken, _SpeakingPhase.run)) {
          turn.cancel();
          res = await _awaitTurnResult(turn);
        }
        if (!_isLivePhase(session, token, _recordToken, _SpeakingPhase.run)) {
          _finishingRecord = false;
          return;
        }
        if (res != null) {
          if (_fatalMicErrors.contains(res.error)) {
            _enterFatalMicGate();
            return;
          }
          if (res.alternatives.isNotEmpty) {
            _currentTranscript = res.topGuess ?? '';
            _currentConfidence = res.confidence;
          }
        }
      } else {
        turn.cancel();
      }
    }

    _recordToken++;
    _finishingRecord = false;
    _answers[item.id] = _currentTranscript;
    if (_currentConfidence != null) {
      _confidences[item.id] = _currentConfidence!;
      _answers[checkSpeakingConfidencesKey] = Map<String, double>.from(
        _confidences,
      );
    }
    _advanceStep();
  }

  void _advanceStep() {
    if (!mounted || _phase != _SpeakingPhase.run) return;
    _cancelStepActivity(stopClipPlayer: true);
    final steps = _stepsForTask(widget.paper.tasks[_taskIndex]);
    if (_stepIndex + 1 < steps.length) {
      setState(() => _stepIndex++);
      _persistProgress();
      _enterCurrentStep();
      return;
    }
    _completeCurrentTask();
  }

  void _completeCurrentTask() {
    final task = widget.paper.tasks[_taskIndex];
    final taskScore = scoreSpeakingTask(
      task,
      answers: _answers,
      confidences: _confidences,
      language: widget.services.course.language,
      selectedPassage: _selectedPassageFor(task),
    );
    if (taskScore.shouldStopEarly ||
        _taskIndex >= widget.paper.tasks.length - 1) {
      _finishSpeaking(
        completedUpToTaskIndex: _taskIndex,
        stoppedEarly: taskScore.shouldStopEarly,
      );
      return;
    }
    setState(() {
      _taskIndex++;
      _stepIndex = 0;
    });
    _persistProgress();
    _enterCurrentStep();
  }

  void _handleTimeExpired() {
    if (!mounted || _phase != _SpeakingPhase.run) return;
    final closeSheet = _closeActiveSheet;
    _closeActiveSheet = null;
    closeSheet?.call();
    _finishSpeaking(completedUpToTaskIndex: _taskIndex, stoppedEarly: false);
  }

  void _finishSpeaking({
    required int completedUpToTaskIndex,
    required bool stoppedEarly,
  }) {
    _stopAllActivity();
    final result = scoreSpeakingPaper(
      widget.paper,
      answers: _answers,
      confidences: _confidences,
      selectedPassageByTaskId: {
        for (final task in widget.paper.tasks)
          if (_choices[task.id] != null) task.id: _choices[task.id]!,
      },
      completedUpToTaskIndex: completedUpToTaskIndex,
      language: widget.services.course.language,
      completedAtMs: widget.services.clock.nowMs(),
      testId: widget.test.id,
    );
    final outcome = widget.store.saveResult(result);
    widget.onSkillFinished(outcome);
    if (!mounted) return;
    setState(() {
      _stoppedEarly = stoppedEarly;
      _phase = _SpeakingPhase.end;
    });
  }

  void _leaveAndSave() {
    if (!mounted) return;
    _stopAllActivity();
    if (_phase == _SpeakingPhase.run) _persistProgress();
    widget.onLeave();
  }

  void _openLeaveSheet() {
    showCheckLeaveSheet(
      context: context,
      skill: CheckSkill.speaking,
      onLeaveConfirm: _leaveAndSave,
      onActiveSheetChanged: (close) => _closeActiveSheet = close,
      currentActiveSheet: () => _closeActiveSheet,
    );
  }

  CheckPassage? _selectedPassageFor(CheckTask task, {CheckItem? item}) {
    if (item?.passageId != null) {
      return task.passages.where((p) => p.id == item!.passageId).firstOrNull;
    }
    if (task.passages.isEmpty) return null;
    final chosenId = _choices[task.id];
    if (chosenId != null) {
      return task.passages.where((p) => p.id == chosenId).firstOrNull;
    }
    if (task.choosePromptCount == null || task.choosePromptCount == 0) {
      return task.passages.first;
    }
    return null;
  }

  CheckOption? _selectedOptionFor(CheckItem item) {
    final chosenId = _choices[item.id];
    if (chosenId == null) return null;
    return item.options.where((o) => o.id == chosenId).firstOrNull;
  }

  Widget _circleIcon(
    double size,
    Color bg,
    Widget child, {
    bool bordered = false,
  }) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: bg,
        shape: BoxShape.circle,
        border: bordered ? Border.all(color: NocheColors.line, width: 1) : null,
      ),
      alignment: AlignmentDirectional.center,
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final skillName = CheckWording.skillName(CheckSkill.speaking);
    final totalTasks = math.max(1, widget.paper.tasks.length);
    final displayedTaskNumber = (_taskIndex + 1).clamp(1, totalTasks);
    final inIntro =
        _phase == _SpeakingPhase.checkingMic ||
        _phase == _SpeakingPhase.micUnavailable ||
        _phase == _SpeakingPhase.micTest;

    return CheckRunnerScaffold(
      skillUpper: skillName.toUpperCase(),
      subtitle: inIntro
          ? CheckWording.speakingTestSubtitle
          : CheckWording.taskOf(displayedTaskNumber, totalTasks),
      clock: formatCheckClock(widget.paper.timeLimitSeconds - _elapsedSeconds),
      totalTasks: totalTasks,
      currentTask: inIntro ? 0 : displayedTaskNumber,
      onClose: () {
        if (_phase == _SpeakingPhase.run) {
          _openLeaveSheet();
        } else {
          _stopAllActivity();
          widget.onLeave();
        }
      },
      child: switch (_phase) {
        _SpeakingPhase.checkingMic => Center(
          child: Padding(
            padding: const EdgeInsetsDirectional.all(24),
            child: Text(
              CheckWording.checkingMicrophone,
              textAlign: TextAlign.center,
              style: NocheType.lessonPrompt.copyWith(color: NocheColors.label),
            ),
          ),
        ),
        _SpeakingPhase.micUnavailable => _buildMicUnavailableView(),
        _SpeakingPhase.micTest => _buildMicTestView(),
        _SpeakingPhase.run => _buildRunView(),
        _SpeakingPhase.end => _buildEndView(),
      },
    );
  }

  Widget _buildMicUnavailableView() {
    return CheckScrollFooterLayout(
      key: const Key('speaking-mic-unavailable'),
      padding: const EdgeInsetsDirectional.fromSTEB(16, 36, 16, 16),
      crossAxisAlignment: CrossAxisAlignment.start,
      footer: CheckPinnedLinkFooter(
        primaryLabel: CheckWording.checkMicAgain,
        primaryKey: const Key('speaking-mic-retry'),
        onPrimaryPressed: _retryMicAvailability,
        quietLabel: CheckWording.backToLevelCheck,
        quietKey: const Key('speaking-mic-back'),
        onQuietPressed: () {
          _stopAllActivity();
          widget.onLeave();
        },
      ),
      children: [
        _circleIcon(
          64,
          NocheColors.panel,
          NocheIcon(NocheIcons.mic, size: 28, color: NocheColors.other),
          bordered: true,
        ),
        const SizedBox(height: 20),
        Text(
          CheckWording.micNeededTitle,
          style: NocheType.placeTitle.copyWith(color: NocheColors.text),
        ),
        const SizedBox(height: 12),
        Text(
          CheckWording.micNeededBody,
          style: NocheType.lessonPrompt.copyWith(color: NocheColors.label),
        ),
      ],
    );
  }

  Widget _liveStatusColumn(String title, String subtitle, TextStyle subStyle) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(
              title,
              style: NocheType.primarySmall.copyWith(color: NocheColors.text),
            ),
          ),
          const SizedBox(height: 2),
          Text(subtitle, style: subStyle),
        ],
      ),
    );
  }

  Widget _buildMicTestView() {
    final (bodyText, statusText) = switch (_micTestState) {
      _MicTestState.playing => (
        CheckWording.speakingMicTestBodyPlaying,
        CheckWording.speakingTestStatusPlaying,
      ),
      _MicTestState.listening => (
        CheckWording.speakingMicTestBodyListening,
        CheckWording.speakingTestStatusListening,
      ),
      _MicTestState.heard => (
        CheckWording.speakingMicTestBodyHeard,
        CheckWording.speakingTestStatusHeard,
      ),
      _MicTestState.nothingHeard => (
        CheckWording.speakingMicTestBodyNothing,
        CheckWording.speakingTestStatusNothing,
      ),
    };

    return CheckScrollFooterLayout(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 24, 16, 16),
      crossAxisAlignment: CrossAxisAlignment.start,
      footer: switch (_micTestState) {
        _MicTestState.playing => const SizedBox.shrink(),
        _MicTestState.listening => CheckPinnedPrimaryFooter(
          buttonKey: const Key('speaking-test-finish-rec'),
          label: CheckWording.finishRecording,
          onPressed: _finishingMicTest
              ? null
              : () => unawaited(_finishMicTestEarly()),
        ),
        _MicTestState.heard => CheckPinnedLinkFooter(
          primaryLabel: CheckWording.startSpeaking,
          primaryKey: const Key('speaking-test-start'),
          onPrimaryPressed: _startFromMicTest,
          quietLabel: CheckWording.recordTestAgain,
          quietKey: const Key('speaking-test-redo'),
          onQuietPressed: () => unawaited(_runMicTest()),
        ),
        _MicTestState.nothingHeard => CheckPinnedLinkFooter(
          primaryLabel: CheckWording.recordTestAgain,
          primaryKey: const Key('speaking-test-redo'),
          onPrimaryPressed: () => unawaited(_runMicTest()),
          quietLabel: CheckWording.backToLevelCheck,
          quietKey: const Key('speaking-mic-back'),
          onQuietPressed: () {
            _stopAllActivity();
            widget.onLeave();
          },
        ),
      },
      children: [
        Text(
          CheckWording.speakingMicTestTitle,
          style: NocheType.placeTitle.copyWith(color: NocheColors.text),
        ),
        const SizedBox(height: 10),
        Text(
          bodyText,
          style: NocheType.lessonPrompt.copyWith(color: NocheColors.text),
        ),
        const SizedBox(height: 20),
        NocheCard(
          child: Row(
            children: [
              CheckAudioBars(
                active:
                    _micTestState == _MicTestState.playing ||
                    _micTestState == _MicTestState.listening,
              ),
              const SizedBox(width: 14),
              _liveStatusColumn(
                statusText,
                CheckWording.notScored,
                NocheType.bodySmall.copyWith(color: NocheColors.label),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        for (final bullet in const [
          CheckWording.speakingTestBullet1,
          CheckWording.speakingTestBullet2,
          CheckWording.speakingTestBullet3,
        ]) ...[const SizedBox(height: 6), CheckBulletLine(bullet)],
      ],
    );
  }

  Widget _buildRunView() {
    final steps = _stepsForTask(widget.paper.tasks[_taskIndex]);
    if (steps.isEmpty) return const SizedBox.shrink();
    final step = steps[_stepIndex.clamp(0, steps.length - 1)];

    return switch (step.kind) {
      _StepKind.choosePassage => _buildChoiceStep(
        step.task.id,
        step.task.instructions,
        [
          for (final p in step.task.passages)
            (
              id: p.id,
              picture: p.picture,
              text: _choicePassageText(step.task, p),
            ),
        ],
      ),
      _StepKind.chooseOption => _buildChoiceStep(
        step.item!.id,
        step.item!.prompt.isNotEmpty
            ? step.item!.prompt
            : step.task.instructions,
        [
          for (final o in step.item!.options)
            (id: o.id, picture: o.picture, text: o.text ?? o.label ?? ''),
        ],
      ),
      _StepKind.prep => _buildPrepStep(step.task),
      _StepKind.listen => _buildListenStep(step),
      _StepKind.record => _buildRecordStep(step),
    };
  }

  Widget _buildChoiceStep(
    String choiceKey,
    String prompt,
    List<_ChoiceItem> items,
  ) {
    final chosenId = _choices[choiceKey];
    final hasSelection = items.any((c) => c.id == chosenId);

    return CheckScrollFooterLayout(
      footer: CheckPinnedPrimaryFooter(
        buttonKey: const Key('speaking-choice-continue'),
        label: CheckWording.continueLabel,
        onPressed: hasSelection ? _advanceStep : null,
      ),
      children: [
        Text(
          prompt,
          style: NocheType.transcript.copyWith(color: NocheColors.text),
        ),
        const SizedBox(height: 14),
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          CheckChoiceCard(
            key: Key('speaking-choice-$i'),
            label: CheckWording.promptChoiceLabel(i + 1),
            selected: chosenId == items[i].id,
            picture: items[i].picture,
            text: items[i].text,
            pictureSource: widget.services.pictures,
            course: widget.services.course,
            onTap: () {
              setState(() => _choices[choiceKey] = items[i].id);
              _persistProgress();
            },
          ),
        ],
      ],
    );
  }

  String _choicePassageText(CheckTask task, CheckPassage passage) {
    final title = passage.title?.trim() ?? '';
    final text = passage.text?.trim() ?? '';
    if (title.isNotEmpty) {
      if (text.isNotEmpty &&
          (task.prepSeconds == null || task.prepSeconds == 0)) {
        return '$title\n$text';
      }
      return title;
    }
    return text;
  }

  Widget _buildPrepStep(CheckTask task) {
    final passage = _selectedPassageFor(task);
    return CheckScrollFooterLayout(
      footer: CheckPinnedPrimaryFooter(
        buttonKey: const Key('speaking-prep-continue'),
        label: task.scoredItems.length <= 1
            ? CheckWording.startRecording
            : CheckWording.continueLabel,
        onPressed: () {
          _prepTimer?.cancel();
          _prepTimer = null;
          _advanceStep();
        },
      ),
      children: [
        Text(
          task.instructions,
          style: NocheType.transcript.copyWith(color: NocheColors.text),
        ),
        const SizedBox(height: 10),
        Text(
          CheckWording.timeRemainingShort(_prepRemainingSeconds),
          style: NocheType.bodySmall.copyWith(color: NocheColors.label),
        ),
        if (passage != null) ...[
          const SizedBox(height: 12),
          CheckContextCard(
            passage: passage,
            pictureSource: widget.services.pictures,
            course: widget.services.course,
          ),
        ],
      ],
    );
  }

  Widget _buildListenStep(_SpeakingStep step) {
    final maxPlays = step.task.maxPlays > 0 ? step.task.maxPlays : 2;
    final canAnswer = !_listenPlaying && !_listenFailed;
    final canHearAgain = canAnswer && _listenPlays < maxPlays;

    final (statusText, helpText) = _listenFailed
        ? (CheckWording.audioFailedTitle, CheckWording.audioFailedSub)
        : (_listenPlaying
              ? (
                  CheckWording.listenToQuestion,
                  CheckWording.spokenNotWrittenHelp,
                )
              : (
                  CheckWording.endOfQuestion,
                  _listenPlays >= maxPlays
                      ? CheckWording.heardTwiceAnswerReady
                      : CheckWording.answerOrHearOnceMore,
                ));

    return CheckScrollFooterLayout(
      footer: CheckPinnedFooter(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            NochePrimaryButton(
              key: const Key('speaking-answer-now'),
              label: CheckWording.answerNow,
              small: true,
              onPressed: canAnswer ? _advanceStep : null,
            ),
            const SizedBox(height: 10),
            NocheOutlineButton(
              key: const Key('speaking-hear-again'),
              label: _listenPlays >= maxPlays
                  ? CheckWording.heardTwice
                  : CheckWording.hearOnceMore,
              onPressed: canHearAgain
                  ? () => unawaited(_playListenStepClip(step))
                  : null,
            ),
          ],
        ),
      ),
      children: [
        Text(
          CheckWording.questionOf(
            step.questionIndex,
            step.totalQuestions,
          ).toUpperCase(),
          style: NocheType.label.copyWith(color: NocheColors.label),
        ),
        const SizedBox(height: 36),
        Center(
          child: _circleIcon(
            120,
            NocheColors.panel,
            CheckAudioBars(active: _listenPlaying, scale: 1.8),
            bordered: true,
          ),
        ),
        const SizedBox(height: 20),
        Semantics(
          liveRegion: true,
          child: Text(
            statusText,
            textAlign: TextAlign.center,
            style: NocheType.cardTitle.copyWith(color: NocheColors.text),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          helpText,
          textAlign: TextAlign.center,
          style: NocheType.body.copyWith(color: NocheColors.label),
        ),
        if (_listenFailed) ...[
          const SizedBox(height: 16),
          NocheOutlineButton(
            key: const Key('speaking-audio-retry'),
            label: CheckWording.audioTryAgain,
            onPressed: () => unawaited(_playListenStepClip(step)),
          ),
        ],
      ],
    );
  }

  Widget _buildRecordStep(_SpeakingStep step) {
    final task = step.task;
    final item = step.item!;
    final chosenOption = _selectedOptionFor(item);
    final passage = _selectedPassageFor(task, item: item);
    final hasClip = item.clipId != null && item.clipId!.isNotEmpty;
    final instructionText = hasClip
        ? CheckWording.answerQuestionNumber(step.questionIndex)
        : (item.prompt.isNotEmpty && (chosenOption != null || passage != null)
              ? item.prompt
              : task.instructions);

    final progressValue = _recordTotalSeconds <= 0
        ? 0.0
        : (_recordRemainingSeconds / _recordTotalSeconds).clamp(0.0, 1.0);
    final hasPic = item.picture != null && item.picture!.isNotEmpty;
    final showContext =
        chosenOption != null ||
        passage != null ||
        hasPic ||
        (!hasClip && item.prompt.isNotEmpty);

    return CheckScrollFooterLayout(
      footer: DecoratedBox(
        key: const Key('speaking-recording-dock'),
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
                  _circleIcon(
                    44,
                    NocheColors.other,
                    NocheIcon(
                      NocheIcons.mic,
                      size: 22,
                      color: NocheColors.onAccent,
                    ),
                  ),
                  const SizedBox(width: 12),
                  _liveStatusColumn(
                    _recordNoSpeech
                        ? CheckWording.nothingHeardTryAgain
                        : CheckWording.recordingYourAnswer,
                    CheckWording.timeRemainingShort(_recordRemainingSeconds),
                    NocheType.body.copyWith(color: NocheColors.label),
                  ),
                  const SizedBox(width: 8),
                  CheckAudioBars(
                    active: !_recordNoSpeech,
                    color: NocheColors.other,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              NocheProgressBar(
                value: progressValue,
                color: NocheColors.other,
                trackColor: NocheColors.ground,
                height: 8,
              ),
              if (_recordNoSpeech) ...[
                const SizedBox(height: 10),
                NocheOutlineButton(
                  key: const Key('speaking-retry-mic'),
                  label: CheckWording.trySpeakingAgain,
                  onPressed: _finishingRecord
                      ? null
                      : () => _retryMicDuringRecord(item),
                ),
              ],
              const SizedBox(height: 12),
              NochePrimaryButton(
                key: const Key('speaking-finish-answer'),
                label: CheckWording.finishAnswer,
                small: true,
                onPressed: _finishingRecord
                    ? null
                    : () =>
                          unawaited(_finishRecordStep(item, fromTimer: false)),
              ),
            ],
          ),
        ),
      ),
      children: [
        Text(
          instructionText,
          style: NocheType.transcript.copyWith(color: NocheColors.text),
        ),
        if (showContext) ...[
          const SizedBox(height: 12),
          CheckContextCard(
            option: chosenOption,
            passage: chosenOption == null ? passage : null,
            picture: chosenOption == null && passage == null && hasPic
                ? item.picture
                : null,
            text: chosenOption == null && passage == null && !hasPic && !hasClip
                ? item.prompt
                : null,
            pictureSource: widget.services.pictures,
            course: widget.services.course,
          ),
        ],
      ],
    );
  }

  Widget _buildEndView() {
    final skillLower = CheckWording.skillName(CheckSkill.speaking)
        .toLowerCase();
    final allDone = widget.store.results.length == CheckSkill.values.length;
    return CheckSkillEndView(
      test: widget.test,
      store: widget.store,
      skill: CheckSkill.speaking,
      title: _stoppedEarly
          ? CheckWording.enoughSkillTitle(skillLower)
          : CheckWording.allSkillTitle(skillLower),
      body: _stoppedEarly
          ? CheckWording.stoppedEarlyBody
          : (allDone
                ? CheckWording.speakingSavedAllDoneBody
                : CheckWording.speakingSavedWaitBody),
      onLeave: widget.onLeave,
      onGoNextSkill: widget.onGoNextSkill,
      onOpenResults: widget.onOpenResults,
    );
  }
}
