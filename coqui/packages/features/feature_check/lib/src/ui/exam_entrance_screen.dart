import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_check/src/logic/check_engine.dart';
import 'package:feature_check/src/logic/exam_controller.dart';
import 'package:feature_check/src/logic/exam_session.dart';
import 'package:feature_check/src/motion.dart';
import 'package:feature_check/src/ui/check_icons.dart';
import 'package:feature_check/src/ui/check_runner_chrome.dart';
import 'package:feature_check/src/ui/exam_common.dart';
import 'package:feature_check/src/wording.dart';
import 'package:material_ui/material_ui.dart';

/// The exam page (`Etapa-Entrada.dc.html`): what the exam opens, the four
/// papers with their numbers (all read from the [CheckTest]), the pass rule,
/// and the button for where the learner is.
class ExamEntranceScreen extends StatefulWidget {
  const ExamEntranceScreen({
    super.key,
    required this.controller,
    required this.store,
    required this.onBack,
    required this.onStartPaper,
    required this.onSeeResult,
  });

  final ExamController controller;
  final StageExamStore store;
  final VoidCallback onBack;
  final ValueChanged<CheckSkill> onStartPaper;
  final VoidCallback onSeeResult;

  @override
  State<ExamEntranceScreen> createState() => _ExamEntranceScreenState();
}

class _ExamEntranceScreenState extends State<ExamEntranceScreen> {
  Timer? _timer;

  ExamController get _c => widget.controller;
  CheckLevel get _stage => _c.test.stage!;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(CheckMotion.timerTick, (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  bool get _sittingBegun => stageExamPaperOrder.any(
    (s) => _c.sessionOf(s).started || _c.sessionOf(s).finished,
  );

  @override
  Widget build(BuildContext context) {
    final test = _c.test;
    final code = _stage.stageCode;
    final next = ExamWording.nextCode(_stage);
    final passed = widget.store.passed(_stage);
    final retakeAt = widget.store.retakeAtMs(_stage);
    final now = _c.nowMs();
    final closed =
        !passed && !_sittingBegun && retakeAt != null && now < retakeAt;
    final last = widget.store.latestResult(_stage);
    final current = _c.session.currentPaper ?? stageExamPaperOrder.first;

    final String label;
    final String? foot;
    VoidCallback? action;
    if (passed) {
      label = ExamWording.seeYourResult;
      foot = null;
      action = widget.onSeeResult;
    } else if (closed) {
      label = ExamWording.notOpenYet;
      foot = ExamWording.retakeIn(
        ((retakeAt - now) / Duration.millisecondsPerDay).ceil(),
      );
      action = null;
    } else if (_sittingBegun) {
      label = ExamWording.continuePaper(CheckWording.skillName(current));
      foot = null;
      action = () => widget.onStartPaper(current);
    } else {
      label = ExamWording.startPaper(CheckWording.skillName(current));
      foot = ExamWording.orderLine([
        for (final s in stageExamPaperOrder) CheckWording.skillName(s),
      ]);
      action = () => widget.onStartPaper(current);
    }
    final showLast = !passed && last != null;

    return NocheScreen(
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 64,
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(4, 0, 16, 0),
              child: Row(
                children: [
                  Pressable(
                    key: const Key('exam-entrance-back'),
                    onPressed: widget.onBack,
                    semanticLabel: CheckWording.back,
                    disc: true,
                    builder: (context, _) => const SizedBox(
                      width: NocheSize.touch,
                      height: NocheSize.touch,
                      child: Center(
                        child: NocheIcon(
                          NocheIcons.back,
                          size: 24,
                          color: NocheColors.text,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        ExamWording.title(code),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NocheType.pageTitle.copyWith(
                          color: NocheColors.text,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _stageCard(code, next),
                  const SizedBox(height: 16),
                  Text(
                    ExamWording.headline(_stage),
                    style: NocheType.cardTitle.copyWith(
                      color: NocheColors.text,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    ExamWording.papersLabel(
                      test.papers.length,
                      test.papers.first.maxPoints,
                    ).toUpperCase(),
                    style: NocheType.label.copyWith(color: NocheColors.label),
                  ),
                  const SizedBox(height: 10),
                  _groupCard(1, [
                    CheckSkill.reading,
                    CheckSkill.writing,
                  ], NocheColors.listening),
                  const SizedBox(height: 12),
                  _groupCard(2, [
                    CheckSkill.listening,
                    CheckSkill.speaking,
                  ], NocheColors.other),
                  const SizedBox(height: 14),
                  Text(
                    ExamWording.passRule(
                      stageExamGroupPassPoints,
                      stageExamGroupMaxPoints,
                    ),
                    style: NocheType.bodyLarge.copyWith(
                      color: NocheColors.text,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    ExamWording.restLine,
                    style: NocheType.bodyLarge.copyWith(
                      color: NocheColors.label,
                    ),
                  ),
                ],
              ),
            ),
          ),
          CheckPinnedFooter(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                NochePrimaryButton(
                  key: const Key('exam-entrance-primary'),
                  label: label,
                  small: true,
                  onPressed: action,
                ),
                if (showLast)
                  Center(
                    child: Pressable(
                      key: const Key('exam-entrance-last'),
                      onPressed: widget.onSeeResult,
                      semanticLabel: ExamWording.seeLastResult,
                      builder: (context, _) => ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 44),
                        child: Padding(
                          padding: const EdgeInsetsDirectional.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          child: Text(
                            ExamWording.seeLastResult,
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
                if (foot != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    foot,
                    key: const Key('exam-entrance-foot'),
                    textAlign: TextAlign.center,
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
    );
  }

  Widget _stageCard(String code, String? next) {
    Widget chip(String text, bool open) => Container(
      padding: const EdgeInsetsDirectional.symmetric(
        horizontal: 12,
        vertical: 5,
      ),
      decoration: BoxDecoration(
        color: open ? NocheColors.next : NocheColors.chip,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(
        text,
        style: NocheType.labelStrong.copyWith(
          color: open ? NocheColors.onAccent : NocheColors.text,
        ),
      ),
    );
    Widget side(String chipText, bool open, String? line) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          chip(chipText, open),
          if (line != null) ...[
            const SizedBox(height: 8),
            Text(
              line,
              style: NocheType.bodyLarge.copyWith(
                color: open ? NocheColors.text : NocheColors.label,
                fontWeight: open ? FontWeight.w700 : FontWeight.w400,
              ),
            ),
          ],
        ],
      ),
    );
    return Container(
      key: const Key('exam-stage-card'),
      padding: const EdgeInsetsDirectional.all(16),
      decoration: BoxDecoration(
        color: NocheColors.lessonPanel,
        border: Border.all(color: NocheColors.chip, width: 1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          side(ExamWording.nowChip(code), false, ExamWording.lifeLine(_stage)),
          if (next != null) ...[
            const Padding(
              padding: EdgeInsetsDirectional.fromSTEB(4, 2, 12, 0),
              child: NocheIcon(
                CheckIcons.chevronForward,
                size: 20,
                color: NocheColors.next,
              ),
            ),
            side(
              ExamWording.opensChip(next),
              true,
              ExamWording.lifeLine(_stage, next: true),
            ),
          ],
        ],
      ),
    );
  }

  Widget _groupCard(int number, List<CheckSkill> skills, Color color) {
    final test = _c.test;
    final points = [for (final s in skills) test.paperFor(s)!.maxPoints]
        .fold<int>(0, (a, b) => a + b);
    return Container(
      key: Key('exam-group-$number'),
      padding: const EdgeInsetsDirectional.fromSTEB(16, 14, 16, 6),
      decoration: BoxDecoration(
        color: NocheColors.lessonPanel,
        border: Border.all(color: NocheColors.chip, width: 1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            ExamWording.groupTitle(number, points),
            style: NocheType.labelStrong.copyWith(color: color),
          ),
          for (var i = 0; i < skills.length; i++) ...[
            if (i > 0) const Divider(height: 1, color: NocheColors.line),
            _paperRow(skills[i]),
          ],
        ],
      ),
    );
  }

  Widget _paperRow(CheckSkill skill) {
    final paper = _c.paperOf(skill);
    final s = _c.sessionOf(skill);
    final objective =
        skill == CheckSkill.reading || skill == CheckSkill.listening;
    final meta = objective
        ? ExamWording.tasksAndQuestions(
            paper.tasks.length,
            paperQuestionCount(paper),
          )
        : ExamWording.tasksOnly(paper.tasks.length);
    final String time;
    String? more;
    var done = false;
    if (s.finished) {
      time = ExamWording.finished;
      done = true;
    } else if (s.started) {
      final left = _c.remainingSeconds(skill);
      time = left == 0
          ? ExamWording.timeIsUpShort
          : ExamWording.minutesLeft((left / 60).ceil());
    } else if (skill == CheckSkill.speaking && s.prepStartedAtMs != null) {
      final talk = _c.talkRemainingSinceSeconds();
      time = talk == null
          ? ExamWording.minutesLeft(
              ((_c.prepRemainingSeconds() ?? 0) / 60).ceil(),
            )
          : (talk == 0
                ? ExamWording.timeIsUpShort
                : ExamWording.minutesLeft((talk / 60).ceil()));
    } else {
      time = ExamWording.minutes((paper.timeLimitSeconds / 60).round());
      if (paper.prepSeconds > 0) {
        more = ExamWording.plusToPrepare((paper.prepSeconds / 60).round());
      }
    }
    return Padding(
      key: Key('exam-paper-${skill.name}'),
      padding: const EdgeInsetsDirectional.symmetric(vertical: 10),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: const BoxDecoration(
              color: NocheColors.chip,
              shape: BoxShape.circle,
            ),
            alignment: AlignmentDirectional.center,
            child: NocheIcon(
              done ? NocheIcons.check : examPaperIcon(skill),
              size: 20,
              color: done ? NocheColors.listening : NocheColors.text,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  CheckWording.skillName(skill),
                  style: NocheType.rowTitle.copyWith(color: NocheColors.text),
                ),
                Text(
                  meta,
                  style: NocheType.bodySmall.copyWith(color: NocheColors.label),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 120),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  time,
                  key: Key('exam-paper-time-${skill.name}'),
                  textAlign: TextAlign.end,
                  style: NocheType.buttonStrong.copyWith(
                    color: NocheColors.text,
                  ),
                ),
                if (more != null)
                  Text(
                    more,
                    textAlign: TextAlign.end,
                    style: NocheType.bodySmall.copyWith(
                      color: NocheColors.text,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
