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

/// Returns a shallow-cloned answer map with copied list and map entries.
Map<String, Object?> cloneAnswersMap(Map<String, Object?> source) {
  return {
    for (final entry in source.entries)
      entry.key: switch (entry.value) {
        final List<Object?> list => List<Object?>.from(list),
        final Map<Object?, Object?> map => Map<String, Object?>.from(map),
        final other => other,
      },
  };
}

/// Extracts non-empty `String -> String` entries from a persisted map value.
Map<String, String> readStringMap(Object? raw) {
  if (raw is! Map) return {};
  return {
    for (final entry in raw.entries)
      if (entry.key is String &&
          entry.value is String &&
          (entry.value as String).isNotEmpty)
        entry.key as String: entry.value as String,
  };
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

/// Opens a two-button Noche confirmation sheet and tracks active-sheet closing.
void showCheckConfirmSheet({
  required BuildContext context,
  required String title,
  required String body,
  required String primaryLabel,
  Key? primaryKey,
  required VoidCallback onPrimaryPressed,
  required String secondaryLabel,
  Key? secondaryKey,
  VoidCallback? onSecondaryPressed,
  bool primaryFirst = true,
  required ValueChanged<VoidCallback?> onActiveSheetChanged,
  VoidCallback? Function()? currentActiveSheet,
}) {
  void clearIfCurrent(VoidCallback close) {
    if (currentActiveSheet == null || identical(currentActiveSheet(), close)) {
      onActiveSheetChanged(null);
    }
  }

  VoidCallback? sheetClose;
  unawaited(
    showNocheSheet<void>(
      context,
      title: title,
      builder: (ctx, close) {
        sheetClose = close;
        onActiveSheetChanged(close);
        final primaryBtn = NochePrimaryButton(
          key: primaryFirst ? primaryKey : secondaryKey,
          label: primaryFirst ? primaryLabel : secondaryLabel,
          small: true,
          onPressed: () {
            clearIfCurrent(close);
            close();
            if (primaryFirst) {
              onPrimaryPressed();
            } else {
              onSecondaryPressed?.call();
            }
          },
        );
        final outlineBtn = NocheOutlineButton(
          key: primaryFirst ? secondaryKey : primaryKey,
          label: primaryFirst ? secondaryLabel : primaryLabel,
          onPressed: () {
            clearIfCurrent(close);
            close();
            if (primaryFirst) {
              onSecondaryPressed?.call();
            } else {
              onPrimaryPressed();
            }
          },
        );
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              body,
              style: NocheType.bodyLarge.copyWith(color: NocheColors.text),
            ),
            const SizedBox(height: 16),
            primaryBtn,
            const SizedBox(height: 10),
            outlineBtn,
          ],
        );
      },
    ).whenComplete(() {
      if (sheetClose != null) clearIfCurrent(sheetClose!);
    }),
  );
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
  showCheckConfirmSheet(
    context: context,
    title: CheckWording.leaveSkillTitle(skillLower),
    body: CheckWording.leaveSkillBody,
    primaryLabel: CheckWording.leaveForNow,
    primaryKey: const Key('check-leave-confirm'),
    onPrimaryPressed: onLeaveConfirm,
    secondaryLabel: CheckWording.keepGoing,
    primaryFirst: false,
    onActiveSheetChanged: onActiveSheetChanged,
    currentActiveSheet: currentActiveSheet,
  );
}

/// Shared outer scaffold with top bar and segmented task strip.
class CheckRunnerScaffold extends StatelessWidget {
  const CheckRunnerScaffold({
    super.key,
    required this.skillUpper,
    required this.subtitle,
    required this.clock,
    required this.totalTasks,
    required this.currentTask,
    required this.onClose,
    required this.child,
  });

  final String skillUpper;
  final String subtitle;
  final String clock;
  final int totalTasks;
  final int currentTask;
  final VoidCallback onClose;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return NocheScreen(
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CheckRunnerTopBar(
            skillUpper: skillUpper,
            subtitle: subtitle,
            clock: clock,
            onClose: onClose,
          ),
          CheckSegmentedTaskProgress(
            total: totalTasks,
            currentTask: currentTask,
          ),
          const SizedBox(height: 4),
          Expanded(child: child),
        ],
      ),
    );
  }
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
    if (oldWidget.active != widget.active) _syncAnimation();
  }

  void _syncAnimation() {
    if (widget.active && _loops) {
      if (!_controller.isAnimating) _controller.repeat();
    } else {
      if (_controller.isAnimating) _controller.stop();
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

/// Shared pinned bottom container with top hairline border.
class CheckPinnedFooter extends StatelessWidget {
  const CheckPinnedFooter({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: NocheColors.ground,
        border: Border(top: BorderSide(color: NocheColors.chip, width: 1)),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 16),
        child: child,
      ),
    );
  }
}

/// Pinned bottom footer with one primary CTA.
class CheckPinnedPrimaryFooter extends StatelessWidget {
  const CheckPinnedPrimaryFooter({
    super.key,
    required this.buttonKey,
    required this.label,
    required this.onPressed,
  });

  final Key buttonKey;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return CheckPinnedFooter(
      child: NochePrimaryButton(
        key: buttonKey,
        label: label,
        small: true,
        onPressed: onPressed,
      ),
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
    return CheckPinnedFooter(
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
    );
  }
}

/// Shared scrollable body + pinned footer layout used across runner phases.
class CheckScrollFooterLayout extends StatelessWidget {
  const CheckScrollFooterLayout({
    super.key,
    required this.children,
    required this.footer,
    this.padding = const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 16),
    this.crossAxisAlignment = CrossAxisAlignment.stretch,
  });

  final List<Widget> children;
  final Widget footer;
  final EdgeInsetsDirectional padding;
  final CrossAxisAlignment crossAxisAlignment;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: padding,
            child: Column(
              crossAxisAlignment: crossAxisAlignment,
              children: children,
            ),
          ),
        ),
        footer,
      ],
    );
  }
}

/// Shared end-of-skill screen used after finishing Writing or Speaking.
class CheckSkillEndView extends StatelessWidget {
  const CheckSkillEndView({
    super.key,
    required this.test,
    required this.store,
    required this.skill,
    required this.title,
    required this.body,
    required this.onLeave,
    required this.onGoNextSkill,
    required this.onOpenResults,
  });

  final CheckTest test;
  final CheckStateStore store;
  final CheckSkill skill;
  final String title;
  final String body;
  final VoidCallback onLeave;
  final ValueChanged<CheckSkill> onGoNextSkill;
  final VoidCallback onOpenResults;

  @override
  Widget build(BuildContext context) {
    final allDone = store.results.length == CheckSkill.values.length;
    final nextSkill = nextCheckSkillToOffer(test, store, skill);

    final String primaryLabel;
    final VoidCallback primaryAction;
    if (allDone) {
      primaryLabel = CheckWording.seeYourLevel;
      primaryAction = onOpenResults;
    } else if (nextSkill != null) {
      primaryLabel = CheckWording.nextSkill(
        CheckWording.skillName(nextSkill).toLowerCase(),
      );
      primaryAction = () => onGoNextSkill(nextSkill);
    } else {
      primaryLabel = CheckWording.seeYourResults;
      primaryAction = onOpenResults;
    }

    return CheckScrollFooterLayout(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 40, 16, 16),
      crossAxisAlignment: CrossAxisAlignment.start,
      footer: CheckPinnedLinkFooter(
        primaryLabel: primaryLabel,
        primaryKey: const Key('check-end-primary'),
        onPrimaryPressed: primaryAction,
        quietLabel: CheckWording.backToLevelCheck,
        quietKey: const Key('check-end-back'),
        onQuietPressed: onLeave,
      ),
      children: [
        Text(
          title,
          style: NocheType.placeTitle.copyWith(color: NocheColors.text),
        ),
        const SizedBox(height: 14),
        Text(
          body,
          style: NocheType.lessonPrompt.copyWith(color: NocheColors.text),
        ),
      ],
    );
  }
}

/// Shared stimulus/context card for Writing prompts and Speaking steps.
class CheckContextCard extends StatelessWidget {
  const CheckContextCard({
    super.key,
    this.passage,
    this.option,
    this.picture,
    this.text,
    required this.pictureSource,
    required this.course,
    this.pictureHeight = 160,
    this.includePictureSemanticLabel = true,
    this.footer,
  });

  final CheckPassage? passage;
  final CheckOption? option;
  final String? picture;
  final String? text;
  final PictureSource pictureSource;
  final CourseCatalog course;
  final double pictureHeight;
  final bool includePictureSemanticLabel;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final pic = passage?.picture ?? option?.picture ?? picture;
    final title = passage?.title;
    final body = passage?.text ?? option?.text ?? option?.label ?? text;
    final points = passage?.points ?? const <String>[];
    final hasPic = pic != null && pic.isNotEmpty;
    final hasTitle = title != null && title.isNotEmpty;
    final hasBody = body != null && body.isNotEmpty;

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
          if (hasPic) ...[
            CheckPictureBox(
              picture: pic,
              pictureSource: pictureSource,
              course: course,
              height: pictureHeight,
              borderRadius: 12,
              semanticLabel: includePictureSemanticLabel
                  ? (body ?? title ?? pic)
                  : null,
            ),
            if (hasTitle || hasBody || points.isNotEmpty)
              SizedBox(height: includePictureSemanticLabel ? 10 : 10),
          ],
          if (hasTitle) ...[
            Text(
              title,
              style: NocheType.primarySmall.copyWith(color: NocheColors.text),
            ),
            if (hasBody) SizedBox(height: includePictureSemanticLabel ? 6 : 8),
          ],
          if (hasBody)
            Text(
              body,
              style: NocheType.transcript.copyWith(color: NocheColors.text),
            ),
          for (final point in points) ...[
            const SizedBox(height: 6),
            Text(
              point,
              style: NocheType.body.copyWith(color: NocheColors.label),
            ),
          ],
          if (footer != null) ...[const SizedBox(height: 6), footer!],
        ],
      ),
    );
  }
}

/// Shared prompt-choice card for Writing and Speaking option selection.
class CheckChoiceCard extends StatelessWidget {
  const CheckChoiceCard({
    super.key,
    required this.label,
    required this.pictureSource,
    required this.course,
    required this.onTap,
    this.selected,
    this.picture,
    this.title,
    this.text,
  });

  final String label;
  final bool? selected;
  final String? picture;
  final String? title;
  final String? text;
  final PictureSource pictureSource;
  final CourseCatalog course;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isSelectable = selected != null;
    final isSelected = selected ?? false;
    final hasPic = picture != null && picture!.isNotEmpty;
    final hasTitle = title != null && title!.isNotEmpty;
    final hasText = text != null && text!.isNotEmpty;
    final semantic = [
      label,
      if (hasTitle) title!,
      if (hasText) text!,
    ].join(', ');

    return Pressable(
      onPressed: onTap,
      selected: selected,
      scaleOnPress: !isSelectable || !hasPic,
      semanticLabel: semantic,
      builder: (context, _) => Container(
        padding: const EdgeInsetsDirectional.all(14),
        decoration: BoxDecoration(
          color: NocheColors.panel,
          border: Border.all(
            color: isSelected ? NocheColors.listening : NocheColors.line,
            width: isSelected ? 2 : 1,
          ),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (isSelectable)
              Container(
                padding: const EdgeInsetsDirectional.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: isSelected ? NocheColors.listening : NocheColors.chip,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  label,
                  style: NocheType.bodySmall.copyWith(
                    color: isSelected ? NocheColors.ground : NocheColors.label,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              )
            else
              Text(
                label.toUpperCase(),
                style: NocheType.label.copyWith(color: NocheColors.label),
              ),
            if (hasPic) ...[
              SizedBox(height: isSelectable ? 10 : 8),
              CheckPictureBox(
                picture: picture!,
                pictureSource: pictureSource,
                course: course,
                height: isSelectable ? 130 : 120,
                borderRadius: 12,
                semanticLabel: isSelectable ? (hasText ? text : picture) : null,
              ),
            ],
            if (hasTitle) ...[
              const SizedBox(height: 8),
              Text(
                title!,
                style: NocheType.primarySmall.copyWith(color: NocheColors.text),
              ),
            ],
            if (hasText) ...[
              SizedBox(height: isSelectable ? 10 : 6),
              Text(
                text!,
                style: NocheType.bodyLarge.copyWith(color: NocheColors.text),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Turns a picture path into the address of the file.
typedef CheckImageUrl = String Function(String path);

/// Turns an address into the picture to load.
typedef CheckImageProvider = ImageProvider Function(String url);

/// `libros/` + the path + `?v=39`, the old site's relative address.
String defaultCheckImageUrl(String path) => 'libros/$path?v=39';

/// The picture at [url], over the network.
ImageProvider networkCheckImage(String url) => NetworkImage(url);

/// Provides the module's image loaders to nested level-check pictures.
class CheckPictureImages extends InheritedWidget {
  const CheckPictureImages({
    super.key,
    required this.imageUrl,
    required this.imageProvider,
    required super.child,
  });

  final CheckImageUrl imageUrl;
  final CheckImageProvider imageProvider;

  @override
  bool updateShouldNotify(CheckPictureImages oldWidget) =>
      imageUrl != oldWidget.imageUrl ||
      imageProvider != oldWidget.imageProvider;
}

/// Renders dedicated word pictures or ordinary pair and scene references.
class CheckPictureBox extends StatelessWidget {
  const CheckPictureBox({
    super.key,
    required this.picture,
    required this.pictureSource,
    required this.course,
    this.height = 64,
    this.borderRadius = 10,
    this.semanticLabel,
    this.imageUrl,
    this.imageProvider,
  });

  final String picture;
  final PictureSource pictureSource;
  final CourseCatalog course;
  final double height;
  final double borderRadius;
  final String? semanticLabel;
  final CheckImageUrl? imageUrl;
  final CheckImageProvider? imageProvider;

  static const _picturePixels = 128;
  static final _assetLike = RegExp(
    r'[/\\]|^word_assets(?:$|[%?#])|\.(?:png|jpe?g|gif|webp|svg|avif|bmp)(?:$|[?#])',
    caseSensitive: false,
  );

  @override
  Widget build(BuildContext context) {
    final path = picture.trim();
    if (WordPictureEntry.isValidAssetPath(path)) {
      final inherited = context
          .dependOnInheritedWidgetOfExactType<CheckPictureImages>();
      final url = (imageUrl ?? inherited?.imageUrl ?? defaultCheckImageUrl)(
        path,
      );
      final provider =
          imageProvider ?? inherited?.imageProvider ?? networkCheckImage;
      return _wordPicture(context, provider(url));
    }
    if (_assetLike.hasMatch(path)) return _wordPicture(context, null);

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
    if (semanticLabel == null || semanticLabel!.isEmpty) return box;
    return Semantics(image: true, label: semanticLabel, child: box);
  }

  Widget _wordPicture(BuildContext context, ImageProvider? image) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final room = math.min(
          constraints.hasBoundedWidth ? constraints.maxWidth : height,
          height,
        );
        final scale = (room * dpr / _picturePixels).floor();
        final side = scale >= 1 ? _picturePixels * scale / dpr : room;
        return Semantics(
          image: true,
          label: semanticLabel,
          child: ExcludeSemantics(
            child: SizedBox(
              width: side,
              height: side,
              child: image == null
                  ? _pictureNotLoaded()
                  : Image(
                      image: image,
                      width: side,
                      height: side,
                      fit: BoxFit.contain,
                      filterQuality: FilterQuality.none,
                      gaplessPlayback: true,
                      errorBuilder: (context, error, stack) =>
                          _pictureNotLoaded(),
                    ),
            ),
          ),
        );
      },
    );
  }

  Widget _pictureNotLoaded() => Center(
    child: Text(
      ExamWording.pictureNotLoaded,
      textAlign: TextAlign.center,
      style: NocheType.bodySmall.copyWith(color: NocheColors.label),
    ),
  );
}
