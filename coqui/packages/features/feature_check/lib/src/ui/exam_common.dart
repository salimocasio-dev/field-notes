import 'dart:async';
import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_check/src/logic/exam_controller.dart';
import 'package:feature_check/src/motion.dart';
import 'package:feature_check/src/ui/check_icons.dart';
import 'package:feature_check/src/ui/check_runner_chrome.dart';
import 'package:feature_check/src/wording.dart';
import 'package:material_ui/material_ui.dart';

/// Turns a picture path into the address of the file.
typedef CheckImageUrl = String Function(String path);

/// Turns an address into the picture to load.
typedef CheckImageProvider = ImageProvider Function(String url);

/// `libros/` + the path + `?v=39`, the old site's relative address.
String defaultCheckImageUrl(String path) => 'libros/$path?v=39';

/// The picture at [url], over the network.
ImageProvider networkCheckImage(String url) => NetworkImage(url);

/// A word picture of the course's own pictures starts with this.
const String examWordAssetPrefix = 'word_assets/';

/// The size, in picture pixels, of a word picture (they are all square).
const int examPictureSize = 128;

/// [text] without its own [label] in front (`A. Colmado` with label `A`).
String stripOwnLabel(String text, String? label) {
  if (label == null || label.isEmpty) return text;
  final re = RegExp('^\\s*${RegExp.escape(label)}\\s*[.):\\-]\\s+');
  return text.replaceFirst(re, '');
}

/// One-second timer of a running paper: it only repaints and checks the clock.
class ExamTicker {
  ExamTicker({
    required this.controller,
    required this.skill,
    required this.onTick,
  });

  final ExamController controller;
  final CheckSkill skill;
  final VoidCallback onTick;
  Timer? _timer;

  void start() {
    _timer?.cancel();
    _timer = Timer.periodic(CheckMotion.timerTick, (_) {
      controller.tick(skill);
      onTick();
    });
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }
}

/// A word picture (`word_assets/…`) at a whole number of device pixels per
/// picture pixel when it fits, else contained; any other id is a scene picture.
/// Its label for a screen reader is `Picture A`, never the file name.
class ExamPicture extends StatelessWidget {
  const ExamPicture({
    super.key,
    required this.picture,
    required this.letter,
    required this.services,
    required this.imageUrl,
    required this.imageProvider,
    this.maxHeight = 96,
  });

  final String picture;
  final String letter;
  final Services services;
  final CheckImageUrl imageUrl;
  final CheckImageProvider imageProvider;
  final double maxHeight;

  @override
  Widget build(BuildContext context) {
    final label = ExamWording.pictureLabel(letter);
    if (!picture.startsWith(examWordAssetPrefix)) {
      return CheckPictureBox(
        picture: picture,
        pictureSource: services.pictures,
        course: services.course,
        height: maxHeight,
        semanticLabel: label,
      );
    }
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final room = math.min(
          constraints.hasBoundedWidth ? constraints.maxWidth : maxHeight,
          maxHeight,
        );
        final k = (room * dpr / examPictureSize).floor();
        final side = k >= 1 ? examPictureSize * k / dpr : room;
        return Semantics(
          image: true,
          label: label,
          child: ExcludeSemantics(
            child: SizedBox(
              width: side,
              height: side,
              child: Image(
                image: imageProvider(imageUrl(picture)),
                width: side,
                height: side,
                fit: BoxFit.contain,
                filterQuality: FilterQuality.none,
                gaplessPlayback: true,
                errorBuilder: (context, error, stack) => Center(
                  child: Text(
                    ExamWording.pictureNotLoaded,
                    textAlign: TextAlign.center,
                    style: NocheType.bodySmall.copyWith(
                      color: NocheColors.label,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// A pill button of the exam footers (Back, Next, Finish paper).
class ExamPillButton extends StatelessWidget {
  const ExamPillButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.primary = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final bg = primary ? NocheColors.next : NocheColors.ground;
    final fg = primary
        ? NocheColors.onAccent
        : (enabled ? NocheColors.text : NocheColors.label);
    return Opacity(
      opacity: enabled ? 1 : 0.5,
      child: Pressable(
        onPressed: onPressed,
        semanticLabel: label,
        builder: (context, _) => Container(
          height: 48,
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: bg,
            border: primary
                ? null
                : Border.all(color: NocheColors.line, width: 1),
            borderRadius: BorderRadius.circular(24),
          ),
          alignment: AlignmentDirectional.center,
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: NocheType.buttonStrong.copyWith(color: fg),
          ),
        ),
      ),
    );
  }
}

/// Back and Next, side by side, pinned at the foot of a runner.
class ExamFooterRow extends StatelessWidget {
  const ExamFooterRow({
    super.key,
    required this.backLabel,
    required this.onBack,
    required this.nextLabel,
    required this.onNext,
    this.backKey = const Key('exam-back'),
    this.nextKey = const Key('exam-next'),
  });

  final String backLabel;
  final VoidCallback? onBack;
  final String nextLabel;
  final VoidCallback? onNext;
  final Key backKey;
  final Key nextKey;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: ExamPillButton(
            key: backKey,
            label: backLabel,
            onPressed: onBack,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: ExamPillButton(
            key: nextKey,
            label: nextLabel,
            onPressed: onNext,
            primary: true,
          ),
        ),
      ],
    );
  }
}

/// The two-button confirmation sheet every exam question goes through.
void showExamSheet({
  required BuildContext context,
  required String title,
  required String body,
  required String primaryLabel,
  required VoidCallback onPrimary,
  required String secondaryLabel,
  required ValueChanged<VoidCallback?> onActiveSheetChanged,
  VoidCallback? Function()? currentActiveSheet,
  Key primaryKey = const Key('exam-sheet-primary'),
}) {
  showCheckConfirmSheet(
    context: context,
    title: title,
    body: body,
    primaryLabel: primaryLabel,
    primaryKey: primaryKey,
    onPrimaryPressed: onPrimary,
    secondaryLabel: secondaryLabel,
    onActiveSheetChanged: onActiveSheetChanged,
    currentActiveSheet: currentActiveSheet,
  );
}

/// The "Leave the exam?" sheet: the paper's clock keeps running.
void showExamLeaveSheet({
  required BuildContext context,
  required VoidCallback onLeave,
  required ValueChanged<VoidCallback?> onActiveSheetChanged,
  VoidCallback? Function()? currentActiveSheet,
}) {
  showCheckConfirmSheet(
    context: context,
    title: ExamWording.leaveTitle,
    body: ExamWording.leaveBody,
    primaryLabel: ExamWording.leave,
    primaryKey: const Key('exam-leave-confirm'),
    onPrimaryPressed: onLeave,
    secondaryLabel: CheckWording.keepGoing,
    primaryFirst: false,
    onActiveSheetChanged: onActiveSheetChanged,
    currentActiveSheet: currentActiveSheet,
  );
}

/// A card of the exam: title line, optional text and bullet points.
class ExamCard extends StatelessWidget {
  const ExamCard({
    super.key,
    this.eyebrow,
    this.title,
    this.text,
    this.points = const [],
    this.child,
  });

  final String? eyebrow;
  final String? title;
  final String? text;
  final List<String> points;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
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
          if (eyebrow != null) ...[
            Text(
              eyebrow!.toUpperCase(),
              style: NocheType.label.copyWith(color: NocheColors.label),
            ),
            const SizedBox(height: 6),
          ],
          if (title != null && title!.isNotEmpty)
            Text(
              title!,
              style: NocheType.primarySmall.copyWith(color: NocheColors.text),
            ),
          if (text != null && text!.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              text!,
              style: NocheType.transcript.copyWith(color: NocheColors.text),
            ),
          ],
          for (final p in points) ...[
            const SizedBox(height: 6),
            CheckBulletLine(p),
          ],
          if (child != null) ...[const SizedBox(height: 10), child!],
        ],
      ),
    );
  }
}

/// A small coloured pill used for the stage chips and the group names.
class ExamChip extends StatelessWidget {
  const ExamChip({
    super.key,
    required this.label,
    this.selected = false,
    this.onTap,
    this.color,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final child = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Container(
        padding: const EdgeInsetsDirectional.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: selected ? NocheColors.text : Colors.transparent,
          border: Border.all(
            color: selected ? NocheColors.text : (color ?? NocheColors.line),
            width: 1,
          ),
          borderRadius: BorderRadius.circular(22),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 42),
          child: Center(
            widthFactor: 1,
            child: Text(
              label,
              style: NocheType.buttonStrong.copyWith(
                color: selected ? NocheColors.ground : NocheColors.text,
              ),
            ),
          ),
        ),
      ),
    );
    if (onTap == null) return child;
    return Pressable(
      onPressed: onTap,
      selected: selected,
      semanticLabel: label,
      builder: (context, _) => child,
    );
  }
}

/// The icon of each paper, on the entrance and the result.
NocheIconData examPaperIcon(CheckSkill skill) => switch (skill) {
  CheckSkill.reading => NocheIcons.library,
  CheckSkill.listening => CheckIcons.ear,
  CheckSkill.writing => CheckIcons.pencil,
  CheckSkill.speaking => NocheIcons.mic,
};

/// What shows when a paper ends, by the learner or by its clock. It says
/// nothing about right or wrong.
class ExamPaperEndView extends StatelessWidget {
  const ExamPaperEndView({
    super.key,
    required this.controller,
    required this.skill,
    required this.timedOut,
    required this.onNext,
    required this.onRest,
    required this.onResult,
  });

  final ExamController controller;
  final CheckSkill skill;
  final bool timedOut;
  final ValueChanged<CheckSkill> onNext;
  final VoidCallback onRest;
  final VoidCallback onResult;

  @override
  Widget build(BuildContext context) {
    final name = CheckWording.skillName(skill);
    final paper = controller.paperOf(skill);
    final next = controller.session.currentPaper;
    final objective =
        skill == CheckSkill.reading || skill == CheckSkill.listening;
    return NocheScreen(
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsetsDirectional.fromSTEB(16, 56, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    timedOut
                        ? ExamWording.timeIsUp
                        : ExamWording.paperFinished(name),
                    key: const Key('exam-end-title'),
                    style: NocheType.placeTitle.copyWith(
                      color: NocheColors.text,
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (timedOut)
                    Text(
                      ExamWording.timeIsUpBody(
                        (paper.timeLimitSeconds / 60).round(),
                        name,
                      ),
                      style: NocheType.lessonPrompt.copyWith(
                        color: NocheColors.text,
                      ),
                    ),
                  if (objective) ...[
                    const SizedBox(height: 10),
                    Text(
                      ExamWording.answeredQuestions(
                        controller.answeredCount(skill),
                        controller.questionCount(skill),
                      ),
                      style: NocheType.lessonPrompt.copyWith(
                        color: NocheColors.text,
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Text(
                    ExamWording.nothingShowsYet,
                    style: NocheType.bodyLarge.copyWith(
                      color: NocheColors.label,
                    ),
                  ),
                ],
              ),
            ),
          ),
          next == null
              ? CheckPinnedPrimaryFooter(
                  buttonKey: const Key('exam-end-primary'),
                  label: ExamWording.seeYourResult,
                  onPressed: onResult,
                )
              : CheckPinnedLinkFooter(
                  primaryLabel: ExamWording.nextPaper(
                    CheckWording.skillName(next),
                  ),
                  primaryKey: const Key('exam-end-primary'),
                  onPrimaryPressed: () => onNext(next),
                  quietLabel: ExamWording.restAndGoOn,
                  quietKey: const Key('exam-end-rest'),
                  onQuietPressed: onRest,
                ),
        ],
      ),
    );
  }
}
