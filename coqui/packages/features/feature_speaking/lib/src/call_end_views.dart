import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_speaking/src/call_look.dart';
import 'package:feature_speaking/src/motion.dart';
import 'package:material_ui/material_ui.dart';

/// Calm arrival for the plain error line after the live call fades out.
class CallErrorArrival extends StatefulWidget {
  const CallErrorArrival({
    super.key,
    required this.errorLine,
    required this.serviceReduceMotion,
    required this.onBack,
    this.backLabel,
  });

  final String errorLine;

  /// The calm back button's label, or null when the error has no button.
  final String? backLabel;
  final VoidCallback onBack;
  final bool serviceReduceMotion;

  @override
  State<CallErrorArrival> createState() => _CallErrorArrivalState();
}

class _CallErrorArrivalState extends State<CallErrorArrival>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this);
  NocheMotionData _motion = NocheMotion.normal;
  bool _started = false;
  Duration _total = Duration.zero;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _motion = SpeakingMotion.resolve(
      context,
      serviceReduceMotion: widget.serviceReduceMotion,
    );
    _total = SpeakingMotion.doneStartAfter + _motion.move;
    if (_total <= Duration.zero) {
      _controller.value = 1.0;
    } else {
      _controller.duration = _total;
      _controller.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final line = Text(
      widget.errorLine,
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
      style: CallText.error,
    );
    final backLabel = widget.backLabel;
    return Semantics(
      liveRegion: true,
      child: Center(
        child: Padding(
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 24),
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, child) {
              final elapsedUs =
                  _controller.value * _total.inMicroseconds.toDouble();
              final p = _controller.isCompleted
                  ? 1.0
                  : SpeakingMotion.segmentProgressUs(
                      elapsedUs: elapsedUs,
                      start: SpeakingMotion.doneStartAfter,
                      duration: _motion.move,
                      curve: _motion.enter,
                    );
              final dy = _motion.row * (1.0 - p);
              return Transform.translate(
                key: const ValueKey('call-error-motion'),
                offset: Offset(0, dy),
                child: Opacity(opacity: p, child: child),
              );
            },
            child: backLabel == null
                ? line
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      line,
                      const SizedBox(height: 16),
                      NochePrimaryButton(
                        key: const Key('call-error-back'),
                        label: backLabel,
                        onPressed: widget.onBack,
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
