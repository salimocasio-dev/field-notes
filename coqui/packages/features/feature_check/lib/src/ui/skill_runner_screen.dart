import 'dart:async';
import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_check/src/logic/check_engine.dart';
import 'package:feature_check/src/logic/check_store.dart';
import 'package:feature_check/src/motion.dart';
import 'package:feature_check/src/ui/check_icons.dart';
import 'package:feature_check/src/wording.dart';
import 'package:material_ui/material_ui.dart';

enum _RunnerPhase { soundTest, run, jump, end }

enum _AudioPhase {
  idle,
  preRead,
  playingFirst,
  betweenPlays,
  playingSecond,
  finished,
  failed,
}

/// Runs a single [CheckPaper] (Reading or Listening) through sound test,
/// task-by-task items, between-task jump cards, leave/finish sheets, and skill
/// end (`Noche-Nivel-Lectura.dc.html`, `Noche-Nivel-Escucha.dc.html`,
/// `Flow-Nivel.dc.html`).
class SkillRunnerScreen extends StatefulWidget {
  const SkillRunnerScreen({
    super.key,
    required this.services,
    required this.test,
    required this.paper,
    required this.store,
    required this.soundTestClipId,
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
  final VoidCallback onLeave;
  final ValueChanged<SkillAttemptOutcome> onSkillFinished;
  final ValueChanged<CheckSkill> onGoNextSkill;
  final VoidCallback onOpenResults;

  @override
  State<SkillRunnerScreen> createState() => _SkillRunnerScreenState();
}

class _SkillRunnerScreenState extends State<SkillRunnerScreen> {
  static final RegExp _gapTokenRegex = RegExp(r'\{(\d+)\}');

  late _RunnerPhase _phase;
  late int _taskIndex;
  late int _itemIndex;
  late int _elapsedSeconds;
  late int _startedAtMs;
  late int _seed;
  late Map<String, Object?> _answers;
  late Map<String, Map<String, List<CheckOption>>> _orderedByTask;

  int? _activePassageOverride;
  int _justFinishedTaskNumber = 1;
  bool _stoppedEarly = false;

  Timer? _skillTimer;
  Timer? _soundTestTimer;
  Timer? _audioWaitTimer;
  Completer<void>? _audioWaitCompleter;
  int _audioSessionToken = 0;
  int _soundTestToken = 0;
  bool _soundTestLoopActive = false;

  _AudioPhase _audioPhase = _AudioPhase.idle;
  double _audioProgress = 0.0;
  VoidCallback? _closeActiveSheet;

  @override
  void initState() {
    super.initState();
    _initSession();
  }

  void _initSession() {
    final existing = widget.store.inProgressFor(widget.paper.skill);
    final hasValidResume =
        existing != null &&
        existing.testId == widget.test.id &&
        existing.taskIndex < widget.paper.tasks.length;

    if (hasValidResume) {
      _taskIndex = existing.taskIndex;
      final task = widget.paper.tasks[_taskIndex];
      final maxItem = math.max(0, task.scoredItems.length - 1);
      _itemIndex = existing.itemIndex.clamp(0, maxItem);
      _elapsedSeconds = existing.elapsedSeconds;
      _startedAtMs = existing.startedAtMs;
      _answers = _cloneAnswersMap(existing.answers);
      final savedSeed = _answers[checkSeedKey];
      _seed = savedSeed is int ? savedSeed : _generateSeed();
      _answers[checkSeedKey] = _seed;
    } else {
      _taskIndex = 0;
      _itemIndex = 0;
      _elapsedSeconds = 0;
      _startedAtMs = widget.services.clock.nowMs();
      _seed = _generateSeed();
      _answers = <String, Object?>{checkSeedKey: _seed};
    }

    _orderedByTask = {
      for (final task in widget.paper.tasks)
        task.id: orderedOptionsForTask(task, seed: _seed),
    };

    if (widget.paper.tasks.isEmpty) {
      _phase = _RunnerPhase.end;
      return;
    }

    if (widget.paper.requiresAudioCheck && !hasValidResume) {
      _phase = _RunnerPhase.soundTest;
      _startSoundTestLoop();
    } else {
      _phase = _RunnerPhase.run;
      if (!hasValidResume) {
        _persistProgress();
      }
      _startSkillTimer();
      _startTaskAudioIfNeeded();
    }
  }

  int _generateSeed() {
    final raw = (widget.services.rng.next() * 0x7FFFFFFF).floor() & 0x7FFFFFFF;
    return raw == 0 ? 1 : raw;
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

  @override
  void didUpdateWidget(SkillRunnerScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.paper.id != widget.paper.id ||
        oldWidget.test.id != widget.test.id) {
      _closeActiveSheet = null;
      _stopAllTimersAndAudio();
      _activePassageOverride = null;
      _stoppedEarly = false;
      _audioPhase = _AudioPhase.idle;
      _audioProgress = 0.0;
      _initSession();
    }
  }

  @override
  void dispose() {
    _closeActiveSheet = null;
    if (_phase == _RunnerPhase.run || _phase == _RunnerPhase.jump) {
      _persistProgress();
    }
    _stopAllTimersAndAudio(fromDispose: true);
    super.dispose();
  }

  void _stopAllTimersAndAudio({bool fromDispose = false}) {
    _skillTimer?.cancel();
    _skillTimer = null;
    _stopSoundTestLoop(stopPlayer: false);
    _cancelTaskAudio(stopPlayer: !fromDispose);
    if (fromDispose) {
      unawaited(widget.services.clips.stop());
    }
  }

  void _startSkillTimer() {
    _skillTimer?.cancel();
    _skillTimer = Timer.periodic(CheckMotion.timerTick, (_) {
      if (!mounted || _phase != _RunnerPhase.run) return;
      setState(() {
        _elapsedSeconds++;
      });
      if (_elapsedSeconds >= widget.paper.timeLimitSeconds) {
        _handleTimeExpired();
      }
    });
  }

  void _stopSkillTimer() {
    _skillTimer?.cancel();
    _skillTimer = null;
  }

  void _startSoundTestLoop() {
    _stopSoundTestLoop(stopPlayer: false);
    _soundTestLoopActive = true;
    final token = _soundTestToken;
    unawaited(_runSoundTestLoop(token));
  }

  Future<void> _runSoundTestLoop(int token) async {
    await widget.services.clips.unlock();
    final clipId = widget.soundTestClipId;
    while (mounted &&
        _soundTestLoopActive &&
        token == _soundTestToken &&
        _phase == _RunnerPhase.soundTest) {
      if (clipId != null && clipId.isNotEmpty) {
        final failed = await widget.services.clips.preload([clipId]);
        if (!mounted ||
            !_soundTestLoopActive ||
            token != _soundTestToken ||
            _phase != _RunnerPhase.soundTest) {
          return;
        }
        if (failed.isEmpty) {
          await widget.services.clips.play(clipId);
        } else {
          widget.services.clips.tone(440, dur: 0.25);
        }
      } else {
        widget.services.clips.tone(440, dur: 0.25);
      }
      if (!mounted ||
          !_soundTestLoopActive ||
          token != _soundTestToken ||
          _phase != _RunnerPhase.soundTest) {
        break;
      }
      final completer = Completer<void>();
      _soundTestTimer?.cancel();
      _soundTestTimer = Timer(CheckMotion.soundTestGap, () {
        if (!completer.isCompleted) completer.complete();
      });
      await completer.future;
    }
  }

  void _stopSoundTestLoop({bool stopPlayer = true}) {
    _soundTestLoopActive = false;
    _soundTestToken++;
    _soundTestTimer?.cancel();
    _soundTestTimer = null;
    if (stopPlayer) {
      unawaited(widget.services.clips.stop());
    }
  }

  void _cancelTaskAudio({bool stopPlayer = true}) {
    _audioSessionToken++;
    _audioWaitTimer?.cancel();
    _audioWaitTimer = null;
    final completer = _audioWaitCompleter;
    _audioWaitCompleter = null;
    if (completer != null && !completer.isCompleted) {
      completer.complete();
    }
    if (stopPlayer) {
      unawaited(widget.services.clips.stop());
    }
  }

  Future<bool> _waitAudio(Duration duration, int token) async {
    if (!mounted || token != _audioSessionToken) return false;
    if (duration <= Duration.zero) return true; // non-motion: zero check
    final completer = Completer<void>();
    _audioWaitCompleter = completer;
    _audioWaitTimer?.cancel();
    _audioWaitTimer = Timer(duration, () {
      if (!completer.isCompleted) completer.complete();
    });
    await completer.future;
    if (identical(_audioWaitCompleter, completer)) {
      _audioWaitCompleter = null;
    }
    return mounted && token == _audioSessionToken;
  }

  Map<String, int> _audioPlayCounts() {
    final raw = _answers[checkAudioPlaysKey];
    final result = <String, int>{};
    if (raw is Map) {
      for (final entry in raw.entries) {
        final key = entry.key;
        final value = entry.value;
        if (key is String && value is int) {
          result[key] = value;
        }
      }
    }
    return result;
  }

  void _recordTaskPlayCount(String taskId, int count) {
    final counts = _audioPlayCounts();
    counts[taskId] = count;
    _answers[checkAudioPlaysKey] = counts;
    _persistProgress();
  }

  List<String> _clipIdsForTask(CheckTask task) {
    if (task.clipId != null) return [task.clipId!];
    return [
      for (final p in task.passages)
        if (p.clipId != null) p.clipId!,
      for (final item in task.items)
        if (item.clipId != null) item.clipId!,
    ];
  }

  void _startTaskAudioIfNeeded() {
    if (widget.paper.skill != CheckSkill.listening) return;
    if (_taskIndex < 0 || _taskIndex >= widget.paper.tasks.length) return;
    _cancelTaskAudio(stopPlayer: false);
    final task = widget.paper.tasks[_taskIndex];
    final plays = _audioPlayCounts()[task.id] ?? 0;
    final maxPlays = task.maxPlays > 0 ? task.maxPlays : 2;
    if (plays >= maxPlays) {
      setState(() {
        _audioPhase = _AudioPhase.finished;
        _audioProgress = 1.0;
      });
      return;
    }
    final token = _audioSessionToken;
    unawaited(_runListeningAudioSequence(task, plays, maxPlays, token));
  }

  Future<bool> _playTaskClips(List<String> clipIds, int token) async {
    if (!mounted || token != _audioSessionToken) return false;
    final failed = await widget.services.clips.preload(clipIds);
    if (!mounted || token != _audioSessionToken) return false;
    if (failed.isNotEmpty) return false;
    for (final id in clipIds) {
      if (!mounted || token != _audioSessionToken) return false;
      final ok = await widget.services.clips.play(id);
      if (!mounted || token != _audioSessionToken) return false;
      if (!ok) return false;
    }
    return mounted && token == _audioSessionToken;
  }

  Future<void> _runListeningAudioSequence(
    CheckTask task,
    int initialPlays,
    int maxPlays,
    int token,
  ) async {
    var completedPlays = initialPlays;
    final clipIds = _clipIdsForTask(task);

    if (completedPlays == 0) {
      if (!mounted || token != _audioSessionToken) return;
      setState(() {
        _audioPhase = _AudioPhase.preRead;
        _audioProgress = 0.0;
      });
      final preRead = task.preReadSeconds != null
          ? CheckMotion.seconds(task.preReadSeconds!)
          : CheckMotion.defaultPreRead;
      if (!await _waitAudio(preRead, token)) return;

      if (!mounted || token != _audioSessionToken) return;
      setState(() {
        _audioPhase = _AudioPhase.playingFirst;
        _audioProgress = 0.35;
      });
      final allPlayed = await _playTaskClips(clipIds, token);
      if (!mounted || token != _audioSessionToken) return;
      if (!allPlayed) {
        setState(() {
          _audioPhase = _AudioPhase.failed;
          _audioProgress = 0.0;
        });
        return;
      }
      completedPlays = 1;
      _recordTaskPlayCount(task.id, completedPlays);
    }

    if (completedPlays < maxPlays) {
      if (!mounted || token != _audioSessionToken) return;
      setState(() {
        _audioPhase = _AudioPhase.betweenPlays;
        _audioProgress = 0.5;
      });
      if (!await _waitAudio(CheckMotion.betweenPlays, token)) return;

      if (!mounted || token != _audioSessionToken) return;
      setState(() {
        _audioPhase = _AudioPhase.playingSecond;
        _audioProgress = 0.85;
      });
      final allPlayed = await _playTaskClips(clipIds, token);
      if (!mounted || token != _audioSessionToken) return;
      if (!allPlayed) {
        setState(() {
          _audioPhase = _AudioPhase.failed;
          _audioProgress = 0.0;
        });
        return;
      }
      completedPlays = maxPlays;
      _recordTaskPlayCount(task.id, completedPlays);
    }

    if (!mounted || token != _audioSessionToken) return;
    setState(() {
      _audioPhase = _AudioPhase.finished;
      _audioProgress = 1.0;
    });
  }

  void _persistProgress() {
    widget.store.saveInProgress(
      SkillCheckInProgress(
        skill: widget.paper.skill,
        testId: widget.test.id,
        taskIndex: _taskIndex,
        itemIndex: _itemIndex,
        answers: _answers,
        elapsedSeconds: _elapsedSeconds,
        startedAtMs: _startedAtMs,
        updatedAtMs: widget.services.clock.nowMs(),
      ),
    );
  }

  void _startFromSoundTest() {
    _stopSoundTestLoop(stopPlayer: true);
    setState(() {
      _phase = _RunnerPhase.run;
    });
    _persistProgress();
    _startSkillTimer();
    _startTaskAudioIfNeeded();
  }

  void _leaveFromSoundTest() {
    _stopSoundTestLoop(stopPlayer: true);
    widget.onLeave();
  }

  void _leaveAndSave() {
    if (!mounted) return;
    _stopAllTimersAndAudio();
    if (_phase == _RunnerPhase.end) {
      widget.onLeave();
      return;
    }
    if (_phase == _RunnerPhase.run || _phase == _RunnerPhase.jump) {
      _persistProgress();
    }
    widget.onLeave();
  }

  void _handleTimeExpired() {
    if (!mounted || _phase != _RunnerPhase.run) return;
    final closeSheet = _closeActiveSheet;
    _closeActiveSheet = null;
    closeSheet?.call();
    final task = widget.paper.tasks[_taskIndex];
    final taskScore = scoreTask(task, _answers);
    _finishSkill(
      completedUpToTaskIndex: _taskIndex,
      stoppedEarly: taskScore.shouldStopEarly,
    );
  }

  void _confirmFinishTask() {
    if (!mounted || _phase != _RunnerPhase.run) return;
    final task = widget.paper.tasks[_taskIndex];
    final taskScore = scoreTask(task, _answers);
    _cancelTaskAudio(stopPlayer: true);
    _stopSkillTimer();

    if (taskScore.shouldStopEarly) {
      _finishSkill(completedUpToTaskIndex: _taskIndex, stoppedEarly: true);
      return;
    }
    if (_taskIndex >= widget.paper.tasks.length - 1) {
      _finishSkill(completedUpToTaskIndex: _taskIndex, stoppedEarly: false);
      return;
    }

    setState(() {
      _justFinishedTaskNumber = _taskIndex + 1;
      _taskIndex += 1;
      _itemIndex = 0;
      _activePassageOverride = null;
      _audioPhase = _AudioPhase.idle;
      _audioProgress = 0.0;
      _phase = _RunnerPhase.jump;
    });
    _persistProgress();
  }

  void _startNextTaskFromJump() {
    setState(() {
      _phase = _RunnerPhase.run;
      _itemIndex = 0;
      _activePassageOverride = null;
    });
    _persistProgress();
    _startSkillTimer();
    _startTaskAudioIfNeeded();
  }

  void _finishSkill({
    required int completedUpToTaskIndex,
    required bool stoppedEarly,
  }) {
    _stopAllTimersAndAudio();
    final result = scorePaper(
      widget.paper,
      answers: _answers,
      completedUpToTaskIndex: completedUpToTaskIndex,
      completedAtMs: widget.services.clock.nowMs(),
      testId: widget.test.id,
    );
    final outcome = widget.store.saveResult(result);
    widget.onSkillFinished(outcome);
    if (!mounted) return;
    setState(() {
      _stoppedEarly = stoppedEarly;
      _phase = _RunnerPhase.end;
    });
  }

  List<CheckOption> _optionsFor(CheckTask task, CheckItem item) {
    return _orderedByTask[task.id]?[item.id] ??
        (item.options.isNotEmpty ? item.options : task.sharedOptions);
  }

  void _selectOption(CheckTask task, CheckItem item, CheckOption option) {
    if (_phase != _RunnerPhase.run) return;
    setState(() {
      if (item.answerKey.isMultiSelect) {
        final raw = _answers[item.id];
        final current = raw is Iterable
            ? raw.whereType<String>().toList()
            : <String>[];
        if (current.contains(option.id)) {
          current.remove(option.id);
        } else if (current.length < item.selectCount) {
          current.add(option.id);
        }
        _answers[item.id] = current;
      } else {
        _answers[item.id] = option.id;
      }
    });
    _persistProgress();
  }

  void _goToItem(int newIndex, {bool clearPassageOverride = false}) {
    if (_phase != _RunnerPhase.run) return;
    final task = widget.paper.tasks[_taskIndex];
    final scored = task.scoredItems;
    if (scored.isEmpty) return;
    final clamped = newIndex.clamp(0, scored.length - 1);
    final targetItem = scored[clamped];
    setState(() {
      _itemIndex = clamped;
      if (clearPassageOverride || targetItem.passageId != null) {
        _activePassageOverride = null;
      }
    });
    _persistProgress();
  }

  void _openLeaveSheet() {
    final skillLower = CheckWording.skillName(widget.paper.skill).toLowerCase();
    VoidCallback? sheetClose;
    unawaited(
      showNocheSheet<void>(
        context,
        title: CheckWording.leaveSkillTitle(skillLower),
        builder: (ctx, close) {
          sheetClose = close;
          _closeActiveSheet = close;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                CheckWording.leaveSkillBody,
                style: NocheType.bodyLarge.copyWith(color: NocheColors.text),
              ),
              const SizedBox(height: 16),
              NochePrimaryButton(
                label: CheckWording.keepGoing,
                small: true,
                onPressed: () {
                  if (identical(_closeActiveSheet, close)) {
                    _closeActiveSheet = null;
                  }
                  close();
                },
              ),
              const SizedBox(height: 10),
              NocheOutlineButton(
                key: const Key('check-leave-confirm'),
                label: CheckWording.leaveForNow,
                onPressed: () {
                  if (identical(_closeActiveSheet, close)) {
                    _closeActiveSheet = null;
                  }
                  close();
                  _leaveAndSave();
                },
              ),
            ],
          );
        },
      ).whenComplete(() {
        if (sheetClose != null && identical(_closeActiveSheet, sheetClose)) {
          _closeActiveSheet = null;
        }
      }),
    );
  }

  void _openConfirmFinishSheet(int answeredCount, int totalToAnswer) {
    final body = answeredCount < totalToAnswer
        ? CheckWording.confirmSomeAnswered(answeredCount, totalToAnswer)
        : CheckWording.confirmAllAnswered(totalToAnswer);
    VoidCallback? sheetClose;
    unawaited(
      showNocheSheet<void>(
        context,
        title: CheckWording.confirmFinishTitle,
        builder: (ctx, close) {
          sheetClose = close;
          _closeActiveSheet = close;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                body,
                style: NocheType.bodyLarge.copyWith(color: NocheColors.text),
              ),
              const SizedBox(height: 16),
              NochePrimaryButton(
                key: const Key('check-finish-confirm'),
                label: CheckWording.finishTask,
                small: true,
                onPressed: () {
                  if (identical(_closeActiveSheet, close)) {
                    _closeActiveSheet = null;
                  }
                  close();
                  _confirmFinishTask();
                },
              ),
              const SizedBox(height: 10),
              NocheOutlineButton(
                label: CheckWording.keepWorkingOnIt,
                onPressed: () {
                  if (identical(_closeActiveSheet, close)) {
                    _closeActiveSheet = null;
                  }
                  close();
                },
              ),
            ],
          );
        },
      ).whenComplete(() {
        if (sheetClose != null && identical(_closeActiveSheet, sheetClose)) {
          _closeActiveSheet = null;
        }
      }),
    );
  }

  CheckSkill? _nextSkillToOffer() {
    final all = CheckSkill.values;
    final startIdx = all.indexOf(widget.paper.skill);
    for (var offset = 1; offset < all.length; offset++) {
      final candidate = all[(startIdx + offset) % all.length];
      if (widget.test.paperFor(candidate) != null &&
          widget.store.resultFor(candidate) == null) {
        return candidate;
      }
    }
    return null;
  }

  String _formatClock() {
    final remaining = math.max(
      0,
      widget.paper.timeLimitSeconds - _elapsedSeconds,
    );
    final mm = remaining ~/ 60;
    final ss = remaining % 60;
    return '$mm:${ss.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final skillName = CheckWording.skillName(widget.paper.skill);
    final totalTasks = math.max(1, widget.paper.tasks.length);
    final displayedTaskNumber = _phase == _RunnerPhase.jump
        ? _justFinishedTaskNumber
        : (_taskIndex + 1).clamp(1, totalTasks);
    final subtitle = _phase == _RunnerPhase.soundTest
        ? CheckWording.soundTest
        : CheckWording.taskOf(displayedTaskNumber, totalTasks);
    final segIndex = _phase == _RunnerPhase.soundTest ? 0 : displayedTaskNumber;

    return NocheScreen(
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _RunnerTopBar(
            skillUpper: skillName.toUpperCase(),
            subtitle: subtitle,
            clock: _formatClock(),
            onClose: () {
              if (_phase == _RunnerPhase.soundTest) {
                _leaveFromSoundTest();
              } else if (_phase == _RunnerPhase.end) {
                widget.onLeave();
              } else {
                _openLeaveSheet();
              }
            },
          ),
          _SegmentedTaskProgress(total: totalTasks, currentTask: segIndex),
          const SizedBox(height: 4),
          Expanded(
            child: switch (_phase) {
              _RunnerPhase.soundTest => _SoundTestView(
                onStart: _startFromSoundTest,
                onLeave: _leaveFromSoundTest,
              ),
              _RunnerPhase.run => _buildRunView(),
              _RunnerPhase.jump => _JumpView(
                finishedTaskNumber: _justFinishedTaskNumber,
                nextTaskNumber: _taskIndex + 1,
                totalTasks: totalTasks,
                nextTask: widget.paper.tasks[_taskIndex],
                onStartNext: _startNextTaskFromJump,
                onLeave: _leaveAndSave,
              ),
              _RunnerPhase.end => _buildEndView(),
            },
          ),
        ],
      ),
    );
  }

  Widget _buildRunView() {
    final task = widget.paper.tasks[_taskIndex];
    final scored = task.scoredItems;
    final examples = [
      for (final item in task.items)
        if (item.isExample) item,
    ];
    final safeItemIndex = scored.isEmpty
        ? 0
        : _itemIndex.clamp(0, scored.length - 1);
    final currentItem = scored.isEmpty ? null : scored[safeItemIndex];
    final currentOptions = currentItem == null
        ? const <CheckOption>[]
        : _optionsFor(task, currentItem);
    final isListening = widget.paper.skill == CheckSkill.listening;

    final answeredCount = countTaskAnswered(task, _answers);
    final isSingleMulti =
        scored.length == 1 && scored.first.answerKey.isMultiSelect;
    final totalToAnswer = isSingleMulti
        ? scored.first.selectCount
        : scored.length;

    return LayoutBuilder(
      builder: (context, constraints) {
        final dockMaxHeight = (constraints.maxHeight * 0.54).clamp(
          200.0,
          380.0,
        );

        final dock = _QuestionDock(
          task: task,
          scoredItems: scored,
          itemIndex: safeItemIndex,
          currentItem: currentItem,
          options: currentOptions,
          answers: _answers,
          answeredCount: answeredCount,
          totalToAnswer: totalToAnswer,
          isSingleMultiSelect: isSingleMulti,
          pictureSource: widget.services.pictures,
          course: widget.services.course,
          onSelectOption: (option) {
            if (currentItem != null) {
              _selectOption(task, currentItem, option);
            }
          },
          onPrev: safeItemIndex > 0 ? () => _goToItem(safeItemIndex - 1) : null,
          onNext: safeItemIndex < scored.length - 1
              ? () => _goToItem(safeItemIndex + 1)
              : null,
          onFinish: () => _openConfirmFinishSheet(answeredCount, totalToAnswer),
        );

        if (isListening) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      task.instructions,
                      style: NocheType.bodyLarge.copyWith(
                        color: NocheColors.label,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 10),
                    _ListeningAudioCard(
                      phase: _audioPhase,
                      progress: _audioProgress,
                      completedPlays: _audioPlayCounts()[task.id] ?? 0,
                      onRetryAudio: _startTaskAudioIfNeeded,
                    ),
                    if (examples.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      _ExampleCallout(
                        example: examples.first,
                        options: _optionsFor(task, examples.first),
                      ),
                    ],
                  ],
                ),
              ),
              Expanded(child: dock),
            ],
          );
        }

        final activePassageIndex = _resolveActivePassageIndex(
          task,
          currentItem,
        );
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
                      style: NocheType.bodyLarge.copyWith(
                        color: NocheColors.label,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (examples.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      _ExampleCallout(
                        example: examples.first,
                        options: _optionsFor(task, examples.first),
                      ),
                    ],
                    if (task.passages.length > 1) ...[
                      const SizedBox(height: 10),
                      NocheSegmented<int>(
                        role: NocheSegmentedRole.tabList,
                        backgroundColor: NocheColors.chip,
                        padding: const EdgeInsetsDirectional.all(3),
                        selected: activePassageIndex,
                        options: [
                          for (var i = 0; i < task.passages.length; i++)
                            NocheSegmentOption<int>(
                              value: i,
                              label: task.passages[i].title ?? '${i + 1}',
                            ),
                        ],
                        onChanged: (idx) {
                          if (task.kind == CheckTaskKind.fillGap) {
                            final pid = task.passages[idx].id;
                            final firstGap = scored.indexWhere(
                              (it) => it.passageId == pid,
                            );
                            if (firstGap >= 0) {
                              _goToItem(firstGap, clearPassageOverride: true);
                              return;
                            }
                          }
                          setState(() {
                            _activePassageOverride = idx;
                          });
                        },
                      ),
                    ],
                    if (task.passages.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      _PassageCard(
                        task: task,
                        passage: task.passages[activePassageIndex],
                        scoredItems: scored,
                        activeItemIndex: safeItemIndex,
                        answers: _answers,
                        optionsFor: (item) => _optionsFor(task, item),
                        gapTokenRegex: _gapTokenRegex,
                        onTapGap: (gapIdx) =>
                            _goToItem(gapIdx, clearPassageOverride: true),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: dockMaxHeight),
              child: dock,
            ),
          ],
        );
      },
    );
  }

  int _resolveActivePassageIndex(CheckTask task, CheckItem? currentItem) {
    if (task.passages.isEmpty) return 0;
    if (_activePassageOverride != null) {
      return _activePassageOverride!.clamp(0, task.passages.length - 1);
    }
    final pid = currentItem?.passageId;
    if (pid != null) {
      final idx = task.passages.indexWhere((p) => p.id == pid);
      if (idx >= 0) return idx;
    }
    return 0;
  }

  Widget _buildEndView() {
    final skillLower = CheckWording.skillName(widget.paper.skill).toLowerCase();
    final allDone = widget.store.results.length == CheckSkill.values.length;
    final nextSkill = _nextSkillToOffer();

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
                      : CheckWording.finishedAllBody,
                  style: NocheType.lessonPrompt.copyWith(
                    color: NocheColors.text,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  allDone
                      ? CheckWording.answersInAllDoneBody
                      : CheckWording.answersInWaitBody,
                  style: NocheType.bodyLarge.copyWith(color: NocheColors.label),
                ),
              ],
            ),
          ),
        ),
        _PinnedLinkFooter(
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

class _RunnerTopBar extends StatelessWidget {
  const _RunnerTopBar({
    required this.skillUpper,
    required this.subtitle,
    required this.clock,
    required this.onClose,
  });

  final String skillUpper;
  final String subtitle;
  final String clock;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 56,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(4, 0, 16, 0),
        child: Row(
          children: [
            Pressable(
              key: const Key('check-runner-close'),
              onPressed: onClose,
              semanticLabel: CheckWording.leaveTheTest,
              disc: true,
              builder: (context, _) => const SizedBox(
                width: NocheSize.touch,
                height: NocheSize.touch,
                child: Center(
                  child: NocheIcon(
                    NocheIcons.close,
                    size: 24,
                    color: NocheColors.text,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    skillUpper,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NocheType.label.copyWith(color: NocheColors.label),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NocheType.rowTitle.copyWith(color: NocheColors.text),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Semantics(
              label: '${CheckWording.timeLeft} $clock',
              readOnly: true,
              child: ExcludeSemantics(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    NocheIcon(
                      NocheIcons.clock,
                      size: 16,
                      color: NocheColors.label,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      clock,
                      style: NocheType.button.copyWith(
                        color: NocheColors.label,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SegmentedTaskProgress extends StatelessWidget {
  const _SegmentedTaskProgress({
    required this.total,
    required this.currentTask,
  });

  final int total;
  final int currentTask;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsetsDirectional.symmetric(horizontal: 16),
        child: Row(
          children: [
            for (var i = 1; i <= total; i++) ...[
              if (i > 1) const SizedBox(width: 4),
              Expanded(
                child: Container(
                  height: 4,
                  decoration: BoxDecoration(
                    color: i < currentTask
                        ? NocheColors.listening
                        : (i == currentTask
                              ? NocheColors.text
                              : NocheColors.line),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SoundTestView extends StatelessWidget {
  const _SoundTestView({required this.onStart, required this.onLeave});

  final VoidCallback onStart;
  final VoidCallback onLeave;

  @override
  Widget build(BuildContext context) {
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
                  CheckWording.soundTest,
                  style: NocheType.placeTitle.copyWith(color: NocheColors.text),
                ),
                const SizedBox(height: 10),
                Text(
                  CheckWording.soundTestBody,
                  style: NocheType.lessonPrompt.copyWith(
                    color: NocheColors.text,
                  ),
                ),
                const SizedBox(height: 20),
                NocheCard(
                  child: Row(
                    children: [
                      const _AudioBars(active: true),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              CheckWording.sampleAudioPlaying,
                              style: NocheType.primarySmall.copyWith(
                                color: NocheColors.text,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              CheckWording.sampleRepeats,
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
                const _BulletLine(CheckWording.soundTestBullet1),
                const SizedBox(height: 6),
                const _BulletLine(CheckWording.soundTestBullet2),
                const SizedBox(height: 6),
                const _BulletLine(CheckWording.soundTestBullet3),
              ],
            ),
          ),
        ),
        _PinnedLinkFooter(
          primaryLabel: CheckWording.canHearStart,
          primaryKey: const Key('check-sound-start'),
          onPrimaryPressed: onStart,
          quietLabel: CheckWording.cantHearLeave,
          quietKey: const Key('check-sound-leave'),
          onQuietPressed: onLeave,
        ),
      ],
    );
  }
}

class _BulletLine extends StatelessWidget {
  const _BulletLine(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.only(top: 6, end: 10),
          child: Container(
            width: 5,
            height: 5,
            decoration: const BoxDecoration(
              color: NocheColors.label,
              shape: BoxShape.circle,
            ),
          ),
        ),
        Expanded(
          child: Text(
            text,
            style: NocheType.bodyLarge.copyWith(color: NocheColors.label),
          ),
        ),
      ],
    );
  }
}

class _ListeningAudioCard extends StatelessWidget {
  const _ListeningAudioCard({
    required this.phase,
    required this.progress,
    required this.completedPlays,
    required this.onRetryAudio,
  });

  final _AudioPhase phase;
  final double progress;
  final int completedPlays;
  final VoidCallback onRetryAudio;

  @override
  Widget build(BuildContext context) {
    final active =
        phase == _AudioPhase.playingFirst || phase == _AudioPhase.playingSecond;
    final statusText = switch (phase) {
      _AudioPhase.idle ||
      _AudioPhase.preRead => CheckWording.recordingStartsSoon,
      _AudioPhase.playingFirst => CheckWording.firstPlay,
      _AudioPhase.betweenPlays => CheckWording.playingSecondTimeSoon,
      _AudioPhase.playingSecond => CheckWording.secondPlay,
      _AudioPhase.finished => CheckWording.endOfRecording,
      _AudioPhase.failed => CheckWording.audioFailedTitle,
    };
    final subtitle = switch (phase) {
      _AudioPhase.finished => CheckWording.playedTwiceFinishAnswers,
      _AudioPhase.failed => CheckWording.audioFailedSub,
      _ => CheckWording.playsTwiceNoReplay,
    };

    final p1On =
        phase == _AudioPhase.playingFirst ||
        phase == _AudioPhase.betweenPlays ||
        phase == _AudioPhase.playingSecond ||
        phase == _AudioPhase.finished ||
        (phase == _AudioPhase.failed && completedPlays >= 1);
    final p2On =
        phase == _AudioPhase.playingSecond || phase == _AudioPhase.finished;

    return Container(
      key: const Key('check-listening-audio-card'),
      padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: NocheColors.lessonPanel,
        border: Border.all(color: NocheColors.chip, width: 1),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _AudioBars(active: active),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        statusText,
                        style: NocheType.rowTitle.copyWith(
                          color: NocheColors.text,
                        ),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: NocheType.bodySmall.copyWith(
                        color: NocheColors.label,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _PlayNumberBadge(number: 1, active: p1On),
              const SizedBox(width: 6),
              _PlayNumberBadge(number: 2, active: p2On),
            ],
          ),
          const SizedBox(height: 10),
          NocheProgressBar(
            value: progress,
            color: NocheColors.listening,
            trackColor: NocheColors.chip,
            height: 6,
          ),
          if (phase == _AudioPhase.failed) ...[
            const SizedBox(height: 10),
            NocheOutlineButton(
              key: const Key('check-audio-retry'),
              label: CheckWording.audioTryAgain,
              onPressed: onRetryAudio,
            ),
          ],
        ],
      ),
    );
  }
}

class _PlayNumberBadge extends StatelessWidget {
  const _PlayNumberBadge({required this.number, required this.active});

  final int number;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        color: active ? NocheColors.listening : NocheColors.chip,
        shape: BoxShape.circle,
      ),
      alignment: AlignmentDirectional.center,
      child: Text(
        '$number',
        style: NocheType.bodySmall.copyWith(
          color: active ? NocheColors.ground : NocheColors.label,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _AudioBars extends StatefulWidget {
  const _AudioBars({required this.active});

  final bool active;

  @override
  State<_AudioBars> createState() => _AudioBarsState();
}

class _AudioBarsState extends State<_AudioBars>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: CheckMotion.audioBarsCycle,
  );

  bool _loops = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _loops = NocheMotion.of(context).loops;
    _syncAnimation();
  }

  @override
  void didUpdateWidget(_AudioBars oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) {
      _syncAnimation();
    }
  }

  void _syncAnimation() {
    if (widget.active && _loops) {
      if (!_controller.isAnimating) {
        _controller.repeat();
      }
    } else {
      if (_controller.isAnimating) {
        _controller.stop();
      }
      _controller.value = 0.0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const delays = [0.0, 0.125, 0.25, 0.375, 0.5];
    return ExcludeSemantics(
      child: SizedBox(
        height: 24,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            return Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                for (var i = 0; i < delays.length; i++) ...[
                  if (i > 0) const SizedBox(width: 3),
                  _buildBar((_controller.value + delays[i]) % 1.0),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildBar(double t) {
    final scale = (widget.active && _loops)
        ? 0.35 + 0.65 * (0.5 - 0.5 * math.cos(t * 2 * math.pi))
        : 0.35;
    return Transform.scale(
      scaleY: scale,
      child: Container(
        width: 4,
        height: 24,
        decoration: BoxDecoration(
          color: NocheColors.listening,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }
}

class _ExampleCallout extends StatelessWidget {
  const _ExampleCallout({required this.example, required this.options});

  final CheckItem example;
  final List<CheckOption> options;

  @override
  Widget build(BuildContext context) {
    final correctId = example.answerKey.correctOptionId;
    CheckOption? answerOption;
    if (correctId != null) {
      for (final opt in options) {
        if (opt.id == correctId) {
          answerOption = opt;
          break;
        }
      }
    }
    final answerText = answerOption?.text ?? answerOption?.label ?? '';
    return Container(
      padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: NocheColors.panel,
        border: Border.all(color: NocheColors.line, width: 1),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            CheckWording.exampleLabel.toUpperCase(),
            style: NocheType.labelStrong.copyWith(color: NocheColors.listening),
          ),
          if (example.prompt.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              example.prompt,
              style: NocheType.body.copyWith(color: NocheColors.text),
            ),
          ],
          if (answerText.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              answerText,
              style: NocheType.body.copyWith(
                color: NocheColors.listening,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PassageCard extends StatelessWidget {
  const _PassageCard({
    required this.task,
    required this.passage,
    required this.scoredItems,
    required this.activeItemIndex,
    required this.answers,
    required this.optionsFor,
    required this.gapTokenRegex,
    required this.onTapGap,
  });

  final CheckTask task;
  final CheckPassage passage;
  final List<CheckItem> scoredItems;
  final int activeItemIndex;
  final Map<String, Object?> answers;
  final List<CheckOption> Function(CheckItem item) optionsFor;
  final RegExp gapTokenRegex;
  final ValueChanged<int> onTapGap;

  @override
  Widget build(BuildContext context) {
    final title = passage.title;
    final body = passage.text ?? '';
    final paragraphs = [
      for (final line in body.split('\n'))
        if (line.trim().isNotEmpty) line.trim(),
    ];

    final textStyle = NocheType.lessonPrompt.copyWith(
      color: NocheColors.text,
      height: task.kind == CheckTaskKind.fillGap ? 1.85 : 1.55,
    );

    return Container(
      key: Key('check-passage-${passage.id}'),
      padding: const EdgeInsetsDirectional.all(16),
      decoration: BoxDecoration(
        color: NocheColors.lessonPanel,
        border: Border.all(color: NocheColors.chip, width: 1),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null && title.isNotEmpty) ...[
            Text(
              title.toUpperCase(),
              style: NocheType.label.copyWith(color: NocheColors.label),
            ),
            const SizedBox(height: 8),
          ],
          for (var i = 0; i < paragraphs.length; i++) ...[
            if (i > 0) const SizedBox(height: 12),
            _buildParagraph(paragraphs[i], textStyle),
          ],
          for (final point in passage.points) ...[
            const SizedBox(height: 8),
            Text(
              point,
              style: NocheType.bodyLarge.copyWith(color: NocheColors.text),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildParagraph(String paragraph, TextStyle style) {
    if (task.kind != CheckTaskKind.fillGap) {
      return Text(paragraph, style: style);
    }
    final matches = gapTokenRegex.allMatches(paragraph).toList();
    if (matches.isEmpty) {
      return Text(paragraph, style: style);
    }

    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final match in matches) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: paragraph.substring(cursor, match.start)));
      }
      final gapNumber = int.tryParse(match.group(1)!) ?? 0;
      final gapIndex = gapNumber - 1;
      if (gapIndex >= 0 && gapIndex < scoredItems.length) {
        final item = scoredItems[gapIndex];
        final opts = optionsFor(item);
        final selectedId = answers[item.id] as String?;
        final selectedIdx = selectedId == null
            ? -1
            : opts.indexWhere((o) => o.id == selectedId);
        String label = '$gapNumber';
        if (selectedIdx >= 0) {
          final opt = opts[selectedIdx];
          final text = opt.text ?? opt.label ?? '';
          if (text.isNotEmpty && text.length <= 16 && opts.length <= 4) {
            label = '$gapNumber · $text';
          } else {
            final letter = _letterFor(selectedIdx, uppercase: opts.length > 3);
            label = '$gapNumber · $letter';
          }
        }
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: _GapChip(
              key: Key('check-gap-$gapNumber'),
              label: label,
              isCurrent: gapIndex == activeItemIndex,
              semanticLabel: CheckWording.gapOf(gapNumber, scoredItems.length),
              onTap: () => onTapGap(gapIndex),
            ),
          ),
        );
      } else {
        spans.add(TextSpan(text: match.group(0)));
      }
      cursor = match.end;
    }
    if (cursor < paragraph.length) {
      spans.add(TextSpan(text: paragraph.substring(cursor)));
    }
    return Text.rich(TextSpan(style: style, children: spans));
  }
}

class _GapChip extends StatelessWidget {
  const _GapChip({
    super.key,
    required this.label,
    required this.isCurrent,
    required this.semanticLabel,
    required this.onTap,
  });

  final String label;
  final bool isCurrent;
  final String semanticLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.symmetric(horizontal: 3),
      child: Pressable(
        onPressed: onTap,
        semanticLabel: '$semanticLabel, $label',
        selected: isCurrent,
        builder: (context, _) => ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 44, minHeight: 32),
          child: Container(
            padding: const EdgeInsetsDirectional.symmetric(
              horizontal: 10,
              vertical: 4,
            ),
            decoration: BoxDecoration(
              color: isCurrent ? NocheColors.listening : NocheColors.panel,
              border: Border.all(
                color: isCurrent ? NocheColors.listening : NocheColors.label,
                width: 1.5,
              ),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              label,
              style: NocheType.rowTitle.copyWith(
                color: isCurrent ? NocheColors.ground : NocheColors.text,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _QuestionDock extends StatelessWidget {
  const _QuestionDock({
    required this.task,
    required this.scoredItems,
    required this.itemIndex,
    required this.currentItem,
    required this.options,
    required this.answers,
    required this.answeredCount,
    required this.totalToAnswer,
    required this.isSingleMultiSelect,
    required this.pictureSource,
    required this.course,
    required this.onSelectOption,
    required this.onPrev,
    required this.onNext,
    required this.onFinish,
  });

  final CheckTask task;
  final List<CheckItem> scoredItems;
  final int itemIndex;
  final CheckItem? currentItem;
  final List<CheckOption> options;
  final Map<String, Object?> answers;
  final int answeredCount;
  final int totalToAnswer;
  final bool isSingleMultiSelect;
  final PictureSource pictureSource;
  final CourseCatalog course;
  final ValueChanged<CheckOption> onSelectOption;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;
  final VoidCallback onFinish;

  @override
  Widget build(BuildContext context) {
    final unitLabel = _unitLabel();
    final promptText = currentItem?.prompt ?? '';
    final useTwoCols =
        (task.kind == CheckTaskKind.optionBank &&
            !isSingleMultiSelect &&
            options.length >= 10) ||
        task.kind == CheckTaskKind.pictureOptions;
    final useUppercaseLetters =
        task.kind == CheckTaskKind.match ||
        task.kind == CheckTaskKind.optionBank ||
        (task.kind == CheckTaskKind.fillGap && options.length > 3);

    return DecoratedBox(
      key: const Key('check-question-dock'),
      decoration: const BoxDecoration(
        color: NocheColors.panel,
        border: Border(top: BorderSide(color: NocheColors.line, width: 1)),
        borderRadius: BorderRadiusDirectional.only(
          topStart: Radius.circular(24),
          topEnd: Radius.circular(24),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsetsDirectional.fromSTEB(16, 14, 16, 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    unitLabel.toUpperCase(),
                    style: NocheType.label.copyWith(color: NocheColors.label),
                  ),
                  if (promptText.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      promptText,
                      style: NocheType.lessonPrompt.copyWith(
                        color: NocheColors.text,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  if (useTwoCols)
                    _buildTwoColumnOptions(useUppercaseLetters)
                  else
                    _buildSingleColumnOptions(useUppercaseLetters),
                ],
              ),
            ),
          ),
          _DockFooter(
            answeredLabel: isSingleMultiSelect
                ? CheckWording.chosenOf(answeredCount, totalToAnswer)
                : CheckWording.answeredOf(answeredCount, totalToAnswer),
            onPrev: onPrev,
            onNext: onNext,
            onFinish: onFinish,
          ),
        ],
      ),
    );
  }

  String _unitLabel() {
    if (isSingleMultiSelect && currentItem != null) {
      return CheckWording.chooseCountOf(
        currentItem!.selectCount,
        options.length,
      );
    }
    final total = scoredItems.length;
    final current = itemIndex + 1;
    return switch (task.kind) {
      CheckTaskKind.match => CheckWording.statementOf(current, total),
      CheckTaskKind.fillGap => CheckWording.gapOf(current, total),
      _ => CheckWording.questionOf(current, total),
    };
  }

  bool _isSelected(CheckOption option) {
    final item = currentItem;
    if (item == null) return false;
    final raw = answers[item.id];
    if (item.answerKey.isMultiSelect) {
      return raw is Iterable && raw.whereType<String>().contains(option.id);
    }
    return raw == option.id;
  }

  Widget _buildSingleColumnOptions(bool uppercase) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < options.length; i++) ...[
          if (i > 0) const SizedBox(height: 8),
          _OptionTile(
            key: Key('check-opt-$i'),
            option: options[i],
            letter: isSingleMultiSelect
                ? null
                : _letterFor(i, uppercase: uppercase),
            selected: _isSelected(options[i]),
            compact: options.length >= 5,
            pictureSource: pictureSource,
            course: course,
            onTap: () => onSelectOption(options[i]),
          ),
        ],
      ],
    );
  }

  Widget _buildTwoColumnOptions(bool uppercase) {
    final rows = <Widget>[];
    for (var i = 0; i < options.length; i += 2) {
      final leftOpt = options[i];
      final rightOpt = (i + 1 < options.length) ? options[i + 1] : null;
      if (i > 0) rows.add(const SizedBox(height: 8));
      rows.add(
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _OptionTile(
                  key: Key('check-opt-$i'),
                  option: leftOpt,
                  letter: isSingleMultiSelect
                      ? null
                      : _letterFor(i, uppercase: uppercase),
                  selected: _isSelected(leftOpt),
                  compact: true,
                  pictureSource: pictureSource,
                  course: course,
                  onTap: () => onSelectOption(leftOpt),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: rightOpt == null
                    ? const SizedBox.shrink()
                    : _OptionTile(
                        key: Key('check-opt-${i + 1}'),
                        option: rightOpt,
                        letter: isSingleMultiSelect
                            ? null
                            : _letterFor(i + 1, uppercase: uppercase),
                        selected: _isSelected(rightOpt),
                        compact: true,
                        pictureSource: pictureSource,
                        course: course,
                        onTap: () => onSelectOption(rightOpt),
                      ),
              ),
            ],
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: rows,
    );
  }
}

class _OptionTile extends StatelessWidget {
  const _OptionTile({
    super.key,
    required this.option,
    required this.letter,
    required this.selected,
    required this.compact,
    required this.pictureSource,
    required this.course,
    required this.onTap,
  });

  final CheckOption option;
  final String? letter;
  final bool selected;
  final bool compact;
  final PictureSource pictureSource;
  final CourseCatalog course;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = option.text ?? option.label ?? '';
    final picture = option.picture;

    Widget? pictureWidget;
    if (picture != null && picture.isNotEmpty) {
      final pair = course.pairFor(picture);
      final ref = pair != null
          ? PictureRef.of(pair, pair.yes)
          : PictureRef(
              scene: picture,
              cam: const [0, 0, 196, 104],
              name: picture,
            );
      pictureWidget = SizedBox(
        height: 64,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: FittedBox(
            fit: BoxFit.contain,
            child: pictureSource.of(ref, width: 196, height: 104),
          ),
        ),
      );
    }

    final textStyle = (compact ? NocheType.body : NocheType.bodyLarge).copyWith(
      color: NocheColors.text,
    );

    return Pressable(
      onPressed: onTap,
      selected: selected,
      scaleOnPress: pictureWidget == null,
      semanticLabel: [
        ?letter,
        if (text.isNotEmpty) text,
        if (picture != null && text.isEmpty) picture,
      ].join(' '),
      builder: (context, _) => Container(
        constraints: BoxConstraints(minHeight: compact ? 46 : 52),
        padding: EdgeInsetsDirectional.symmetric(
          horizontal: compact ? 10 : 14,
          vertical: compact ? 8 : 12,
        ),
        decoration: BoxDecoration(
          color: NocheColors.ground,
          border: Border.all(
            color: selected ? NocheColors.listening : NocheColors.line,
            width: selected ? 2 : 1,
          ),
          borderRadius: BorderRadius.circular(16),
        ),
        child: pictureWidget != null
            ? Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  pictureWidget,
                  if (letter != null || text.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        if (letter != null) ...[
                          _LetterBadge(
                            letter: letter!,
                            selected: selected,
                            small: compact,
                          ),
                          const SizedBox(width: 8),
                        ],
                        if (text.isNotEmpty)
                          Expanded(child: Text(text, style: textStyle)),
                      ],
                    ),
                  ],
                ],
              )
            : Row(
                children: [
                  if (letter != null) ...[
                    _LetterBadge(
                      letter: letter!,
                      selected: selected,
                      small: compact,
                    ),
                    SizedBox(width: compact ? 8 : 12),
                  ] else if (selected) ...[
                    const NocheIcon(
                      NocheIcons.check,
                      size: 16,
                      color: NocheColors.listening,
                    ),
                    const SizedBox(width: 8),
                  ],
                  Expanded(child: Text(text, style: textStyle)),
                ],
              ),
      ),
    );
  }
}

class _LetterBadge extends StatelessWidget {
  const _LetterBadge({
    required this.letter,
    required this.selected,
    required this.small,
  });

  final String letter;
  final bool selected;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final size = small ? 24.0 : 28.0;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: selected ? NocheColors.listening : Colors.transparent,
        shape: BoxShape.circle,
        border: selected
            ? null
            : Border.all(color: NocheColors.label, width: 1.5),
      ),
      alignment: AlignmentDirectional.center,
      child: Text(
        letter,
        style: NocheType.bodySmall.copyWith(
          color: selected ? NocheColors.ground : NocheColors.label,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _DockFooter extends StatelessWidget {
  const _DockFooter({
    required this.answeredLabel,
    required this.onPrev,
    required this.onNext,
    required this.onFinish,
  });

  final String answeredLabel;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;
  final VoidCallback onFinish;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 10, 16, 16),
      child: Row(
        children: [
          Opacity(
            opacity: onPrev == null ? 0.4 : 1.0,
            child: Pressable(
              key: const Key('check-prev-item'),
              onPressed: onPrev,
              semanticLabel: CheckWording.backOne,
              builder: (context, _) => Container(
                width: NocheSize.touch,
                height: NocheSize.touch,
                decoration: BoxDecoration(
                  color: NocheColors.ground,
                  border: Border.all(color: NocheColors.line, width: 1),
                  borderRadius: BorderRadius.circular(24),
                ),
                alignment: AlignmentDirectional.center,
                child: const NocheIcon(
                  NocheIcons.back,
                  size: 20,
                  color: NocheColors.text,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              answeredLabel,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: NocheType.bodySmall.copyWith(color: NocheColors.label),
            ),
          ),
          const SizedBox(width: 8),
          if (onNext != null)
            Pressable(
              key: const Key('check-next-item'),
              onPressed: onNext,
              semanticLabel: CheckWording.next,
              builder: (context, _) => Container(
                height: NocheSize.touch,
                padding: const EdgeInsetsDirectional.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  color: NocheColors.ground,
                  border: Border.all(color: NocheColors.line, width: 1),
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      CheckWording.next,
                      style: NocheType.buttonStrong.copyWith(
                        color: NocheColors.text,
                      ),
                    ),
                    const SizedBox(width: 4),
                    const NocheIcon(
                      CheckIcons.chevronForward,
                      size: 18,
                      color: NocheColors.text,
                    ),
                  ],
                ),
              ),
            )
          else
            Pressable(
              key: const Key('check-finish-task'),
              onPressed: onFinish,
              semanticLabel: CheckWording.finishTask,
              builder: (context, _) => Container(
                height: NocheSize.touch,
                padding: const EdgeInsetsDirectional.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  color: NocheColors.next,
                  borderRadius: BorderRadius.circular(24),
                ),
                alignment: AlignmentDirectional.center,
                child: Text(
                  CheckWording.finishTask,
                  style: NocheType.buttonStrong.copyWith(
                    color: NocheColors.onAccent,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _JumpView extends StatelessWidget {
  const _JumpView({
    required this.finishedTaskNumber,
    required this.nextTaskNumber,
    required this.totalTasks,
    required this.nextTask,
    required this.onStartNext,
    required this.onLeave,
  });

  final int finishedTaskNumber;
  final int nextTaskNumber;
  final int totalTasks;
  final CheckTask nextTask;
  final VoidCallback onStartNext;
  final VoidCallback onLeave;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 28, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: const BoxDecoration(
                        color: NocheColors.chip,
                        shape: BoxShape.circle,
                      ),
                      alignment: AlignmentDirectional.center,
                      child: const NocheIcon(
                        NocheIcons.check,
                        size: 20,
                        color: NocheColors.listening,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        CheckWording.taskFinished(finishedTaskNumber),
                        style: NocheType.rowTitle.copyWith(
                          color: NocheColors.listening,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                NocheCard(
                  padding: const EdgeInsetsDirectional.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        CheckWording.nextEyebrow.toUpperCase(),
                        style: NocheType.label.copyWith(
                          color: NocheColors.label,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        CheckWording.taskOf(nextTaskNumber, totalTasks),
                        style: NocheType.placeTitle.copyWith(
                          color: NocheColors.text,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        nextTask.instructions,
                        style: NocheType.lessonPrompt.copyWith(
                          color: NocheColors.text,
                        ),
                      ),
                      if (nextTask.title.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Text(
                          '${nextTask.title}. ${CheckWording.cantComeBackToTask(finishedTaskNumber)}',
                          style: NocheType.bodySmall.copyWith(
                            color: NocheColors.label,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        _PinnedLinkFooter(
          primaryLabel: CheckWording.startTask(nextTaskNumber),
          primaryKey: const Key('check-jump-start'),
          onPrimaryPressed: onStartNext,
          quietLabel: CheckWording.leaveForNow,
          quietKey: const Key('check-jump-leave'),
          onQuietPressed: onLeave,
        ),
      ],
    );
  }
}

class _PinnedLinkFooter extends StatelessWidget {
  const _PinnedLinkFooter({
    required this.primaryLabel,
    required this.primaryKey,
    required this.onPrimaryPressed,
    required this.quietLabel,
    required this.quietKey,
    required this.onQuietPressed,
  });

  final String primaryLabel;
  final Key primaryKey;
  final VoidCallback onPrimaryPressed;
  final String quietLabel;
  final Key quietKey;
  final VoidCallback onQuietPressed;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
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
              key: primaryKey,
              label: primaryLabel,
              small: true,
              onPressed: onPrimaryPressed,
            ),
            const SizedBox(height: 4),
            Center(
              child: Pressable(
                key: quietKey,
                onPressed: onQuietPressed,
                semanticLabel: quietLabel,
                builder: (context, _) => ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Padding(
                    padding: const EdgeInsetsDirectional.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    child: Text(
                      quietLabel,
                      textAlign: TextAlign.center,
                      style: NocheType.button.copyWith(
                        color: NocheColors.text,
                        decoration: TextDecoration.underline,
                        decorationColor: NocheColors.text,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _letterFor(int index, {required bool uppercase}) {
  final base = uppercase ? 65 : 97;
  if (index >= 0 && index < 26) {
    return String.fromCharCode(base + index);
  }
  return '${index + 1}';
}
