import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_check/src/logic/exam_controller.dart';
import 'package:feature_check/src/logic/exam_session.dart';
import 'package:feature_check/src/ui/check_runner_chrome.dart';
import 'package:feature_check/src/ui/exam_common.dart';
import 'package:feature_check/src/ui/exam_entrance_screen.dart';
import 'package:feature_check/src/ui/exam_objective_runner.dart';
import 'package:feature_check/src/ui/exam_result_screen.dart';
import 'package:feature_check/src/ui/exam_speaking_runner.dart';
import 'package:feature_check/src/ui/exam_writing_runner.dart';
import 'package:feature_check/src/ui/level_check_flow.dart';
import 'package:feature_check/src/wording.dart';
import 'package:material_ui/material_ui.dart';

sealed class _View {
  const _View();
}

final class _Entrance extends _View {
  const _Entrance();
}

final class _Paper extends _View {
  const _Paper(this.skill);
  final CheckSkill skill;
}

final class _PaperEnd extends _View {
  const _PaperEnd(this.skill, this.timedOut);
  final CheckSkill skill;
  final bool timedOut;
}

final class _Result extends _View {
  const _Result();
}

/// Whether [test] has all four papers, each with tasks that have scored questions.
bool stageExamIsReady(CheckTest? test) {
  if (test == null || test.kind != CheckKind.stageExam || test.stage == null) {
    return false;
  }
  return stageExamPaperOrder.every((s) {
    final tasks = test.paperFor(s)?.tasks ?? const <CheckTask>[];
    return tasks.isNotEmpty && tasks.every((t) => t.scoredItems.isNotEmpty);
  });
}

/// Coordinator of a stage exam: the exam page, then each paper, its end view,
/// and the result (`Flow-Etapa.dc.html`). It opens on the exam page.
class StageExamFlow extends StatefulWidget {
  const StageExamFlow({
    super.key,
    required this.services,
    required this.stage,
    required this.test,
    required this.soundTestClipId,
    required this.imageUrl,
    required this.imageProvider,
  });

  final Services services;
  final CheckLevel stage;
  final CheckTest? test;
  final String? soundTestClipId;
  final CheckImageUrl imageUrl;
  final CheckImageProvider imageProvider;

  @override
  State<StageExamFlow> createState() => _StageExamFlowState();
}

class _StageExamFlowState extends State<StageExamFlow> {
  static const String _storageSpace = 'feature_check';

  _View _view = const _Entrance();
  ExamController? _controller;
  StageExamStore? _store;

  @override
  void initState() {
    super.initState();
    _build();
  }

  @override
  void didUpdateWidget(StageExamFlow old) {
    super.didUpdateWidget(old);
    // A new Services with the same stores is not a new exam: only another test,
    // stage or progress store starts the flow again, from the exam page.
    if (old.test != widget.test ||
        old.stage != widget.stage ||
        !identical(old.services.progress, widget.services.progress)) {
      final gone = _controller;
      if (gone != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => gone.dispose());
      }
      _view = const _Entrance();
      _build();
    }
  }

  void _build() {
    final test = widget.test;
    if (!stageExamIsReady(test)) {
      _controller = null;
      return;
    }
    final store = StageExamStore(
      progress: widget.services.progress,
      storage: widget.services.storage(_storageSpace),
      languageCode: test!.languageCode,
    );
    _store = store;
    _controller = ExamController(
      test: test,
      services: widget.services,
      store: store,
    );
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  void _show(_View view) => setState(() => _view = view);

  void _openEntrance() {
    _controller!.startFreshIfComplete();
    _show(const _Entrance());
  }

  StageExamResult? get _shownResult =>
      _controller!.sittingResult ?? _store!.latestResult(widget.stage);

  @override
  Widget build(BuildContext context) {
    final code = widget.stage.stageCode;
    final c = _controller;
    if (c == null) {
      return CheckUnavailableScreen(
        onBack: widget.services.nav.back,
        title: ExamWording.title(code),
        message: ExamWording.notReady(code),
      );
    }
    return switch (_view) {
      _Entrance() => ExamEntranceScreen(
        controller: c,
        store: _store!,
        onBack: widget.services.nav.back,
        onStartPaper: (skill) => _show(_Paper(skill)),
        onSeeResult: () => _show(const _Result()),
      ),
      _Paper(:final skill) => switch (skill) {
        CheckSkill.reading || CheckSkill.listening => ExamObjectiveRunner(
          key: ValueKey('exam-${skill.name}'),
          services: widget.services,
          controller: c,
          skill: skill,
          soundTestClipId: widget.soundTestClipId,
          imageUrl: widget.imageUrl,
          imageProvider: widget.imageProvider,
          onLeave: _openEntrance,
          onFinished: (timedOut) => _show(_PaperEnd(skill, timedOut)),
        ),
        CheckSkill.writing => ExamWritingRunner(
          key: const ValueKey('exam-writing'),
          services: widget.services,
          controller: c,
          onLeave: _openEntrance,
          onFinished: (timedOut) => _show(_PaperEnd(skill, timedOut)),
        ),
        CheckSkill.speaking => ExamSpeakingRunner(
          key: const ValueKey('exam-speaking'),
          services: widget.services,
          controller: c,
          onLeave: _openEntrance,
          onFinished: (timedOut) => _show(_PaperEnd(skill, timedOut)),
        ),
      },
      _PaperEnd(:final skill, :final timedOut) => ExamPaperEndView(
        controller: c,
        skill: skill,
        timedOut: timedOut,
        onNext: (next) => _show(_Paper(next)),
        onRest: _openEntrance,
        onResult: () => _show(const _Result()),
      ),
      _Result() => switch (_shownResult) {
        final StageExamResult result => ExamResultScreen(
          result: result,
          nav: widget.services.nav,
          retakeAtMs: _store!.retakeAtMs(widget.stage),
          nowMs: c.nowMs(),
          onBackToExam: _openEntrance,
        ),
        null => ExamEntranceScreen(
          controller: c,
          store: _store!,
          onBack: widget.services.nav.back,
          onStartPaper: (skill) => _show(_Paper(skill)),
          onSeeResult: () => _show(const _Result()),
        ),
      },
    };
  }
}
