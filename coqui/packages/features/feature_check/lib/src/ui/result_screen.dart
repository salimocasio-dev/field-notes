import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_check/src/logic/check_engine.dart';
import 'package:feature_check/src/logic/check_store.dart';
import 'package:feature_check/src/wording.dart';
import 'package:material_ui/material_ui.dart';

/// Level check results and placement screen (`Noche-Nivel-Resultado.dc.html`).
class LevelCheckResultScreen extends StatelessWidget {
  const LevelCheckResultScreen({
    super.key,
    required this.store,
    required this.sessionOutcomes,
    required this.onBack,
    required this.onRetake,
    required this.onStartLearning,
  });

  final CheckStateStore store;
  final Map<CheckSkill, SkillAttemptOutcome> sessionOutcomes;
  final VoidCallback onBack;
  final VoidCallback onRetake;
  final VoidCallback onStartLearning;

  @override
  Widget build(BuildContext context) {
    final results = store.results;
    final doneCount = results.length;
    final allDone = doneCount == CheckSkill.values.length;
    final placementStage = store.placementStage;

    final retakenOutcomes = [
      for (final o in sessionOutcomes.values)
        if (o.previous != null) o,
    ];
    final isRetake = retakenOutcomes.isNotEmpty;
    final improvedCount = retakenOutcomes.where((o) => o.improved).length;

    CheckLevel? lowest;
    CheckLevel? highest;
    final skillsAtLowest = <CheckSkill>[];
    final strongerSkills = <CheckSkill>[];
    var stageChanged = true;

    if (allDone) {
      lowest = CheckLevel.c2;
      highest = CheckLevel.belowA1;
      for (final skill in CheckSkill.values) {
        final level = results[skill]!.level;
        if (level.index < lowest!.index) lowest = level;
        if (level.index > highest!.index) highest = level;
      }
      for (final skill in CheckSkill.values) {
        final level = results[skill]!.level;
        if (level == lowest) {
          skillsAtLowest.add(skill);
        } else if (level.index > lowest!.index) {
          strongerSkills.add(skill);
        }
      }
      if (isRetake) {
        final previousSkills = <CheckSkill, CheckLevel>{
          for (final skill in CheckSkill.values)
            skill:
                sessionOutcomes[skill]?.previous?.level ??
                results[skill]!.level,
        };
        final previousStage = placementStageForSkills(previousSkills);
        stageChanged = placementStage != previousStage;
      }
    }

    final introText = CheckWording.resultIntro(
      doneCount: doneCount,
      isRetake: isRetake,
      retakenCount: retakenOutcomes.length,
      improvedCount: improvedCount,
      lowest: lowest,
      highest: highest,
      readingLevel: results[CheckSkill.reading]?.level,
      speakingLevel: results[CheckSkill.speaking]?.level,
    );

    final knownNote = (allDone && lowest != null)
        ? CheckWording.knownWordsNote(lowest, strongerSkills)
        : null;

    return NocheScreen(
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _ResultHeader(onBack: onBack),
          Expanded(
            child: SingleChildScrollView(
              key: const Key('check-results-scroll'),
              primary: false,
              padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 48),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    introText,
                    style: NocheType.bodyLarge.copyWith(
                      color: NocheColors.text,
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (allDone &&
                      placementStage != null &&
                      lowest != null &&
                      highest != null)
                    NocheCard(
                      key: const Key('check-placement-card'),
                      variant: NocheCardVariant.highlight,
                      padding: const EdgeInsetsDirectional.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            (isRetake
                                    ? CheckWording.whereYouAre
                                    : CheckWording.whereYouStart)
                                .toUpperCase(),
                            style: NocheType.label.copyWith(
                              color: NocheColors.next,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            CheckWording.stageTitle(placementStage),
                            style: NocheType.pageTitle.copyWith(
                              color: NocheColors.text,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            CheckWording.stageLifeLine(placementStage),
                            style: NocheType.bodyLarge.copyWith(
                              color: NocheColors.text,
                            ),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            CheckWording.whyLabel.toUpperCase(),
                            style: NocheType.label.copyWith(
                              color: NocheColors.label,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            CheckWording.resultWhy(
                              lowest: lowest,
                              highest: highest,
                              skillsAtLowest: skillsAtLowest,
                              isRetake: isRetake,
                              stageChanged: stageChanged,
                            ),
                            style: NocheType.body.copyWith(
                              color: NocheColors.text,
                            ),
                          ),
                          if (knownNote != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              knownNote,
                              style: NocheType.body.copyWith(
                                color: NocheColors.label,
                              ),
                            ),
                          ],
                        ],
                      ),
                    )
                  else
                    NocheCard(
                      key: const Key('check-partial-card'),
                      padding: const EdgeInsetsDirectional.all(16),
                      child: Text(
                        CheckWording.partialSkillsNotice(doneCount),
                        style: NocheType.bodyLarge.copyWith(
                          color: NocheColors.text,
                        ),
                      ),
                    ),
                  const SizedBox(height: 20),
                  const NocheSectionLabel(
                    CheckWording.yourFourSkills,
                    bottomGap: 6,
                  ),
                  Text(
                    CheckWording.fourSkillsSubtitle,
                    style: NocheType.bodySmall.copyWith(
                      color: NocheColors.label,
                    ),
                  ),
                  const SizedBox(height: 10),
                  NocheCard(
                    padding: const EdgeInsetsDirectional.fromSTEB(
                      16,
                      12,
                      16,
                      4,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const _ScaleHeaderRow(),
                        for (final skill in CheckSkill.values)
                          _SkillResultRow(
                            skill: skill,
                            result: results[skill],
                            outcome: sessionOutcomes[skill],
                            isRetakeSession: isRetake,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          _ResultFooter(
            allDone: allDone,
            isRetake: isRetake,
            stageCode: placementStage?.stageCode ?? 'A1',
            onRetake: onRetake,
            onStartLearning: onStartLearning,
            onBackToSkills: onBack,
          ),
        ],
      ),
    );
  }
}

class _ResultHeader extends StatelessWidget {
  const _ResultHeader({required this.onBack});

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 64,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(4, 0, 16, 0),
        child: Row(
          children: [
            Pressable(
              key: const Key('check-result-back'),
              onPressed: onBack,
              semanticLabel: CheckWording.backToLevelCheck,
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
                  CheckWording.yourLevel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: NocheType.pageTitle.copyWith(color: NocheColors.text),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ScaleHeaderRow extends StatelessWidget {
  const _ScaleHeaderRow();

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Row(
        children: [
          for (var i = 0; i < CheckWording.scaleHeaders.length; i++) ...[
            if (i > 0) const SizedBox(width: 3),
            Expanded(
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    CheckWording.scaleHeaders[i],
                    maxLines: 1,
                    style: NocheType.bodySmall.copyWith(
                      color: NocheColors.label,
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

class _SkillResultRow extends StatelessWidget {
  const _SkillResultRow({
    required this.skill,
    required this.result,
    required this.outcome,
    required this.isRetakeSession,
  });

  final CheckSkill skill;
  final SkillCheckResult? result;
  final SkillAttemptOutcome? outcome;
  final bool isRetakeSession;

  @override
  Widget build(BuildContext context) {
    final name = CheckWording.skillName(skill);
    final r = result;

    if (r == null) {
      return Container(
        key: Key('check-result-row-${skill.name}'),
        margin: const EdgeInsetsDirectional.only(top: 8),
        padding: const EdgeInsetsDirectional.only(top: 10, bottom: 12),
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: NocheColors.line, width: 1)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _MutedScaleBar(),
            const SizedBox(height: 10),
            Text(
              name,
              style: NocheType.primarySmall.copyWith(color: NocheColors.text),
            ),
            const SizedBox(height: 2),
            Text(
              CheckWording.notFinishedYet,
              style: NocheType.bodySmall.copyWith(color: NocheColors.label),
            ),
          ],
        ),
      );
    }

    final bandIdx = _bandIndex(r.level);
    final fraction = sieleBarFraction(skill, r.points);
    final isBelow = r.level == CheckLevel.belowA1;
    final badgeBg = isBelow ? NocheColors.line : NocheColors.next;
    final badgeFg = isBelow ? NocheColors.text : NocheColors.onAccent;

    String? keepNote;
    if (outcome != null && outcome!.keptPreviousHigher) {
      keepNote = CheckWording.keptAfterLower(
        CheckWording.levelDisplay(outcome!.attempt.level),
        outcome!.attempt.points,
        CheckWording.levelDisplay(outcome!.kept.level),
      );
    } else if (isRetakeSession && outcome == null) {
      keepNote = CheckWording.notRetakenKept(
        CheckWording.levelDisplay(r.level),
      );
    }

    return Semantics(
      label:
          '$name: ${CheckWording.levelDisplay(r.level)}, '
          '${CheckWording.pointsOfMax(r.points)}',
      child: Container(
        key: Key('check-result-row-${skill.name}'),
        margin: const EdgeInsetsDirectional.only(top: 8),
        padding: const EdgeInsetsDirectional.only(top: 10, bottom: 12),
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: NocheColors.line, width: 1)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _ScaleBarWithDot(bandIndex: bandIdx, fraction: fraction),
            const SizedBox(height: 10),
            Row(
              children: [
                Container(
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 36,
                  ),
                  padding: const EdgeInsetsDirectional.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: badgeBg,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  alignment: AlignmentDirectional.center,
                  child: Text(
                    CheckWording.levelBadge(r.level),
                    style: NocheType.row.copyWith(
                      color: badgeFg,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: NocheType.primarySmall.copyWith(
                          color: NocheColors.text,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        CheckWording.pointsOfMax(r.points),
                        style: NocheType.bodySmall.copyWith(
                          color: NocheColors.label,
                        ),
                      ),
                    ],
                  ),
                ),
                if (outcome != null && outcome!.improved) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsetsDirectional.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: NocheColors.listening,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      CheckWording.upFrom(
                        CheckWording.levelDisplay(outcome!.previous!.level),
                      ),
                      style: NocheType.labelStrong.copyWith(
                        color: NocheColors.ground,
                        letterSpacing: 0,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 6),
            Text(
              CheckWording.skillDescriptor(skill, r.level),
              style: NocheType.body.copyWith(color: NocheColors.text),
            ),
            if (keepNote != null) ...[
              const SizedBox(height: 4),
              Text(
                keepNote,
                style: NocheType.bodySmall.copyWith(color: NocheColors.label),
              ),
            ],
          ],
        ),
      ),
    );
  }

  int _bandIndex(CheckLevel level) => switch (level) {
    CheckLevel.belowA1 => 0,
    CheckLevel.a1 => 1,
    CheckLevel.a2 => 2,
    CheckLevel.b1 => 3,
    CheckLevel.b2 => 4,
    CheckLevel.c1 || CheckLevel.c2 => 5,
  };
}

class _MutedScaleBar extends StatelessWidget {
  const _MutedScaleBar();

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox(
        height: 16,
        child: Center(
          child: Row(
            children: [
              for (var j = 0; j < 6; j++) ...[
                if (j > 0) const SizedBox(width: 3),
                Expanded(
                  child: Container(
                    height: 10,
                    decoration: BoxDecoration(
                      color: NocheColors.chip,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ScaleBarWithDot extends StatelessWidget {
  const _ScaleBarWithDot({required this.bandIndex, required this.fraction});

  final int bandIndex;
  final double fraction;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox(
        height: 16,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final dotStart = (fraction * width - 8)
                .clamp(0.0, math.max(0.0, width - 16))
                .toDouble();
            return Stack(
              clipBehavior: Clip.none,
              children: [
                PositionedDirectional(
                  start: 0,
                  end: 0,
                  top: 3,
                  height: 10,
                  child: Row(
                    children: [
                      for (var j = 0; j < 6; j++) ...[
                        if (j > 0) const SizedBox(width: 3),
                        Expanded(
                          child: Container(
                            height: 10,
                            decoration: BoxDecoration(
                              color: j < bandIndex
                                  ? NocheColors.bar
                                  : (j == bandIndex
                                        ? NocheColors.next
                                        : NocheColors.chip),
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                PositionedDirectional(
                  start: dotStart,
                  top: 0,
                  width: 16,
                  height: 16,
                  child: Container(
                    decoration: BoxDecoration(
                      color: NocheColors.text,
                      shape: BoxShape.circle,
                      border: Border.all(color: NocheColors.ground, width: 3),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ResultFooter extends StatelessWidget {
  const _ResultFooter({
    required this.allDone,
    required this.isRetake,
    required this.stageCode,
    required this.onRetake,
    required this.onStartLearning,
    required this.onBackToSkills,
  });

  final bool allDone;
  final bool isRetake;
  final String stageCode;
  final VoidCallback onRetake;
  final VoidCallback onStartLearning;
  final VoidCallback onBackToSkills;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: NocheColors.ground,
        border: Border(top: BorderSide(color: NocheColors.chip, width: 1)),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 16),
        child: allDone
            ? Row(
                children: [
                  Flexible(
                    child: NocheOutlineButton(
                      key: const Key('check-result-retake'),
                      label: CheckWording.takeASkillAgain,
                      expand: false,
                      onPressed: onRetake,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: NochePrimaryButton(
                      key: const Key('check-result-start-stage'),
                      label: isRetake
                          ? CheckWording.keepLearning
                          : CheckWording.startInStage(stageCode),
                      small: true,
                      onPressed: onStartLearning,
                    ),
                  ),
                ],
              )
            : NochePrimaryButton(
                key: const Key('check-result-back-skills'),
                label: CheckWording.backToSkills,
                small: true,
                onPressed: onBackToSkills,
              ),
      ),
    );
  }
}
