/// Live-call UI building blocks extracted from [CallScreen].
library;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_speaking/src/call_controller.dart';
import 'package:feature_speaking/src/call_look.dart';
import 'package:feature_speaking/src/call_mic.dart';
import 'package:feature_speaking/src/call_text.dart';
import 'package:feature_speaking/src/motion.dart';
import 'package:material_ui/material_ui.dart';

/// Rises a newly arrived partner line, heard line, or help note by `motion.row`
/// (`0` under reduced motion) and fades `0 -> 1` in `motion.move` on `enter`.
class CallRisingLine extends StatefulWidget {
  const CallRisingLine({
    super.key,
    required this.contentKey,
    required this.animateInitial,
    required this.serviceReduceMotion,
    required this.motionKey,
    required this.child,
  });

  final Object? contentKey;
  final bool animateInitial;
  final bool serviceReduceMotion;
  final Key motionKey;
  final Widget child;

  @override
  State<CallRisingLine> createState() => _CallRisingLineState();
}

class _CallRisingLineState extends State<CallRisingLine>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    value: 1.0,
  );
  NocheMotionData _motion = NocheMotion.normal;
  bool _didInit = false;

  void _startRise() {
    _motion = SpeakingMotion.resolve(
      context,
      serviceReduceMotion: widget.serviceReduceMotion,
    );
    _controller.duration = _motion.move;
    _controller.forward(from: 0.0);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_didInit) {
      _motion = SpeakingMotion.resolve(
        context,
        serviceReduceMotion: widget.serviceReduceMotion,
      );
      return;
    }
    _didInit = true;
    _motion = SpeakingMotion.resolve(
      context,
      serviceReduceMotion: widget.serviceReduceMotion,
    );
    if (widget.animateInitial && widget.contentKey != null) {
      _startRise();
    }
  }

  @override
  void didUpdateWidget(CallRisingLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.serviceReduceMotion != oldWidget.serviceReduceMotion) {
      _motion = SpeakingMotion.resolve(
        context,
        serviceReduceMotion: widget.serviceReduceMotion,
      );
    }
    if (widget.contentKey != null &&
        widget.contentKey != oldWidget.contentKey) {
      _startRise();
    } else if (widget.contentKey == null) {
      _controller.value = 1.0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final p = _controller.isCompleted
            ? 1.0
            : _motion.enter.transform(_controller.value).clamp(0.0, 1.0);
        final dy = _motion.row * (1.0 - p);
        return Transform.translate(
          key: widget.motionKey,
          offset: Offset(0, dy),
          child: Opacity(opacity: p, child: child),
        );
      },
      child: widget.child,
    );
  }
}

/// Outline Help button; keeps its room before the call connects.
class CallHelpButton extends StatelessWidget {
  const CallHelpButton({
    super.key,
    required this.show,
    required this.helpPressed,
    required this.motion,
    required this.onPressed,
  });

  final bool show;
  final bool helpPressed;
  final NocheMotionData motion;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Visibility(
      visible: show,
      maintainSize: true,
      maintainAnimation: true,
      maintainState: true,
      child: AnimatedOpacity(
        opacity: show ? 1.0 : 0.0,
        duration: motion.quick,
        curve: motion.enter,
        child: SizedBox(
          width: CallMetrics.helpWidth,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: helpPressed ? CallColors.helpPressed : null,
              borderRadius: BorderRadius.circular(NocheSize.pillRadius),
            ),
            child: NocheOutlineButton(
              label: CallTexts.help,
              semanticLabel: CallTexts.help,
              expand: true,
              onPressed: show ? onPressed : null,
            ),
          ),
        ),
      ),
    );
  }
}

/// Call mic stage wrapped in the shared-element [Hero] during live calls.
class CallMicHero extends StatelessWidget {
  const CallMicHero({
    super.key,
    required this.state,
    required this.language,
    required this.ring,
    required this.wave,
    required this.label,
    required this.reduce,
    required this.motion,
    required this.land,
    required this.live,
    required this.onTap,
  });

  final CallState state;
  final Language language;
  final double ring;
  final double wave;
  final String label;
  final bool reduce;
  final NocheMotionData motion;
  final bool land;
  final bool live;
  final VoidCallback onTap;

  Widget _buildMicHeroShuttle(
    BuildContext flightContext,
    Animation<double> animation,
    HeroFlightDirection flightDirection,
    BuildContext fromHeroContext,
    BuildContext toHeroContext,
  ) {
    return IgnorePointer(
      child: ExcludeSemantics(
        child: Center(
          child: SizedBox(
            width: NocheSize.mic,
            height: NocheSize.mic,
            child: NochePlayDisc(
              size: NocheSize.mic,
              icon: NocheIcons.mic,
              halo: true,
              semanticLabel: CallTexts.startCall,
              onPressed: null,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget mic = CallMicStage(
      key: const Key('call-mic-stage'),
      state: state,
      language: language,
      ring: ring,
      wave: wave,
      reduceMotion: reduce,
      compactLabel: false,
      labelGap: 20,
      barGroupGap: land ? 8 : NocheMic.defaultBarGroupGap,
      semanticLabel: state == CallState.idle ? CallTexts.startCall : label,
      onTap: onTap,
    );
    if (!reduce && TickerMode.valuesOf(context).enabled && live) {
      mic = Hero(
        tag: SpeakingMotion.callMicHeroTag,
        curve: motion.travel,
        createRectTween: (begin, end) => RectTween(begin: begin, end: end),
        flightShuttleBuilder: _buildMicHeroShuttle,
        child: mic,
      );
    }
    return mic;
  }
}
