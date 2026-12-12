import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_speaking/src/motion.dart';
import 'package:material_ui/material_ui.dart';

/// Fades [child] along with the current route's outgoing/returning transition.
class HablarRouteFade extends StatelessWidget {
  const HablarRouteFade({
    super.key,
    required this.secondaryAnimation,
    required this.motion,
    required this.child,
    this.opacityKey,
  });

  final Animation<double>? secondaryAnimation;
  final NocheMotionData motion;
  final Widget child;
  final Key? opacityKey;

  @override
  Widget build(BuildContext context) {
    final animation = secondaryAnimation;
    if (animation == null) {
      return opacityKey == null
          ? child
          : Opacity(key: opacityKey, opacity: 1.0, child: child);
    }
    return AnimatedBuilder(
      animation: animation,
      builder: (context, inner) {
        final isReturning = animation.status == AnimationStatus.reverse;
        final opacity = isReturning
            ? SpeakingMotion.backReturnOpacity(
                reverseProgress: 1.0 - animation.value,
                motion: motion,
              )
            : SpeakingMotion.outgoingFadeOpacity(
                routeValue: animation.value,
                motion: motion,
                totalDuration: motion.pageIn,
              );
        return Opacity(key: opacityKey, opacity: opacity, child: inner);
      },
      child: child,
    );
  }
}
