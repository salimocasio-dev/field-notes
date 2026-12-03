import 'dart:async';
import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_check/src/logic/check_store.dart';
import 'package:feature_check/src/motion.dart';
import 'package:feature_check/src/wording.dart';
import 'package:material_ui/material_ui.dart';

/// Formats remaining seconds as `m:ss`.
String formatCheckClock(int remainingSeconds) {
  final safe = math.max(0, remainingSeconds);
  final mm = safe ~/ 60;
  final ss = safe % 60;
  return '$mm:${ss.toString().padLeft(2, '0')}';
}

/// Returns the next available unfinished skill in [test] after [currentSkill],
/// or `null` when all available skills are finished.
CheckSkill? nextCheckSkillToOffer(
  CheckTest test,
  CheckStateStore store,
  CheckSkill currentSkill,
) {
  final all = CheckSkill.values;
  final startIdx = all.indexOf(currentSkill);
  for (var offset = 1; offset < all.length; offset++) {
    final candidate = all[(startIdx + offset) % all.length];
    if (test.paperFor(candidate) != null &&
        store.resultFor(candidate) == null) {
      return candidate;
    }
  }
  return null;
}

/// Opens the standard Noche confirmation sheet before leaving a skill runner.
void showCheckLeaveSheet({
  required BuildContext context,
  required CheckSkill skill,
  required VoidCallback onLeaveConfirm,
  required ValueChanged<VoidCallback?> onActiveSheetChanged,
  VoidCallback? Function()? currentActiveSheet,
}) {
  final skillLower = CheckWording.skillName(skill).toLowerCase();
  VoidCallback? sheetClose;
  unawaited(
    showNocheSheet<void>(
      context,
      title: CheckWording.leaveSkillTitle(skillLower),
      builder: (ctx, close) {
        sheetClose = close;
        onActiveSheetChanged(close);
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
                if (currentActiveSheet == null ||
                    identical(currentActiveSheet(), close)) {
                  onActiveSheetChanged(null);
                }
                close();
              },
            ),
            const SizedBox(height: 10),
            NocheOutlineButton(
              key: const Key('check-leave-confirm'),
              label: CheckWording.leaveForNow,
              onPressed: () {
                if (currentActiveSheet == null ||
                    identical(currentActiveSheet(), close)) {
                  onActiveSheetChanged(null);
                }
                close();
                onLeaveConfirm();
              },
            ),
          ],
        );
      },
    ).whenComplete(() {
      if (sheetClose != null &&
          (currentActiveSheet == null ||
              identical(currentActiveSheet(), sheetClose))) {
        onActiveSheetChanged(null);
      }
    }),
  );
}

/// Shared top bar for Reading, Listening, Writing, and Speaking runners.
class CheckRunnerTopBar extends StatelessWidget {
  const CheckRunnerTopBar({
    super.key,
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

/// Shared segmented progress strip across a skill's tasks.
class CheckSegmentedTaskProgress extends StatelessWidget {
  const CheckSegmentedTaskProgress({
    super.key,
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

/// Animated 5-bar waveform used by Listening and Speaking audio states.
class CheckAudioBars extends StatefulWidget {
  const CheckAudioBars({
    super.key,
    required this.active,
    this.color = NocheColors.listening,
    this.scale = 1.0,
  });

  final bool active;
  final Color color;
  final double scale;

  @override
  State<CheckAudioBars> createState() => _CheckAudioBarsState();
}

class _CheckAudioBarsState extends State<CheckAudioBars>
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
  void didUpdateWidget(CheckAudioBars oldWidget) {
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
    final barHeight = 24.0 * widget.scale;
    final barWidth = 4.0 * widget.scale;
    final gap = 3.0 * widget.scale;
    return ExcludeSemantics(
      child: SizedBox(
        height: barHeight,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            return Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                for (var i = 0; i < delays.length; i++) ...[
                  if (i > 0) SizedBox(width: gap),
                  _buildBar(
                    (_controller.value + delays[i]) % 1.0,
                    barWidth: barWidth,
                    barHeight: barHeight,
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildBar(
    double t, {
    required double barWidth,
    required double barHeight,
  }) {
    final scale = (widget.active && _loops)
        ? 0.35 + 0.65 * (0.5 - 0.5 * math.cos(t * 2 * math.pi))
        : 0.35;
    return Transform.scale(
      scaleY: scale,
      child: Container(
        width: barWidth,
        height: barHeight,
        decoration: BoxDecoration(
          color: widget.color,
          borderRadius: BorderRadius.circular(barWidth / 2),
        ),
      ),
    );
  }
}

/// Shared bullet line used in sound/mic test intro views.
class CheckBulletLine extends StatelessWidget {
  const CheckBulletLine(this.text, {super.key});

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

/// Pinned bottom footer with one primary CTA and a quiet underlined link.
class CheckPinnedLinkFooter extends StatelessWidget {
  const CheckPinnedLinkFooter({
    super.key,
    required this.primaryLabel,
    required this.primaryKey,
    required this.onPrimaryPressed,
    required this.quietLabel,
    required this.quietKey,
    required this.onQuietPressed,
  });

  final String primaryLabel;
  final Key primaryKey;
  final VoidCallback? onPrimaryPressed;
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

/// Renders a [picture] scene slug via [PictureSource] and [CourseCatalog.pairFor].
class CheckPictureBox extends StatelessWidget {
  const CheckPictureBox({
    super.key,
    required this.picture,
    required this.pictureSource,
    required this.course,
    this.height = 64,
    this.borderRadius = 10,
    this.semanticLabel,
  });

  final String picture;
  final PictureSource pictureSource;
  final CourseCatalog course;
  final double height;
  final double borderRadius;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final pair = course.pairFor(picture);
    final ref = pair != null
        ? PictureRef.of(pair, pair.yes)
        : PictureRef(
            scene: picture,
            cam: const [0, 0, 196, 104],
            name: picture,
          );
    final box = SizedBox(
      height: height,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: FittedBox(
          fit: BoxFit.contain,
          child: pictureSource.of(ref, width: 196, height: 104),
        ),
      ),
    );
    if (semanticLabel == null || semanticLabel!.isEmpty) {
      return box;
    }
    return Semantics(image: true, label: semanticLabel, child: box);
  }
}
