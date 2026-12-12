import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_speaking/src/call_controller.dart';
import 'package:feature_speaking/src/call_minutes.dart';
import 'package:feature_speaking/src/call_plan.dart';
import 'package:feature_speaking/src/call_review.dart';
import 'package:feature_speaking/src/call_widgets.dart';
import 'package:feature_speaking/src/hablar_widgets.dart';
import 'package:feature_speaking/src/hablar_footer.dart';
import 'package:feature_speaking/src/hablar_route.dart';
import 'package:feature_speaking/src/motion.dart';
import 'package:feature_speaking/src/speech_note.dart';
import 'package:feature_speaking/src/wording.dart';
import 'package:material_ui/material_ui.dart';

class HablarTab extends StatefulWidget {
  const HablarTab({
    super.key,
    required this.services,
    this.callsLater,
    this.voiceTestLabel,
    this.showSpeechNote = false,
    this.completedCallIds = const {},
    this.shortCallsEnabled = false,
  });

  final Services services;

  /// Line shown when this build cannot place calls (`call.available == false`).
  final String? callsLater;

  /// Optional entry label for `VoiceTestRoute`.
  final String? voiceTestLabel;

  /// Shows `notaHabla` on the Speak tab when requested.
  final bool showSpeechNote;

  /// Optional override/test set of completed call IDs, merged with
  /// `services.progress.callDone(callId)`.
  final Set<String> completedCallIds;

  /// Enables starting smaller calls via `CallRoute(placeId, callId:)` once
  /// the shell's address router preserves `callId` (default `false`).
  final bool shortCallsEnabled;

  @override
  State<HablarTab> createState() => _HablarTabState();
}

class _HablarTabState extends State<HablarTab> with WidgetsBindingObserver {
  Services get s => widget.services;
  late CallMinutes _meter;
  late CallPlan _plan;
  CallRoute? _route;
  List<String>? _placeWords;

  StreamSubscription<void>? _progress;
  StreamSubscription<void>? _entitlements;
  Timer? _refresh;
  String? _note;
  bool? _available;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _bind();
  }

  void _bind() {
    _available = null;
    _route = null;
    _placeWords = null;
    _note = null;
    _meter = CallMinutes.of(s);
    _meter.addListener(_balanceChanged);
    _read();
    _progress = s.progress.changes.listen((_) => _reload());
    _entitlements = s.entitlements.changes.listen((_) {
      _available = null;
      _reload();
    });
    if (widget.showSpeechNote) unawaited(_loadNote(s));
  }

  Future<void> _loadNote(Services services) async {
    final note = await speechNote(
      speech: services.speech,
      progress: services.progress,
      clock: services.clock,
    );
    if (mounted && identical(s, services) && widget.showSpeechNote) {
      setState(() => _note = note);
    }
  }

  void _read() {
    _plan = CallPlan.read(s.progress);
    final route = !_plan.open
        ? null
        : nextConversation(
            s.course,
            s.progress,
            shortCallsEnabled: widget.shortCallsEnabled,
            completed: widget.completedCallIds,
          );
    if (route?.placeId != _route?.placeId) {
      _placeWords = null;
      if (route != null) unawaited(_loadWords(s.course, route.placeId));
    }
    _route = route;
    _refresh?.cancel();
    // Kept-alive tabs must also see midnight refills.
    final now = _meter.now;
    _refresh = Timer(
      DateTime(now.year, now.month, now.day + 1).difference(now),
      _reload,
    );
  }

  Future<void> _loadWords(CourseCatalog course, String id) async {
    final place = course.places.firstWhere((p) => p.id == id);
    final result = await loadPlaceCallWords(course, place);
    if (mounted && identical(course, s.course) && _route?.placeId == id) {
      setState(() => _placeWords = result.words);
    }
  }

  List<String> _reviewWords() {
    final words = _placeWords;
    return words == null
        ? const []
        : callVocabulary(s.course, _plan, words).review;
  }

  void _reload() {
    if (mounted) setState(_read);
  }

  void _balanceChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _reload();
  }

  @override
  void didUpdateWidget(HablarTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.services, s) ||
        oldWidget.showSpeechNote != widget.showSpeechNote) {
      _unbind();
      _bind();
    } else if (oldWidget.shortCallsEnabled != widget.shortCallsEnabled ||
        oldWidget.completedCallIds != widget.completedCallIds) {
      _read();
    }
  }

  void _unbind() {
    _meter.removeListener(_balanceChanged);
    unawaited(_progress?.cancel());
    unawaited(_entitlements?.cancel());
    _refresh?.cancel();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _unbind();
    super.dispose();
  }

  void _go(AppRoute route) {
    s.haptics.tick();
    s.nav.go(route);
  }

  Widget _action(NocheMotionData motion, bool empty) {
    if (!_plan.open) {
      return HablarAction(
        text: SpeakWording.town,
        onPressed: () => _go(const TabRoute(NocheTabs.map)),
      );
    }
    if (empty) {
      return _footer(
        SpeakWording.noMinutes(_meter.now),
        HablarAction(
          text: SpeakWording.goTo(CoquiLabels.review),
          onPressed: () => _go(const ReviewRoute()),
        ),
      );
    }
    if (!s.entitlements.has(Feature.calls)) {
      return _footer(
        SpeakWording.planCardTitle,
        HablarAction(
          text: SpeakWording.seePlans,
          onPressed: () => _go(const PlansRoute()),
        ),
      );
    }
    final route = _route;
    if (route == null || !(_available ??= s.call.available)) {
      return KeyedSubtree(
        key: const Key('speak-coming-soon'),
        child: _message(
          widget.callsLater ??
              SpeakWording.callsLaterFor(s.course.language.partnerName),
        ),
      );
    }
    Widget action = HablarAction(
      key: const Key('speak-call-disc'),
      text: SpeakWording.callPartner(s.course.language.partnerName),
      call: true,
      onPressed: () {
        if (!s.entitlements.has(Feature.calls) ||
            !_meter.canStart ||
            !CallPlan.read(s.progress).open) {
          _reload();
          return;
        }
        s.haptics.tick();
        CallLaunch.request(s, route);
      },
    );
    if (!motion.reduced && TickerMode.valuesOf(context).enabled) {
      action = Hero(
        tag: SpeakingMotion.callMicHeroTag,
        curve: motion.travel,
        createRectTween: (a, b) => RectTween(begin: a, end: b),
        child: action,
      );
    }
    return action;
  }

  Widget _message(String text) => Text(
    text,
    textAlign: TextAlign.center,
    style: NocheType.bodyLarge.copyWith(
      color: NocheColors.label,
      fontWeight: FontWeight.w600,
    ),
  );

  Widget _footer(String text, Widget action) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [_message(text), const SizedBox(height: 24), action],
  );

  @override
  Widget build(BuildContext context) {
    final lang = s.course.language;
    final motion = SpeakingMotion.resolve(
      context,
      serviceReduceMotion: s.reduceMotion,
    );
    final mq = MediaQuery.of(context);
    final remaining = _meter.displayMinutes;
    final empty = !_meter.canStart;
    final title = lang.tabNames[CoquiTabs.speakId] ?? CoquiLabels.speak;
    return MediaQuery(
      data: mq.copyWith(disableAnimations: motion.reduced),
      child: Directionality(
        textDirection: lang.uiTextDirection,
        child: ColoredBox(
          color: NocheColors.ground,
          child: SafeArea(
            child: Align(
              alignment: AlignmentDirectional.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: NocheLessonFrame.columnMax,
                ),
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(
                    16,
                    0,
                    16,
                    NocheSize.aboveTabBar + 32,
                  ),
                  child: HablarRouteFade(
                    secondaryAnimation: ModalRoute.of(context)
                        ?.secondaryAnimation,
                    motion: motion,
                    opacityKey: const ValueKey('speak-outgoing-opacity'),
                    child: CustomScrollView(
                      slivers: [
                        SliverToBoxAdapter(
                          child: SizedBox(
                            height: 64,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Flexible(
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      title,
                                      style: NocheType.forScript(
                                        NocheType.pageTitle,
                                        lang.script,
                                      ).copyWith(color: NocheColors.text),
                                    ),
                                  ),
                                ),
                                if (_plan.open && remaining != null && !empty)
                                  Flexible(
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: MinutesPill.dashboard(remaining),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        if (_plan.open)
                          SliverPadding(
                            padding: const EdgeInsetsDirectional.only(top: 8),
                            sliver: SliverToBoxAdapter(
                              child: SpeakingDashboard(
                                plan: _plan,
                                words: _reviewWords(),
                                language: lang,
                                empty: empty,
                                onWords: () =>
                                    _go(const TabRoute(NocheTabs.words)),
                              ),
                            ),
                          ),
                        if (widget.voiceTestLabel case final label?)
                          SliverToBoxAdapter(
                            child: NocheOutlineButton(
                              label: label,
                              onPressed: () => _go(const VoiceTestRoute()),
                            ),
                          ),
                        if (_note case final note?)
                          SliverToBoxAdapter(child: _message(note)),
                        SliverFillRemaining(
                          hasScrollBody: false,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (!_plan.open)
                                Expanded(
                                  child: ColoredBox(
                                    key: const Key('speak-next-call-card'),
                                    color: NocheColors.ground,
                                    child: Center(
                                      child: SpeakingGate(
                                        _plan.speaking.length,
                                        lang.partnerName,
                                      ),
                                    ),
                                  ),
                                )
                              else
                                const Spacer(),
                              SizedBox(height: _plan.open ? 24 : 40),
                              _action(motion, empty),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
