/// The shell's own surfaces for waiting and for a failed load: the loading surface ([ShellLoading]) and the failed
/// surface ([LoadFailed], one line over "Try again"). Used for the course at the start and for the parts.
library;

import 'package:app/src/motion.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:material_ui/material_ui.dart';

/// The line shown under the pulsing dots while the course loads.
const String loadingCourseLine = 'Getting your course';

/// What a screen reader says of [ShellLoading.part], which has no line.
const String loadingPartLabel = 'Loading';

/// The one line the app shows when the course cannot be loaded, over a "Try again" button.
const String loadFailedLine = 'Coquí could not load. Check your connection.';

/// The button under [loadFailedLine].
const String tryAgainLabel = 'Try again';

/// The second button of a failed load of a part: the Town works without it.
const String backToTownLabel = 'Back to Town';

/// Stable shell-owned key for the boot loading surface.
const ValueKey<String> shellLoadingKey = ValueKey('shell-loading');

/// Stable shell-owned key for the loading surface of a part ([ShellLoading.part]).
const ValueKey<String> shellPartLoadingKey = ValueKey('shell-part-loading');

/// Stable shell-owned key for the loading dots row on [ShellLoading].
const ValueKey<String> shellLoadingDotsKey = ValueKey('shell-loading-dots');

/// Stable shell-owned key for the loading status line on [ShellLoading].
const ValueKey<String> shellLoadingLineKey = ValueKey('shell-loading-line');

/// The loading surface. The boot one is silent for
/// [ShellMotion.loadSilentDelay], then fades in three staggered pulsing dots
/// and [loadingCourseLine].
///
/// [ShellLoading.part] is for a tab or a screen whose part is still on its way:
/// the dots alone, there from the first frame, so that one such surface taking
/// over from another leaves no blank. They pulse while the tickers run and
/// stand at full opacity when they do not, or under reduced motion. They are
/// centred in the whole box, the media padding ignored.
class ShellLoading extends StatefulWidget {
  const ShellLoading({super.key}) : part = false;

  const ShellLoading.part({super.key}) : part = true;

  /// Whether this is the loading surface of a part, not of the start.
  final bool part;

  @override
  State<ShellLoading> createState() => _ShellLoadingState();
}

class _ShellLoadingState extends State<ShellLoading>
    with TickerProviderStateMixin {
  late final AnimationController _enterController = AnimationController(
    vsync: this,
    animationBehavior: AnimationBehavior.preserve,
  );
  late final AnimationController _dotsController = AnimationController(
    vsync: this,
    duration: NocheMotion.thinkingCycle,
    animationBehavior: AnimationBehavior.preserve,
  );

  late NocheMotionData _motion;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextMotion = NocheMotion.of(context);
    if (!_started) {
      _started = true;
      _motion = nextMotion;
      if (!widget.part) {
        _enterController.duration = ShellMotion.loadSilentDelay + _motion.move;
        _enterController.forward(from: 0.0);
      }
      if (_motion.loops) {
        _dotsController.repeat();
      } else {
        _dotsController.value = 0.0;
      }
    } else if (_motion.loops != nextMotion.loops) {
      _motion = nextMotion;
      if (_motion.loops) {
        _dotsController.repeat();
      } else {
        _dotsController
          ..stop()
          ..value = 0.0;
      }
    }
  }

  @override
  void dispose() {
    _enterController.dispose();
    _dotsController.dispose();
    super.dispose();
  }

  double _enterOpacity() {
    if (_enterController.isCompleted) return 1.0;
    final totalUs = (ShellMotion.loadSilentDelay + _motion.move).inMicroseconds
        .toDouble();
    final elapsedUs = _enterController.value * totalUs;
    final delayUs = ShellMotion.loadSilentDelay.inMicroseconds.toDouble();
    if (elapsedUs <= delayUs) return 0.0;
    final moveUs = _motion.move.inMicroseconds.toDouble();
    if (moveUs <= 0) return 1.0;
    final raw = ((elapsedUs - delayUs) / moveUs).clamp(0.0, 1.0);
    return _motion.enter.transform(raw).clamp(0.0, 1.0);
  }

  double _dotOpacity(int index) {
    if (!_motion.loops || _motion.reduced) return 1.0;
    final cycleUs = NocheMotion.thinkingCycle.inMicroseconds.toDouble();
    final staggerUs = ShellMotion.loadDotStagger.inMicroseconds.toDouble();
    var phase = (_dotsController.value - (index * staggerUs) / cycleUs) % 1.0;
    if (phase < 0) phase += 1.0;
    if (phase <= 0.3) {
      final t = (phase / 0.3).clamp(0.0, 1.0);
      return 0.35 + 0.65 * _motion.travel.transform(t);
    }
    if (phase <= 0.6) {
      final t = ((phase - 0.3) / 0.3).clamp(0.0, 1.0);
      return 1.0 - 0.65 * _motion.travel.transform(t);
    }
    return 0.35;
  }

  // The three dots; [still] draws them all at full opacity.
  Widget _dots({required bool still}) => ExcludeSemantics(
    key: shellLoadingDotsKey,
    child: AnimatedBuilder(
      animation: _dotsController,
      builder: (context, _) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < 3; i++) ...[
            if (i > 0) const SizedBox(width: ShellMotion.loadDotGap),
            Opacity(
              opacity: still ? 1.0 : _dotOpacity(i),
              child: const DecoratedBox(
                decoration: BoxDecoration(
                  color: NocheColors.label,
                  shape: BoxShape.circle,
                ),
                child: SizedBox(
                  width: ShellMotion.loadDotSize,
                  height: ShellMotion.loadDotSize,
                ),
              ),
            ),
          ],
        ],
      ),
    ),
  );

  Widget _partContent(BuildContext context) => Semantics(
    liveRegion: true,
    label: loadingPartLabel,
    child: _dots(still: !TickerMode.valuesOf(context).enabled),
  );

  Widget _bootContent() => AnimatedBuilder(
    animation: _enterController,
    builder: (context, child) {
      final enterOpacity = _enterOpacity();
      return ExcludeSemantics(
        excluding: enterOpacity == 0.0,
        child: Opacity(opacity: enterOpacity, child: child),
      );
    },
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _dots(still: false),
        const SizedBox(height: ShellMotion.loadLineGap),
        Semantics(
          liveRegion: true,
          child: Text(
            loadingCourseLine,
            key: shellLoadingLineKey,
            style: NocheType.bodyLarge.copyWith(color: NocheColors.label),
            textAlign: TextAlign.center,
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final centred = Center(
      child: Padding(
        padding: const EdgeInsetsDirectional.symmetric(
          horizontal: NocheSize.grid * 3,
        ),
        child: widget.part ? _partContent(context) : _bootContent(),
      ),
    );
    return ColoredBox(
      key: widget.part ? shellPartLoadingKey : shellLoadingKey,
      color: NocheColors.ground,
      // A part's surface takes the whole box, whatever the media padding says: the cover is told of the tab bar and
      // the screen that takes over from it is not, and their dots must stand in the same place.
      child: widget.part ? centred : SafeArea(child: centred),
    );
  }
}

/// The course could not be loaded (no network): one line and "Try again", on the page colour. With [onHome], a second
/// button under it goes back to the Town.
class LoadFailed extends StatelessWidget {
  const LoadFailed({super.key, required this.onRetry, this.onHome});

  /// Stable shell-owned key for the failed-load surface.
  static const ValueKey<String> screenKey = ValueKey('shell-load-failed');

  /// Stable shell-owned key for the retry button on [LoadFailed].
  static const ValueKey<String> retryKey = ValueKey('shell-load-failed-retry');

  /// Stable shell-owned key for the way back to the Town on [LoadFailed].
  static const ValueKey<String> homeKey = ValueKey('shell-load-failed-home');

  final VoidCallback onRetry;
  final VoidCallback? onHome;

  @override
  Widget build(BuildContext context) {
    final motion = NocheMotion.of(context);
    final home = onHome;
    final retry = NochePrimaryButton(
      key: retryKey,
      label: tryAgainLabel,
      onPressed: onRetry,
    );
    return ColoredBox(
      key: screenKey,
      color: NocheColors.ground,
      child: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsetsDirectional.all(NocheSize.grid * 3),
            child: NocheArrive(
              delay: motion.swapAfter,
              nextSpacing: ShellMotion.loadLineGap,
              next: home == null
                  ? retry
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        retry,
                        const SizedBox(height: ShellMotion.loadLineGap),
                        NocheOutlineButton(
                          key: homeKey,
                          label: backToTownLabel,
                          onPressed: home,
                          expand: false,
                        ),
                      ],
                    ),
              children: [
                Text(
                  loadFailedLine,
                  style: NocheType.bodyLarge.copyWith(color: NocheColors.text),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
