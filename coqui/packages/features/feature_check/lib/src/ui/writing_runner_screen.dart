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
  final _draftSelections = <String, TextSelection>{};

  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  final ScrollController _scrollController = ScrollController(
    keepScrollOffset: false,
  );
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
      _answers = cloneAnswersMap(existing.answers);
    } else {
      _taskIndex = 0;
      _elapsedSeconds = 0;
      _startedAtMs = widget.services.clock.nowMs();
      _answers = <String, Object?>{};
    }

    _choices = readStringMap(_answers[checkWritingChoicesKey]);
    if (_choices.isNotEmpty) {
      _answers[checkWritingChoicesKey] = Map<String, String>.from(_choices);
    }

    if (widget.paper.tasks.isEmpty) {
      _phase = _WritingPhase.end;
      return;
    }

    _phase = _WritingPhase.run;
    _syncControllerFromCurrentTask();
    if (!hasValidResume) _persistProgress();
    _startSkillTimer();
  }

  String _answerKeyForTask(CheckTask task) =>
      task.scoredItems.isEmpty ? task.id : task.scoredItems.first.id;

  String _textForTaskIndex(int idx) {
    if (idx < 0 || idx >= widget.paper.tasks.length) return '';
    final raw = _answers[_answerKeyForTask(widget.paper.tasks[idx])];
    return raw is String ? raw : '';
  }

  void _syncCurrentDraftToAnswers() {
    if (widget.paper.tasks.isEmpty) return;
    _answers[_answerKeyForTask(widget.paper.tasks[_taskIndex])] =
        _controller.text;
  }

  void _syncControllerFromCurrentTask() {
    if (widget.paper.tasks.isEmpty) {
      _controller.clear();
      return;
    }
    final text = _textForTaskIndex(_taskIndex);
    final task = widget.paper.tasks[_taskIndex];
    _controller.value = TextEditingValue(
      text: text,
      selection:
          _draftSelections[task.id] ??
          TextSelection.collapsed(offset: text.length),
    );
  }

  @override
  void didUpdateWidget(WritingRunnerScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.paper.id != widget.paper.id ||
        oldWidget.test.id != widget.test.id) {
      _focusNode.unfocus();
      _draftSelections.clear();
      _closeActiveSheet = null;
      _stopSkillTimer();
      _initSession();
      _scrollToTop();
    }
  }

  @override
  void dispose() {
    _focusNode.unfocus();
    _closeActiveSheet = null;
    if (_phase == _WritingPhase.run && widget.paper.tasks.isNotEmpty) {
      _syncCurrentDraftToAnswers();
      _persistProgress();
    }
    _stopSkillTimer();
    _scrollController.dispose();
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _startSkillTimer() {
    _skillTimer?.cancel();
    _skillTimer = Timer.periodic(CheckMotion.timerTick, (_) {
      if (!mounted || _phase != _WritingPhase.run) return;
      setState(() => _elapsedSeconds++);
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
    final key = _answerKeyForTask(widget.paper.tasks[_taskIndex]);
    setState(() => _answers[key] = text);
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
    _controller.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: start + glyph.length),
    );
    _focusNode.requestFocus();
    _onDraftChanged(nextText);
  }

  void _switchTask(int newIndex) {
    if (_phase != _WritingPhase.run || widget.paper.tasks.isEmpty) return;
    final clamped = newIndex.clamp(0, widget.paper.tasks.length - 1);
    if (clamped == _taskIndex) return;
    _syncCurrentDraftToAnswers();
    final selection = _controller.selection;
    if (selection.isValid) {
      _draftSelections[widget.paper.tasks[_taskIndex].id] = selection;
    }
    _focusNode.unfocus();
    setState(() => _taskIndex = clamped);
    _syncControllerFromCurrentTask();
    _scrollToTop();
    _persistProgress();
  }

  void _selectPromptChoice(CheckTask task, CheckPassage passage) {
    if (_phase != _WritingPhase.run) return;
    _focusNode.unfocus();
    setState(() {
      _choices[task.id] = passage.id;
      _answers[checkWritingChoicesKey] = Map<String, String>.from(_choices);
    });
    _scrollToTop();
    _persistProgress();
  }

  void _clearPromptChoice(CheckTask task) {
    if (_phase != _WritingPhase.run) return;
    _focusNode.unfocus();
    setState(() {
      _choices.remove(task.id);
      _answers[checkWritingChoicesKey] = Map<String, String>.from(_choices);
      _answers.remove(_answerKeyForTask(task));
      _draftSelections.remove(task.id);
      _controller.clear();
    });
    _scrollToTop();
    _persistProgress();
  }

  void _scrollToTop() {
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
  }

  void _leaveAndSave() {
    if (!mounted) return;
    _focusNode.unfocus();
    _stopSkillTimer();
    if (_phase == _WritingPhase.run && widget.paper.tasks.isNotEmpty) {
      _syncCurrentDraftToAnswers();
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
    _focusNode.unfocus();
    _stopSkillTimer();
    _syncCurrentDraftToAnswers();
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
    setState(() => _phase = _WritingPhase.end);
  }

  void _openLeaveSheet() {
    _focusNode.unfocus();
    showCheckLeaveSheet(
      context: context,
      skill: CheckSkill.writing,
      onLeaveConfirm: _leaveAndSave,
      onActiveSheetChanged: (close) => _closeActiveSheet = close,
      currentActiveSheet: () => _closeActiveSheet,
    );
  }

  void _openConfirmFinishSheet() {
    _focusNode.unfocus();
    _syncCurrentDraftToAnswers();
    final summaries = [
      for (var i = 0; i < widget.paper.tasks.length; i++)
        CheckWording.writingTaskWordSummary(
          i + 1,
          countCheckWords(_textForTaskIndex(i)),
        ),
    ];
    showCheckConfirmSheet(
      context: context,
      title: CheckWording.confirmFinishWritingTitle,
      body: '${summaries.join(' ')} ${CheckWording.cantChangeTextsAfter}',
      primaryLabel: CheckWording.finishWriting,
      primaryKey: const Key('writing-finish-confirm'),
      onPrimaryPressed: _finishWriting,
      secondaryLabel: CheckWording.keepWriting,
      onActiveSheetChanged: (close) => _closeActiveSheet = close,
      currentActiveSheet: () => _closeActiveSheet,
    );
  }

  CheckPassage? _selectedPassageFor(CheckTask task) {
    if (task.passages.isEmpty) return null;
    if (task.choosePromptCount != null &&
        task.choosePromptCount! > 0 &&
        task.passages.length > 1) {
      final chosenId = _choices[task.id];
      if (chosenId == null) return null;
      return task.passages.where((p) => p.id == chosenId).firstOrNull;
    }
    return task.passages.first;
  }

  @override
  Widget build(BuildContext context) {
    final skillName = CheckWording.skillName(CheckSkill.writing);
    final totalTasks = math.max(1, widget.paper.tasks.length);
    final displayedTaskNumber = (_taskIndex + 1).clamp(1, totalTasks);

    // A resizing parent Scaffold already consumes this inset.
    return Padding(
      padding: EdgeInsetsDirectional.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: CheckRunnerScaffold(
        skillUpper: skillName.toUpperCase(),
        subtitle: CheckWording.taskOf(displayedTaskNumber, totalTasks),
        clock: formatCheckClock(
          widget.paper.timeLimitSeconds - _elapsedSeconds,
        ),
        totalTasks: totalTasks,
        currentTask: displayedTaskNumber,
        centerBody: true,
        onClose: () {
          if (_phase == _WritingPhase.end) {
            widget.onLeave();
          } else {
            _openLeaveSheet();
          }
        },
        child: switch (_phase) {
          _WritingPhase.run => _buildRunView(),
          _WritingPhase.end => _buildEndView(),
        },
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
            key: const Key('writing-scroll'),
            controller: _scrollController,
            primary: false,
            padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 32),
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
                    _WritingPromptOption(
                      key: Key('writing-choice-$i'),
                      label: CheckWording.promptChoiceLabel(i + 1),
                      passage: task.passages[i],
                      onTap: () => _selectPromptChoice(task, task.passages[i]),
                    ),
                  ],
                ] else ...[
                  if (selectedPassage != null) ...[
                    const SizedBox(height: 12),
                    CheckContextCard(
                      passage: selectedPassage,
                      pictureHeight: 140,
                      includePictureSemanticLabel: false,
                      header: needsChoice
                          ? _SelectedWritingPrompt(
                              number:
                                  task.passages.indexOf(selectedPassage) + 1,
                              onChange: () => _clearPromptChoice(task),
                            )
                          : null,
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
                  KeyedSubtree(
                    key: ValueKey((task.id, selectedPassage?.id)),
                    child: _buildEditor(textDir),
                  ),
                ],
              ],
            ),
          ),
        ),
        _WritingDock(
          key: const Key('writing-dock'),
          wordCount: countCheckWords(_controller.text),
          minWords: minWords,
          maxWords: maxWords,
          accentKeys: isChoosing ? const [] : accentKeysForLanguage(language),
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

  Widget _buildEditor(TextDirection textDir) {
    OutlineInputBorder border(Color color, double width) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: BorderSide(color: color, width: width),
    );
    return Material(
      type: MaterialType.transparency,
      child: TextField(
        key: const Key('writing-input'),
        controller: _controller,
        focusNode: _focusNode,
        textDirection: textDir,
        keyboardType: TextInputType.multiline,
        textInputAction: TextInputAction.newline,
        minLines: _taskIndex == 0 ? 6 : 8,
        maxLines: 8,
        // Opt out of web autofill so the engine removes the textarea on exit.
        autofillHints: null,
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
          contentPadding: const EdgeInsetsDirectional.fromSTEB(16, 14, 16, 14),
          enabledBorder: border(NocheColors.line, 1),
          focusedBorder: border(NocheColors.listening, 1.5),
        ),
      ),
    );
  }

  Widget _buildEndView() {
    final skillLower = CheckWording.skillName(CheckSkill.writing).toLowerCase();
    final allDone = widget.store.results.length == CheckSkill.values.length;
    return CheckSkillEndView(
      test: widget.test,
      store: widget.store,
      skill: CheckSkill.writing,
      title: CheckWording.allSkillTitle(skillLower),
      body: allDone
          ? CheckWording.writingSavedAllDoneBody
          : CheckWording.writingSavedWaitBody,
      onLeave: widget.onLeave,
      onGoNextSkill: widget.onGoNextSkill,
      onOpenResults: widget.onOpenResults,
    );
  }
}

class _SelectedWritingPrompt extends StatelessWidget {
  const _SelectedWritingPrompt({required this.number, required this.onChange});

  final int number;
  final VoidCallback onChange;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const NocheIcon(NocheIcons.check, size: 18, color: NocheColors.next),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            CheckWording.selectedPromptChoice(number),
            style: NocheType.labelStrong.copyWith(color: NocheColors.next),
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Pressable(
            key: const Key('writing-change-choice'),
            onPressed: onChange,
            semanticLabel: CheckWording.chooseTheOtherOne,
            builder: (context, _) => ConstrainedBox(
              constraints: const BoxConstraints(minHeight: NocheSize.touch),
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: Text(
                  CheckWording.chooseTheOtherOne,
                  textAlign: TextAlign.end,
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
    );
  }
}

class _WritingPromptOption extends StatelessWidget {
  const _WritingPromptOption({
    super.key,
    required this.label,
    required this.passage,
    required this.onTap,
  });

  final String label;
  final CheckPassage passage;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final title = passage.title;
    final headline = title != null && title.trim().isNotEmpty
        ? title
        : passage.text ?? '';
    return Semantics(
      checked: false,
      inMutuallyExclusiveGroup: true,
      child: Pressable(
        onPressed: onTap,
        semanticsButton: false,
        semanticLabel: headline.isEmpty ? label : '$label, $headline',
        builder: (context, _) => ExcludeSemantics(
          child: Container(
            constraints: const BoxConstraints(minHeight: NocheSize.touch),
            padding: const EdgeInsetsDirectional.all(12),
            decoration: BoxDecoration(
              color: NocheColors.panel,
              border: Border.all(color: NocheColors.line),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: NocheColors.label, width: 2),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label.toUpperCase(),
                        style: NocheType.label.copyWith(
                          color: NocheColors.label,
                        ),
                      ),
                      if (headline.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          headline,
                          style: NocheType.primarySmall.copyWith(
                            color: NocheColors.text,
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
      ),
    );
  }
}

class _WritingDock extends StatelessWidget {
  const _WritingDock({
    super.key,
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
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        height: 8,
                        decoration: BoxDecoration(
                          color: NocheColors.ground,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Stack(
                          children: [
                            _barSeg(
                              width * 0.50,
                              width * 0.25,
                              NocheColors.line,
                            ),
                            _barSeg(
                              0,
                              width * fillFraction.clamp(0.0, 1.0),
                              barColor,
                              radius: 4,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 4),
                      SizedBox(
                        height: 16,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            _rangeMark(width, 0.50, '$minWords'),
                            _rangeMark(width, 0.75, '$maxWords'),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
            if (accentKeys.isNotEmpty) ...[
              const SizedBox(height: 8),
              CheckAccentKeys(keys: accentKeys, onTap: onTapAccent),
            ],
            const SizedBox(height: 10),
            Row(
              children: [
                if (nextTaskNumber != null) ...[
                  Expanded(
                    child: _dockAction(
                      key: const Key('writing-next-task'),
                      label: CheckWording.goToTask(nextTaskNumber!),
                      onPressed: onGoNextTask,
                      primary: true,
                      trailing: const NocheIcon(
                        CheckIcons.chevronForward,
                        size: 18,
                        color: NocheColors.onAccent,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: _dockAction(
                    key: const Key('writing-finish'),
                    label: CheckWording.finishWriting,
                    onPressed: onFinish,
                    primary: nextTaskNumber == null,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _barSeg(double start, double width, Color color, {double radius = 0}) {
    return PositionedDirectional(
      start: start,
      width: width,
      top: 0,
      bottom: 0,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: color,
          borderRadius: radius > 0 ? BorderRadius.circular(radius) : null,
        ),
      ),
    );
  }

  Widget _rangeMark(double width, double frac, String text) {
    return PositionedDirectional(
      start: (width * frac - 18).clamp(0.0, width - 36),
      width: 36,
      top: 0,
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: NocheType.bodySmall.copyWith(color: NocheColors.label),
      ),
    );
  }

  Widget _dockAction({
    required Key key,
    required String label,
    required VoidCallback onPressed,
    required bool primary,
    Widget? trailing,
  }) {
    final fg = primary ? NocheColors.onAccent : NocheColors.text;
    final text = Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: NocheType.buttonStrong.copyWith(color: fg),
    );
    return Pressable(
      key: key,
      onPressed: onPressed,
      semanticLabel: label,
      builder: (context, _) => Container(
        height: NocheSize.touch,
        padding: const EdgeInsetsDirectional.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: primary ? NocheColors.next : NocheColors.ground,
          border: !primary
              ? Border.all(color: NocheColors.line, width: 1)
              : null,
          borderRadius: BorderRadius.circular(24),
        ),
        alignment: AlignmentDirectional.center,
        child: trailing == null
            ? text
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(child: text),
                  const SizedBox(width: 4),
                  trailing,
                ],
              ),
      ),
    );
  }
}

/// The row of accent and punctuation keys under a writing field. Tapping a key
/// calls [onTap] and never takes focus away from the field being typed in.
class CheckAccentKeys extends StatelessWidget {
  const CheckAccentKeys({super.key, required this.keys, required this.onTap});

  final List<String> keys;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: CheckWording.accentsGroupLabel,
      child: Row(
        children: [
          for (var i = 0; i < keys.length; i++) ...[
            if (i > 0) const SizedBox(width: 4),
            Expanded(
              child: Pressable(
                key: Key('writing-accent-${keys[i]}'),
                onPressed: () => onTap(keys[i]),
                semanticLabel: CheckWording.typeCharacter(keys[i]),
                builder: (context, _) => Container(
                  height: 44,
                  decoration: BoxDecoration(
                    color: NocheColors.ground,
                    border: Border.all(color: NocheColors.line, width: 1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  alignment: AlignmentDirectional.center,
                  child: Text(
                    keys[i],
                    style: NocheType.row.copyWith(color: NocheColors.text),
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
