import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_check/src/logic/exam_session.dart';
import 'package:feature_check/src/ui/check_icons.dart';
import 'package:feature_check/src/ui/check_runner_chrome.dart';
import 'package:feature_check/src/ui/exam_common.dart';
import 'package:feature_check/src/wording.dart';
import 'package:material_ui/material_ui.dart';

/// The result of a stage exam (`Etapa-Resultado.dc.html`): passed, or not yet
/// with what to practise. Every number comes from [result] and its groups.
class ExamResultScreen extends StatefulWidget {
  const ExamResultScreen({
    super.key,
    required this.result,
    required this.nav,
    required this.onBackToExam,
    required this.retakeAtMs,
    required this.nowMs,
  });

  final StageExamResult result;
  final AppNavigator nav;
  final VoidCallback onBackToExam;

  /// When the exam may be taken again, and now (null: no wait).
  final int? retakeAtMs;
  final int nowMs;

  @override
  State<ExamResultScreen> createState() => _ExamResultScreenState();
}

class _ExamResultScreenState extends State<ExamResultScreen> {
  bool _points = false;

  StageExamResult get _r => widget.result;

  @override
  Widget build(BuildContext context) {
    if (!_r.passed) return _notYet();
    return _points ? _pointsView() : _passed();
  }

  Widget _frame({
    required List<Widget> children,
    required Widget footer,
    Widget? top,
  }) => NocheScreen(
    body: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ?top,
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        ),
        footer,
      ],
    ),
  );

  void _startNext() => widget.nav.go(const TabRoute('town'));

  Widget _passed() {
    final code = _r.stage.stageCode;
    final next = ExamWording.nextCode(_r.stage);
    Widget chip(String text, bool open) => Container(
      padding: const EdgeInsetsDirectional.symmetric(
        horizontal: 14,
        vertical: 6,
      ),
      decoration: BoxDecoration(
        color: open ? NocheColors.next : NocheColors.chip,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(
        text,
        style: NocheType.labelStrong.copyWith(
          color: open ? NocheColors.onAccent : NocheColors.text,
        ),
      ),
    );
    return _frame(
      top: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 24, 16, 0),
        child: Row(
          children: [
            Expanded(
              child: Text(
                ExamWording.passedLabel(code).toUpperCase(),
                style: NocheType.label.copyWith(color: NocheColors.label),
              ),
            ),
            chip(code, false),
            if (next != null) ...[
              const Padding(
                padding: EdgeInsetsDirectional.symmetric(horizontal: 8),
                child: NocheIcon(
                  CheckIcons.chevronForward,
                  size: 18,
                  color: NocheColors.next,
                ),
              ),
              chip(next, true),
            ],
          ],
        ),
      ),
      children: [
        const SizedBox(height: 120),
        Text(
          ExamWording.youPassed(code),
          key: const Key('exam-result-title'),
          style: NocheType.pageTitle.copyWith(color: NocheColors.text),
        ),
        const SizedBox(height: 10),
        Text(
          ExamWording.openedLine(_r.stage),
          style: NocheType.lessonPrompt.copyWith(color: NocheColors.label),
        ),
      ],
      footer: CheckPinnedFooter(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (next != null) ...[
              NochePrimaryButton(
                key: const Key('exam-result-start-next'),
                label: ExamWording.startStage(next),
                small: true,
                onPressed: _startNext,
              ),
              const SizedBox(height: 10),
            ],
            NocheOutlineButton(
              key: const Key('exam-result-points'),
              label: ExamWording.seeYourPoints,
              onPressed: () => setState(() => _points = true),
            ),
          ],
        ),
      ),
    );
  }

  Widget _pointsView() {
    final next = ExamWording.nextCode(_r.stage);
    return _frame(
      children: [
        Text(
          ExamWording.yourPoints,
          style: NocheType.pageTitle.copyWith(color: NocheColors.text),
        ),
        const SizedBox(height: 14),
        _groupCard(1, _r.readingWritingGroup),
        const SizedBox(height: 12),
        _groupCard(2, _r.listeningSpeakingGroup),
        const SizedBox(height: 14),
        Text(
          ExamWording.bothPassed(_r.groupPassThreshold),
          style: NocheType.bodyLarge.copyWith(color: NocheColors.label),
        ),
      ],
      footer: next == null
          ? CheckPinnedPrimaryFooter(
              buttonKey: const Key('exam-points-primary'),
              label: CheckWording.back,
              onPressed: () => setState(() => _points = false),
            )
          : CheckPinnedLinkFooter(
              primaryLabel: ExamWording.startStage(next),
              primaryKey: const Key('exam-points-primary'),
              onPrimaryPressed: _startNext,
              quietLabel: CheckWording.back,
              quietKey: const Key('exam-points-back'),
              onQuietPressed: () => setState(() => _points = false),
            ),
    );
  }

  Widget _notYet() {
    final short = [
      for (final g in _r.groups)
        if (!g.passed) g,
    ];
    final practise =
        <StageExamPaperResult>[
          // the papers of a short group with less than half of its line
          for (final g in short)
            for (final p in [g.first, g.second])
              if (p.points < g.passThreshold / 2) p,
        ]..sort((a, b) {
          final byPoints = a.points.compareTo(b.points);
          return byPoints != 0
              ? byPoints
              : stageExamPaperOrder
                    .indexOf(a.skill)
                    .compareTo(stageExamPaperOrder.indexOf(b.skill));
        });
    return _frame(
      children: [
        Text(
          ExamWording.notYet,
          key: const Key('exam-result-title'),
          style: NocheType.pageTitle.copyWith(color: NocheColors.text),
        ),
        const SizedBox(height: 10),
        for (final g in short)
          Padding(
            padding: const EdgeInsetsDirectional.only(bottom: 6),
            child: Text(
              ExamWording.shortLead(
                _groupName(g),
                g.points,
                g.maxPoints,
                g.passThreshold,
                g.pointsShort,
              ),
              style: NocheType.lessonPrompt.copyWith(color: NocheColors.text),
            ),
          ),
        if (short.length == 1)
          Text(
            ExamWording.otherPassed(
              _groupName(_r.groups.firstWhere((g) => g.passed)),
            ),
            style: NocheType.lessonPrompt.copyWith(color: NocheColors.label),
          ),
        const SizedBox(height: 16),
        _groupCard(1, _r.readingWritingGroup),
        const SizedBox(height: 12),
        _groupCard(2, _r.listeningSpeakingGroup),
        const SizedBox(height: 20),
        Text(
          ExamWording.practiseTitle,
          style: NocheType.cardTitle.copyWith(color: NocheColors.text),
        ),
        const SizedBox(height: 8),
        for (final p in practise) _practiceRow(p),
        const SizedBox(height: 12),
        Text(
          ExamWording.retakeLine(widget.retakeAtMs, widget.nowMs),
          key: const Key('exam-result-retake'),
          style: NocheType.bodyLarge.copyWith(color: NocheColors.label),
        ),
      ],
      footer: CheckPinnedPrimaryFooter(
        buttonKey: const Key('exam-result-back'),
        label: ExamWording.backToExamPage,
        onPressed: widget.onBackToExam,
      ),
    );
  }

  String _groupName(StageExamGroupResult g) => ExamWording.groupSkills(
    CheckWording.skillName(g.first.skill),
    CheckWording.skillName(g.second.skill),
  );

  AppRoute _routeFor(CheckSkill skill) => switch (skill) {
    CheckSkill.reading || CheckSkill.listening => const TabRoute('library'),
    CheckSkill.writing => const ReviewRoute(),
    CheckSkill.speaking => const TabRoute('speak'),
  };

  Widget _practiceRow(StageExamPaperResult p) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(bottom: 8),
      child: Pressable(
        key: Key('exam-practise-${p.skill.name}'),
        onPressed: () => widget.nav.go(_routeFor(p.skill)),
        semanticLabel: ExamWording.practiseLabel(
          CheckWording.skillName(p.skill),
          p.points,
          p.maxPoints,
        ),
        builder: (context, _) => Container(
          padding: const EdgeInsetsDirectional.all(14),
          decoration: BoxDecoration(
            color: NocheColors.panel,
            border: Border.all(color: NocheColors.line, width: 1),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              NocheIcon(
                examPaperIcon(p.skill),
                size: 22,
                color: NocheColors.text,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      ExamWording.practiseLabel(
                        CheckWording.skillName(p.skill),
                        p.points,
                        p.maxPoints,
                      ),
                      style: NocheType.rowTitle.copyWith(
                        color: NocheColors.text,
                      ),
                    ),
                    Text(
                      ExamWording.practiseLine(p.skill),
                      style: NocheType.bodySmall.copyWith(
                        color: NocheColors.label,
                      ),
                    ),
                  ],
                ),
              ),
              const NocheIcon(
                CheckIcons.chevronForward,
                size: 18,
                color: NocheColors.label,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _groupCard(int number, StageExamGroupResult g) {
    final over = g.points - g.passThreshold;
    final verdict = g.passed
        ? (over == 0
              ? ExamWording.passedOnTheLine
              : ExamWording.passedOver(ExamWording.number(over)))
        : ExamWording.pointsUnder(g.pointsShort);
    final fill = (g.points / g.maxPoints).clamp(0.0, 1.0);
    final mark = g.passThreshold / g.maxPoints;
    return Container(
      key: Key('exam-result-group-$number'),
      padding: const EdgeInsetsDirectional.all(16),
      decoration: BoxDecoration(
        color: NocheColors.lessonPanel,
        border: Border.all(color: NocheColors.chip, width: 1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Text(
                  ExamWording.groupLabel(number, _groupName(g)),
                  style: NocheType.rowTitle.copyWith(color: NocheColors.text),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                ExamWording.number(g.points),
                style: NocheType.pageTitle.copyWith(color: NocheColors.text),
              ),
              Text(
                ' ${ExamWording.ofMax(g.maxPoints)}',
                style: NocheType.body.copyWith(color: NocheColors.label),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ExcludeSemantics(
            child: LayoutBuilder(
              builder: (context, c) => SizedBox(
                height: 12,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: NocheColors.chip,
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                    ),
                    PositionedDirectional(
                      start: 0,
                      width: c.maxWidth * fill,
                      top: 0,
                      bottom: 0,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: g.passed
                              ? NocheColors.listening
                              : NocheColors.next,
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                    ),
                    PositionedDirectional(
                      start: c.maxWidth * mark - 1,
                      width: 2,
                      top: -3,
                      bottom: -3,
                      child: const ColoredBox(color: NocheColors.text),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Text(
                  verdict,
                  key: Key('exam-result-verdict-$number'),
                  style: NocheType.body.copyWith(
                    color: NocheColors.text,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                ExamWording.theLineIs(g.passThreshold),
                style: NocheType.bodySmall.copyWith(color: NocheColors.label),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final p in [g.first, g.second])
            Padding(
              padding: const EdgeInsetsDirectional.only(top: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      CheckWording.skillName(p.skill),
                      style: NocheType.body.copyWith(color: NocheColors.text),
                    ),
                  ),
                  Text(
                    ExamWording.sumOf(
                      ExamWording.number(p.points),
                      p.maxPoints,
                    ),
                    style: NocheType.body.copyWith(color: NocheColors.label),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
