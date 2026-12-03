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

enum _MicTestState { listening, heard, nothingHeard }

sealed class _SpeakingStep {
  const _SpeakingStep();
}

final class _ChoosePassageStep extends _SpeakingStep {
  const _ChoosePassageStep(this.task);
  final CheckTask task;
}

final class _PrepStep extends _SpeakingStep {
  const _PrepStep(this.task);
  final CheckTask task;
}

final class _ChooseOptionStep extends _SpeakingStep {
  const _ChooseOptionStep(this.task, this.item);
  final CheckTask task;
  final CheckItem item;
}

final class _ListenStep extends _SpeakingStep {
  const _ListenStep(
    this.task,
    this.item, {
    required this.questionIndex,
    required this.totalQuestions,
  });

  final CheckTask task;
  final CheckItem item;
  final int questionIndex;
  final int totalQuestions;
}

final class _RecordStep extends _SpeakingStep {
  const _RecordStep(
    this.task,
    this.item, {
    required this.questionIndex,
    required this.totalQuestions,
  });

  final CheckTask task;
  final CheckItem item;
  final int questionIndex;
  final int totalQuestions;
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
    required this.onLeave,
    required this.onSkillFinished,
    required this.onGoNextSkill,
    required this.onOpenResults,
  });

  final Services services;
  final CheckTest test;
  final CheckPaper paper;
  final CheckStateStore store;
  final VoidCallback onLeave;
  final ValueChanged<SkillAttemptOutcome> onSkillFinished;
  final ValueChanged<CheckSkill> onGoNextSkill;
  final VoidCallback onOpenResults;

  @override
  State<SpeakingRunnerScreen> createState() => _SpeakingRunnerScreenState();
}

class _SpeakingRunnerScreenState extends State<SpeakingRunnerScreen> {
  static const Set<String> _fatalMicErrors = {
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
    _initSession();
  }

  void _initSession() {
    _sessionToken++;
    _finishingRecord = false;
    _finishingMicTest = false;
    final existing = widget.store.inProgressFor(CheckSkill.speaking);
    _hasValidResume =
        existing != null &&
        existing.testId == widget.test.id &&
        existing.taskIndex < widget.paper.tasks.length;

    if (_hasValidResume) {
      _taskIndex = existing!.taskIndex;
      _elapsedSeconds = existing.elapsedSeconds;
      _startedAtMs = existing.startedAtMs;
      _answers = _cloneAnswersMap(existing.answers);
      final savedStep = _answers[checkSpeakingStepKey];
      _stepIndex = savedStep is int ? savedStep : existing.itemIndex;
    } else {
      _taskIndex = 0;
      _stepIndex = 0;
      _elapsedSeconds = 0;
      _startedAtMs = widget.services.clock.nowMs();
      _answers = <String, Object?>{};
    }

    _choices = _readStringMap(_answers[checkSpeakingChoicesKey]);
    if (_choices.isNotEmpty) {
      _answers[checkSpeakingChoicesKey] = Map<String, String>.from(_choices);
    }
    _confidences = _readDoubleMap(_answers[checkSpeakingConfidencesKey]);
    if (_confidences.isNotEmpty) {
      _answers[checkSpeakingConfidencesKey] = Map<String, double>.from(
        _confidences,
      );
    }

    if (widget.paper.tasks.isEmpty) {
      _phase = _SpeakingPhase.end;
      return;
    }

    final steps = _stepsForTask(widget.paper.tasks[_taskIndex]);
    if (steps.isEmpty) {
      _stepIndex = 0;
    } else {
      _stepIndex = _stepIndex.clamp(0, steps.length - 1);
    }

    _phase = _SpeakingPhase.checkingMic;
    unawaited(_checkMicAvailability());
  }

  Map<String, Object?> _cloneAnswersMap(Map<String, Object?> source) {
    final copy = <String, Object?>{};
    for (final entry in source.entries) {
      final value = entry.value;
      if (value is List) {
        copy[entry.key] = List<Object?>.from(value);
      } else if (value is Map) {
        copy[entry.key] = Map<String, Object?>.from(value);
      } else {
        copy[entry.key] = value;
      }
    }
    return copy;
  }

  Map<String, String> _readStringMap(Object? raw) {
    final result = <String, String>{};
    if (raw is Map) {
      for (final entry in raw.entries) {
        final key = entry.key;
        final value = entry.value;
        if (key is String && value is String && value.isNotEmpty) {
          result[key] = value;
        }
      }
    }
    return result;
  }

  Map<String, double> _readDoubleMap(Object? raw) {
    final result = <String, double>{};
    if (raw is Map) {
      for (final entry in raw.entries) {
        final key = entry.key;
        final value = entry.value;
        if (key is String && value is num && value.isFinite) {
          result[key] = value.toDouble();
        }
      }
    }
    return result;
  }

  List<_SpeakingStep> _stepsForTask(CheckTask task) {
    final steps = <_SpeakingStep>[];
    if (task.choosePromptCount != null &&
        task.choosePromptCount! > 0 &&
        task.passages.length > 1) {
      steps.add(_ChoosePassageStep(task));
    }
    if (task.prepSeconds != null && task.prepSeconds! > 0) {
      steps.add(_PrepStep(task));
    }
    final scored = task.scoredItems;
    for (var i = 0; i < scored.length; i++) {
      final item = scored[i];
      if (item.options.length > 1 && !item.answerKey.isObjective) {
        steps.add(_ChooseOptionStep(task, item));
      }
      if (item.clipId != null && item.clipId!.isNotEmpty) {
        steps.add(
          _ListenStep(
            task,
            item,
            questionIndex: i + 1,
            totalQuestions: scored.length,
          ),
        );
      }
      steps.add(
        _RecordStep(
          task,
          item,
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
    if (_phase == _SpeakingPhase.run) {
      _persistProgress();
    }
    _stopAllActivity(fromDispose: true);
    super.dispose();
  }

  void _stopAllActivity({bool fromDispose = false}) {
    _skillTimer?.cancel();
    _skillTimer = null;
    _cancelStepActivity(stopClipPlayer: !fromDispose);
    if (fromDispose) {
      unawaited(widget.services.clips.stop());
    }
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
    if (stopClipPlayer) {
      unawaited(widget.services.clips.stop());
    }
  }

  Future<void> _checkMicAvailability() async {
    final session = _sessionToken;
    final token = ++_micCheckToken;
    if (mounted) {
      setState(() {
        _phase = _SpeakingPhase.checkingMic;
      });
    }
    final available = await widget.services.speech.available();
    if (!mounted || session != _sessionToken || token != _micCheckToken) {
      return;
    }
    if (!available) {
      setState(() {
        _phase = _SpeakingPhase.micUnavailable;
      });
      return;
    }
    if (_hasValidResume) {
      setState(() {
        _phase = _SpeakingPhase.run;
      });
      _startSkillTimer();
      _enterCurrentStep();
    } else {
      setState(() {
        _phase = _SpeakingPhase.micTest;
      });
      _startMicTestListen();
    }
  }

  void _startMicTestListen() {
    _cancelStepActivity(stopClipPlayer: false);
    final token = ++_micTestToken;
    final session = _sessionToken;
    setState(() {
      _micTestState = _MicTestState.listening;
    });
    final turn = widget.services.speech.listen(
      locale: widget.services.course.language.recognitionLocale,
      limit: CheckMotion.micTestLimit,
    );
    _activeTurn = turn;
    unawaited(_handleMicTestTurn(turn, token, session));
  }

  Future<void> _handleMicTestTurn(
    SpeechTurn turn,
    int token,
    int session,
  ) async {
    final res = await turn.result;
    if (!mounted ||
        session != _sessionToken ||
        token != _micTestToken ||
        _phase != _SpeakingPhase.micTest) {
      return;
    }
    if (identical(_activeTurn, turn)) {
      _activeTurn = null;
    }
    if (_fatalMicErrors.contains(res.error)) {
      setState(() {
        _phase = _SpeakingPhase.micUnavailable;
      });
      return;
    }
    if (res.alternatives.isNotEmpty) {
      setState(() {
        _micTestState = _MicTestState.heard;
      });
      return;
    }
    setState(() {
      _micTestState = _MicTestState.nothingHeard;
    });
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
    if (_finishingMicTest || !mounted || _phase != _SpeakingPhase.micTest) {
      return;
    }
    final turn = _activeTurn;
    _activeTurn = null;
    if (turn == null || _micTestState != _MicTestState.listening) {
      _micTestToken++;
      if (_micTestState == _MicTestState.listening) {
        setState(() {
          _micTestState = _MicTestState.nothingHeard;
        });
      }
      return;
    }

    setState(() {
      _finishingMicTest = true;
    });
    final session = _sessionToken;
    final token = _micTestToken;
    turn.cancel();
    final res = await _awaitTurnResult(turn);
    if (!mounted ||
        session != _sessionToken ||
        token != _micTestToken ||
        _phase != _SpeakingPhase.micTest) {
      _finishingMicTest = false;
      return;
    }

    _micTestToken++;
    _finishingMicTest = false;
    if (res != null && _fatalMicErrors.contains(res.error)) {
      setState(() {
        _phase = _SpeakingPhase.micUnavailable;
      });
      return;
    }
    if (res != null && res.alternatives.isNotEmpty) {
      setState(() {
        _micTestState = _MicTestState.heard;
      });
      return;
    }
    setState(() {
      _micTestState = _MicTestState.nothingHeard;
    });
  }

  void _startFromMicTest() {
    if (_micTestState != _MicTestState.heard) return;
    _cancelStepActivity(stopClipPlayer: true);
    setState(() {
      _phase = _SpeakingPhase.run;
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
      setState(() {
        _elapsedSeconds++;
      });
      if (_elapsedSeconds >= widget.paper.timeLimitSeconds) {
        _handleTimeExpired();
      }
    });
  }

  void _persistProgress() {
    _answers[checkSpeakingStepKey] = _stepIndex;
    if (_choices.isNotEmpty) {
      _answers[checkSpeakingChoicesKey] = Map<String, String>.from(_choices);
    }
    if (_confidences.isNotEmpty) {
      _answers[checkSpeakingConfidencesKey] = Map<String, double>.from(
        _confidences,
      );
    }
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
    final task = widget.paper.tasks[_taskIndex];
    final steps = _stepsForTask(task);
    if (steps.isEmpty) {
      _completeCurrentTask();
      return;
    }
    if (_stepIndex >= steps.length) {
      _completeCurrentTask();
      return;
    }

    final step = steps[_stepIndex];
    switch (step) {
      case _ChoosePassageStep() || _ChooseOptionStep():
        break;
      case _PrepStep():
        final prepSeconds = step.task.prepSeconds ?? 15;
        final token = ++_prepToken;
        setState(() {
          _prepRemainingSeconds = prepSeconds;
        });
        _prepTimer = Timer.periodic(CheckMotion.timerTick, (_) {
          if (!mounted || token != _prepToken || _phase != _SpeakingPhase.run) {
            return;
          }
          if (_prepRemainingSeconds <= 1) {
            _prepTimer?.cancel();
            _prepTimer = null;
            _advanceStep();
            return;
          }
          setState(() {
            _prepRemainingSeconds--;
          });
        });
      case _ListenStep():
        setState(() {
          _listenPlays = 0;
          _listenPlaying = false;
          _listenFailed = false;
        });
        unawaited(_playListenStepClip(step));
      case _RecordStep():
        final responseSeconds = step.task.responseSeconds ?? 30;
        final token = ++_recordToken;
        setState(() {
          _recordTotalSeconds = responseSeconds;
          _recordRemainingSeconds = responseSeconds;
          _currentTranscript = '';
          _currentConfidence = null;
          _recordNoSpeech = false;
        });
        _startRecordingTurn(step.item, responseSeconds, token);
        _recordTimer = Timer.periodic(CheckMotion.timerTick, (_) {
          if (!mounted ||
              token != _recordToken ||
              _phase != _SpeakingPhase.run) {
            return;
          }
          if (_recordRemainingSeconds <= 1) {
            unawaited(_finishRecordStep(step.item, fromTimer: true));
            return;
          }
          setState(() {
            _recordRemainingSeconds--;
          });
        });
    }
  }

  Future<void> _playListenStepClip(_ListenStep step) async {
    final clipId = step.item.clipId;
    if (clipId == null || clipId.isEmpty) return;
    final session = _sessionToken;
    final token = ++_audioToken;
    setState(() {
      _listenPlaying = true;
      _listenFailed = false;
    });

    final failed = await widget.services.clips.preload([clipId]);
    if (!mounted ||
        session != _sessionToken ||
        token != _audioToken ||
        _phase != _SpeakingPhase.run) {
      return;
    }
    if (failed.isNotEmpty) {
      setState(() {
        _listenPlaying = false;
        _listenFailed = true;
      });
      return;
    }

    final ok = await widget.services.clips.play(clipId);
    if (!mounted ||
        session != _sessionToken ||
        token != _audioToken ||
        _phase != _SpeakingPhase.run) {
      return;
    }
    if (!ok) {
      setState(() {
        _listenPlaying = false;
        _listenFailed = true;
      });
      return;
    }

    setState(() {
      _listenPlaying = false;
      _listenFailed = false;
      _listenPlays++;
    });
  }

  void _startRecordingTurn(CheckItem item, int responseSeconds, int token) {
    final oldTurn = _activeTurn;
    _activeTurn = null;
    oldTurn?.cancel();

    final session = _sessionToken;
    final turn = widget.services.speech.listen(
      locale: widget.services.course.language.recognitionLocale,
      limit: CheckMotion.seconds(responseSeconds),
    );
    _activeTurn = turn;
    unawaited(_handleRecordTurn(turn, item, token, session));
  }

  void _retryMicDuringRecord(CheckItem item) {
    if (_finishingRecord || _phase != _SpeakingPhase.run) return;
    final token = ++_recordToken;
    setState(() {
      _recordNoSpeech = false;
    });
    _startRecordingTurn(item, math.max(1, _recordRemainingSeconds), token);
    _recordTimer?.cancel();
    _recordTimer = Timer.periodic(CheckMotion.timerTick, (_) {
      if (!mounted || token != _recordToken || _phase != _SpeakingPhase.run) {
        return;
      }
      if (_recordRemainingSeconds <= 1) {
        unawaited(_finishRecordStep(item, fromTimer: true));
        return;
      }
      setState(() {
        _recordRemainingSeconds--;
      });
    });
  }

  Future<void> _handleRecordTurn(
    SpeechTurn turn,
    CheckItem item,
    int token,
    int session,
  ) async {
    final res = await turn.result;
    if (!mounted ||
        session != _sessionToken ||
        token != _recordToken ||
        _phase != _SpeakingPhase.run) {
      return;
    }
    if (identical(_activeTurn, turn)) {
      _activeTurn = null;
    }
    if (_fatalMicErrors.contains(res.error)) {
      _recordTimer?.cancel();
      _recordTimer = null;
      _skillTimer?.cancel();
      _skillTimer = null;
      _persistProgress();
      setState(() {
        _phase = _SpeakingPhase.micUnavailable;
      });
      return;
    }
    if (res.alternatives.isNotEmpty) {
      setState(() {
        _currentTranscript = res.topGuess ?? '';
        _currentConfidence = res.confidence;
        _recordNoSpeech = false;
      });
      return;
    }
    if (res.error == 'no-speech') {
      setState(() {
        _recordNoSpeech = true;
      });
    }
  }

  Future<void> _finishRecordStep(
    CheckItem item, {
    bool fromTimer = false,
  }) async {
    if (_finishingRecord || !mounted || _phase != _SpeakingPhase.run) return;
    setState(() {
      _finishingRecord = true;
    });
    _recordTimer?.cancel();
    _recordTimer = null;

    final session = _sessionToken;
    final token = _recordToken;
    final turn = _activeTurn;
    _activeTurn = null;

    if (turn != null) {
      if (_currentTranscript.isEmpty) {
        SpeechResult? res;
        if (fromTimer) {
          res = await _awaitTurnResult(turn);
          if (res == null &&
              mounted &&
              session == _sessionToken &&
              token == _recordToken &&
              _phase == _SpeakingPhase.run) {
            turn.cancel();
            res = await _awaitTurnResult(turn);
          }
        } else {
          turn.cancel();
          res = await _awaitTurnResult(turn);
        }

        if (!mounted ||
            session != _sessionToken ||
            token != _recordToken ||
            _phase != _SpeakingPhase.run) {
          _finishingRecord = false;
          return;
        }

        if (res != null) {
          if (_fatalMicErrors.contains(res.error)) {
            _skillTimer?.cancel();
            _skillTimer = null;
            _persistProgress();
            _finishingRecord = false;
            setState(() {
              _phase = _SpeakingPhase.micUnavailable;
            });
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
    final task = widget.paper.tasks[_taskIndex];
    final steps = _stepsForTask(task);
    if (_stepIndex + 1 < steps.length) {
      setState(() {
        _stepIndex++;
      });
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

    if (taskScore.shouldStopEarly) {
      _finishSpeaking(completedUpToTaskIndex: _taskIndex, stoppedEarly: true);
      return;
    }
    if (_taskIndex >= widget.paper.tasks.length - 1) {
      _finishSpeaking(completedUpToTaskIndex: _taskIndex, stoppedEarly: false);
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
    final taskPassageChoices = <String, String>{};
    for (final task in widget.paper.tasks) {
      final chosen = _choices[task.id];
      if (chosen != null) {
        taskPassageChoices[task.id] = chosen;
      }
    }
    final result = scoreSpeakingPaper(
      widget.paper,
      answers: _answers,
      confidences: _confidences,
      selectedPassageByTaskId: taskPassageChoices,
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
    if (_phase == _SpeakingPhase.run) {
      _persistProgress();
    }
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
      for (final p in task.passages) {
        if (p.id == item!.passageId) return p;
      }
    }
    if (task.passages.isEmpty) return null;
    final chosenId = _choices[task.id];
    if (chosenId != null) {
      for (final p in task.passages) {
        if (p.id == chosenId) return p;
      }
    }
    if (task.choosePromptCount == null || task.choosePromptCount == 0) {
      return task.passages.first;
    }
    return null;
  }

  CheckOption? _selectedOptionFor(CheckItem item) {
    final chosenId = _choices[item.id];
    if (chosenId == null) return null;
    for (final opt in item.options) {
      if (opt.id == chosenId) return opt;
    }
    return null;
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

    final subtitle = inIntro
        ? CheckWording.speakingTestSubtitle
        : CheckWording.taskOf(displayedTaskNumber, totalTasks);
    final segIndex = inIntro ? 0 : displayedTaskNumber;

    return NocheScreen(
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CheckRunnerTopBar(
            skillUpper: skillName.toUpperCase(),
            subtitle: subtitle,
            clock: formatCheckClock(
              widget.paper.timeLimitSeconds - _elapsedSeconds,
            ),
            onClose: () {
              if (_phase == _SpeakingPhase.checkingMic ||
                  _phase == _SpeakingPhase.micUnavailable ||
                  _phase == _SpeakingPhase.micTest ||
                  _phase == _SpeakingPhase.end) {
                _stopAllActivity();
                widget.onLeave();
              } else {
                _openLeaveSheet();
              }
            },
          ),
          CheckSegmentedTaskProgress(total: totalTasks, currentTask: segIndex),
          const SizedBox(height: 4),
          Expanded(
            child: switch (_phase) {
              _SpeakingPhase.checkingMic => _buildCheckingMicView(),
              _SpeakingPhase.micUnavailable => _MicUnavailableView(
                onRetry: _checkMicAvailability,
                onBack: () {
                  _stopAllActivity();
                  widget.onLeave();
                },
              ),
              _SpeakingPhase.micTest => _buildMicTestView(),
              _SpeakingPhase.run => _buildRunView(),
              _SpeakingPhase.end => _buildEndView(),
            },
          ),
        ],
      ),
    );
  }

  Widget _buildCheckingMicView() {
    return Center(
      child: Padding(
        padding: const EdgeInsetsDirectional.all(24),
        child: Text(
          CheckWording.checkingMicrophone,
          textAlign: TextAlign.center,
          style: NocheType.lessonPrompt.copyWith(color: NocheColors.label),
        ),
      ),
    );
  }

  Widget _buildMicTestView() {
    final bodyText = switch (_micTestState) {
      _MicTestState.listening => CheckWording.speakingMicTestBodyListening,
      _MicTestState.heard => CheckWording.speakingMicTestBodyHeard,
      _MicTestState.nothingHeard => CheckWording.speakingMicTestBodyNothing,
    };
    final statusText = switch (_micTestState) {
      _MicTestState.listening => CheckWording.speakingTestStatusListening,
      _MicTestState.heard => CheckWording.speakingTestStatusHeard,
      _MicTestState.nothingHeard => CheckWording.speakingTestStatusNothing,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 24, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  CheckWording.speakingMicTestTitle,
                  style: NocheType.placeTitle.copyWith(color: NocheColors.text),
                ),
                const SizedBox(height: 10),
                Text(
                  bodyText,
                  style: NocheType.lessonPrompt.copyWith(
                    color: NocheColors.text,
                  ),
                ),
                const SizedBox(height: 20),
                NocheCard(
                  child: Row(
                    children: [
                      CheckAudioBars(
                        active: _micTestState == _MicTestState.listening,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Semantics(
                              liveRegion: true,
                              child: Text(
                                statusText,
                                style: NocheType.primarySmall.copyWith(
                                  color: NocheColors.text,
                                ),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              CheckWording.notScored,
                              style: NocheType.bodySmall.copyWith(
                                color: NocheColors.label,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                const CheckBulletLine(CheckWording.speakingTestBullet1),
                const SizedBox(height: 6),
                const CheckBulletLine(CheckWording.speakingTestBullet2),
                const SizedBox(height: 6),
                const CheckBulletLine(CheckWording.speakingTestBullet3),
              ],
            ),
          ),
        ),
        if (_micTestState == _MicTestState.listening)
          DecoratedBox(
            decoration: const BoxDecoration(
              color: NocheColors.ground,
              border: Border(
                top: BorderSide(color: NocheColors.chip, width: 1),
              ),
            ),
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 16),
              child: NochePrimaryButton(
                key: const Key('speaking-test-finish-rec'),
                label: CheckWording.finishRecording,
                small: true,
                onPressed: _finishingMicTest
                    ? null
                    : () => unawaited(_finishMicTestEarly()),
              ),
            ),
          )
        else if (_micTestState == _MicTestState.heard)
          CheckPinnedLinkFooter(
            primaryLabel: CheckWording.startSpeaking,
            primaryKey: const Key('speaking-test-start'),
            onPrimaryPressed: _startFromMicTest,
            quietLabel: CheckWording.recordTestAgain,
            quietKey: const Key('speaking-test-redo'),
            onQuietPressed: _startMicTestListen,
          )
        else
          CheckPinnedLinkFooter(
            primaryLabel: CheckWording.recordTestAgain,
            primaryKey: const Key('speaking-test-redo'),
            onPrimaryPressed: _startMicTestListen,
            quietLabel: CheckWording.backToLevelCheck,
            quietKey: const Key('speaking-mic-back'),
            onQuietPressed: () {
              _stopAllActivity();
              widget.onLeave();
            },
          ),
      ],
    );
  }

  Widget _buildRunView() {
    final task = widget.paper.tasks[_taskIndex];
    final steps = _stepsForTask(task);
    if (steps.isEmpty) {
      return const SizedBox.shrink();
    }
    final step = steps[_stepIndex.clamp(0, steps.length - 1)];

    return switch (step) {
      _ChoosePassageStep() => _buildChoosePassageStep(step.task),
      _ChooseOptionStep() => _buildChooseOptionStep(step.task, step.item),
      _PrepStep() => _buildPrepStep(step.task),
      _ListenStep() => _buildListenStep(step),
      _RecordStep() => _buildRecordStep(step),
    };
  }

  Widget _buildChoosePassageStep(CheckTask task) {
    final chosenId = _choices[task.id];
    final hasSelection =
        chosenId != null && task.passages.any((p) => p.id == chosenId);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  task.instructions,
                  style: NocheType.transcript.copyWith(color: NocheColors.text),
                ),
                const SizedBox(height: 14),
                for (var i = 0; i < task.passages.length; i++) ...[
                  if (i > 0) const SizedBox(height: 10),
                  _SpeakingChoiceCard(
                    key: Key('speaking-choice-$i'),
                    label: CheckWording.promptChoiceLabel(i + 1),
                    selected: chosenId == task.passages[i].id,
                    picture: task.passages[i].picture,
                    text: _choicePassageText(task, task.passages[i]),
                    pictureSource: widget.services.pictures,
                    course: widget.services.course,
                    onTap: () {
                      setState(() {
                        _choices[task.id] = task.passages[i].id;
                      });
                      _persistProgress();
                    },
                  ),
                ],
              ],
            ),
          ),
        ),
        _PinnedPrimaryFooter(
          buttonKey: const Key('speaking-choice-continue'),
          label: CheckWording.continueLabel,
          onPressed: hasSelection ? _advanceStep : null,
        ),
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

  Widget _buildChooseOptionStep(CheckTask task, CheckItem item) {
    final chosenId = _choices[item.id];
    final hasSelection =
        chosenId != null && item.options.any((o) => o.id == chosenId);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  item.prompt.isNotEmpty ? item.prompt : task.instructions,
                  style: NocheType.transcript.copyWith(color: NocheColors.text),
                ),
                const SizedBox(height: 14),
                for (var i = 0; i < item.options.length; i++) ...[
                  if (i > 0) const SizedBox(height: 10),
                  _SpeakingChoiceCard(
                    key: Key('speaking-choice-$i'),
                    label: CheckWording.promptChoiceLabel(i + 1),
                    selected: chosenId == item.options[i].id,
                    picture: item.options[i].picture,
                    text: item.options[i].text ?? item.options[i].label ?? '',
                    pictureSource: widget.services.pictures,
                    course: widget.services.course,
                    onTap: () {
                      setState(() {
                        _choices[item.id] = item.options[i].id;
                      });
                      _persistProgress();
                    },
                  ),
                ],
              ],
            ),
          ),
        ),
        _PinnedPrimaryFooter(
          buttonKey: const Key('speaking-choice-continue'),
          label: CheckWording.continueLabel,
          onPressed: hasSelection ? _advanceStep : null,
        ),
      ],
    );
  }

  Widget _buildPrepStep(CheckTask task) {
    final passage = _selectedPassageFor(task);
    final isPhotoOrSingle = task.scoredItems.length <= 1;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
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
                  _SpeakingContextCard(
                    passage: passage,
                    pictureSource: widget.services.pictures,
                    course: widget.services.course,
                  ),
                ],
              ],
            ),
          ),
        ),
        _PinnedPrimaryFooter(
          buttonKey: const Key('speaking-prep-continue'),
          label: isPhotoOrSingle
              ? CheckWording.startRecording
              : CheckWording.continueLabel,
          onPressed: () {
            _prepTimer?.cancel();
            _prepTimer = null;
            _advanceStep();
          },
        ),
      ],
    );
  }

  Widget _buildListenStep(_ListenStep step) {
    final maxPlays = step.task.maxPlays > 0 ? step.task.maxPlays : 2;
    final canAnswer = !_listenPlaying && !_listenFailed;
    final canHearAgain =
        !_listenPlaying && !_listenFailed && _listenPlays < maxPlays;

    final String statusText;
    final String helpText;
    if (_listenFailed) {
      statusText = CheckWording.audioFailedTitle;
      helpText = CheckWording.audioFailedSub;
    } else if (_listenPlaying) {
      statusText = CheckWording.listenToQuestion;
      helpText = CheckWording.spokenNotWrittenHelp;
    } else {
      statusText = CheckWording.endOfQuestion;
      helpText = _listenPlays >= maxPlays
          ? CheckWording.heardTwiceAnswerReady
          : CheckWording.answerOrHearOnceMore;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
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
                  child: Container(
                    width: 120,
                    height: 120,
                    decoration: BoxDecoration(
                      color: NocheColors.panel,
                      shape: BoxShape.circle,
                      border: Border.all(color: NocheColors.line, width: 1),
                    ),
                    alignment: AlignmentDirectional.center,
                    child: CheckAudioBars(active: _listenPlaying, scale: 1.8),
                  ),
                ),
                const SizedBox(height: 20),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    statusText,
                    textAlign: TextAlign.center,
                    style: NocheType.cardTitle.copyWith(
                      color: NocheColors.text,
                    ),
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
            ),
          ),
        ),
        DecoratedBox(
          decoration: const BoxDecoration(
            color: NocheColors.ground,
            border: Border(top: BorderSide(color: NocheColors.chip, width: 1)),
          ),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 16),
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
        ),
      ],
    );
  }

  Widget _buildRecordStep(_RecordStep step) {
    final task = step.task;
    final item = step.item;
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  instructionText,
                  style: NocheType.transcript.copyWith(color: NocheColors.text),
                ),
                if (chosenOption != null) ...[
                  const SizedBox(height: 12),
                  _SpeakingContextCard(
                    option: chosenOption,
                    pictureSource: widget.services.pictures,
                    course: widget.services.course,
                  ),
                ] else if (passage != null) ...[
                  const SizedBox(height: 12),
                  _SpeakingContextCard(
                    passage: passage,
                    pictureSource: widget.services.pictures,
                    course: widget.services.course,
                  ),
                ] else if (item.picture != null &&
                    item.picture!.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  _SpeakingContextCard(
                    picture: item.picture,
                    pictureSource: widget.services.pictures,
                    course: widget.services.course,
                  ),
                ] else if (!hasClip && item.prompt.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  _SpeakingContextCard(
                    text: item.prompt,
                    pictureSource: widget.services.pictures,
                    course: widget.services.course,
                  ),
                ],
              ],
            ),
          ),
        ),
        DecoratedBox(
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
                    Container(
                      width: 44,
                      height: 44,
                      decoration: const BoxDecoration(
                        color: NocheColors.other,
                        shape: BoxShape.circle,
                      ),
                      alignment: AlignmentDirectional.center,
                      child: NocheIcon(
                        NocheIcons.mic,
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
                              _recordNoSpeech
                                  ? CheckWording.nothingHeardTryAgain
                                  : CheckWording.recordingYourAnswer,
                              style: NocheType.primarySmall.copyWith(
                                color: NocheColors.text,
                              ),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            CheckWording.timeRemainingShort(
                              _recordRemainingSeconds,
                            ),
                            style: NocheType.body.copyWith(
                              color: NocheColors.label,
                            ),
                          ),
                        ],
                      ),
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
                      : () => unawaited(
                          _finishRecordStep(item, fromTimer: false),
                        ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildEndView() {
    final skillLower = CheckWording.skillName(CheckSkill.speaking)
        .toLowerCase();
    final allDone = widget.store.results.length == CheckSkill.values.length;
    final nextSkill = nextCheckSkillToOffer(
      widget.test,
      widget.store,
      CheckSkill.speaking,
    );

    final String primaryLabel;
    final VoidCallback primaryAction;
    if (allDone) {
      primaryLabel = CheckWording.seeYourLevel;
      primaryAction = widget.onOpenResults;
    } else if (nextSkill != null) {
      primaryLabel = CheckWording.nextSkill(
        CheckWording.skillName(nextSkill).toLowerCase(),
      );
      primaryAction = () => widget.onGoNextSkill(nextSkill);
    } else {
      primaryLabel = CheckWording.seeYourResults;
      primaryAction = widget.onOpenResults;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 40, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _stoppedEarly
                      ? CheckWording.enoughSkillTitle(skillLower)
                      : CheckWording.allSkillTitle(skillLower),
                  style: NocheType.placeTitle.copyWith(color: NocheColors.text),
                ),
                const SizedBox(height: 14),
                Text(
                  _stoppedEarly
                      ? CheckWording.stoppedEarlyBody
                      : (allDone
                            ? CheckWording.speakingSavedAllDoneBody
                            : CheckWording.speakingSavedWaitBody),
                  style: NocheType.lessonPrompt.copyWith(
                    color: NocheColors.text,
                  ),
                ),
              ],
            ),
          ),
        ),
        CheckPinnedLinkFooter(
          primaryLabel: primaryLabel,
          primaryKey: const Key('check-end-primary'),
          onPrimaryPressed: primaryAction,
          quietLabel: CheckWording.backToLevelCheck,
          quietKey: const Key('check-end-back'),
          onQuietPressed: widget.onLeave,
        ),
      ],
    );
  }
}

class _MicUnavailableView extends StatelessWidget {
  const _MicUnavailableView({required this.onRetry, required this.onBack});

  final VoidCallback onRetry;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return Column(
      key: const Key('speaking-mic-unavailable'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 36, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: NocheColors.panel,
                    shape: BoxShape.circle,
                    border: Border.all(color: NocheColors.line, width: 1),
                  ),
                  alignment: AlignmentDirectional.center,
                  child: NocheIcon(
                    NocheIcons.mic,
                    size: 28,
                    color: NocheColors.other,
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  CheckWording.micNeededTitle,
                  style: NocheType.placeTitle.copyWith(color: NocheColors.text),
                ),
                const SizedBox(height: 12),
                Text(
                  CheckWording.micNeededBody,
                  style: NocheType.lessonPrompt.copyWith(
                    color: NocheColors.label,
                  ),
                ),
              ],
            ),
          ),
        ),
        CheckPinnedLinkFooter(
          primaryLabel: CheckWording.checkMicAgain,
          primaryKey: const Key('speaking-mic-retry'),
          onPrimaryPressed: onRetry,
          quietLabel: CheckWording.backToLevelCheck,
          quietKey: const Key('speaking-mic-back'),
          onQuietPressed: onBack,
        ),
      ],
    );
  }
}

class _SpeakingChoiceCard extends StatelessWidget {
  const _SpeakingChoiceCard({
    super.key,
    required this.label,
    required this.selected,
    required this.picture,
    required this.text,
    required this.pictureSource,
    required this.course,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final String? picture;
  final String text;
  final PictureSource pictureSource;
  final CourseCatalog course;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final hasPicture = picture != null && picture!.isNotEmpty;
    return Pressable(
      onPressed: onTap,
      selected: selected,
      scaleOnPress: !hasPicture,
      semanticLabel: '$label${text.isNotEmpty ? ', $text' : ''}',
      builder: (context, _) => Container(
        padding: const EdgeInsetsDirectional.all(14),
        decoration: BoxDecoration(
          color: NocheColors.panel,
          border: Border.all(
            color: selected ? NocheColors.listening : NocheColors.line,
            width: selected ? 2 : 1,
          ),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsetsDirectional.symmetric(
                horizontal: 10,
                vertical: 4,
              ),
              decoration: BoxDecoration(
                color: selected ? NocheColors.listening : NocheColors.chip,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                label,
                style: NocheType.bodySmall.copyWith(
                  color: selected ? NocheColors.ground : NocheColors.label,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (hasPicture) ...[
              const SizedBox(height: 10),
              CheckPictureBox(
                picture: picture!,
                pictureSource: pictureSource,
                course: course,
                height: 130,
                borderRadius: 12,
                semanticLabel: text.isNotEmpty ? text : picture,
              ),
            ],
            if (text.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                text,
                style: NocheType.bodyLarge.copyWith(color: NocheColors.text),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SpeakingContextCard extends StatelessWidget {
  const _SpeakingContextCard({
    this.passage,
    this.option,
    this.picture,
    this.text,
    required this.pictureSource,
    required this.course,
  });

  final CheckPassage? passage;
  final CheckOption? option;
  final String? picture;
  final String? text;
  final PictureSource pictureSource;
  final CourseCatalog course;

  @override
  Widget build(BuildContext context) {
    final resolvedPic = passage?.picture ?? option?.picture ?? picture;
    final resolvedTitle = passage?.title;
    final resolvedText = passage?.text ?? option?.text ?? option?.label ?? text;

    return Container(
      padding: const EdgeInsetsDirectional.all(16),
      decoration: BoxDecoration(
        color: NocheColors.lessonPanel,
        border: Border.all(color: NocheColors.chip, width: 1),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (resolvedPic != null && resolvedPic.isNotEmpty) ...[
            CheckPictureBox(
              picture: resolvedPic,
              pictureSource: pictureSource,
              course: course,
              height: 160,
              borderRadius: 12,
              semanticLabel: resolvedText ?? resolvedTitle ?? resolvedPic,
            ),
            if ((resolvedTitle != null && resolvedTitle.isNotEmpty) ||
                (resolvedText != null && resolvedText.isNotEmpty))
              const SizedBox(height: 10),
          ],
          if (resolvedTitle != null && resolvedTitle.isNotEmpty) ...[
            Text(
              resolvedTitle,
              style: NocheType.primarySmall.copyWith(color: NocheColors.text),
            ),
            if (resolvedText != null && resolvedText.isNotEmpty)
              const SizedBox(height: 6),
          ],
          if (resolvedText != null && resolvedText.isNotEmpty)
            Text(
              resolvedText,
              style: NocheType.transcript.copyWith(color: NocheColors.text),
            ),
        ],
      ),
    );
  }
}

class _PinnedPrimaryFooter extends StatelessWidget {
  const _PinnedPrimaryFooter({
    required this.buttonKey,
    required this.label,
    required this.onPressed,
  });

  final Key buttonKey;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: NocheColors.ground,
        border: Border(top: BorderSide(color: NocheColors.chip, width: 1)),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 16),
        child: NochePrimaryButton(
          key: buttonKey,
          label: label,
          small: true,
          onPressed: onPressed,
        ),
      ),
    );
  }
}
