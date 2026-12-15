/// The Town's room and place name chip, [NocheTag].
library;

import 'dart:math' as math;

import 'package:coqui_ui/src/noche_icons.dart';
import 'package:coqui_ui/src/noche_motion.dart';
import 'package:coqui_ui/src/noche_tokens.dart';
import 'package:coqui_ui/src/pressable.dart';
import 'package:material_ui/material_ui.dart';

/// What a [NocheTag] says about its place.
enum NocheTagState {
  /// Quiet: only the icon, a 32 px disc.
  rest,

  /// The name is shown beside the icon.
  named,

  /// The place to go next, in the accent colour.
  next,

  /// The place the learner is in.
  here,

  /// A place not open yet: always the padlock, and the name if there is one.
  locked,
}

/// Where a [NocheTag]'s name opens to. The parent aligns the tag with
/// [NocheTag.anchorFor] so the icon stays where it is.
enum NocheTagGrow {
  /// The name opens toward the start; the icon stays at the end edge.
  start,

  /// The name opens toward the end; the icon stays at the start edge.
  end,

  /// The chip grows both ways about its centre.
  center,
}

/// One borderless room/place name chip for the Town (Fable's room-names
/// redesign §3): five states ([NocheTagState]), a 32 px chip inside an
/// invisible 48 px touch box.
///
/// Geometry. The chip is [NocheSize.chipHeight] high with
/// [NocheSize.chipRadius] corners, a fill and nothing else: no border and no
/// shadow in any state. The touch box is the chip plus [touchInset] on all
/// four sides, so it is [NocheSize.touch] high and at least that wide, and the
/// whole box takes the touch; the focus ring and hover rim of [Pressable] lie
/// on the chip. The icon is [iconSize] px. With an icon the chip reads, from
/// its start edge: 8, icon, 8, then the name and 12. Closed (`rest`, or no
/// name) that is a 32 px disc. With no icon the chip is 12, the name, 12, and
/// a closed one is the same empty 32 px disc. The chip is at least
/// [NocheSize.chipHeight] wide in every state (a narrower content is centred),
/// so the touch box is never under 48 x 48, and at most [maxChipWidth] wide: a
/// longer name ends in an ellipsis on one line. The chip is at most 176 wide,
/// or narrower when the parent's max width is less (minus the 8 px ears), so a
/// tag in a tight slot never overflows it.
///
/// Growing. [anchorFor] gives the alignment a parent uses for a
/// [NocheTagGrow]: with `growToward: end` the tag sits at the start of its
/// space, with `start` at its end, so the icon is [iconCentreInset] from that
/// edge of the touch box in every state and never moves when the name opens.
/// With `center` the parent centres the tag, so the chip grows both ways and
/// the icon moves by half of the growth; the never-moves guarantee is for
/// `start` and `end` only.
///
/// Motion. The name opens over [NocheMotion.move] with [NocheMotion.enter] and
/// closes with [NocheMotion.exit], with an icon or without one (a text-only
/// tag opens from the empty disc); a name that goes away stays drawn until
/// the close is over. A change of fill or colour runs over
/// [NocheMotion.quick]. With reduced motion both are instant, even one already
/// running. A tag that is built open is open: nothing animates on mount.
///
/// The tag takes its natural size: give it loose constraints.
class NocheTag extends StatefulWidget {
  const NocheTag({
    super.key,
    required this.state,
    this.icon,
    this.name,
    this.script = 'Latn',
    this.locale,
    this.textDirection,
    this.growToward = NocheTagGrow.end,
    this.onPressed,
    this.semanticLabel,
  });

  final NocheTagState state;

  /// The glyph, drawn [iconSize] px. Null: a text-only tag. A `locked` tag
  /// draws [NocheIcons.lock] instead of any icon given.
  final NocheIconData? icon;

  /// The place's name. Null: an icon-only tag.
  final String? name;

  /// ISO 15924 script of [name], for [NocheType.forScript].
  final String script;

  /// The language of [name], set on its text.
  final Locale? locale;

  /// When given, the whole tag is drawn in this direction; else the ambient one.
  final TextDirection? textDirection;

  /// Which way the name opens; see [anchorFor].
  final NocheTagGrow growToward;

  /// Null: the tag is not a button.
  final VoidCallback? onPressed;

  /// What a screen reader says; defaults to [name].
  final String? semanticLabel;

  /// The icon glyph's side.
  static const double iconSize = 16;

  /// The widest a chip gets; a longer name is cut with an ellipsis.
  static const double maxChipWidth = 176;

  /// The invisible ear around the chip on every side:
  /// `(NocheSize.touch - NocheSize.chipHeight) / 2`.
  static const double touchInset = 8;

  /// From the edge of the touch box the tag is anchored to, to the icon's
  /// centre, in every state: [touchInset] + 8 + half of [iconSize].
  static const double iconCentreInset = 24;

  static const Key chipKey = ValueKey('noche-tag-chip');
  static const Key iconKey = ValueKey('noche-tag-icon');
  static const Key nameKey = ValueKey('noche-tag-name');

  // The chip's insets.
  static const double _before = 8;
  static const double _between = 8;
  static const double _after = 12;
  static const double _textOnly = 12;

  /// The alignment a parent gives a tag so its icon never moves: `end` is
  /// [AlignmentDirectional.centerStart], `start` is
  /// [AlignmentDirectional.centerEnd], `center` is [Alignment.center].
  static AlignmentGeometry anchorFor(NocheTagGrow grow) => switch (grow) {
    NocheTagGrow.end => AlignmentDirectional.centerStart,
    NocheTagGrow.start => AlignmentDirectional.centerEnd,
    NocheTagGrow.center => Alignment.center,
  };

  @override
  State<NocheTag> createState() => _NocheTagState();
}

typedef _Look = ({Color fill, Color foreground});

_Look _lookOf(NocheTagState state) => switch (state) {
  NocheTagState.rest => (
    fill: NocheColors.panel.withValues(alpha: 0.72),
    foreground: NocheColors.text.withValues(alpha: 0.90),
  ),
  NocheTagState.named => (
    fill: NocheColors.panel.withValues(alpha: 0.92),
    foreground: NocheColors.text,
  ),
  NocheTagState.next => (
    fill: NocheColors.next,
    foreground: NocheColors.onAccent,
  ),
  NocheTagState.here => (fill: NocheColors.chip, foreground: NocheColors.text),
  NocheTagState.locked => (
    fill: NocheColors.panel.withValues(alpha: 0.92),
    foreground: NocheColors.label,
  ),
};

class _NocheTagState extends State<NocheTag>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final CurvedAnimation _open;

  /// The name being drawn: [NocheTag.name] while there is one, and the last
  /// one while the name closes after it went away.
  String? _shownName;

  /// Whether the name shows: a name, and not at rest.
  static bool _nameShows(NocheTag tag) =>
      tag.name != null && tag.state != NocheTagState.rest;

  @override
  void initState() {
    super.initState();
    _shownName = widget.name;
    _controller = AnimationController(
      vsync: this,
      duration: NocheMotion.move,
      value: _nameShows(widget) ? 1 : 0,
    );
    _open = CurvedAnimation(
      parent: _controller,
      curve: NocheMotion.enter,
      reverseCurve: NocheMotion.exit,
    );
    _controller.addStatusListener(_onStatus);
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed &&
        widget.name == null &&
        _shownName != null &&
        mounted) {
      setState(() => _shownName = null);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Reduced motion turned on in the middle of a change: finish it now.
    if (NocheMotion.of(context).reduced && _controller.isAnimating) {
      if (!_nameShows(widget) && widget.name == null) _shownName = null;
      _controller.value = _nameShows(widget) ? 1 : 0;
    }
  }

  @override
  void didUpdateWidget(NocheTag oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A new name shows at once; a name that went away is kept (see
    // [_shownName]) until the close is over.
    if (widget.name != null) _shownName = widget.name;
    final reduced = NocheMotion.of(context).reduced;
    final shows = _nameShows(widget);
    if (shows != _nameShows(oldWidget)) {
      if (reduced) {
        if (widget.name == null) _shownName = null;
        _controller.value = shows ? 1 : 0;
      } else if (shows) {
        _controller.forward();
      } else {
        _controller.reverse();
      }
    }
    if (widget.name == null &&
        (reduced || _controller.status == AnimationStatus.dismissed)) {
      _shownName = null;
    }
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_onStatus);
    _open.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final motion = NocheMotion.of(context);
    final look = _lookOf(widget.state);

    final label = widget.semanticLabel ?? widget.name;
    // Reduced motion: the final colours at once, even in the middle of a
    // change (a running tween would not finish by a zero duration).
    Widget tag = motion.reduced
        ? _box(look.fill, look.foreground)
        : TweenAnimationBuilder<Color?>(
            tween: ColorTween(end: look.fill),
            duration: motion.quick,
            curve: NocheMotion.enter,
            builder: (context, fill, _) => TweenAnimationBuilder<Color?>(
              tween: ColorTween(end: look.foreground),
              duration: motion.quick,
              curve: NocheMotion.enter,
              builder: (context, foreground, _) => _box(fill!, foreground!),
            ),
          );
    if (widget.onPressed != null) {
      final face = tag;
      tag = Pressable(
        onPressed: widget.onPressed,
        semanticLabel: label,
        rimRadius: BorderRadius.circular(NocheSize.chipRadius),
        rimInset: NocheTag.touchInset,
        builder: (context, pressed) => face,
      );
    } else {
      // Always wrapped, even with no label, so a name that comes or goes
      // never adds or removes a widget above the colour tweens.
      tag = Semantics(
        container: true,
        label: label,
        child: ExcludeSemantics(child: tag),
      );
    }
    final direction = widget.textDirection;
    return direction == null
        ? tag
        : Directionality(textDirection: direction, child: tag);
  }

  /// The touch box: the chip with the invisible ear around it.
  Widget _box(Color fill, Color foreground) {
    final lock = widget.state == NocheTagState.locked;
    final icon = lock ? NocheIcons.lock : widget.icon;
    return LayoutBuilder(
      builder: (context, constraints) {
        // The widest chip: 176, or what the parent leaves minus the ears.
        final room = constraints.maxWidth - 2 * NocheTag.touchInset;
        final available = room.isFinite
            ? math.min(NocheTag.maxChipWidth, room)
            : NocheTag.maxChipWidth;
        final Widget content = icon == null
            ? _textOnly(foreground, available)
            : _withIcon(icon, foreground, available);
        return Padding(
          padding: const EdgeInsetsDirectional.all(NocheTag.touchInset),
          child: ConstrainedBox(
            // Never narrower than it is high, so the touch box is 48 x 48 at
            // least.
            constraints: const BoxConstraints(minWidth: NocheSize.chipHeight),
            child: SizedBox(
              height: NocheSize.chipHeight,
              child: DecoratedBox(
                key: NocheTag.chipKey,
                decoration: BoxDecoration(
                  color: fill,
                  borderRadius: BorderRadius.circular(NocheSize.chipRadius),
                ),
                // A narrow content sits in the middle of the minimum width.
                child: Center(widthFactor: 1, child: content),
              ),
            ),
          ),
        );
      },
    );
  }

  /// Shows [child] by [_open]: nothing at 0, then the part of it nearest the
  /// anchored edge grows to the full width. [fromEnd]: it opens toward the
  /// start, so the end edge stays.
  Widget _reveal({required bool fromEnd, required Widget child}) =>
      AnimatedBuilder(
        animation: _open,
        builder: (context, _) {
          final t = _open.value.clamp(0.0, 1.0);
          if (t <= 0) return const SizedBox.shrink();
          return ClipRect(
            child: Align(
              alignment: fromEnd
                  ? AlignmentDirectional.centerEnd
                  : AlignmentDirectional.centerStart,
              widthFactor: t,
              child: child,
            ),
          );
        },
      );

  Widget _name(Color foreground, double maxWidth) => ConstrainedBox(
    constraints: BoxConstraints(maxWidth: math.max(0, maxWidth)),
    // A name on its way out is drawn but not read.
    child: ExcludeSemantics(
      excluding: widget.name == null,
      child: Text(
        _shownName!,
        key: NocheTag.nameKey,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.ellipsis,
        locale: widget.locale,
        style: NocheType.forScript(
          NocheType.buttonStrong,
          widget.script,
        ).copyWith(color: foreground),
      ),
    ),
  );

  /// No icon: an empty disc (the chip's minimum width) at rest, else 12, the
  /// name, 12, opened over the same fraction as the icon tags.
  Widget _textOnly(Color foreground, double available) {
    // No room for a name (a slot under 41 px): the empty disc.
    if (_shownName == null || available - 2 * NocheTag._textOnly <= 0) {
      return const SizedBox.shrink();
    }
    return _reveal(
      fromEnd: widget.growToward == NocheTagGrow.start,
      child: Padding(
        padding: const EdgeInsetsDirectional.symmetric(
          horizontal: NocheTag._textOnly,
        ),
        child: _name(foreground, available - 2 * NocheTag._textOnly),
      ),
    );
  }

  Widget _withIcon(NocheIconData icon, Color foreground, double available) {
    final glyph = NocheIcon(
      icon,
      key: NocheTag.iconKey,
      size: NocheTag.iconSize,
      color: foreground,
    );
    // The icon side of the chip: 8, icon, 8 (or the mirror).
    const double fixed =
        NocheTag._before + NocheTag.iconSize + NocheTag._between;
    final nameMax = available - fixed - NocheTag._after;
    // No room for a name (a slot of 48 to 60 px): the whole reveal, inset
    // included, is left out, so the chip is the disc and nothing overflows.
    final hasName = _shownName != null && nameMax > 0;
    final grow = widget.growToward;
    final nameFirst = grow == NocheTagGrow.start;

    Widget reveal() {
      const inset = SizedBox(width: NocheTag._after);
      return _reveal(
        fromEnd: nameFirst,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (nameFirst) inset,
            _name(foreground, nameMax),
            if (!nameFirst) inset,
          ],
        ),
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (nameFirst && hasName) reveal(),
        if (nameFirst)
          const SizedBox(width: NocheTag._between)
        else
          const SizedBox(width: NocheTag._before),
        glyph,
        if (nameFirst)
          const SizedBox(width: NocheTag._before)
        else
          const SizedBox(width: NocheTag._between),
        if (!nameFirst && hasName) reveal(),
      ],
    );
  }
}
