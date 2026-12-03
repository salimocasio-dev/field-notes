import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_check/src/logic/check_store.dart';
import 'package:feature_check/src/ui/check_icons.dart';
import 'package:feature_check/src/wording.dart';
import 'package:material_ui/material_ui.dart';

/// Level check landing screen (`Noche-Nivel.dc.html`).
class LevelCheckStartScreen extends StatelessWidget {
  const LevelCheckStartScreen({
    super.key,
    required this.test,
    required this.languageName,
    required this.store,
    required this.retakeMode,
    required this.onBack,
    required this.onStartSkill,
    required this.onOpenResults,
  });

  final CheckTest test;
  final String languageName;
  final CheckStateStore store;
  final bool retakeMode;
  final VoidCallback onBack;
  final ValueChanged<CheckSkill> onStartSkill;
  final VoidCallback onOpenResults;

  @override
  Widget build(BuildContext context) {
    final results = store.results;
    final inProgressMap = <CheckSkill, SkillCheckInProgress>{};
    for (final skill in CheckSkill.values) {
      final prog = store.inProgressFor(skill);
      if (prog != null) {
        inProgressMap[skill] = prog;
      }
    }

    final doneCount = results.length;
    final allDone = doneCount == CheckSkill.values.length;

    CheckSkill? activeInProgressSkill;
    for (final skill in CheckSkill.values) {
      if (inProgressMap.containsKey(skill) && test.paperFor(skill) != null) {
        activeInProgressSkill = skill;
        break;
      }
    }

    CheckSkill? nextAvailableSkill;
    for (final skill in CheckSkill.values) {
      if (!results.containsKey(skill) && test.paperFor(skill) != null) {
        nextAvailableSkill = skill;
        break;
      }
    }

    final bannerText = _bannerText(
      doneCount: doneCount,
      allDone: allDone,
      activeInProgress: activeInProgressSkill == null
          ? null
          : inProgressMap[activeInProgressSkill],
    );

    final (String primaryLabel, VoidCallback primaryAction) = _primaryCta(
      allDone: allDone,
      doneCount: doneCount,
      activeInProgressSkill: activeInProgressSkill,
      nextAvailableSkill: nextAvailableSkill,
    );

    final showSkip = doneCount == 0 && inProgressMap.isEmpty;
    final showNotNow = !showSkip && !allDone;

    return NocheScreen(
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _StartHeader(onBack: onBack),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    CheckWording.startIntro(languageName),
                    style: NocheType.transcript.copyWith(
                      color: NocheColors.text,
                    ),
                  ),
                  if (bannerText != null) ...[
                    const SizedBox(height: 14),
                    _StatusBanner(text: bannerText),
                  ],
                  const SizedBox(height: 20),
                  const NocheSectionLabel(
                    CheckWording.theFourSkills,
                    bottomGap: 10,
                  ),
                  for (var i = 0; i < CheckSkill.values.length; i++) ...[
                    if (i > 0) const SizedBox(height: 8),
                    _SkillCard(
                      skill: CheckSkill.values[i],
                      paper: test.paperFor(CheckSkill.values[i]),
                      result: results[CheckSkill.values[i]],
                      inProgress: inProgressMap[CheckSkill.values[i]],
                      retakeMode: retakeMode,
                      onTap: () => _handleSkillTap(
                        context,
                        CheckSkill.values[i],
                        test.paperFor(CheckSkill.values[i]),
                        results[CheckSkill.values[i]],
                        inProgressMap[CheckSkill.values[i]],
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Text(
                    CheckWording.startNote,
                    style: NocheType.body.copyWith(color: NocheColors.label),
                  ),
                ],
              ),
            ),
          ),
          _StartFooter(
            primaryLabel: primaryLabel,
            onPrimaryPressed: primaryAction,
            quietLabel: showSkip
                ? CheckWording.skipNewToLanguage(languageName)
                : (showNotNow ? CheckWording.notNow : null),
            onQuietPressed: (showSkip || showNotNow) ? onBack : null,
          ),
        ],
      ),
    );
  }

  String? _bannerText({
    required int doneCount,
    required bool allDone,
    required SkillCheckInProgress? activeInProgress,
  }) {
    if (activeInProgress != null) {
      return CheckWording.resumedBanner(
        CheckWording.skillName(activeInProgress.skill).toLowerCase(),
        activeInProgress.taskIndex + 1,
      );
    }
    if (allDone) {
      return CheckWording.allDoneBanner;
    }
    if (doneCount > 0) {
      return CheckWording.someDoneBanner(
        doneCount,
        CheckSkill.values.length - doneCount,
      );
    }
    return null;
  }

  (String, VoidCallback) _primaryCta({
    required bool allDone,
    required int doneCount,
    required CheckSkill? activeInProgressSkill,
    required CheckSkill? nextAvailableSkill,
  }) {
    if (activeInProgressSkill != null) {
      return (
        CheckWording.continueSkill(
          CheckWording.skillName(activeInProgressSkill).toLowerCase(),
        ),
        () => onStartSkill(activeInProgressSkill),
      );
    }
    if (allDone) {
      return (CheckWording.seeYourLevel, onOpenResults);
    }
    if (nextAvailableSkill != null) {
      final lower = CheckWording.skillName(nextAvailableSkill).toLowerCase();
      final label = doneCount == 0 && nextAvailableSkill == CheckSkill.reading
          ? CheckWording.startWith(lower)
          : CheckWording.nextSkill(lower);
      return (label, () => onStartSkill(nextAvailableSkill));
    }
    if (doneCount > 0) {
      return (CheckWording.seeYourResults, onOpenResults);
    }
    return (CheckWording.back, onBack);
  }

  void _handleSkillTap(
    BuildContext context,
    CheckSkill skill,
    CheckPaper? paper,
    SkillCheckResult? result,
    SkillCheckInProgress? inProgress,
  ) {
    if (paper == null) {
      final name = CheckWording.skillName(skill);
      showNocheSheet<void>(
        context,
        title: CheckWording.skillComingSoonTitle(name),
        builder: (ctx, close) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              CheckWording.skillComingSoonBody(name),
              style: NocheType.bodyLarge.copyWith(color: NocheColors.label),
            ),
            const SizedBox(height: 16),
            NochePrimaryButton(
              label: CheckWording.gotIt,
              small: true,
              onPressed: close,
            ),
          ],
        ),
      );
      return;
    }
    if (inProgress != null) {
      onStartSkill(skill);
      return;
    }
    if (result != null && !retakeMode) {
      onOpenResults();
      return;
    }
    onStartSkill(skill);
  }
}

class _StartHeader extends StatelessWidget {
  const _StartHeader({required this.onBack});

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
              key: const Key('check-start-back'),
              onPressed: onBack,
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
                  CheckWording.levelCheckTitle,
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

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 14, 12),
        decoration: BoxDecoration(
          color: NocheColors.chip,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsetsDirectional.only(top: 1),
              child: NocheIcon(
                NocheIcons.check,
                size: 20,
                color: NocheColors.listening,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                text,
                style: NocheType.bodyLarge.copyWith(
                  color: NocheColors.text,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SkillCard extends StatelessWidget {
  const _SkillCard({
    required this.skill,
    required this.paper,
    required this.result,
    required this.inProgress,
    required this.retakeMode,
    required this.onTap,
  });

  final CheckSkill skill;
  final CheckPaper? paper;
  final SkillCheckResult? result;
  final SkillCheckInProgress? inProgress;
  final bool retakeMode;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final name = CheckWording.skillName(skill);
    final meta = paper != null
        ? CheckWording.skillMeta(
            paper!.tasks.length,
            math.max(1, (paper!.timeLimitSeconds / 60).ceil()),
          )
        : CheckWording.defaultSkillMeta(skill);

    final isInProgress = inProgress != null && paper != null;
    final isDone = result != null && !isInProgress;
    final isAvailable = paper != null;

    final discBg = isDone ? NocheColors.line : NocheColors.ground;
    final discFg = isDone ? NocheColors.text : NocheColors.label;

    final iconData = switch (skill) {
      CheckSkill.reading => NocheIcons.library,
      CheckSkill.listening => CheckIcons.ear,
      CheckSkill.writing => CheckIcons.pencil,
      CheckSkill.speaking => NocheIcons.mic,
    };

    String? progressLine;
    if (isInProgress) {
      final totalTasks = math.max(1, paper!.tasks.length);
      final remainingSecs =
          (paper!.timeLimitSeconds - inProgress!.elapsedSeconds).clamp(
            0,
            paper!.timeLimitSeconds,
          );
      final minutesLeft = math.max(0, (remainingSecs / 60).ceil());
      progressLine = CheckWording.inProgressMeta(
        inProgress!.taskIndex + 1,
        totalTasks,
        minutesLeft,
      );
    }

    final statusSummary = isDone
        ? '${CheckWording.done}, ${CheckWording.levelDisplay(result!.level)}'
        : (isInProgress
              ? CheckWording.continueLabel
              : (isAvailable
                    ? CheckWording.notStarted
                    : CheckWording.comingSoon));

    return NocheCard(
      key: Key('skill-card-${skill.name}'),
      variant: isInProgress
          ? NocheCardVariant.highlight
          : NocheCardVariant.standard,
      padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 12, 12),
      semanticLabel: '$name, $meta, $statusSummary',
      onPressed: onTap,
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: discBg, shape: BoxShape.circle),
            alignment: AlignmentDirectional.center,
            child: NocheIcon(iconData, size: 22, color: discFg),
          ),
          const SizedBox(width: 12),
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
                const SizedBox(height: 3),
                Text(
                  meta,
                  style: NocheType.bodySmall.copyWith(color: NocheColors.label),
                ),
                if (progressLine != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    progressLine,
                    style: NocheType.bodySmall.copyWith(
                      color: NocheColors.next,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          _TrailingStatus(
            isDone: isDone,
            isInProgress: isInProgress,
            isAvailable: isAvailable,
            retakeMode: retakeMode,
            result: result,
          ),
        ],
      ),
    );
  }
}

class _TrailingStatus extends StatelessWidget {
  const _TrailingStatus({
    required this.isDone,
    required this.isInProgress,
    required this.isAvailable,
    required this.retakeMode,
    required this.result,
  });

  final bool isDone;
  final bool isInProgress;
  final bool isAvailable;
  final bool retakeMode;
  final SkillCheckResult? result;

  @override
  Widget build(BuildContext context) {
    if (isDone && result != null) {
      final isBelow = result!.level == CheckLevel.belowA1;
      final badgeBg = isBelow ? NocheColors.line : NocheColors.next;
      final badgeFg = isBelow ? NocheColors.text : NocheColors.onAccent;
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Container(
            constraints: const BoxConstraints(minWidth: 44, minHeight: 30),
            padding: const EdgeInsetsDirectional.symmetric(
              horizontal: 10,
              vertical: 4,
            ),
            decoration: BoxDecoration(
              color: badgeBg,
              borderRadius: BorderRadius.circular(10),
            ),
            alignment: AlignmentDirectional.center,
            child: Text(
              CheckWording.levelBadge(result!.level),
              style: NocheType.rowTitle.copyWith(
                color: badgeFg,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(height: 4),
          if (retakeMode)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  CheckWording.retake,
                  style: NocheType.bodySmall.copyWith(color: NocheColors.label),
                ),
                const SizedBox(width: 2),
                const NocheIcon(
                  CheckIcons.chevronForward,
                  size: 16,
                  color: NocheColors.label,
                ),
              ],
            )
          else
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const NocheIcon(
                  NocheIcons.check,
                  size: 14,
                  color: NocheColors.label,
                ),
                const SizedBox(width: 3),
                Text(
                  CheckWording.done,
                  style: NocheType.bodySmall.copyWith(color: NocheColors.label),
                ),
              ],
            ),
        ],
      );
    }

    if (!isAvailable) {
      return Text(
        CheckWording.comingSoon,
        style: NocheType.bodySmall.copyWith(color: NocheColors.label),
      );
    }

    final text = isInProgress
        ? CheckWording.continueLabel
        : CheckWording.notStarted;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          text,
          style: NocheType.bodySmall.copyWith(color: NocheColors.label),
        ),
        const SizedBox(width: 2),
        const NocheIcon(
          CheckIcons.chevronForward,
          size: 18,
          color: NocheColors.label,
        ),
      ],
    );
  }
}

class _StartFooter extends StatelessWidget {
  const _StartFooter({
    required this.primaryLabel,
    required this.onPrimaryPressed,
    this.quietLabel,
    this.onQuietPressed,
  });

  final String primaryLabel;
  final VoidCallback onPrimaryPressed;
  final String? quietLabel;
  final VoidCallback? onQuietPressed;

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
              key: const Key('check-start-primary'),
              label: primaryLabel,
              small: true,
              onPressed: onPrimaryPressed,
            ),
            if (quietLabel != null && onQuietPressed != null) ...[
              const SizedBox(height: 4),
              Center(
                child: Pressable(
                  key: const Key('check-start-quiet'),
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
                        quietLabel!,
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
          ],
        ),
      ),
    );
  }
}
