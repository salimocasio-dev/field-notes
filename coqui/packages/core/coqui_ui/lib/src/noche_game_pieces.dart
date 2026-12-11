/// Noche game pieces for Repaso and the lesson games: badges, the touch sign,
/// the picture choice, word and speaker tiles, the tile tray, the streak chip
/// and the round speaker.
///
/// Built solely on Noche tokens (`NocheColors`, `NocheType`, `NocheSize`,
/// `NocheIcon`, `NocheIcons`, `NocheMotion`) with directional layout APIs.
/// Calm feedback: a wrong choice is a white outline, never red, and nothing
/// shakes. A word's language comes in as the plain `textDirection`, `script`
/// and `locale` inputs.
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:coqui_ui/src/game_tiles.dart' show TileLook;
import 'package:coqui_ui/src/lesson_frame.dart' show ChoiceDim, ChoiceRing;
import 'package:coqui_ui/src/noche_icons.dart';
import 'package:coqui_ui/src/noche_lesson_frame.dart';
import 'package:coqui_ui/src/noche_motion.dart';
import 'package:coqui_ui/src/noche_motion_pieces.dart' show NocheLtr;
import 'package:coqui_ui/src/noche_tokens.dart';
import 'package:coqui_ui/src/pressable.dart';
import 'package:material_ui/material_ui.dart';

/// Sizes shared by the check, wrong and number badges.
abstract final class NocheBadge {
  /// Width and height of the check and wrong badges.
  static const double size = 28;

  /// Distance of a picture choice's badge from its corner.
  static const double inset = 8;

  /// Width of the ring round a badge.
  static const double ring = 2;
}

/// 28x28 green check badge with a white ring.
class NocheCheckBadge extends StatelessWidget {
  const NocheCheckBadge({super.key});

  @override
  Widget build(BuildContext context) => Container(
    width: NocheBadge.size,
    height: NocheBadge.size,
    alignment: AlignmentDirectional.center,
    decoration: const BoxDecoration(
      shape: BoxShape.circle,
      color: NocheColors.right,
      boxShadow: [
        BoxShadow(color: NocheColors.text, spreadRadius: NocheBadge.ring),
      ],
    ),
    child: const NocheIcon(
      NocheIcons.check,
      size: 16,
      strokeWidth: 3,
      color: NocheColors.onAccent,
    ),
  );
}

/// 28x28 calm wrong badge: panel fill with white outline (never red).
class NocheWrongBadge extends StatelessWidget {
  const NocheWrongBadge({super.key});

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Wrong',
    excludeSemantics: true,
    child: Container(
      width: NocheBadge.size,
      height: NocheBadge.size,
      alignment: AlignmentDirectional.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: NocheColors.lessonPanel,
        border: Border.all(color: NocheColors.text, width: NocheBadge.ring),
      ),
      child: const NocheIcon(
        NocheIcons.close,
        size: 16,
        strokeWidth: 2.5,
        color: NocheColors.text,
      ),
    ),
  );
}

/// 22x22 pair-number badge for Parejas.
class NocheNumberBadge extends StatelessWidget {
  const NocheNumberBadge({super.key, required this.number});

  static const double size = 22;
  final int number;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Pair $number',
    excludeSemantics: true,
    child: Container(
      width: size,
      height: size,
      alignment: AlignmentDirectional.center,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        color: NocheColors.text,
      ),
      child: Text(
        '$number',
        style: NocheType.labelStrong.copyWith(
          color: NocheColors.lessonGround,
          letterSpacing: 0,
        ),
      ),
    ),
  );
}

/// 44x44 pointing-hand disc indicating the right option to touch.
class NocheTouchSign extends StatefulWidget {
  const NocheTouchSign({super.key, this.still = false});

  static const double size = 44;
  static const double pictureInset = 12;
  static const double bounce = 5;

  /// The bounce period.
  static final Duration cycle = NocheMotion.ms(700);

  final bool still;

  @override
  State<NocheTouchSign> createState() => _NocheTouchSignState();
}

class _NocheTouchSignState extends State<NocheTouchSign>
    with SingleTickerProviderStateMixin {
  late final AnimationController _a = AnimationController(
    vsync: this,
    duration: NocheTouchSign.cycle,
  );

  bool get _still => widget.still || NocheMotion.of(context).reduced;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(NocheTouchSign old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    if (_still) {
      _a.stop();
      _a.value = 0;
    } else if (!_a.isAnimating) {
      _a.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final motion = NocheMotion.of(context);
    return IgnorePointer(
      child: Semantics(
        label: 'Touch here',
        child: AnimatedBuilder(
          animation: _a,
          builder: (context, child) => Transform.translate(
            offset: Offset(
              0,
              _still
                  ? 0
                  : -NocheTouchSign.bounce * motion.travel.transform(_a.value),
            ),
            child: child,
          ),
          child: Container(
            width: NocheTouchSign.size,
            height: NocheTouchSign.size,
            alignment: AlignmentDirectional.center,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: NocheColors.right,
              boxShadow: [BoxShadow(color: NocheColors.text, spreadRadius: 2)],
            ),
            child: const NocheIcon(
              NocheIcons.touchApp,
              size: 30,
              color: NocheColors.onAccent,
            ),
          ),
        ),
      ),
    );
  }
}

(Color, double) _pictureRingSpec(ChoiceRing ring) => switch (ring) {
  ChoiceRing.none => (NocheColors.lessonBorder, NocheLessonFrame.border),
  ChoiceRing.right => (NocheColors.right, 3.0),
  ChoiceRing.wrong => (NocheColors.text, 3.0),
  ChoiceRing.selected => (NocheColors.text, 3.0),
};

/// Noche picture choice frame (green right, white outline + calm wrong badge on
/// wrong and never red, plain white outline on selected).
class NochePictureChoice extends StatefulWidget {
  const NochePictureChoice({
    super.key,
    required this.child,
    this.ring = ChoiceRing.none,
    this.dim = ChoiceDim.none,
    this.check = false,
    this.cross = false,
    this.inside = false,
    this.onTap,
    this.semanticLabel,
  });

  final Widget child;
  final ChoiceRing ring;
  final ChoiceDim dim;
  final bool inside;
  final bool check;
  final bool cross;
  final VoidCallback? onTap;
  final String? semanticLabel;

  /// The key of the ring that spreads once from a picture or tile that turns
  /// right (the tile's face uses the same key).
  static const Key rightRingKey = ValueKey('noche_choice_right_ring');

  @override
  State<NochePictureChoice> createState() => _NochePictureChoiceState();
}

class _NochePictureChoiceState extends State<NochePictureChoice>
    with TickerProviderStateMixin {
  late final AnimationController _ringCtrl = AnimationController(
    vsync: this,
    value: 1.0,
  );
  late final AnimationController _badgeCtrl = AnimationController(
    vsync: this,
    value: 1.0,
  );
  late final AnimationController _expandCtrl = AnimationController(vsync: this)
    ..addStatusListener(_handleExpandStatus);

  late Color _fromColor;
  late Color _toColor;
  late double _fromWidth;
  late double _toWidth;
  bool _showExpandRing = false;

  void _handleExpandStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && _showExpandRing && mounted) {
      setState(() => _showExpandRing = false);
    }
  }

  @override
  void initState() {
    super.initState();
    final (c, w) = _pictureRingSpec(widget.ring);
    _fromColor = _toColor = c;
    _fromWidth = _toWidth = w;
  }

  @override
  void didUpdateWidget(NochePictureChoice oldWidget) {
    super.didUpdateWidget(oldWidget);
    final motion = NocheMotion.of(context);
    if (widget.ring != oldWidget.ring) {
      final t = motion.enter.transform(_ringCtrl.value);
      _fromColor = Color.lerp(_fromColor, _toColor, t) ?? _toColor;
      _fromWidth = ui.lerpDouble(_fromWidth, _toWidth, t) ?? _toWidth;
      final (c, w) = _pictureRingSpec(widget.ring);
      _toColor = c;
      _toWidth = w;
      _ringCtrl.duration = motion.quick;
      _ringCtrl.forward(from: 0.0);

      if (oldWidget.ring != ChoiceRing.right &&
          widget.ring == ChoiceRing.right &&
          !motion.reduced) {
        _showExpandRing = true;
        _expandCtrl.duration = motion.settle;
        _expandCtrl.forward(from: 0.0);
      } else if (widget.ring != ChoiceRing.right && _showExpandRing) {
        _showExpandRing = false;
        _expandCtrl.stop();
        _expandCtrl.value = 0.0;
      }
    }

    final oldShowCross =
        oldWidget.cross ||
        (!oldWidget.check && oldWidget.ring == ChoiceRing.wrong);
    final newShowCross =
        widget.cross || (!widget.check && widget.ring == ChoiceRing.wrong);
    final oldHasBadge = oldWidget.check || oldShowCross;
    final newHasBadge = widget.check || newShowCross;
    if (newHasBadge && (!oldHasBadge || widget.check != oldWidget.check)) {
      _badgeCtrl.duration = motion.quick;
      _badgeCtrl.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _ringCtrl.dispose();
    _badgeCtrl.dispose();
    _expandCtrl
      ..removeStatusListener(_handleExpandStatus)
      ..dispose();
    super.dispose();
  }

  Widget _animatedBadge(NocheMotionData motion, Widget badge) =>
      AnimatedBuilder(
        animation: _badgeCtrl,
        child: badge,
        builder: (context, child) {
          final p = motion.enter.transform(_badgeCtrl.value).clamp(0.0, 1.0);
          final scale = motion.reduced ? 1.0 : (0.8 + 0.2 * p);
          return Opacity(
            opacity: p,
            child: Transform.scale(scale: scale, child: child),
          );
        },
      );

  @override
  Widget build(BuildContext context) {
    final motion = NocheMotion.of(context);
    final showCross =
        widget.cross || (!widget.check && widget.ring == ChoiceRing.wrong);
    final pictureContent = AnimatedOpacity(
      opacity: widget.dim == ChoiceDim.whileSentence ? 0.5 : 1.0,
      duration: motion.move,
      curve: motion.enter,
      child: widget.child,
    );

    final body = AnimatedOpacity(
      opacity: widget.dim == ChoiceDim.unchosen ? 0.4 : 1.0,
      duration: motion.move,
      curve: motion.enter,
      child: AnimatedBuilder(
        animation: _ringCtrl,
        child: pictureContent,
        builder: (context, child) {
          final p = motion.enter.transform(_ringCtrl.value);
          final color = Color.lerp(_fromColor, _toColor, p) ?? _toColor;
          final width = ui.lerpDouble(_fromWidth, _toWidth, p) ?? _toWidth;
          if (widget.inside) {
            return Stack(
              children: [
                child!,
                Positioned.fill(
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border.all(color: color, width: width),
                      ),
                    ),
                  ),
                ),
              ],
            );
          }
          return DecoratedBox(
            decoration: BoxDecoration(
              boxShadow: [BoxShadow(color: color, spreadRadius: width)],
            ),
            child: child,
          );
        },
      ),
    );

    final picture = Stack(
      clipBehavior: Clip.none,
      children: [
        body,
        if (_showExpandRing && !motion.reduced)
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _expandCtrl,
                builder: (context, _) {
                  final p = motion.enter.transform(_expandCtrl.value);
                  final scale = 1.0 + 0.08 * p;
                  final opacity = (0.9 * (1.0 - p)).clamp(0.0, 1.0);
                  return Transform.scale(
                    key: NochePictureChoice.rightRingKey,
                    scale: scale,
                    child: Opacity(
                      opacity: opacity,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: NocheColors.right,
                            width: 2.0,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        if (widget.check)
          PositionedDirectional(
            end: NocheBadge.inset,
            top: NocheBadge.inset,
            child: _animatedBadge(motion, const NocheCheckBadge()),
          )
        else if (showCross)
          PositionedDirectional(
            end: NocheBadge.inset,
            top: NocheBadge.inset,
            child: _animatedBadge(motion, const NocheWrongBadge()),
          ),
      ],
    );
    if (widget.onTap == null) return picture;
    return Pressable(
      rimRadius: BorderRadius.zero,
      onPressed: widget.onTap,
      semanticLabel: widget.semanticLabel,
      builder: (context, pressed) => picture,
    );
  }
}

const double _nocheTileHeight = 56;
const double _nocheRingWidth = 3;
const double _nocheSignInset = 6;
const double _nocheEndRoom = 40;

Color? _nocheTileRingColor(ChoiceRing r) => switch (r) {
  ChoiceRing.none => null,
  ChoiceRing.right => NocheColors.right,
  ChoiceRing.wrong => NocheColors.text,
  ChoiceRing.selected => NocheColors.text,
};

(Color, double) _tileBorderSpec(TileLook look, ChoiceRing ring) {
  final empty = look == TileLook.empty;
  final rc = empty ? null : _nocheTileRingColor(ring);
  return (
    empty
        ? NocheColors.lessonLine.withValues(alpha: 0.6)
        : (rc ?? NocheColors.lessonBorder),
    rc == null ? NocheLessonFrame.border : _nocheRingWidth,
  );
}

class _NocheTileFace extends StatefulWidget {
  const _NocheTileFace({
    required this.child,
    required this.look,
    required this.ring,
    required this.check,
    required this.cross,
    required this.number,
    required this.sign,
    required this.pressed,
    required this.still,
    this.minWidth = _nocheTileHeight,
  });

  final Widget child;
  final TileLook look;
  final ChoiceRing ring;
  final bool check;
  final bool cross;
  final int? number;
  final bool sign;
  final bool pressed;
  final bool still;
  final double minWidth;

  @override
  State<_NocheTileFace> createState() => _NocheTileFaceState();
}

class _NocheTileFaceState extends State<_NocheTileFace>
    with TickerProviderStateMixin {
  late final AnimationController _ringCtrl = AnimationController(
    vsync: this,
    value: 1.0,
  );
  late final AnimationController _badgeCtrl = AnimationController(
    vsync: this,
    value: 1.0,
  );
  late final AnimationController _expandCtrl = AnimationController(vsync: this)
    ..addStatusListener(_handleExpandStatus);

  late Color _fromColor;
  late Color _toColor;
  late double _fromWidth;
  late double _toWidth;
  bool _showExpandRing = false;

  void _handleExpandStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && _showExpandRing && mounted) {
      setState(() => _showExpandRing = false);
    }
  }

  @override
  void initState() {
    super.initState();
    final (c, w) = _tileBorderSpec(widget.look, widget.ring);
    _fromColor = _toColor = c;
    _fromWidth = _toWidth = w;
  }

  @override
  void didUpdateWidget(_NocheTileFace oldWidget) {
    super.didUpdateWidget(oldWidget);
    final motion = NocheMotion.of(context);
    final calm = widget.still || motion.reduced;
    if (widget.ring != oldWidget.ring ||
        (widget.look == TileLook.empty) != (oldWidget.look == TileLook.empty)) {
      final t = motion.enter.transform(_ringCtrl.value);
      _fromColor = Color.lerp(_fromColor, _toColor, t) ?? _toColor;
      _fromWidth = ui.lerpDouble(_fromWidth, _toWidth, t) ?? _toWidth;
      final (c, w) = _tileBorderSpec(widget.look, widget.ring);
      _toColor = c;
      _toWidth = w;
      _ringCtrl.duration = motion.quick;
      _ringCtrl.forward(from: 0.0);

      if (oldWidget.ring != ChoiceRing.right &&
          widget.ring == ChoiceRing.right &&
          widget.look != TileLook.empty &&
          !calm) {
        _showExpandRing = true;
        _expandCtrl.duration = motion.settle;
        _expandCtrl.forward(from: 0.0);
      } else if (widget.ring != ChoiceRing.right && _showExpandRing) {
        _showExpandRing = false;
        _expandCtrl.stop();
        _expandCtrl.value = 0.0;
      }
    }

    final oldEmpty = oldWidget.look == TileLook.empty;
    final newEmpty = widget.look == TileLook.empty;
    final oldShowCross =
        !oldEmpty &&
        (oldWidget.cross ||
            (!oldWidget.check && oldWidget.ring == ChoiceRing.wrong));
    final newShowCross =
        !newEmpty &&
        (widget.cross || (!widget.check && widget.ring == ChoiceRing.wrong));
    final oldHasBadge = oldWidget.check || oldShowCross;
    final newHasBadge = widget.check || newShowCross;
    if (newHasBadge && (!oldHasBadge || widget.check != oldWidget.check)) {
      _badgeCtrl.duration = motion.quick;
      _badgeCtrl.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _ringCtrl.dispose();
    _badgeCtrl.dispose();
    _expandCtrl
      ..removeStatusListener(_handleExpandStatus)
      ..dispose();
    super.dispose();
  }

  Widget _animatedBadge(NocheMotionData motion, Widget badge) =>
      AnimatedBuilder(
        animation: _badgeCtrl,
        child: badge,
        builder: (context, child) {
          final p = motion.enter.transform(_badgeCtrl.value).clamp(0.0, 1.0);
          final scale = motion.reduced ? 1.0 : (0.8 + 0.2 * p);
          return Opacity(
            opacity: p,
            child: Transform.scale(scale: scale, child: child),
          );
        },
      );

  @override
  Widget build(BuildContext context) {
    final motion = NocheMotion.of(context);
    final empty = widget.look == TileLook.empty;
    final calm = widget.still || motion.reduced;
    Widget face = AnimatedBuilder(
      animation: _ringCtrl,
      child: Align(
        widthFactor: 1,
        heightFactor: 1,
        child: empty ? Opacity(opacity: 0, child: widget.child) : widget.child,
      ),
      builder: (context, child) {
        final p = motion.enter.transform(_ringCtrl.value);
        final borderColor = Color.lerp(_fromColor, _toColor, p) ?? _toColor;
        final borderWidth = ui.lerpDouble(_fromWidth, _toWidth, p) ?? _toWidth;
        return Container(
          constraints: BoxConstraints(
            minHeight: _nocheTileHeight,
            minWidth: widget.minWidth,
          ),
          padding: const EdgeInsetsDirectional.symmetric(
            horizontal: 16 + NocheLessonFrame.border,
          ),
          decoration: BoxDecoration(
            color: empty
                ? null
                : (widget.pressed
                      ? NocheColors.litSentence
                      : NocheColors.lessonPanel),
            borderRadius: BorderRadius.circular(NocheSize.tileRadius),
          ),
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(NocheSize.tileRadius),
            border: Border.all(color: borderColor, width: borderWidth),
          ),
          child: child,
        );
      },
    );
    face = AnimatedOpacity(
      opacity: switch (widget.look) {
        TileLook.normal || TileLook.empty => 1.0,
        TileLook.waiting => 0.5,
        TileLook.dim => 0.4,
      },
      duration: motion.move,
      curve: motion.enter,
      child: face,
    );
    final showCross =
        !empty &&
        (widget.cross || (!widget.check && widget.ring == ChoiceRing.wrong));
    return Stack(
      clipBehavior: Clip.none,
      fit: StackFit.passthrough,
      children: [
        face,
        if (_showExpandRing && !calm)
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _expandCtrl,
                builder: (context, _) {
                  final p = motion.enter.transform(_expandCtrl.value);
                  final scale = 1.0 + 0.08 * p;
                  final opacity = (0.9 * (1.0 - p)).clamp(0.0, 1.0);
                  return Transform.scale(
                    key: NochePictureChoice.rightRingKey,
                    scale: scale,
                    child: Opacity(
                      opacity: opacity,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(
                            NocheSize.tileRadius,
                          ),
                          border: Border.all(
                            color: NocheColors.right,
                            width: 2.0,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        if (widget.check)
          PositionedDirectional(
            end: -6,
            top: -10,
            child: _animatedBadge(motion, const NocheCheckBadge()),
          ),
        if (showCross)
          PositionedDirectional(
            end: -6,
            top: -10,
            child: _animatedBadge(motion, const NocheWrongBadge()),
          ),
        if (widget.number != null)
          PositionedDirectional(
            end: (widget.check || showCross) ? 28 : -4,
            top: (widget.check || showCross) ? -7 : -8,
            child: NocheNumberBadge(number: widget.number!),
          ),
        if (widget.sign)
          PositionedDirectional(
            end: _nocheSignInset,
            top: 0,
            bottom: 0,
            child: IgnorePointer(
              child: Center(child: NocheTouchSign(still: calm)),
            ),
          ),
      ],
    );
  }
}

/// Noche word tile (56 min height, radius 16, calm feedback without shaking or red).
class NocheWordTile extends StatelessWidget {
  const NocheWordTile({
    super.key,
    required this.word,
    this.onTap,
    this.onSpeaker,
    this.look = TileLook.normal,
    this.ring = ChoiceRing.none,
    this.check = false,
    this.cross = false,
    this.number,
    this.sign = false,
    this.reserveSignRoom = false,
    this.still = false,
    this.expand = false,
    this.textDirection,
    this.script = 'Latn',
    this.locale,
  });

  final String word;
  final VoidCallback? onTap;
  final VoidCallback? onSpeaker;
  final TileLook look;
  final ChoiceRing ring;
  final bool check;
  final bool cross;
  final int? number;
  final bool sign;

  /// Reserve trailing padding for [NocheTouchSign] even when [sign] is false and [onSpeaker] is null, so
  /// speakerless tiles never re-wrap or change height when the pointing hand appears.
  final bool reserveSignRoom;

  final bool still;
  final bool expand;

  /// The word's direction; `null` takes the one around it.
  final TextDirection? textDirection;

  /// The word's script, an ISO 15924 code such as `Latn` or `Arab`, as
  /// [NocheType.forScript] takes it.
  final String script;

  /// The word's locale.
  final Locale? locale;

  @override
  Widget build(BuildContext context) {
    final wordStyle = NocheType.forScript(
      NocheType.row,
      script,
    ).copyWith(color: NocheColors.text);
    final text = Text(
      word,
      textAlign: TextAlign.center,
      textDirection: textDirection,
      locale: locale,
      style: wordStyle,
    );
    final empty = look == TileLook.empty;
    final speaker = empty || sign ? null : onSpeaker;
    final endRoom = !empty && (onSpeaker != null || sign || reserveSignRoom);
    Widget tile = Pressable(
      onPressed: empty ? null : onTap,
      semanticLabel: empty ? '' : word,
      builder: (context, pressed) => _NocheTileFace(
        look: look,
        ring: ring,
        check: check,
        cross: cross,
        number: number,
        sign: sign,
        pressed: pressed,
        still: still,
        child: Padding(
          padding: EdgeInsetsDirectional.symmetric(
            vertical: 12,
            horizontal: endRoom ? _nocheEndRoom : 0,
          ),
          child: text,
        ),
      ),
    );
    if (expand) tile = SizedBox(width: double.infinity, child: tile);
    if (speaker == null) return tile;
    return Stack(
      children: [
        tile,
        PositionedDirectional(
          end: 2,
          top: 0,
          bottom: 0,
          child: Center(child: _NocheSpeakerButton(onPressed: speaker)),
        ),
      ],
    );
  }
}

class _NocheSpeakerButton extends StatelessWidget {
  const _NocheSpeakerButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Pressable(
    // The rim lies on the 40 px disc, 4 px in from the 48 px target.
    rimRadius: BorderRadius.circular(20),
    rimInset: 4,
    onPressed: onPressed,
    semanticLabel: 'Hear the word',
    // The disc is 40 px; the target around it is 48 px, so the disc stays
    // where it was (2 px + 4 px from the end).
    builder: (context, pressed) => SizedBox.square(
      dimension: NocheSize.touch,
      child: Center(
        child: Container(
          width: 40,
          height: 40,
          alignment: AlignmentDirectional.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: pressed ? NocheColors.litSentence : null,
          ),
          child: const NocheIcon(
            NocheIcons.speaker,
            size: 22,
            color: NocheColors.lessonLabel,
          ),
        ),
      ),
    ),
  );
}

/// Noche speaker tile for Parejas.
class NocheSpeakerTile extends StatelessWidget {
  const NocheSpeakerTile({
    super.key,
    required this.onTap,
    this.label = 'Play',
    this.look = TileLook.normal,
    this.ring = ChoiceRing.none,
    this.check = false,
    this.cross = false,
    this.number,
    this.playing = false,
    this.still = false,
    this.width = 88,
  });

  final VoidCallback? onTap;
  final String label;
  final TileLook look;
  final ChoiceRing ring;
  final bool check;
  final bool cross;
  final int? number;
  final bool playing;
  final bool still;
  final double width;

  @override
  Widget build(BuildContext context) => Pressable(
    onPressed: onTap,
    semanticLabel: label,
    builder: (context, pressed) => _NocheTileFace(
      look: look,
      ring: ring,
      check: check,
      cross: cross,
      number: number,
      sign: false,
      pressed: pressed,
      still: still,
      minWidth: width,
      child: NocheIcon(
        NocheIcons.speaker,
        size: 26,
        color: playing ? NocheColors.text : NocheColors.lessonLabel,
      ),
    ),
  );
}

/// Noche tile tray for the word bank or answer line in Arma la frase.
class NocheTileTray extends StatelessWidget {
  const NocheTileTray({
    super.key,
    required this.children,
    this.line = false,
    this.lineRows = 1,
    this.lineTileHeight = _nocheTileHeight,
  });

  final List<Widget> children;
  final bool line;
  final int lineRows;
  final double lineTileHeight;

  static double lineHeight(int rows, {double tileHeight = _nocheTileHeight}) =>
      rows * tileHeight + (rows - 1) * 12 + 16 + NocheLessonFrame.border;

  @override
  Widget build(BuildContext context) {
    final wrap = Wrap(
      alignment: line ? WrapAlignment.start : WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 12,
      children: children,
    );
    if (!line) return wrap;
    return Container(
      constraints: BoxConstraints(
        minHeight: lineHeight(lineRows, tileHeight: lineTileHeight),
      ),
      padding: const EdgeInsetsDirectional.only(bottom: 8, top: 8),
      alignment: AlignmentDirectional.topStart,
      decoration: const BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: NocheColors.lessonBorder,
            width: NocheLessonFrame.border,
          ),
        ),
      ),
      child: wrap,
    );
  }
}

/// Noche streak chip ("N in a row").
class NocheStreakChip extends StatelessWidget {
  const NocheStreakChip({
    super.key,
    required this.count,
    this.from = 3,
    this.reserve = false,
  });

  static const double reservedWidth = 132;
  static const double height = 32;

  final int count;
  final int from;
  final bool reserve;

  @override
  Widget build(BuildContext context) {
    if (count < from) {
      return reserve
          ? const SizedBox(width: reservedWidth, height: height)
          : const SizedBox.shrink();
    }
    final chip = Semantics(
      label: '$count in a row',
      excludeSemantics: true,
      child: Container(
        height: height,
        padding: const EdgeInsetsDirectional.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: NocheColors.lessonPanel,
          border: Border.all(color: NocheColors.lessonBorder, width: 1),
          borderRadius: BorderRadius.circular(NocheSize.chipRadius),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const NocheIcon(
              NocheIcons.check,
              size: 16,
              strokeWidth: 3,
              color: NocheColors.right,
            ),
            const SizedBox(width: 6),
            NocheLtr(
              child: Text(
                '$count in a row',
                style: NocheType.button.copyWith(color: NocheColors.text),
              ),
            ),
          ],
        ),
      ),
    );
    if (!reserve) return chip;
    return SizedBox(
      width: reservedWidth,
      height: height,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerEnd,
        child: chip,
      ),
    );
  }
}

/// Noche 64px round speaker button with listening pulse ring and replay arrow
/// spin (`settle`, `enter`, 1 counter-clockwise turn on replay).
class NocheRoundSpeaker extends StatefulWidget {
  const NocheRoundSpeaker({
    super.key,
    required this.onTap,
    this.playing = false,
    this.replayCount = 0,
    this.still = false,
    this.label = 'Hear it again',
  });

  static const double size = NocheSize.disc;
  static const double pulse = 10;

  /// The listening pulse cycle.
  static final Duration pulseCycle = NocheMotion.ms(900);

  /// The key of the replay arrow that turns once on a replay.
  static const Key replayArrowKey = ValueKey('noche_replay_arrow');

  final VoidCallback? onTap;
  final bool playing;
  final int replayCount;
  final bool still;
  final String label;

  @override
  State<NocheRoundSpeaker> createState() => _NocheRoundSpeakerState();
}

class _NocheRoundSpeakerState extends State<NocheRoundSpeaker>
    with TickerProviderStateMixin {
  late final AnimationController _a = AnimationController(
    vsync: this,
    duration: NocheRoundSpeaker.pulseCycle,
  );
  late final AnimationController _spin = AnimationController(vsync: this);

  bool get _calm => widget.still || NocheMotion.of(context).reduced;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(NocheRoundSpeaker old) {
    super.didUpdateWidget(old);
    _sync();
    if (widget.replayCount != old.replayCount &&
        widget.replayCount > old.replayCount &&
        !_calm) {
      final motion = NocheMotion.of(context);
      _spin.duration = motion.settle;
      _spin.forward(from: 0.0);
    } else if (_calm && _spin.isAnimating) {
      _spin.stop();
      _spin.value = 0.0;
    }
  }

  void _sync() {
    if (widget.playing && !_calm) {
      if (!_a.isAnimating) _a.repeat();
    } else {
      _a.stop();
      _a.value = 0;
    }
  }

  @override
  void dispose() {
    _a.dispose();
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final motion = NocheMotion.of(context);
    const box = NocheRoundSpeaker.size + 2 * NocheRoundSpeaker.pulse;
    return SizedBox(
      width: box,
      height: box,
      child: Stack(
        alignment: AlignmentDirectional.center,
        children: [
          if (widget.playing)
            IgnorePointer(
              child: AnimatedBuilder(
                animation: _a,
                builder: (context, _) {
                  final t = _calm ? 0.5 : _a.value;
                  final r =
                      NocheRoundSpeaker.size / 2 + NocheRoundSpeaker.pulse * t;
                  return Container(
                    width: 2 * r,
                    height: 2 * r,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: NocheColors.listening.withValues(
                          alpha: 0.9 * (1 - t),
                        ),
                        width: 3,
                      ),
                    ),
                  );
                },
              ),
            ),
          Pressable(
            onPressed: widget.onTap,
            semanticLabel: widget.label,
            disc: true,
            builder: (context, pressed) => Container(
              width: NocheRoundSpeaker.size,
              height: NocheRoundSpeaker.size,
              alignment: AlignmentDirectional.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: pressed
                    ? NocheColors.litSentence
                    : NocheColors.lessonPanel,
                border: Border.all(
                  color: widget.playing
                      ? NocheColors.listening
                      : NocheColors.lessonBorder,
                  width: NocheLessonFrame.border,
                ),
              ),
              child: AnimatedBuilder(
                animation: _spin,
                builder: (context, child) {
                  final angle = _calm
                      ? 0.0
                      : -2 * math.pi * motion.enter.transform(_spin.value);
                  return Transform.rotate(
                    key: NocheRoundSpeaker.replayArrowKey,
                    angle: angle,
                    child: child,
                  );
                },
                child: NocheIcon(
                  NocheIcons.replay,
                  size: 28,
                  color: widget.playing
                      ? NocheColors.listening
                      : NocheColors.text,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
