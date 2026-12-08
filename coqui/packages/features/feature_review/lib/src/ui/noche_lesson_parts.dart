import 'package:coqui_ui/coqui_ui.dart';
import 'package:material_ui/material_ui.dart';

export 'review_end_schedule.dart' show ReviewEndSchedule;

/// Fades the outgoing lesson item or view out in `quick` (`140 ms`, `exit`)
/// while mounting the incoming view under `ValueKey('review_item_incoming')`.
class NocheItemTransition extends StatefulWidget {
  const NocheItemTransition({
    super.key,
    required this.contentKey,
    required this.child,
    this.expand = false,
  });

  final Object contentKey;
  final Widget child;
  final bool expand;

  @override
  State<NocheItemTransition> createState() => _NocheItemTransitionState();
}

class _NocheItemTransitionState extends State<NocheItemTransition>
    with SingleTickerProviderStateMixin {
  late final AnimationController _outCtrl = AnimationController(
    vsync: this,
    value: 1.0,
  )..addStatusListener(_handleStatus);

  GlobalKey _currentKey = GlobalKey();
  GlobalKey? _outgoingKey;
  Widget? _outgoing;
  NocheMotionData _motion = NocheMotion.normal;

  void _handleStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && _outgoing != null && mounted) {
      setState(() {
        _outgoing = null;
        _outgoingKey = null;
      });
    }
  }

  @override
  void didUpdateWidget(NocheItemTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.contentKey != oldWidget.contentKey) {
      _outgoing = oldWidget.child;
      _outgoingKey = _currentKey;
      _currentKey = GlobalKey();
      _motion = NocheMotion.of(context);
      _outCtrl.duration = _motion.quick;
      _outCtrl.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _outCtrl
      ..removeStatusListener(_handleStatus)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final incoming = KeyedSubtree(
      key: const ValueKey('review_item_incoming'),
      child: KeyedSubtree(key: _currentKey, child: widget.child),
    );

    Widget? outgoingLayer;
    if (_outgoing != null && _outCtrl.value < 1.0) {
      final faded = IgnorePointer(
        child: ExcludeSemantics(
          child: AnimatedBuilder(
            animation: _outCtrl,
            builder: (context, child) {
              final opacity = (1.0 - _motion.exit.transform(_outCtrl.value))
                  .clamp(0.0, 1.0);
              return Opacity(
                key: const ValueKey('review_item_outgoing'),
                opacity: opacity,
                child: child,
              );
            },
            child: KeyedSubtree(key: _outgoingKey, child: _outgoing!),
          ),
        ),
      );
      outgoingLayer = widget.expand ? Positioned.fill(child: faded) : faded;
    }

    if (widget.expand) {
      return Stack(
        fit: StackFit.expand,
        clipBehavior: Clip.none,
        children: [incoming, ?outgoingLayer],
      );
    }
    return Stack(
      alignment: AlignmentDirectional.center,
      clipBehavior: Clip.none,
      children: [incoming, ?outgoingLayer],
    );
  }
}

/// Rises its [child] by `motion.row` (`8 px -> 0`) and fades `0 -> 1` in
/// `motion.move` on `motion.enter` after [delay]. Under reduced motion,
/// `row == 0` and `move == quick`, so it fades in place.
class NocheRiseIn extends StatefulWidget {
  const NocheRiseIn({
    super.key,
    this.delay = Duration.zero,
    this.animate = true,
    required this.child,
  });

  final Duration delay;
  final bool animate;
  final Widget child;

  @override
  State<NocheRiseIn> createState() => _NocheRiseInState();
}

class _NocheRiseInState extends State<NocheRiseIn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this);
  NocheMotionData _motion = NocheMotion.normal;
  bool _started = false;
  double _totalUs = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _motion = NocheMotion.of(context);
    if (!widget.animate) {
      _totalUs = 0;
      _controller.value = 1.0;
      return;
    }
    final total = widget.delay + _motion.move;
    _totalUs = total.inMicroseconds.toDouble();
    if (_totalUs <= 0) {
      _controller.value = 1.0;
    } else {
      _controller.duration = total;
      _controller.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double _progress() {
    if (!widget.animate ||
        _controller.isCompleted ||
        (!_controller.isAnimating && _started)) {
      return 1.0;
    }
    if (_totalUs <= 0) return 1.0;
    final elapsedUs = _controller.value * _totalUs;
    final delayUs = widget.delay.inMicroseconds.toDouble();
    final moveUs = _motion.move.inMicroseconds.toDouble();
    if (elapsedUs <= delayUs) return 0.0;
    if (moveUs <= 0 || elapsedUs >= delayUs + moveUs) return 1.0;
    final raw = ((elapsedUs - delayUs) / moveUs).clamp(0.0, 1.0);
    return _motion.enter.transform(raw);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) {
        final p = _progress();
        final dy = _motion.row * (1.0 - p);
        return Transform.translate(
          offset: Offset(0, dy),
          child: Opacity(opacity: p, child: child),
        );
      },
    );
  }
}
