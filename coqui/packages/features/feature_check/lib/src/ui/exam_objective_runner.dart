import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_check/src/logic/check_engine.dart';
import 'package:feature_check/src/logic/exam_controller.dart';
import 'package:feature_check/src/logic/exam_session.dart';
import 'package:feature_check/src/motion.dart';
import 'package:feature_check/src/ui/check_runner_chrome.dart';
import 'package:feature_check/src/ui/exam_common.dart';
import 'package:feature_check/src/ui/skill_runner_screen.dart';
import 'package:feature_check/src/wording.dart';
import 'package:material_ui/material_ui.dart';

/// Runs the Reading or Listening paper of a stage exam: tasks, a worked example
/// first on each task, then every question on its own page, with a dock below
/// (`Etapa-Lectura.dc.html`, `Etapa-Escucha.dc.html`).
///
/// Nothing shows right or wrong. The paper's clock is the controller's wall
/// clock; when it ends the paper ends by itself with what was answered.
class ExamObjectiveRunner extends StatefulWidget {
  const ExamObjectiveRunner({
    super.key,
    required this.services,
    required this.controller,
    required this.skill,
    required this.soundTestClipId,
    required this.imageUrl,
    required this.imageProvider,
    required this.onLeave,
    required this.onFinished,
  });

  final Services services;
  final ExamController controller;
  final CheckSkill skill;
  final String? soundTestClipId;
  final CheckImageUrl imageUrl;
  final CheckImageProvider imageProvider;
  final VoidCallback onLeave;
  final ValueChanged<bool> onFinished;

  @override
  State<ExamObjectiveRunner> createState() => _ExamObjectiveRunnerState();
}

class _ExamObjectiveRunnerState extends State<ExamObjectiveRunner> {
  late final CheckPaper _paper = widget.controller.paperOf(widget.skill);
  late final ExamTicker _ticker = ExamTicker(
    controller: widget.controller,
    skill: widget.skill,
    onTick: _onTick,
  );

  bool _sound = false;
  bool _ended = false;
  VoidCallback? _closeSheet;

  Timer? _soundTimer;
  int _soundToken = 0;

  CheckAudioPhase _audioPhase = CheckAudioPhase.idle;
  double _audioProgress = 0;
  int _audioToken = 0;
  String? _audioKey;
  Timer? _waitTimer;
  Completer<void>? _waitCompleter;

  ExamController get _c => widget.controller;
  CheckSkill get _skill => widget.skill;
  ExamPaperSession get _s => _c.sessionOf(_skill);
  bool get _listening => _skill == CheckSkill.listening;

  int get _taskIndex => _s.taskIndex.clamp(0, _paper.tasks.length - 1);
  CheckTask get _task => _paper.tasks[_taskIndex];
  int get _pageIndex => _s.pageIndex.clamp(0, _task.items.length - 1);
  CheckItem get _item => _task.items[_pageIndex];

  @override
  void initState() {
    super.initState();
    if (_paper.requiresAudioCheck && !_s.started) {
      _sound = true;
      unawaited(_runSoundLoop(_soundToken));
    } else {
      _beginRun();
    }
  }

  void _beginRun() {
    _c.startClock(_skill);
    _ticker.start();
    WidgetsBinding.instance.addPostFrameCallback((_) => _onTick());
    _syncAudio();
  }

  @override
  void dispose() {
    _closeSheet = null;
    _soundToken++;
    _soundTimer?.cancel();
    _ticker.stop();
    _cancelAudio(stop: false);
    if (!_ended) unawaited(widget.services.clips.stop());
    _c.flush();
    super.dispose();
  }

  // ── clock ─────────────────────────────────────────────────────────────────

  void _onTick() {
    if (!mounted || _ended || _sound) return;
    setState(() {});
    if (_c.timeIsUp(_skill)) _endByTime();
  }

  void _endByTime() {
    if (_ended) return;
    final close = _closeSheet;
    _closeSheet = null;
    close?.call();
    _finish(timedOut: true);
  }

  void _finish({required bool timedOut}) {
    if (_ended) return;
    _ended = true;
    final sheet = _closeSheet;
    _closeSheet = null;
    sheet?.call();
    _ticker.stop();
    _cancelAudio(stop: true);
    _c.finishPaper(_skill, timedOut: timedOut);
    widget.onFinished(timedOut);
  }

  void _leave() {
    if (_ended) return;
    _ended = true;
    _soundToken++;
    _ticker.stop();
    _cancelAudio(stop: true);
    _c.flush();
    widget.onLeave();
  }

  // ── sound test ────────────────────────────────────────────────────────────

  Future<void> _runSoundLoop(int token) async {
    await widget.services.clips.unlock();
    final clipId = widget.soundTestClipId;
    while (mounted && _sound && token == _soundToken) {
      if (clipId != null && clipId.isNotEmpty) {
        final failed = await widget.services.clips.preload([clipId]);
        if (!mounted || !_sound || token != _soundToken) return;
        if (failed.isEmpty) {
          await widget.services.clips.play(clipId);
        } else {
          widget.services.clips.tone(440, dur: 0.25);
        }
      } else {
        widget.services.clips.tone(440, dur: 0.25);
      }
      if (!mounted || !_sound || token != _soundToken) return;
      final done = Completer<void>();
      _soundTimer = Timer(CheckMotion.soundTestGap, done.complete);
      await done.future;
    }
  }

  void _startFromSound() {
    _soundToken++;
    _soundTimer?.cancel();
    unawaited(widget.services.clips.stop());
    setState(() => _sound = false);
    _beginRun();
  }

  // ── listening audio ───────────────────────────────────────────────────────

  ({String key, String clipId})? _clipForPage() {
    if (!_listening) return null;
    final id = _task.clipId;
    if (id != null) return (key: _task.id, clipId: id);
    final own = _item.clipId;
    return own == null ? null : (key: _item.id, clipId: own);
  }

  int get _maxPlays => _task.maxPlays > 0 ? _task.maxPlays : 2;

  /// Starts what the page needs: nothing when its clip is already running.
  void _syncAudio() {
    final clip = _clipForPage();
    if (clip == null) {
      _cancelAudio(stop: true);
      _audioKey = null;
      return;
    }
    if (clip.key == _audioKey) return;
    _cancelAudio(stop: true);
    _audioKey = clip.key;
    unawaited(_runAudio(clip.key, clip.clipId, _audioToken));
  }

  void _retryAudio() {
    final clip = _clipForPage();
    if (clip == null) return;
    _cancelAudio(stop: true);
    _audioKey = clip.key;
    unawaited(_runAudio(clip.key, clip.clipId, _audioToken));
  }

  void _cancelAudio({required bool stop}) {
    _audioToken++;
    _waitTimer?.cancel();
    _waitTimer = null;
    final w = _waitCompleter;
    _waitCompleter = null;
    if (w != null && !w.isCompleted) w.complete();
    if (stop) unawaited(widget.services.clips.stop());
  }

  bool _live(int token) => mounted && !_ended && token == _audioToken;

  Future<bool> _wait(Duration d, int token) async {
    if (!_live(token)) return false;
    final done = Completer<void>();
    _waitCompleter = done;
    _waitTimer = Timer(d, done.complete);
    await done.future;
    return _live(token);
  }

  void _setPlays(String key, int n) =>
      _c.update(_skill, (s) => s.copyWith(plays: {...s.plays, key: n}));

  void _setAudio(CheckAudioPhase phase, double progress) {
    if (!mounted) return;
    setState(() {
      _audioPhase = phase;
      _audioProgress = progress;
    });
  }

  Future<void> _runAudio(String key, String clipId, int token) async {
    final max = _maxPlays;
    var plays = _s.plays[key] ?? 0;
    if (plays >= max) {
      _setAudio(CheckAudioPhase.finished, 1);
      return;
    }
    if (plays == 0) {
      _setAudio(CheckAudioPhase.preRead, 0);
      final preRead = _task.preReadSeconds == null
          ? CheckMotion.defaultPreRead
          : CheckMotion.seconds(_task.preReadSeconds!);
      if (!await _wait(preRead, token)) return;
    }
    while (plays < max) {
      if (plays > 0) {
        _setAudio(CheckAudioPhase.betweenPlays, 0.5);
        if (!await _wait(CheckMotion.betweenPlays, token)) return;
      }
      final failed = await widget.services.clips.preload([clipId]);
      if (!_live(token)) return;
      var ok = failed.isEmpty;
      if (ok) {
        // A play counts when it STARTS, and is saved at once.
        plays++;
        _setPlays(key, plays);
        _setAudio(
          plays == 1
              ? CheckAudioPhase.playingFirst
              : CheckAudioPhase.playingSecond,
          plays == 1 ? 0.35 : 0.85,
        );
        ok = await widget.services.clips.play(clipId);
        if (!_live(token)) return;
        if (!ok) {
          plays--;
          _setPlays(key, plays);
        }
      }
      if (!ok) {
        _setAudio(CheckAudioPhase.failed, 0);
        return;
      }
    }
    _setAudio(CheckAudioPhase.finished, 1);
  }

  // ── pages ─────────────────────────────────────────────────────────────────

  void _goTo(int task, int page) {
    _c.update(_skill, (s) => s.copyWith(taskIndex: task, pageIndex: page));
    setState(() {});
    _syncAudio();
  }

  bool get _canBack =>
      _pageIndex > 0 || (_paper.allowsTaskNavigation && _taskIndex > 0);

  void _back() {
    if (_pageIndex > 0) {
      _goTo(_taskIndex, _pageIndex - 1);
    } else if (_paper.allowsTaskNavigation && _taskIndex > 0) {
      _goTo(_taskIndex - 1, _paper.tasks[_taskIndex - 1].items.length - 1);
    }
  }

  void _next() {
    final lastPage = _pageIndex >= _task.items.length - 1;
    if (!lastPage) return _goTo(_taskIndex, _pageIndex + 1);
    if (_taskIndex >= _paper.tasks.length - 1) return _askFinish();
    final answered = countTaskAnswered(_task, _s.answers);
    final total = _task.scoredItems.length;
    if (_paper.allowsTaskNavigation || answered >= total) {
      return _goTo(_taskIndex + 1, 0);
    }
    showExamSheet(
      context: context,
      title: ExamWording.nextTaskTitle,
      body: ExamWording.cantReturnToTask(answered, total),
      primaryLabel: ExamWording.nextTask,
      primaryKey: const Key('exam-next-task-confirm'),
      onPrimary: () => _goTo(_taskIndex + 1, 0),
      secondaryLabel: CheckWording.keepWorkingOnIt,
      onActiveSheetChanged: (close) => _closeSheet = close,
      currentActiveSheet: () => _closeSheet,
    );
  }

  void _askFinish() {
    showExamSheet(
      context: context,
      title: ExamWording.finishTitle(CheckWording.skillName(_skill)),
      body: ExamWording.finishBody(
        _c.answeredCount(_skill),
        _c.questionCount(_skill),
      ),
      primaryLabel: ExamWording.finishPaper,
      primaryKey: const Key('exam-finish-confirm'),
      onPrimary: () => _finish(timedOut: false),
      secondaryLabel: CheckWording.keepWorkingOnIt,
      onActiveSheetChanged: (close) => _closeSheet = close,
      currentActiveSheet: () => _closeSheet,
    );
  }

  void _select(CheckOption option) {
    if (_ended || _item.isExample) return;
    final id = _item.id;
    _c.update(
      _skill,
      (s) => s.copyWith(answers: {...s.answers, id: option.id}),
    );
    setState(() {});
  }

  // ── build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final skillName = CheckWording.skillName(_skill);
    final tasks = _paper.tasks.length;
    return CheckRunnerScaffold(
      skillUpper: ExamWording.skillUpper(_c.test.stage!, skillName),
      subtitle: _sound
          ? CheckWording.soundTest
          : CheckWording.taskOf(_taskIndex + 1, tasks),
      clock: formatCheckClock(_c.remainingSeconds(_skill)),
      totalTasks: _sound ? 1 : _task.items.length,
      currentTask: _sound ? 0 : _pageIndex + 1,
      onClose: _sound
          ? _leave
          : () => showExamLeaveSheet(
              context: context,
              onLeave: _leave,
              onActiveSheetChanged: (close) => _closeSheet = close,
              currentActiveSheet: () => _closeSheet,
            ),
      child: _sound
          ? CheckSoundTestView(onStart: _startFromSound, onLeave: _leave)
          : _buildRun(),
    );
  }

  List<CheckOption> _optionsOf(CheckItem item) =>
      item.options.isNotEmpty ? item.options : _task.sharedOptions;

  String _letter(List<CheckOption> options, int i) {
    final label = options[i].label;
    return label != null && label.isNotEmpty
        ? label
        : checkLetterFor(i, uppercase: true);
  }

  /// Letters of worked examples that no scored item of the task shares.
  Set<String> get _exampleOnly {
    final scored = {
      for (final i in _task.scoredItems) i.answerKey.correctOptionId,
    };
    return {
      for (final i in _task.items)
        if (i.isExample &&
            i.answerKey.correctOptionId != null &&
            !scored.contains(i.answerKey.correctOptionId))
          i.answerKey.correctOptionId!,
    };
  }

  Widget _buildRun() {
    final task = _task;
    final item = _item;
    final matches =
        task.kind == CheckTaskKind.match ||
        task.kind == CheckTaskKind.optionBank;
    final clip = _clipForPage();
    final passage = task.passages.isEmpty
        ? null
        : task.passages.firstWhere(
            (p) => p.id == item.passageId,
            orElse: () => task.passages.first,
          );

    return LayoutBuilder(
      builder: (context, constraints) {
        final dockMax = constraints.maxHeight * 0.54;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: SingleChildScrollView(
                key: const Key('exam-upper'),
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
                    if (clip != null) ...[
                      const SizedBox(height: 10),
                      CheckListeningAudioCard(
                        phase: _audioPhase,
                        progress: _audioProgress,
                        completedPlays: _s.plays[clip.key] ?? 0,
                        onRetryAudio: _retryAudio,
                      ),
                    ],
                    const SizedBox(height: 12),
                    if (matches)
                      _buildCards()
                    else if (passage != null &&
                        (passage.text ?? passage.title) != null)
                      ExamCard(title: passage.title, text: passage.text),
                  ],
                ),
              ),
            ),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: dockMax),
              child: _buildDock(matches),
            ),
          ],
        );
      },
    );
  }

  // The cards of a match task: the passages when there are as many as shared
  // options (Reading), else the shared options themselves.
  Widget _buildCards() {
    final task = _task;
    final shared = task.sharedOptions;
    final byPassage =
        task.passages.isNotEmpty && task.passages.length == shared.length;
    final example = _exampleOnly;
    final answered = _s.answers[_item.id];
    Widget card(int i) {
      final option = shared[i];
      final letter = _letter(shared, i);
      final isExample = example.contains(option.id);
      final passage = byPassage ? task.passages[i] : null;
      final text = byPassage
          ? passage!.text
          : stripOwnLabel(option.text ?? '', option.label);
      return _OptionCard(
        key: Key('exam-card-${option.id}'),
        letter: letter,
        title: byPassage ? stripOwnLabel(passage!.title ?? '', letter) : null,
        text: text,
        picture: option.picture,
        services: widget.services,
        imageUrl: widget.imageUrl,
        imageProvider: widget.imageProvider,
        selected: _item.isExample
            ? option.id == _item.answerKey.correctOptionId
            : answered == option.id,
        marked: isExample,
        onTap: _item.isExample || isExample ? null : () => _select(option),
      );
    }

    if (shared.any((o) => o.picture != null)) {
      return Column(
        children: [
          for (var i = 0; i < shared.length; i += 3) ...[
            if (i > 0) const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var j = i; j < i + 3; j++) ...[
                  if (j > i) const SizedBox(width: 8),
                  Expanded(
                    child: j < shared.length ? card(j) : const SizedBox(),
                  ),
                ],
              ],
            ),
          ],
        ],
      );
    }
    return Column(
      children: [
        for (var i = 0; i < shared.length; i++) ...[
          if (i > 0) const SizedBox(height: 8),
          card(i),
        ],
      ],
    );
  }

  Widget _buildDock(bool matches) {
    final task = _task;
    final item = _item;
    final scored = task.scoredItems;
    final label = item.isExample
        ? ExamWording.exampleLabel
        : CheckWording.questionOf(scored.indexOf(item) + 1, scored.length);
    final lastTask = _taskIndex >= _paper.tasks.length - 1;
    final lastPage = _pageIndex >= task.items.length - 1;
    return DecoratedBox(
      key: const Key('exam-dock'),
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
                    label.toUpperCase(),
                    style: NocheType.label.copyWith(color: NocheColors.label),
                  ),
                  if (item.prompt.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      item.prompt,
                      style: NocheType.lessonPrompt.copyWith(
                        color: NocheColors.text,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  if (matches) _buildLetterGrid() else _buildAnswers(),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 10, 16, 16),
            child: ExamFooterRow(
              backLabel: CheckWording.back,
              onBack: _canBack ? _back : null,
              nextLabel: !lastPage
                  ? CheckWording.next
                  : (lastTask ? ExamWording.finishPaper : ExamWording.nextTask),
              onNext: _next,
            ),
          ),
        ],
      ),
    );
  }

  String? _chosenFor(CheckItem item) {
    if (item.isExample) return item.answerKey.correctOptionId;
    final raw = _s.answers[item.id];
    return raw is String ? raw : null;
  }

  Widget _buildAnswers() {
    final item = _item;
    final options = _optionsOf(item);
    final chosen = _chosenFor(item);
    final pictured =
        options.isNotEmpty && options.any((o) => o.picture != null);
    final example = item.isExample;
    if (pictured) {
      return IgnorePointer(
        ignoring: example,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < options.length; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(
                child: _PictureTile(
                  key: Key('exam-pic-$i'),
                  option: options[i],
                  letter: _letter(options, i),
                  selected: chosen == options[i].id,
                  services: widget.services,
                  imageUrl: widget.imageUrl,
                  imageProvider: widget.imageProvider,
                  onTap: () => _select(options[i]),
                ),
              ),
            ],
          ],
        ),
      );
    }
    return IgnorePointer(
      ignoring: example,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < options.length; i++) ...[
            if (i > 0) const SizedBox(height: 8),
            CheckOptionTile(
              key: Key('exam-opt-$i'),
              option: CheckOption(
                id: options[i].id,
                text: stripOwnLabel(
                  options[i].text ?? options[i].label ?? '',
                  options[i].label,
                ),
              ),
              letter: _letter(options, i),
              selected: chosen == options[i].id,
              compact: false,
              pictureSource: widget.services.pictures,
              course: widget.services.course,
              onTap: () => _select(options[i]),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildLetterGrid() {
    final item = _item;
    final options = _optionsOf(item);
    final chosen = _chosenFor(item);
    final example = _exampleOnly;
    final cols = options.length <= 10 ? 5 : 6;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            const gap = 8.0;
            final w = ((constraints.maxWidth - gap * (cols - 1)) / cols)
                .floorToDouble();
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (var i = 0; i < options.length; i++)
                  _LetterButton(
                    key: Key('exam-letter-${options[i].id}'),
                    letter: _letter(options, i),
                    width: w,
                    selected: chosen == options[i].id,
                    marked: example.contains(options[i].id),
                    onTap: item.isExample || example.contains(options[i].id)
                        ? null
                        : () => _select(options[i]),
                  ),
              ],
            );
          },
        ),
        for (var i = 0; i < options.length; i++)
          if (example.contains(options[i].id)) ...[
            const SizedBox(height: 8),
            Text(
              ExamWording.exampleLetter(_letter(options, i)),
              style: NocheType.bodySmall.copyWith(color: NocheColors.label),
            ),
          ],
      ],
    );
  }
}

/// A letter button of the match dock.
class _LetterButton extends StatelessWidget {
  const _LetterButton({
    super.key,
    required this.letter,
    required this.width,
    required this.selected,
    required this.marked,
    required this.onTap,
  });

  final String letter;
  final double width;
  final bool selected;
  final bool marked;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onPressed: onTap,
      selected: selected,
      semanticLabel: marked ? '$letter, ${CheckWording.exampleLabel}' : letter,
      builder: (context, _) => Container(
        width: width,
        height: 44,
        decoration: BoxDecoration(
          color: selected ? NocheColors.listening : NocheColors.ground,
          border: Border.all(
            color: selected ? NocheColors.listening : NocheColors.line,
            width: selected ? 2 : 1,
          ),
          borderRadius: BorderRadius.circular(14),
        ),
        alignment: AlignmentDirectional.center,
        child: Text(
          letter,
          style: NocheType.buttonStrong.copyWith(
            color: selected
                ? NocheColors.ground
                : (marked ? NocheColors.label : NocheColors.text),
          ),
        ),
      ),
    );
  }
}

/// A card of the upper part of a match task: a passage or a shared option.
class _OptionCard extends StatelessWidget {
  const _OptionCard({
    super.key,
    required this.letter,
    required this.title,
    required this.text,
    required this.picture,
    required this.services,
    required this.imageUrl,
    required this.imageProvider,
    required this.selected,
    required this.marked,
    required this.onTap,
  });

  final String letter;
  final String? title;
  final String? text;
  final String? picture;
  final Services services;
  final CheckImageUrl imageUrl;
  final CheckImageProvider imageProvider;
  final bool selected;
  final bool marked;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final pic = picture;
    final body = Container(
      padding: const EdgeInsetsDirectional.all(12),
      decoration: BoxDecoration(
        color: NocheColors.lessonPanel,
        border: Border.all(
          color: selected ? NocheColors.listening : NocheColors.chip,
          width: selected ? 2 : 1,
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: pic != null
          ? Column(
              children: [
                ExamPicture(
                  picture: pic,
                  letter: letter,
                  services: services,
                  imageUrl: imageUrl,
                  imageProvider: imageProvider,
                ),
                const SizedBox(height: 8),
                CheckLetterBadge(
                  letter: letter,
                  selected: selected,
                  small: false,
                ),
              ],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CheckLetterBadge(
                  letter: letter,
                  selected: selected,
                  small: false,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (title != null && title!.isNotEmpty)
                        Text(
                          title!,
                          style: NocheType.rowTitle.copyWith(
                            color: NocheColors.text,
                          ),
                        ),
                      if (text != null && text!.isNotEmpty)
                        Text(
                          text!,
                          style: NocheType.body.copyWith(
                            color: NocheColors.text,
                          ),
                        ),
                      if (marked)
                        Text(
                          CheckWording.exampleLabel.toUpperCase(),
                          style: NocheType.labelStrong.copyWith(
                            color: NocheColors.listening,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
    );
    return Pressable(
      onPressed: onTap,
      selected: selected,
      scaleOnPress: pic == null,
      semanticLabel: [
        letter,
        if (pic != null) ExamWording.pictureLabel(letter),
        ?title,
        ?(pic == null ? text : null),
        if (marked) CheckWording.exampleLabel,
      ].join(', '),
      builder: (context, _) => body,
    );
  }
}

/// One of the three picture tiles in a row: the picture, and its letter.
class _PictureTile extends StatelessWidget {
  const _PictureTile({
    super.key,
    required this.option,
    required this.letter,
    required this.selected,
    required this.services,
    required this.imageUrl,
    required this.imageProvider,
    required this.onTap,
  });

  final CheckOption option;
  final String letter;
  final bool selected;
  final Services services;
  final CheckImageUrl imageUrl;
  final CheckImageProvider imageProvider;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onPressed: onTap,
      selected: selected,
      scaleOnPress: false,
      semanticLabel: ExamWording.pictureLabel(letter),
      builder: (context, _) => Container(
        padding: const EdgeInsetsDirectional.symmetric(
          horizontal: 6,
          vertical: 10,
        ),
        decoration: BoxDecoration(
          color: NocheColors.ground,
          border: Border.all(
            color: selected ? NocheColors.listening : NocheColors.line,
            width: selected ? 2 : 1,
          ),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          children: [
            if (option.picture != null)
              ExamPicture(
                picture: option.picture!,
                letter: letter,
                services: services,
                imageUrl: imageUrl,
                imageProvider: imageProvider,
                maxHeight: 112,
              )
            else
              Text(
                option.text ?? '',
                textAlign: TextAlign.center,
                style: NocheType.body.copyWith(color: NocheColors.text),
              ),
            const SizedBox(height: 8),
            CheckLetterBadge(letter: letter, selected: selected, small: false),
          ],
        ),
      ),
    );
  }
}
