import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_check/src/logic/check_scoring.dart';
import 'package:feature_check/src/logic/exam_controller.dart';
import 'package:feature_check/src/logic/exam_session.dart';
import 'package:feature_check/src/logic/exam_scoring.dart';
import 'package:feature_check/src/ui/check_runner_chrome.dart';
import 'package:feature_check/src/ui/exam_common.dart';
import 'package:feature_check/src/ui/writing_runner_screen.dart';
import 'package:feature_check/src/wording.dart';
import 'package:material_ui/material_ui.dart';

/// Runs the Writing paper of a stage exam: the form, then the short text
/// (`Etapa-Escritura.dc.html`). Text is saved on every change, and the paper
/// ends by itself when its time does, with what is written.
class ExamWritingRunner extends StatefulWidget {
  const ExamWritingRunner({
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
  State<ExamWritingRunner> createState() => _ExamWritingRunnerState();
}

class _ExamWritingRunnerState extends State<ExamWritingRunner> {
  static const CheckSkill _skill = CheckSkill.writing;

  late final CheckPaper _paper = widget.controller.paperOf(_skill);
  late final ExamTicker _ticker = ExamTicker(
    controller: widget.controller,
    skill: _skill,
    onTick: _onTick,
  );
  final Map<String, TextEditingController> _texts = {};
  final Map<String, FocusNode> _nodes = {};
  String? _focused;
  bool _ended = false;
  VoidCallback? _closeSheet;

  ExamController get _c => widget.controller;
  ExamPaperSession get _s => _c.sessionOf(_skill);
  int get _taskIndex => _s.taskIndex.clamp(0, _paper.tasks.length - 1);
  CheckTask get _task => _paper.tasks[_taskIndex];

  @override
  void initState() {
    super.initState();
    for (final task in _paper.tasks) {
      for (final item in task.scoredItems) {
        final raw = _s.answers[item.id];
        _texts[item.id] = TextEditingController(text: raw is String ? raw : '');
        _nodes[item.id] = FocusNode()
          ..addListener(() {
            if (_nodes[item.id]!.hasFocus) _focused = item.id;
          });
      }
    }
    _c.startClock(_skill);
    _ticker.start();
    WidgetsBinding.instance.addPostFrameCallback((_) => _onTick());
  }

  @override
  void dispose() {
    _closeSheet = null;
    _ticker.stop();
    for (final t in _texts.values) {
      t.dispose();
    }
    for (final n in _nodes.values) {
      n.dispose();
    }
    _c.flush();
    super.dispose();
  }

  void _onTick() {
    if (!mounted || _ended) return;
    setState(() {});
    if (_c.timeIsUp(_skill)) {
      final close = _closeSheet;
      _closeSheet = null;
      close?.call();
      _finish(timedOut: true);
    }
  }

  void _finish({required bool timedOut}) {
    if (_ended) return;
    _ended = true;
    final sheet = _closeSheet;
    _closeSheet = null;
    sheet?.call();
    _ticker.stop();
    _c.finishPaper(_skill, timedOut: timedOut);
    widget.onFinished(timedOut);
  }

  void _leave() {
    if (_ended) return;
    _ended = true;
    _ticker.stop();
    _c.flush();
    widget.onLeave();
  }

  void _save(String id, String text) {
    _c.update(_skill, (s) => s.copyWith(answers: {...s.answers, id: text}));
    setState(() {});
  }

  void _goTask(int index) {
    _c.update(_skill, (s) => s.copyWith(taskIndex: index));
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {});
  }

  void _insertAccent(String glyph) {
    final id = _focused;
    if (id == null || _nodes[id]?.hasFocus != true) return;
    final c = _texts[id]!;
    final v = c.value;
    final sel = v.selection;
    final start = sel.isValid
        ? sel.start.clamp(0, v.text.length)
        : v.text.length;
    final end = sel.isValid
        ? sel.end.clamp(start, v.text.length)
        : v.text.length;
    final next = v.text.replaceRange(start, end, glyph);
    c.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: start + glyph.length),
    );
    _save(id, next);
  }

  void _askFinish() {
    final summaries = [
      for (var i = 0; i < _paper.tasks.length; i++)
        CheckWording.writingTaskWordSummary(
          i + 1,
          _answerWords(_paper.tasks[i]),
        ),
    ];
    showExamSheet(
      context: context,
      title: ExamWording.finishTitle(CheckWording.skillName(_skill)),
      body: '${summaries.join(' ')} ${CheckWording.cantChangeTextsAfter}',
      primaryLabel: ExamWording.finishPaper,
      primaryKey: const Key('exam-finish-confirm'),
      onPrimary: () => _finish(timedOut: false),
      secondaryLabel: CheckWording.keepWriting,
      onActiveSheetChanged: (close) => _closeSheet = close,
      currentActiveSheet: () => _closeSheet,
    );
  }

  // Words in the answers of a task (a form's short fields are not counted).
  int _answerWords(CheckTask task) {
    var n = 0;
    for (final item in task.scoredItems) {
      if (!isExamFormField(item)) {
        n += countCheckWords(_texts[item.id]!.text);
      }
    }
    return n;
  }

  @override
  Widget build(BuildContext context) {
    final tasks = _paper.tasks.length;
    final last = _taskIndex >= tasks - 1;
    final language = widget.services.course.language;
    final keys = accentKeysForLanguage(language);
    return CheckRunnerScaffold(
      skillUpper: ExamWording.skillUpper(
        _c.test.stage!,
        CheckWording.skillName(_skill),
      ),
      subtitle: CheckWording.taskOf(_taskIndex + 1, tasks),
      clock: formatCheckClock(_c.remainingSeconds(_skill)),
      totalTasks: tasks,
      currentTask: _taskIndex + 1,
      onClose: () => showExamLeaveSheet(
        context: context,
        onLeave: _leave,
        onActiveSheetChanged: (close) => _closeSheet = close,
        currentActiveSheet: () => _closeSheet,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: SingleChildScrollView(
                key: const Key('exam-writing-scroll'),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.manual,
                padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      _task.instructions,
                      style: NocheType.bodyLarge.copyWith(
                        color: NocheColors.label,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 12),
                    _buildTask(language),
                  ],
                ),
              ),
            ),
            DecoratedBox(
              key: const Key('exam-writing-dock'),
              decoration: const BoxDecoration(
                color: NocheColors.panel,
                border: Border(
                  top: BorderSide(color: NocheColors.line, width: 1),
                ),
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
                    if (keys.isNotEmpty) ...[
                      CheckAccentKeys(keys: keys, onTap: _insertAccent),
                      const SizedBox(height: 10),
                    ],
                    ExamFooterRow(
                      backLabel: CheckWording.back,
                      onBack: _paper.allowsTaskNavigation && _taskIndex > 0
                          ? () => _goTask(_taskIndex - 1)
                          : null,
                      nextLabel: last
                          ? ExamWording.finishPaper
                          : ExamWording.nextTask,
                      onNext: last ? _askFinish : () => _goTask(_taskIndex + 1),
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

  Widget _buildTask(Language language) {
    final task = _task;
    final dir = language.direction == LanguageDirection.rtl
        ? TextDirection.rtl
        : TextDirection.ltr;
    final passage = task.passages.isEmpty ? null : task.passages.first;
    final isForm = task.scoredItems.any(isExamFormField);
    final fields = _buildFields(task, dir);
    if (isForm) {
      return ExamCard(
        title: passage?.title,
        text: passage?.text,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: fields,
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (passage != null) ...[
          ExamCard(
            title: passage.title,
            text: passage.text,
            points: passage.points,
          ),
          const SizedBox(height: 16),
        ],
        ...fields,
      ],
    );
  }

  bool _short(CheckItem item) =>
      isExamFormField(item) && item.prompt.length <= 18;

  List<Widget> _buildFields(CheckTask task, TextDirection dir) {
    final items = task.scoredItems;
    final out = <Widget>[];
    for (var i = 0; i < items.length; i++) {
      if (out.isNotEmpty) out.add(const SizedBox(height: 14));
      final item = items[i];
      if (_short(item) && i + 1 < items.length && _short(items[i + 1])) {
        final other = items[i + 1];
        out.add(
          LayoutBuilder(
            builder: (context, constraints) {
              final one = _field(item, dir);
              final two = _field(other, dir);
              if (constraints.maxWidth < 280) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [one, const SizedBox(height: 14), two],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: one),
                  const SizedBox(width: 12),
                  Expanded(child: two),
                ],
              );
            },
          ),
        );
        i++;
      } else {
        out.add(_field(item, dir));
      }
    }
    return out;
  }

  Widget _field(CheckItem item, TextDirection dir) {
    final form = isExamFormField(item);
    final key = item.answerKey;
    final words = countCheckWords(_texts[item.id]!.text);
    OutlineInputBorder border(Color color, double width) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: BorderSide(color: color, width: width),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          item.prompt,
          style: NocheType.rowTitle.copyWith(color: NocheColors.text),
        ),
        const SizedBox(height: 6),
        TextField(
          key: Key('exam-input-${item.id}'),
          controller: _texts[item.id],
          focusNode: _nodes[item.id],
          textDirection: dir,
          autocorrect: false,
          enableSuggestions: false,
          keyboardType: form ? TextInputType.text : TextInputType.multiline,
          textInputAction: form
              ? TextInputAction.next
              : TextInputAction.newline,
          minLines: form
              ? 1
              : (key.maxWords != null && key.maxWords! > 20 ? 4 : 2),
          maxLines: form ? 1 : null,
          cursorColor: NocheColors.next,
          scrollPadding: const EdgeInsets.all(96),
          onTapOutside: (_) {},
          style: NocheType.transcript.copyWith(
            color: NocheColors.text,
            textBaseline: TextBaseline.alphabetic,
          ),
          onChanged: (t) => _save(item.id, t),
          decoration: InputDecoration(
            filled: true,
            fillColor: NocheColors.panel,
            isDense: true,
            contentPadding: const EdgeInsetsDirectional.fromSTEB(
              14,
              12,
              14,
              12,
            ),
            enabledBorder: border(NocheColors.line, 1),
            focusedBorder: border(NocheColors.listening, 1.5),
          ),
        ),
        if (!form) ...[
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: Text(
                  ExamWording.wordCount(words),
                  key: Key('exam-count-${item.id}'),
                  style: NocheType.bodySmall.copyWith(
                    color: NocheColors.text,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (key.minWords != null && key.maxWords != null)
                Text(
                  ExamWording.wordRange(key.minWords!, key.maxWords!),
                  style: NocheType.bodySmall.copyWith(color: NocheColors.label),
                ),
            ],
          ),
        ],
      ],
    );
  }
}
