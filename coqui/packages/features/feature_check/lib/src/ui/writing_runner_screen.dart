import 'dart:async';
import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_check/src/logic/check_engine.dart';
import 'package:feature_check/src/logic/check_scoring.dart';
import 'package:feature_check/src/logic/check_store.dart';
import 'package:feature_check/src/motion.dart';
import 'package:feature_check/src/ui/check_icons.dart';
import 'package:feature_check/src/ui/check_runner_chrome.dart';
import 'package:feature_check/src/wording.dart';
import 'package:material_ui/material_ui.dart';

enum _WritingPhase { run, end }

/// Runs a Writing [CheckPaper] through task switching, optional prompt choice,
/// live word-count & range bar, language accent keys, confirm-finish sheet,
/// and leave/resume (`Noche-Nivel-Escritura.dc.html`).
class WritingRunnerScreen extends StatefulWidget {
  const WritingRunnerScreen({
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
  State<WritingRunnerScreen> createState() => _WritingRunnerScreenState();
}

class _WritingRunnerScreenState extends State<WritingRunnerScreen> {
  late _WritingPhase _phase;
  late int _taskIndex;
  late int _elapsedSeconds;
  late int _startedAtMs;
  late Map<String, Object?> _answers;
  late Map<String, String> _choices;

  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  Timer? _skillTimer;
  VoidCallback? _closeActiveSheet;

  @override
  void initState() {
    super.initState();
    _initSession();
  }

  void _initSession() {
    final existing = widget.store.inProgressFor(CheckSkill.writing);
    final hasValidResume =
        existing != null &&
        existing.testId == widget.test.id &&
        existing.taskIndex < widget.paper.tasks.length;

    if (hasValidResume) {
      _taskIndex = existing.taskIndex;
      _elapsedSeconds = existing.elapsedSeconds;
      _startedAtMs = existing.startedAtMs;
      _answers = _cloneAnswersMap(existing.answers);
    } else {
      _taskIndex = 0;
      _elapsedSeconds = 0;
      _startedAtMs = widget.services.clock.nowMs();
      _answers = <String, Object?>{};
    }

    _choices = _readChoicesMap(_answers[checkWritingChoicesKey]);
    if (_choices.isNotEmpty) {
      _answers[checkWritingChoicesKey] = Map<String, String>.from(_choices);
    }

    if (widget.paper.tasks.isEmpty) {
      _phase = _WritingPhase.end;
      return;
    }

    _phase = _WritingPhase.run;
    _syncControllerFromCurrentTask();
    if (!hasValidResume) {
      _persistProgress();
    }
    _startSkillTimer();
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

  Map<String, String> _readChoicesMap(Object? raw) {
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

  String _answerKeyForTask(CheckTask task) =>
      task.scoredItems.isEmpty ? task.id : task.scoredItems.first.id;

  String _textForTaskIndex(int idx) {
    if (idx < 0 || idx >= widget.paper.tasks.length) return '';
    final key = _answerKeyForTask(widget.paper.tasks[idx]);
    final raw = _answers[key];
    return raw is String ? raw : '';
  }

  void _syncControllerFromCurrentTask() {
    if (widget.paper.tasks.isEmpty) {
      _controller.clear();
      return;
    }
    final text = _textForTaskIndex(_taskIndex);
    _controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  @override
  void didUpdateWidget(WritingRunnerScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.paper.id != widget.paper.id ||
        oldWidget.test.id != widget.test.id) {
      _closeActiveSheet = null;
      _stopSkillTimer();
      _initSession();
    }
  }

  @override
  void dispose() {
    _closeActiveSheet = null;
    if (_phase == _WritingPhase.run && widget.paper.tasks.isNotEmpty) {
      final task = widget.paper.tasks[_taskIndex];
      _answers[_answerKeyForTask(task)] = _controller.text;
      _persistProgress();
    }
    _stopSkillTimer();
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _startSkillTimer() {
    _skillTimer?.cancel();
    _skillTimer = Timer.periodic(CheckMotion.timerTick, (_) {
      if (!mounted || _phase != _WritingPhase.run) return;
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

  void _persistProgress() {
    widget.store.saveInProgress(
      SkillCheckInProgress(
        skill: CheckSkill.writing,
        testId: widget.test.id,
        taskIndex: _taskIndex,
        itemIndex: 0,
        answers: _answers,
        elapsedSeconds: _elapsedSeconds,
        startedAtMs: _startedAtMs,
        updatedAtMs: widget.services.clock.nowMs(),
      ),
    );
  }

  void _onDraftChanged(String text) {
    if (_phase != _WritingPhase.run || widget.paper.tasks.isEmpty) return;
    final task = widget.paper.tasks[_taskIndex];
    setState(() {
      _answers[_answerKeyForTask(task)] = text;
    });
    _persistProgress();
  }

  void _insertAccent(String glyph) {
    if (_phase != _WritingPhase.run) return;
    final value = _controller.value;
    final text = value.text;
    final sel = value.selection;
    final start = sel.isValid ? sel.start.clamp(0, text.length) : text.length;
    final end = sel.isValid ? sel.end.clamp(start, text.length) : text.length;
    final nextText = text.replaceRange(start, end, glyph);
    final nextOffset = start + glyph.length;
    _controller.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: nextOffset),
    );
    _focusNode.requestFocus();
    _onDraftChanged(nextText);
  }

  void _switchTask(int newIndex) {
    if (_phase != _WritingPhase.run || widget.paper.tasks.isEmpty) return;
    final clamped = newIndex.clamp(0, widget.paper.tasks.length - 1);
    if (clamped == _taskIndex) return;
    final currentTask = widget.paper.tasks[_taskIndex];
    _answers[_answerKeyForTask(currentTask)] = _controller.text;
    setState(() {
      _taskIndex = clamped;
    });
    _syncControllerFromCurrentTask();
    _persistProgress();
  }

  void _selectPromptChoice(CheckTask task, CheckPassage passage) {
    if (_phase != _WritingPhase.run) return;
    setState(() {
      _choices[task.id] = passage.id;
      _answers[checkWritingChoicesKey] = Map<String, String>.from(_choices);
    });
    _persistProgress();
  }

  void _clearPromptChoice(CheckTask task) {
    if (_phase != _WritingPhase.run) return;
    setState(() {
      _choices.remove(task.id);
      _answers[checkWritingChoicesKey] = Map<String, String>.from(_choices);
      _answers.remove(_answerKeyForTask(task));
      _controller.clear();
    });
    _persistProgress();
  }

  void _leaveAndSave() {
    if (!mounted) return;
    _stopSkillTimer();
    if (_phase == _WritingPhase.end) {
      widget.onLeave();
      return;
    }
    if (widget.paper.tasks.isNotEmpty) {
      final task = widget.paper.tasks[_taskIndex];
      _answers[_answerKeyForTask(task)] = _controller.text;
      _persistProgress();
    }
    widget.onLeave();
  }

  void _handleTimeExpired() {
    if (!mounted || _phase != _WritingPhase.run) return;
    final closeSheet = _closeActiveSheet;
    _closeActiveSheet = null;
    closeSheet?.call();
    _finishWriting();
  }

  void _finishWriting() {
    _stopSkillTimer();
    if (widget.paper.tasks.isNotEmpty) {
      final task = widget.paper.tasks[_taskIndex];
      _answers[_answerKeyForTask(task)] = _controller.text;
    }
    final result = scoreWritingPaper(
      widget.paper,
      answers: _answers,
      selectedPassageByTaskId: _choices,
      language: widget.services.course.language,
      completedAtMs: widget.services.clock.nowMs(),
      testId: widget.test.id,
    );
    final outcome = widget.store.saveResult(result);
    widget.onSkillFinished(outcome);
    if (!mounted) return;
    setState(() {
      _phase = _WritingPhase.end;
    });
  }

  void _openLeaveSheet() {
    showCheckLeaveSheet(
      context: context,
      skill: CheckSkill.writing,
      onLeaveConfirm: _leaveAndSave,
      onActiveSheetChanged: (close) => _closeActiveSheet = close,
      currentActiveSheet: () => _closeActiveSheet,
    );
  }

  void _openConfirmFinishSheet() {
    if (widget.paper.tasks.isNotEmpty) {
      final task = widget.paper.tasks[_taskIndex];
      _answers[_answerKeyForTask(task)] = _controller.text;
    }
    final summaries = [
      for (var i = 0; i < widget.paper.tasks.length; i++)
        CheckWording.writingTaskWordSummary(
          i + 1,
          countCheckWords(_textForTaskIndex(i)),
        ),
    ];
    final body = '${summaries.join(' ')} ${CheckWording.cantChangeTextsAfter}';

    VoidCallback? sheetClose;
    unawaited(
      showNocheSheet<void>(
        context,
        title: CheckWording.confirmFinishWritingTitle,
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
                key: const Key('writing-finish-confirm'),
                label: CheckWording.finishWriting,
                small: true,
                onPressed: () {
                  if (identical(_closeActiveSheet, close)) {
                    _closeActiveSheet = null;
                  }
                  close();
                  _finishWriting();
                },
              ),
              const SizedBox(height: 10),
              NocheOutlineButton(
                label: CheckWording.keepWriting,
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

  CheckPassage? _selectedPassageFor(CheckTask task) {
    if (task.passages.isEmpty) return null;
    if (task.choosePromptCount != null &&
        task.choosePromptCount! > 0 &&
        task.passages.length > 1) {
      final chosenId = _choices[task.id];
      if (chosenId == null) return null;
      for (final p in task.passages) {
        if (p.id == chosenId) return p;
      }
      return null;
    }
    return task.passages.first;
  }

  @override
  Widget build(BuildContext context) {
    final skillName = CheckWording.skillName(CheckSkill.writing);
    final totalTasks = math.max(1, widget.paper.tasks.length);
    final displayedTaskNumber = (_taskIndex + 1).clamp(1, totalTasks);

    return NocheScreen(
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CheckRunnerTopBar(
            skillUpper: skillName.toUpperCase(),
            subtitle: CheckWording.taskOf(displayedTaskNumber, totalTasks),
            clock: formatCheckClock(
              widget.paper.timeLimitSeconds - _elapsedSeconds,
            ),
            onClose: () {
              if (_phase == _WritingPhase.end) {
                widget.onLeave();
              } else {
                _openLeaveSheet();
              }
            },
          ),
          CheckSegmentedTaskProgress(
            total: totalTasks,
            currentTask: displayedTaskNumber,
          ),
          const SizedBox(height: 4),
          Expanded(
            child: switch (_phase) {
              _WritingPhase.run => _buildRunView(),
              _WritingPhase.end => _buildEndView(),
            },
          ),
        ],
      ),
    );
  }

  Widget _buildRunView() {
    final task = widget.paper.tasks[_taskIndex];
    final needsChoice =
        task.choosePromptCount != null &&
        task.choosePromptCount! > 0 &&
        task.passages.length > 1;
    final selectedPassage = _selectedPassageFor(task);
    final isChoosing = needsChoice && selectedPassage == null;

    final language = widget.services.course.language;
    final textDir = language.direction == LanguageDirection.rtl
        ? TextDirection.rtl
        : TextDirection.ltr;

    final item = task.scoredItems.isEmpty ? null : task.scoredItems.first;
    final minWords = item?.answerKey.minWords ?? (task.number == 1 ? 100 : 250);
    final maxWords = item?.answerKey.maxWords ?? (task.number == 1 ? 150 : 300);
    final wordCount = countCheckWords(_controller.text);
    final accentKeys = accentKeysForLanguage(language);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.paper.tasks.length > 1)
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 4),
            child: NocheSegmented<int>(
              key: const Key('writing-task-switcher'),
              role: NocheSegmentedRole.tabList,
              semanticLabel: CheckWording.taskSwitcherLabel,
              backgroundColor: NocheColors.chip,
              padding: const EdgeInsetsDirectional.all(3),
              selected: _taskIndex,
              options: [
                for (var i = 0; i < widget.paper.tasks.length; i++)
                  NocheSegmentOption<int>(
                    value: i,
                    label: CheckWording.taskLabel(i + 1),
                  ),
              ],
              onChanged: _switchTask,
            ),
          ),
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
                if (isChoosing) ...[
                  const SizedBox(height: 12),
                  for (var i = 0; i < task.passages.length; i++) ...[
                    if (i > 0) const SizedBox(height: 10),
                    _WritingChoiceCard(
                      key: Key('writing-choice-$i'),
                      label: CheckWording.promptChoiceLabel(i + 1),
                      passage: task.passages[i],
                      pictureSource: widget.services.pictures,
                      course: widget.services.course,
                      onTap: () => _selectPromptChoice(task, task.passages[i]),
                    ),
                  ],
                ] else ...[
                  if (selectedPassage != null) ...[
                    const SizedBox(height: 12),
                    _WritingPromptCard(
                      passage: selectedPassage,
                      canChange: needsChoice,
                      pictureSource: widget.services.pictures,
                      course: widget.services.course,
                      onChangeChoice: () => _clearPromptChoice(task),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Text(
                    CheckWording.yourAnswerIn(language.englishName),
                    style: NocheType.bodySmall.copyWith(
                      color: NocheColors.label,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Material(
                    type: MaterialType.transparency,
                    child: TextField(
                      key: const Key('writing-input'),
                      controller: _controller,
                      focusNode: _focusNode,
                      textDirection: textDir,
                      keyboardType: TextInputType.multiline,
                      textInputAction: TextInputAction.newline,
                      minLines: _taskIndex == 0 ? 6 : 8,
                      maxLines: null,
                      cursorColor: NocheColors.next,
                      style: NocheType.transcript.copyWith(
                        color: NocheColors.text,
                        textBaseline: TextBaseline.alphabetic,
                      ),
                      onChanged: _onDraftChanged,
                      decoration: InputDecoration(
                        filled: true,
                        fillColor: NocheColors.panel,
                        hintText: CheckWording.writeHereHint,
                        hintStyle: NocheType.transcript.copyWith(
                          color: NocheColors.label,
                          textBaseline: TextBaseline.alphabetic,
                        ),
                        contentPadding: const EdgeInsetsDirectional.fromSTEB(
                          16,
                          14,
                          16,
                          14,
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: const BorderSide(
                            color: NocheColors.line,
                            width: 1,
                          ),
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
              ],
            ),
          ),
        ),
        if (!isChoosing)
          _WritingDock(
            wordCount: wordCount,
            minWords: minWords,
            maxWords: maxWords,
            accentKeys: accentKeys,
            onTapAccent: _insertAccent,
            nextTaskNumber: _taskIndex < widget.paper.tasks.length - 1
                ? _taskIndex + 2
                : null,
            onGoNextTask: () => _switchTask(_taskIndex + 1),
            onFinish: _openConfirmFinishSheet,
          ),
      ],
    );
  }

  Widget _buildEndView() {
    final skillLower = CheckWording.skillName(CheckSkill.writing).toLowerCase();
    final allDone = widget.store.results.length == CheckSkill.values.length;
    final nextSkill = nextCheckSkillToOffer(
      widget.test,
      widget.store,
      CheckSkill.writing,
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
                  CheckWording.allSkillTitle(skillLower),
                  style: NocheType.placeTitle.copyWith(color: NocheColors.text),
                ),
                const SizedBox(height: 14),
                Text(
                  allDone
                      ? CheckWording.writingSavedAllDoneBody
                      : CheckWording.writingSavedWaitBody,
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

class _WritingChoiceCard extends StatelessWidget {
  const _WritingChoiceCard({
    super.key,
    required this.label,
    required this.passage,
    required this.pictureSource,
    required this.course,
    required this.onTap,
  });

  final String label;
  final CheckPassage passage;
  final PictureSource pictureSource;
  final CourseCatalog course;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final title = passage.title;
    final text = passage.text;
    final semantic = [
      label,
      if (title != null && title.isNotEmpty) title,
      if (text != null && text.isNotEmpty) text,
    ].join(', ');

    return Pressable(
      onPressed: onTap,
      semanticLabel: semantic,
      builder: (context, _) => Container(
        padding: const EdgeInsetsDirectional.all(14),
        decoration: BoxDecoration(
          color: NocheColors.panel,
          border: Border.all(color: NocheColors.line, width: 1),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label.toUpperCase(),
              style: NocheType.label.copyWith(color: NocheColors.label),
            ),
            if (passage.picture != null && passage.picture!.isNotEmpty) ...[
              const SizedBox(height: 8),
              CheckPictureBox(
                picture: passage.picture!,
                pictureSource: pictureSource,
                course: course,
                height: 120,
                borderRadius: 12,
              ),
            ],
            if (title != null && title.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                title,
                style: NocheType.primarySmall.copyWith(color: NocheColors.text),
              ),
            ],
            if (text != null && text.isNotEmpty) ...[
              const SizedBox(height: 6),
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

class _WritingPromptCard extends StatelessWidget {
  const _WritingPromptCard({
    required this.passage,
    required this.canChange,
    required this.pictureSource,
    required this.course,
    required this.onChangeChoice,
  });

  final CheckPassage passage;
  final bool canChange;
  final PictureSource pictureSource;
  final CourseCatalog course;
  final VoidCallback onChangeChoice;

  @override
  Widget build(BuildContext context) {
    final title = passage.title;
    final text = passage.text;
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
          if (passage.picture != null && passage.picture!.isNotEmpty) ...[
            CheckPictureBox(
              picture: passage.picture!,
              pictureSource: pictureSource,
              course: course,
              height: 140,
              borderRadius: 12,
            ),
            const SizedBox(height: 10),
          ],
          if (title != null && title.isNotEmpty) ...[
            Text(
              title,
              style: NocheType.primarySmall.copyWith(color: NocheColors.text),
            ),
            const SizedBox(height: 8),
          ],
          if (text != null && text.isNotEmpty)
            Text(
              text,
              style: NocheType.transcript.copyWith(color: NocheColors.text),
            ),
          for (final point in passage.points) ...[
            const SizedBox(height: 6),
            Text(
              point,
              style: NocheType.body.copyWith(color: NocheColors.label),
            ),
          ],
          if (canChange) ...[
            const SizedBox(height: 6),
            Pressable(
              key: const Key('writing-change-choice'),
              onPressed: onChangeChoice,
              semanticLabel: CheckWording.chooseTheOtherOne,
              builder: (context, _) => ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    CheckWording.chooseTheOtherOne,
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
        ],
      ),
    );
  }
}

class _WritingDock extends StatelessWidget {
  const _WritingDock({
    required this.wordCount,
    required this.minWords,
    required this.maxWords,
    required this.accentKeys,
    required this.onTapAccent,
    required this.nextTaskNumber,
    required this.onGoNextTask,
    required this.onFinish,
  });

  final int wordCount;
  final int minWords;
  final int maxWords;
  final List<String> accentKeys;
  final ValueChanged<String> onTapAccent;
  final int? nextTaskNumber;
  final VoidCallback onGoNextTask;
  final VoidCallback onFinish;

  @override
  Widget build(BuildContext context) {
    final inRange = wordCount >= minWords && wordCount <= maxWords;
    final barColor = inRange ? NocheColors.next : NocheColors.listening;
    final fillFraction = writingRangeBarFraction(wordCount, minWords, maxWords);

    return DecoratedBox(
      decoration: const BoxDecoration(
        color: NocheColors.panel,
        border: Border(top: BorderSide(color: NocheColors.line, width: 1)),
        borderRadius: BorderRadiusDirectional.only(
          topStart: Radius.circular(24),
          topEnd: Radius.circular(24),
        ),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 10, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              liveRegion: true,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    '$wordCount',
                    key: const Key('writing-word-count'),
                    style: NocheType.cardTitle.copyWith(
                      color: NocheColors.text,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      CheckWording.wordCountRecommended(
                        wordCount,
                        minWords,
                        maxWords,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NocheType.bodySmall.copyWith(
                        color: NocheColors.label,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            ExcludeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final width = constraints.maxWidth;
                      return Container(
                        height: 8,
                        decoration: BoxDecoration(
                          color: NocheColors.ground,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Stack(
                          children: [
                            PositionedDirectional(
                              start: width * 0.50,
                              width: width * 0.25,
                              top: 0,
                              bottom: 0,
                              child: const DecoratedBox(
                                decoration: BoxDecoration(
                                  color: NocheColors.line,
                                ),
                              ),
                            ),
                            PositionedDirectional(
                              start: 0,
                              width: width * fillFraction.clamp(0.0, 1.0),
                              top: 0,
                              bottom: 0,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: barColor,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 4),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final width = constraints.maxWidth;
                      final loCenter = width * 0.50;
                      final hiCenter = width * 0.75;
                      return SizedBox(
                        height: 16,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            PositionedDirectional(
                              start: (loCenter - 18).clamp(0.0, width - 36),
                              width: 36,
                              top: 0,
                              child: Text(
                                '$minWords',
                                textAlign: TextAlign.center,
                                style: NocheType.bodySmall.copyWith(
                                  color: NocheColors.label,
                                ),
                              ),
                            ),
                            PositionedDirectional(
                              start: (hiCenter - 18).clamp(0.0, width - 36),
                              width: 36,
                              top: 0,
                              child: Text(
                                '$maxWords',
                                textAlign: TextAlign.center,
                                style: NocheType.bodySmall.copyWith(
                                  color: NocheColors.label,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
            if (accentKeys.isNotEmpty) ...[
              const SizedBox(height: 8),
              Semantics(
                label: CheckWording.accentsGroupLabel,
                child: Row(
                  children: [
                    for (var i = 0; i < accentKeys.length; i++) ...[
                      if (i > 0) const SizedBox(width: 4),
                      Expanded(
                        child: Pressable(
                          key: Key('writing-accent-${accentKeys[i]}'),
                          onPressed: () => onTapAccent(accentKeys[i]),
                          semanticLabel: CheckWording.typeCharacter(
                            accentKeys[i],
                          ),
                          builder: (context, _) => Container(
                            height: 44,
                            decoration: BoxDecoration(
                              color: NocheColors.ground,
                              border: Border.all(
                                color: NocheColors.line,
                                width: 1,
                              ),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            alignment: AlignmentDirectional.center,
                            child: Text(
                              accentKeys[i],
                              style: NocheType.row.copyWith(
                                color: NocheColors.text,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
            const SizedBox(height: 10),
            Row(
              children: [
                if (nextTaskNumber != null) ...[
                  Expanded(
                    child: Pressable(
                      key: const Key('writing-next-task'),
                      onPressed: onGoNextTask,
                      semanticLabel: CheckWording.goToTask(nextTaskNumber!),
                      builder: (context, _) => Container(
                        height: NocheSize.touch,
                        padding: const EdgeInsetsDirectional.symmetric(
                          horizontal: 12,
                        ),
                        decoration: BoxDecoration(
                          color: NocheColors.ground,
                          border: Border.all(color: NocheColors.line, width: 1),
                          borderRadius: BorderRadius.circular(24),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Flexible(
                              child: Text(
                                CheckWording.goToTask(nextTaskNumber!),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: NocheType.buttonStrong.copyWith(
                                  color: NocheColors.text,
                                ),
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
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Pressable(
                    key: const Key('writing-finish'),
                    onPressed: onFinish,
                    semanticLabel: CheckWording.finishWriting,
                    builder: (context, _) => Container(
                      height: NocheSize.touch,
                      padding: const EdgeInsetsDirectional.symmetric(
                        horizontal: 14,
                      ),
                      decoration: BoxDecoration(
                        color: NocheColors.next,
                        borderRadius: BorderRadius.circular(24),
                      ),
                      alignment: AlignmentDirectional.center,
                      child: Text(
                        CheckWording.finishWriting,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NocheType.buttonStrong.copyWith(
                          color: NocheColors.onAccent,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
