import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_speaking/src/call_controller.dart';
import 'package:feature_speaking/src/call_end_views.dart';
import 'package:feature_speaking/src/call_live_widgets.dart';
import 'package:feature_speaking/src/call_minutes.dart';
import 'package:feature_speaking/src/call_plan.dart';
import 'package:feature_speaking/src/call_text.dart';
import 'package:feature_speaking/src/call_widgets.dart';
import 'package:feature_speaking/src/motion.dart';
import 'package:feature_speaking/src/wording.dart';
import 'package:material_ui/material_ui.dart';

class CallScreen extends StatefulWidget {
  const CallScreen({
    super.key,
    required this.services,
    required this.placeId,
    this.callId,
  });
  final Services services;
  final String placeId;
  final String? callId;

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> {
  late final CallController c;
  Timer? _ticker;
  Language get lang => widget.services.course.language;
  String get back => SpeakWording.backToSpeak(
    lang.tabNames[CoquiTabs.speakId] ?? CoquiLabels.speak,
  );

  @override
  void initState() {
    super.initState();
    final s = widget.services;
    c = CallController(
      session: s.call,
      clock: s.clock,
      course: s.course,
      progress: s.progress,
      placeId: widget.placeId,
      callId: widget.callId,
      entitlements: s.entitlements,
      minutes: CallMinutes.of(s),
      clips: s.clips,
      onClose: s.nav.back,
    )..open();
    c.addListener(_changed);
    if (CallLaunch.take(s, CallRoute(widget.placeId, callId: widget.callId))) {
      unawaited(c.start());
    }
  }

  void _changed() {
    if (!mounted) return;
    if (c.ticking) {
      _ticker ??= Timer.periodic(SpeakingMotion.callTick, (_) => c.tick());
    } else {
      _ticker?.cancel();
      _ticker = null;
    }
    setState(() {});
  }

  @override
  void dispose() {
    _ticker?.cancel();
    c.removeListener(_changed);
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    return MediaQuery(
      data: mq.copyWith(
        disableAnimations: widget.services.reduceMotion || mq.disableAnimations,
      ),
      child: Directionality(
        textDirection: lang.uiTextDirection,
        child: Semantics(
          key: const Key('call-screen'),
          container: true,
          label: CallTexts.callPartner(lang.partnerName),
          child: ColoredBox(
            color: NocheColors.lessonGround,
            child: SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: NocheLessonFrame.columnMax,
                  ),
                  child: c.state == CallState.done
                      ? _summary(context)
                      : _conversation(context),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _conversation(BuildContext context) {
    final error = c.state == CallState.err;
    final motion = SpeakingMotion.resolve(
      context,
      serviceReduceMotion: widget.services.reduceMotion,
    );
    final minutes = c.minutes.displayMinutes;
    final short = MediaQuery.sizeOf(context).height < 500;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(14, 8, 16, 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Pressable(
                key: const Key('call-close'),
                onPressed: c.closeX,
                semanticLabel: NocheA11y.label(
                  NocheA11y.close,
                  courseWords: lang.a11yWords,
                ),
                builder: (context, _) => SizedBox.square(
                  dimension: 48,
                  child: Center(
                    child: Container(
                      width: 44,
                      height: 44,
                      alignment: AlignmentDirectional.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: NocheColors.lessonPanel,
                        border: Border.all(color: NocheColors.lessonBorder),
                      ),
                      child: const NocheIcon(
                        NocheIcons.close,
                        size: 20,
                        color: NocheColors.text,
                      ),
                    ),
                  ),
                ),
              ),
              if (!error && minutes != null)
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: MinutesPill(minutes),
                  ),
                ),
            ],
          ),
        ),
        if (error)
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsetsDirectional.symmetric(vertical: 24),
              child: CallErrorArrival(
                errorLine: c.errorLine,
                backLabel: c.errorBack ? back : null,
                onBack: c.close,
                serviceReduceMotion: motion.reduced,
              ),
            ),
          )
        else ...[
          Expanded(
            child: ListView(
              padding: EdgeInsetsDirectional.fromSTEB(
                24,
                short ? 0 : 72,
                24,
                12,
              ),
              children: [
                _line(
                  'partner',
                  c.dannyLine,
                  c.lineMuted
                      ? NocheType.bodyLarge
                      : NocheType.lessonLine.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                  c.lineMuted ? NocheColors.label : NocheColors.text,
                ),
                const SizedBox(height: 24),
                _line(
                  'heard',
                  c.heardLine,
                  NocheType.cardTitle,
                  Color.lerp(NocheColors.right, NocheColors.text, .18)!,
                ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsetsDirectional.only(bottom: short ? 8 : 32),
            child: Column(
              children: [
                CallMicHero(
                  state: c.state,
                  language: lang,
                  ring: c.ring,
                  wave: c.wave,
                  label: c.label,
                  reduce: motion.reduced,
                  motion: motion,
                  land: short,
                  live: true,
                  onTap: () => unawaited(c.start()),
                ),
                SizedBox(height: short ? 8 : 28),
                CallHelpButton(
                  show:
                      c.state != CallState.idle &&
                      c.state != CallState.connecting,
                  helpPressed: c.helpPressed,
                  motion: motion,
                  onPressed: c.help,
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _line(String key, String text, TextStyle style, Color color) =>
      CallRisingLine(
        contentKey: text.isEmpty ? null : text,
        animateInitial: true,
        serviceReduceMotion: widget.services.reduceMotion,
        motionKey: ValueKey('call-$key-line-motion'),
        child: Semantics(
          liveRegion: true,
          child: Text(
            text,
            locale: lang.uiLocale,
            style: NocheType.forScript(
              style,
              lang.script,
            ).copyWith(color: color),
          ),
        ),
      );

  Widget _words(List<String> words) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [for (final word in words) CallWord(word, lang, lesson: true)],
  );

  Widget _summary(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Expanded(
        child: ListView(
          padding: EdgeInsetsDirectional.fromSTEB(
            24,
            MediaQuery.sizeOf(context).height < 500 ? 16 : 92,
            24,
            24,
          ),
          children: [
            Text(
              CallTexts.done,
              style: NocheType.placeTitle.copyWith(color: NocheColors.text),
            ),
            const SizedBox(height: 8),
            Text(
              c.summaryLine,
              style: NocheType.row.copyWith(color: NocheColors.label),
            ),
            const SizedBox(height: 26),
            _words(c.said),
            if (c.helped.isNotEmpty) ...[
              const SizedBox(height: 40),
              Text(
                SpeakWording.comingBack.toUpperCase(),
                style: NocheType.labelStrong.copyWith(
                  color: NocheColors.lessonLabel,
                ),
              ),
              const SizedBox(height: 12),
              _words(c.helped),
            ],
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 32),
        child: NochePrimaryButton(
          key: const Key('call-end-back'),
          label: back,
          onPressed: c.close,
        ),
      ),
    ],
  );
}
