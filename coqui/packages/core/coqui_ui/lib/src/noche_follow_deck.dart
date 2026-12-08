/// [NocheFollowDeck]: a deck of keyed views that keeps every view it has shown
/// mounted, and follows a change of the current view the way [NocheFollow]
/// does (the old one fades out in place, the new one slides in from a side).
library;

import 'package:coqui_ui/src/noche_motion.dart';
import 'package:coqui_ui/src/noche_motion_pieces.dart' show NocheFollowSide;
import 'package:material_ui/material_ui.dart';

/// A deck of [children], one of them [current], that keeps the state of every
/// child it has shown.
///
/// Only the ids that were [current] at some time are built. A visited id stays
/// mounted (offstage, with its tickers stopped, ignoring touch, semantics and
/// focus) until it is removed from [children]; then it is unmounted and
/// forgotten. Every visited child sits inside one fixed chain of wrappers whose
/// types never change, so its `State` is never recreated, and no global key
/// is used.
///
/// When [current] changes, the old child fades out in place over `press` and
/// then goes offstage (it is never unmounted), while the new one waits
/// `followAfter` and then slides in from [side] by [distance] over `move`,
/// exactly as [NocheFollow] does. [side] defaults to [NocheFollowSide.end] when
/// the new id comes after the old one in [children], and
/// [NocheFollowSide.start] otherwise. Mirrors in RTL. Under reduced motion the
/// distance is zero and the timing is the same; the follow is not shortened when
/// the platform disables animations.
class NocheFollowDeck<K extends Object> extends StatefulWidget {
  const NocheFollowDeck({
    super.key,
    required this.current,
    required this.children,
    this.side,
    this.distance = NocheMotion.tab,
    this.alignment = AlignmentDirectional.topStart,
    this.fit = StackFit.loose,
    this.offstage = false,
    this.tickerEnabled = true,
  });

  /// The id of the child that shows. It must be a key of [children].
  final K current;

  /// The views by id. The iteration order is the deck order.
  final Map<K, Widget> children;

  /// The side the new child comes from; `null` takes it from the deck order.
  final NocheFollowSide? side;

  /// How far the new child slides.
  final double distance;

  /// How the children sit in the deck.
  final AlignmentGeometry alignment;

  /// How the deck sizes its children.
  final StackFit fit;

  /// Whether the whole deck is offstage; every visited child stays mounted.
  final bool offstage;

  /// Whether the tickers of the current child run.
  final bool tickerEnabled;

  /// The key of the slot that holds the child with [id].
  static ValueKey<Object> slotKey(Object id) =>
      ValueKey<Object>(('noche_follow_deck_slot', id));

  /// The key of the translation of the child with [id].
  static ValueKey<Object> motionKey(Object id) =>
      ValueKey<Object>(('noche_follow_deck_motion', id));

  /// The key of the opacity of the child with [id].
  static ValueKey<Object> opacityKey(Object id) =>
      ValueKey<Object>(('noche_follow_deck_opacity', id));

  @override
  State<NocheFollowDeck<K>> createState() => _NocheFollowDeckState<K>();
}

class _NocheFollowDeckState<K extends Object> extends State<NocheFollowDeck<K>>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    value: 1.0,
    animationBehavior: AnimationBehavior.preserve,
  )..addStatusListener(_handleStatus);

  final Set<K> _visited = <K>{};
  K? _outgoing;
  bool _following = false;
  NocheMotionData _activeMotion = NocheMotion.normal;
  NocheFollowSide _activeSide = NocheFollowSide.end;

  @override
  void initState() {
    super.initState();
    assert(
      widget.children.containsKey(widget.current),
      'NocheFollowDeck.current must be a key of children',
    );
    _visited.add(widget.current);
  }

  void _handleStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && _following && mounted) {
      setState(() {
        _following = false;
        _outgoing = null;
      });
    }
  }

  @override
  void didUpdateWidget(NocheFollowDeck<K> oldWidget) {
    super.didUpdateWidget(oldWidget);
    assert(
      widget.children.containsKey(widget.current),
      'NocheFollowDeck.current must be a key of children',
    );
    final ids = widget.children.keys.toList();
    _visited.removeWhere((id) => !widget.children.containsKey(id));
    if (_outgoing != null && !widget.children.containsKey(_outgoing)) {
      _outgoing = null;
    }
    if (widget.current != oldWidget.current) {
      final from = oldWidget.current;
      _visited.add(widget.current);
      _outgoing = widget.children.containsKey(from) ? from : null;
      _activeSide =
          widget.side ??
          (ids.indexOf(widget.current) > ids.indexOf(from)
              ? NocheFollowSide.end
              : NocheFollowSide.start);
      _activeMotion = NocheMotion.of(context);
      _following = true;
      _controller.duration = _activeMotion.followAfter + _activeMotion.move;
      _controller.forward(from: 0.0);
    } else if (_following) {
      _activeSide = widget.side ?? _activeSide;
    }
  }

  @override
  void dispose() {
    _controller
      ..removeStatusListener(_handleStatus)
      ..dispose();
    super.dispose();
  }

  Widget _slot({
    required K id,
    required Widget child,
    required bool offstage,
    required bool tickers,
    required bool passive,
    required double dx,
    required double opacity,
  }) => KeyedSubtree(
    key: NocheFollowDeck.slotKey(id),
    child: Offstage(
      offstage: offstage,
      child: TickerMode(
        enabled: tickers,
        child: IgnorePointer(
          ignoring: passive,
          child: ExcludeSemantics(
            excluding: passive,
            child: ExcludeFocus(
              excluding: passive,
              child: Transform.translate(
                key: NocheFollowDeck.motionKey(id),
                offset: Offset(dx, 0),
                child: Opacity(
                  key: NocheFollowDeck.opacityKey(id),
                  opacity: opacity,
                  child: child,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final deckOff = widget.offstage;

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final following = _following && _controller.value < 1.0;
        final motion = following ? _activeMotion : NocheMotion.of(context);
        final totalUs = (motion.followAfter + motion.move).inMicroseconds
            .toDouble();
        final elapsedUs = _controller.value * totalUs;

        // The outgoing child: faded out in place over `press`, then offstage.
        var outgoingOnstage = false;
        var outOpacity = 1.0;
        if (following && _outgoing != null) {
          final pressUs = motion.press.inMicroseconds.toDouble();
          final tOut = pressUs <= 0
              ? 1.0
              : (elapsedUs / pressUs).clamp(0.0, 1.0);
          if (tOut < 1.0) {
            outgoingOnstage = true;
            outOpacity = (1.0 - motion.exit.transform(tOut)).clamp(0.0, 1.0);
          }
        }

        // The current child: slides in from the side while it follows.
        var inOpacity = 1.0;
        var inDx = 0.0;
        if (following) {
          final followAfterUs = motion.followAfter.inMicroseconds.toDouble();
          final moveUs = motion.move.inMicroseconds.toDouble();
          final double pIn;
          if (elapsedUs <= followAfterUs) {
            pIn = 0.0;
          } else if (moveUs <= 0) {
            pIn = 1.0;
          } else {
            final rawIn = ((elapsedUs - followAfterUs) / moveUs).clamp(
              0.0,
              1.0,
            );
            pIn = motion.enter.transform(rawIn);
          }
          final baseSign = _activeSide == NocheFollowSide.end ? 1.0 : -1.0;
          final sign = isRtl ? -baseSign : baseSign;
          final distance = motion.reduced ? 0.0 : widget.distance;
          inOpacity = pIn;
          inDx = sign * distance * (1.0 - pIn);
        }

        final idle = <K>[];
        for (final id in widget.children.keys) {
          if (_visited.contains(id) &&
              id != widget.current &&
              id != _outgoing) {
            idle.add(id);
          }
        }

        final slots = <Widget>[
          for (final id in idle)
            _slot(
              id: id,
              child: widget.children[id]!,
              offstage: true,
              tickers: false,
              passive: true,
              dx: 0,
              opacity: 1,
            ),
          if (_outgoing case final K id?)
            _slot(
              id: id,
              child: widget.children[id]!,
              offstage: deckOff || !outgoingOnstage,
              tickers: false,
              passive: true,
              dx: 0,
              opacity: outgoingOnstage ? outOpacity : 1,
            ),
          _slot(
            id: widget.current,
            child: widget.children[widget.current]!,
            offstage: deckOff,
            tickers: widget.tickerEnabled && !deckOff,
            passive: deckOff,
            dx: inDx,
            opacity: inOpacity,
          ),
        ];

        return Stack(
          alignment: widget.alignment,
          fit: widget.fit,
          clipBehavior: Clip.none,
          children: slots,
        );
      },
    );
  }
}
