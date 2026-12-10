/// Route-fade wrapper, locked-call hint banner, status card, and pinned footer
/// builder for the Noche Speak tab.
library;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_speaking/src/hablar_model.dart';
import 'package:feature_speaking/src/motion.dart';
import 'package:feature_speaking/src/wording.dart';
import 'package:material_ui/material_ui.dart';

/// Viewport height threshold below or at which the Speak tab uses compact CTA sizing.
const double hablarCompactHeightBreakpoint = 700;

/// Outer spread radius of `NochePlayDisc`'s halo shadow.
const double hablarCallDiscHaloSpread = 8;

/// Standard bottom clearance below the call disc halo above the raised tab bar.
const double hablarCallFooterBottomGap = 16;

/// Compact bottom clearance below the call disc halo above the raised tab bar.
const double hablarCallFooterCompactBottomGap = 12;

/// Bottom clearance below non-disc Speak-tab footer elements above the raised tab bar.
const double hablarFooterBottomGap = 16;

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

/// Live-region banner shown when the user taps a locked call card.
class HablarLockedCallHintBanner extends StatelessWidget {
  const HablarLockedCallHintBanner({
    super.key,
    required this.hint,
    required this.courseLocale,
    required this.secondaryAnimation,
    required this.motion,
    this.bottomPadding = 0,
  });

  final String hint;
  final Locale courseLocale;
  final Animation<double>? secondaryAnimation;
  final NocheMotionData motion;
  final double bottomPadding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(16, 12, 16, bottomPadding),
      child: HablarRouteFade(
        secondaryAnimation: secondaryAnimation,
        motion: motion,
        child: Semantics(
          liveRegion: true,
          child: Container(
            key: const Key('speak-locked-call-hint'),
            padding: const EdgeInsetsDirectional.symmetric(
              horizontal: 16,
              vertical: 12,
            ),
            decoration: BoxDecoration(
              color: NocheColors.panel,
              border: Border.all(color: NocheColors.line, width: 1),
              borderRadius: BorderRadius.circular(NocheSize.cardRadius),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                NocheIcon(NocheIcons.lock, size: 18, color: NocheColors.text),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    hint,
                    textDirection: TextDirection.ltr,
                    locale: courseLocale,
                    style: NocheType.body.copyWith(color: NocheColors.text),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Calm status card or line shown in the footer when a stop/call is locked or coming soon.
class HablarStatusCard extends StatelessWidget {
  const HablarStatusCard({
    super.key,
    required this.cardKey,
    required this.state,
    required this.statusLine,
    required this.secondaryAnimation,
    required this.motion,
  });

  final Key cardKey;
  final HablarCallState state;
  final String statusLine;
  final Animation<double>? secondaryAnimation;
  final NocheMotionData motion;

  @override
  Widget build(BuildContext context) {
    final Widget card = state == HablarCallState.soon
        ? NocheCard(
            key: cardKey,
            variant: NocheCardVariant.dashed,
            child: Text(
              statusLine,
              textAlign: TextAlign.center,
              textDirection: TextDirection.ltr,
              style: NocheType.body.copyWith(color: NocheColors.label),
            ),
          )
        : Padding(
            key: cardKey,
            padding: const EdgeInsetsDirectional.symmetric(
              horizontal: 16,
              vertical: 12,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (state == HablarCallState.upcoming) ...[
                  NocheIcon(
                    NocheIcons.lock,
                    size: 16,
                    color: NocheColors.label,
                  ),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: Text(
                    statusLine,
                    textAlign: TextAlign.center,
                    textDirection: TextDirection.ltr,
                    style: NocheType.body.copyWith(color: NocheColors.label),
                  ),
                ),
              ],
            ),
          );
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        16,
        12,
        16,
        hablarFooterBottomGap,
      ),
      child: HablarRouteFade(
        secondaryAnimation: secondaryAnimation,
        motion: motion,
        child: card,
      ),
    );
  }
}

/// Builds the pinned Speak-tab footer (plan card, call mic disc, status card, or null).
Widget? buildHablarFooter(
  BuildContext context,
  HablarCallItem? featured,
  PlaceJourneyStop? selectedStop,
  Language lang, {
  required bool callsEntitled,
  required NocheMotionData motion,
  required Animation<double>? secondaryAnimation,
  required ValueChanged<HablarCallItem> onStartCall,
  required VoidCallback onOpenPlans,
  bool compact = false,
}) {
  if (!callsEntitled) {
    final isRtl = lang.direction == LanguageDirection.rtl;
    final englishAlign = isRtl ? TextAlign.end : TextAlign.start;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        16,
        12,
        16,
        hablarFooterBottomGap,
      ),
      child: HablarRouteFade(
        secondaryAnimation: secondaryAnimation,
        motion: motion,
        child: NocheCard(
          key: const Key('speak-plan-card'),
          variant: NocheCardVariant.highlight,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: SizedBox(
                  width: double.infinity,
                  child: Text(
                    SpeakWording.planCardTitle,
                    textAlign: englishAlign,
                    textDirection: TextDirection.ltr,
                    style: NocheType.sheetTitle.copyWith(
                      color: NocheColors.text,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: Text(
                  SpeakWording.planCardBody(lang.partnerName),
                  textAlign: englishAlign,
                  textDirection: TextDirection.ltr,
                  style: NocheType.body.copyWith(color: NocheColors.label),
                ),
              ),
              const SizedBox(height: 16),
              NochePrimaryButton(
                key: const Key('speak-see-plans-button'),
                label: SpeakWording.seePlans,
                onPressed: onOpenPlans,
              ),
            ],
          ),
        ),
      ),
    );
  }
  if (featured == null) {
    if (selectedStop != null && selectedStop.statusLine.isNotEmpty) {
      return HablarStatusCard(
        cardKey: selectedStop.state == HablarCallState.soon
            ? const Key('speak-coming-soon')
            : const Key('speak-locked-status'),
        state: selectedStop.state,
        statusLine: selectedStop.statusLine,
        secondaryAnimation: secondaryAnimation,
        motion: motion,
      );
    }
    return null;
  }
  if (featured.canStart) {
    final label = SpeakWording.callPartner(lang.partnerName);
    final canHero = !motion.reduced && TickerMode.valuesOf(context).enabled;
    final discSize = compact ? NocheSize.disc : NocheSize.mic;
    final labelGap = compact ? 10.0 : 16.0;
    final topPadding = compact ? 8.0 : 12.0;
    final bottomPadding =
        hablarCallDiscHaloSpread +
        (compact
            ? hablarCallFooterCompactBottomGap
            : hablarCallFooterBottomGap);
    Widget disc = NochePlayDisc(
      key: const Key('speak-call-disc'),
      size: discSize,
      icon: NocheIcons.mic,
      halo: true,
      semanticLabel: SpeakWording.callDiscSemantic(
        lang.partnerName,
        featured.spec.titleEs,
      ),
      onPressed: () => onStartCall(featured),
    );
    if (canHero) {
      disc = Hero(
        tag: SpeakingMotion.callMicHeroTag,
        curve: motion.travel,
        createRectTween: (begin, end) => RectTween(begin: begin, end: end),
        child: disc,
      );
    }
    return Padding(
      key: const Key('speak-call-footer'),
      padding: EdgeInsetsDirectional.fromSTEB(
        16,
        topPadding,
        16,
        bottomPadding,
      ),
      child: NocheArrive(
        delay: NocheMotion.rowsAfter,
        crossAxisAlignment: CrossAxisAlignment.center,
        next: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            HablarRouteFade(
              secondaryAnimation: secondaryAnimation,
              motion: motion,
              child: Text(
                label,
                textDirection: TextDirection.ltr,
                style: NocheType.rowTitle.copyWith(
                  height: 1,
                  color: NocheColors.text,
                ),
              ),
            ),
            SizedBox(height: labelGap),
            disc,
          ],
        ),
        children: const [],
      ),
    );
  }
  if (featured.statusLine.isNotEmpty) {
    return HablarStatusCard(
      cardKey: featured.state == HablarCallState.soon
          ? const Key('speak-coming-soon')
          : const Key('speak-locked-status'),
      state: featured.state,
      statusLine: featured.statusLine,
      secondaryAnimation: secondaryAnimation,
      motion: motion,
    );
  }
  return null;
}
