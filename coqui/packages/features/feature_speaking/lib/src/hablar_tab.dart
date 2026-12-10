/// The Noche Speak tab (story N4.6, issue #106, board `Noche-Hablar.dc.html`,
/// and story N3.3, issue #97, board `Noche-Hablar-Plan.dc.html`):
/// header with language label, "Speak" title and tappable words-ready count,
/// reached place pills plus one dashed-locked next place pill, featured
/// next-call card (with open-word chips when calls are in the plan, or a
/// "Course + Calls" tag when not), 2-per-row other calls, and the pinned
/// 96 px orange mic disc or calm plan card above the floating tab bar.
library;

import 'dart:async';
import 'dart:ui' as ui;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_speaking/src/call_controller.dart'
    show loadPlaceCallWords;
import 'package:feature_speaking/src/call_text.dart';
import 'package:feature_speaking/src/hablar_call_cards.dart';
import 'package:feature_speaking/src/hablar_footer.dart';
import 'package:feature_speaking/src/hablar_model.dart';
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

class _HablarTabState extends State<HablarTab> with TickerProviderStateMixin {
  StreamSubscription<void>? _sub;
  StreamSubscription<void>? _entitlementSub;
  String? _note;
  bool _callsFailed = false;
  bool _openingWords = false;
  String? _selectedPlaceId;

  late final AnimationController _lockHintController = AnimationController(
    vsync: this,
  )..addStatusListener(_handleLockHintStatus);
  final GlobalKey _placeSectionKey = GlobalKey();
  final GlobalKey _lockedPlacePillKey = GlobalKey();
  double? _lockHintAnchorX;
  Place? _lockHintPlace;
  String? _lockedCallHint;
  NocheMotionData _lockHintMotion = NocheMotion.normal;
  NocheFollowSide _placeFollowSide = NocheFollowSide.end;
  int _followEpoch = 0;
  final Map<String, List<String>> _placeWords = {};
  final Set<String> _placeWordsRequested = {};
  int _wordsEpoch = 0;

  void _handleLockHintStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed &&
        _lockHintPlace != null &&
        mounted) {
      setState(() {
        _lockHintPlace = null;
        _lockHintAnchorX = null;
      });
    }
  }

  void _clearLockHint() {
    _lockedCallHint = null;
    _lockHintAnchorX = null;
    if (_lockHintPlace == null && !_lockHintController.isAnimating) return;
    _lockHintController.stop();
    _lockHintController.value = 0.0;
    _lockHintPlace = null;
  }

  double? _measureLockedPlaceAnchorX() {
    final pillObj = _lockedPlacePillKey.currentContext?.findRenderObject();
    final sectionObj = _placeSectionKey.currentContext?.findRenderObject();
    if (pillObj is RenderBox &&
        pillObj.hasSize &&
        sectionObj is RenderBox &&
        sectionObj.hasSize) {
      return pillObj
          .localToGlobal(
            Offset(pillObj.size.width / 2, 0),
            ancestor: sectionObj,
          )
          .dx;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _sub = widget.services.progress.changes.listen((_) {
      _clearLockHint();
      if (mounted) setState(() {});
    });
    _entitlementSub = widget.services.entitlements.changes.listen((_) {
      _clearLockHint();
      _callsFailed = false;
      if (mounted) setState(() {});
    });
    unawaited(_loadNote());
  }

  @override
  void didUpdateWidget(HablarTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    final courseChanged = !identical(
      oldWidget.services.course,
      widget.services.course,
    );
    final progressChanged = !identical(
      oldWidget.services.progress,
      widget.services.progress,
    );
    final entitlementsChanged = !identical(
      oldWidget.services.entitlements,
      widget.services.entitlements,
    );
    if (entitlementsChanged) {
      unawaited(_entitlementSub?.cancel());
      _clearLockHint();
      _callsFailed = false;
      _entitlementSub = widget.services.entitlements.changes.listen((_) {
        _clearLockHint();
        _callsFailed = false;
        if (mounted) setState(() {});
      });
    }
    if (courseChanged || progressChanged) {
      unawaited(_sub?.cancel());
      _sub = widget.services.progress.changes.listen((_) {
        _clearLockHint();
        if (mounted) setState(() {});
      });
      _clearLockHint();
      _selectedPlaceId = null;
      _followEpoch++;
      if (courseChanged) {
        _placeWords.clear();
        _placeWordsRequested.clear();
        _wordsEpoch++;
      }
      _callsFailed = false;
      _note = null;
      unawaited(_loadNote());
    } else if (oldWidget.showSpeechNote != widget.showSpeechNote) {
      if (widget.showSpeechNote) {
        unawaited(_loadNote());
      } else {
        _note = null;
      }
    }
  }

  Future<void> _loadNote() async {
    if (!widget.showSpeechNote) return;
    final s = widget.services;
    final note = await speechNote(
      speech: s.speech,
      progress: s.progress,
      clock: s.clock,
    );
    if (mounted && note != _note) setState(() => _note = note);
  }

  void _ensurePlaceWords(Place place) {
    if (_placeWordsRequested.contains(place.id)) return;
    _placeWordsRequested.add(place.id);
    final epoch = _wordsEpoch;
    final course = widget.services.course;
    unawaited(
      loadPlaceCallWords(course, place).then((res) {
        if (!mounted || epoch != _wordsEpoch) return;
        _placeWords[place.id] = res.words;
        setState(() {});
      }, onError: (Object _) {}),
    );
  }

  @override
  void dispose() {
    _lockHintController
      ..removeStatusListener(_handleLockHintStatus)
      ..dispose();
    unawaited(_sub?.cancel());
    unawaited(_entitlementSub?.cancel());
    super.dispose();
  }

  bool _callsAvailable() {
    if (_callsFailed) return false;
    final available = widget.services.call.available;
    if (!available) _callsFailed = true;
    return available;
  }

  void _startCall(HablarCallItem item) {
    if (!widget.services.entitlements.has(Feature.calls) || !item.canStart) {
      return;
    }
    widget.services.haptics.tick();
    widget.services.nav.go(
      item.spec.isMain
          ? CallRoute(item.place.id)
          : CallRoute(item.place.id, callId: item.spec.id),
    );
  }

  void _openPlans() {
    widget.services.haptics.tick();
    widget.services.nav.go(const PlansRoute());
  }

  void _selectPlace(
    String placeId,
    List<PlaceJourneyStop> reached,
    String currentPlaceId,
  ) {
    final fromIndex = reached.indexWhere((s) => s.place.id == currentPlaceId);
    final toIndex = reached.indexWhere((s) => s.place.id == placeId);
    widget.services.haptics.tick();
    setState(() {
      _clearLockHint();
      if (fromIndex >= 0 && toIndex >= 0 && fromIndex != toIndex) {
        _placeFollowSide = SpeakingMotion.placeFollowSide(
          fromIndex: fromIndex,
          toIndex: toIndex,
        );
      }
      _selectedPlaceId = placeId;
    });
  }

  void _showLockedPlaceHint(Place precedingPlace) {
    final motion = SpeakingMotion.resolve(
      context,
      serviceReduceMotion: widget.services.reduceMotion,
    );
    final anchorX = _measureLockedPlaceAnchorX();
    setState(() {
      _lockHintPlace = precedingPlace;
      _lockHintAnchorX = anchorX;
      _lockHintMotion = motion;
    });
    _lockHintController.duration = motion.press + motion.lockHold + motion.move;
    _lockHintController.forward(from: 0.0);
  }

  void _showLockedCallHint(HablarCallItem item) {
    final hint = item.lockedHintLine;
    if (hint == null || hint.isEmpty) return;
    setState(() {
      _lockedCallHint = hint;
    });
  }

  Future<void> _showWordsSheet(
    BuildContext context,
    List<String> openWords,
    Language lang,
    Locale courseLocale,
  ) async {
    if (_openingWords) return;
    _openingWords = true;
    widget.services.haptics.tick();
    final textDirection = lang.direction == LanguageDirection.rtl
        ? TextDirection.rtl
        : TextDirection.ltr;
    try {
      await showNocheSheet<void>(
        context,
        title: SpeakWording.wordsTitle,
        builder: (ctx, close) => Directionality(
          textDirection: textDirection,
          child: openWords.isEmpty
              ? Text(
                  SpeakWording.wordsNone,
                  textDirection: TextDirection.ltr,
                  style: NocheType.body.copyWith(color: NocheColors.label),
                )
              : Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final w in openWords)
                      NocheChip(
                        label: CallTexts.chip(w),
                        script: lang.script,
                        locale: courseLocale,
                      ),
                  ],
                ),
        ),
      );
    } finally {
      _openingWords = false;
    }
  }

  Widget _header(
    BuildContext context,
    Language lang,
    List<String> openWords,
    Locale courseLocale,
  ) {
    final wordsLabel = SpeakWording.wordsReadyToSay(openWords.length);
    return SizedBox(
      height: 64,
      child: Padding(
        padding: const EdgeInsetsDirectional.symmetric(horizontal: 16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    lang.englishName.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textDirection: TextDirection.ltr,
                    style: NocheType.label.copyWith(color: NocheColors.label),
                  ),
                  const SizedBox(height: 4),
                  Semantics(
                    header: true,
                    child: Text(
                      SpeakWording.screenTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textDirection: TextDirection.ltr,
                      style: NocheType.pageTitle.copyWith(
                        color: NocheColors.text,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Pressable(
              key: const Key('speak-words-button'),
              onPressed: () => unawaited(
                _showWordsSheet(context, openWords, lang, courseLocale),
              ),
              semanticLabel: SpeakWording.wordsButtonSemantic(openWords.length),
              builder: (context, pressed) => ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: NocheSize.touch,
                  minWidth: NocheSize.touch,
                ),
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  widthFactor: 1,
                  child: Opacity(
                    opacity: pressed ? 0.7 : 1,
                    child: NocheLtr(
                      child: Text(
                        wordsLabel,
                        maxLines: 1,
                        softWrap: false,
                        textDirection: TextDirection.ltr,
                        style: NocheType.button.copyWith(
                          color: NocheColors.label,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _placePills(
    BuildContext context,
    HablarSnapshot snap,
    PlaceJourneyStop? selectedStop,
    Language lang,
    Locale courseLocale,
  ) {
    final reached = snap.reachedStops;
    final nextLocked = snap.nextLockedStop;
    final selectedId = selectedStop?.place.id ?? reached.first.place.id;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsetsDirectional.symmetric(horizontal: 16),
      child: NochePillGroup<String>(
        role: NocheSegmentedRole.tabList,
        semanticLabel: SpeakWording.placeTabListLabel,
        selected: selectedId,
        onChanged: (id) => _selectPlace(id, reached, selectedId),
        options: [
          for (final stop in reached)
            NochePillOption<String>(
              value: stop.place.id,
              label: stop.place.name,
              foregroundColor: NocheColors.label,
              script: lang.script,
              locale: courseLocale,
              padding: const EdgeInsetsDirectional.fromSTEB(0, 0, 16, 0),
              leading: MetaData(
                key: Key('speak-place-${stop.place.id}'),
                behavior: HitTestBehavior.translucent,
                child: const SizedBox(width: 8, height: NocheSize.touch),
              ),
            ),
        ],
        trailing: nextLocked != null
            ? Semantics(
                container: true,
                role: ui.SemanticsRole.tab,
                selected: false,
                child: KeyedSubtree(
                  key: _lockedPlacePillKey,
                  child: NocheQuietLock(
                    key: const Key('speak-locked-place-pill'),
                    borderRadius: NocheSize.pillRadius,
                    padding: EdgeInsetsDirectional.zero,
                    semanticLabel: SpeakWording.lockedPlaceLabel(
                      nextLocked.place.name,
                    ),
                    onTap: () => _showLockedPlaceHint(reached.last.place),
                    builder: (context, reasonColor) => SizedBox(
                      width: 46,
                      height: 46,
                      child: Center(
                        child: NocheIcon(
                          NocheIcons.lock,
                          size: 20,
                          color: reasonColor,
                        ),
                      ),
                    ),
                  ),
                ),
              )
            : null,
      ),
    );
  }

  Widget _lockedPlaceHint(Place place, Language lang, Locale courseLocale) {
    return IgnorePointer(
      child: Semantics(
        liveRegion: true,
        excludeSemantics: true,
        label: SpeakWording.afterPlace(place.name),
        child: AnimatedBuilder(
          animation: _lockHintController,
          builder: (context, child) {
            final motion = _lockHintMotion;
            final total = motion.press + motion.lockHold + motion.move;
            final totalUs = total.inMicroseconds.toDouble();
            final elapsedUs = _lockHintController.value * totalUs;
            final pressUs = motion.press.inMicroseconds.toDouble();
            final holdEnd = motion.press + motion.lockHold;
            final holdEndUs = holdEnd.inMicroseconds.toDouble();
            final rise = motion.reduced ? 0.0 : SpeakingMotion.lockHintRise;

            final double opacity;
            final double dy;
            if (elapsedUs < pressUs) {
              final p = SpeakingMotion.segmentProgressUs(
                elapsedUs: elapsedUs,
                start: Duration.zero,
                duration: motion.press,
                curve: motion.enter,
              );
              opacity = p;
              dy = -rise * (1.0 - p);
            } else if (elapsedUs <= holdEndUs) {
              opacity = 1.0;
              dy = 0.0;
            } else {
              final pOut = SpeakingMotion.segmentProgressUs(
                elapsedUs: elapsedUs,
                start: holdEnd,
                duration: motion.move,
                curve: motion.exit,
              );
              opacity = (1.0 - pOut).clamp(0.0, 1.0);
              dy = -rise * pOut;
            }

            return Transform.translate(
              key: const ValueKey('speak-locked-place-hint-motion'),
              offset: Offset(0, dy),
              child: Opacity(opacity: opacity, child: child),
            );
          },
          child: Container(
            key: const Key('speak-locked-place-hint'),
            height: 40,
            padding: const EdgeInsetsDirectional.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              color: NocheColors.panel,
              border: Border.all(color: NocheColors.line, width: 1),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                NocheIcon(NocheIcons.lock, size: 18, color: NocheColors.text),
                const SizedBox(width: 8),
                Flexible(
                  child: NocheLtr(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: SpeakWording.afterPrefix,
                            style: NocheType.buttonStrong.copyWith(
                              color: NocheColors.text,
                            ),
                          ),
                          TextSpan(
                            text: place.name,
                            locale: courseLocale,
                            style: NocheType.forScript(
                              NocheType.buttonStrong,
                              lang.script,
                            ).copyWith(color: NocheColors.text),
                          ),
                        ],
                      ),
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.services;
    final lang = s.course.language;
    final textDirection = lang.direction == LanguageDirection.rtl
        ? TextDirection.rtl
        : TextDirection.ltr;
    final courseLocale = Locale(lang.code);
    final mq = MediaQuery.of(context);
    final pad = mq.padding;
    final reduce = s.reduceMotion || mq.disableAnimations;
    final motion = SpeakingMotion.resolve(
      context,
      serviceReduceMotion: s.reduceMotion,
    );
    final secondaryAnimation = ModalRoute.of(context)?.secondaryAnimation;

    final snap = buildHablarSnapshot(
      course: s.course,
      progress: s.progress,
      callsAvailable: _callsAvailable,
      entitlements: s.entitlements,
      completedCallIds: widget.completedCallIds,
      callsLater: widget.callsLater,
      shortCallsEnabled: widget.shortCallsEnabled,
    );
    final selectedStop =
        snap.stopById(_selectedPlaceId) ?? snap.defaultSelectedStop;
    if (selectedStop != null) {
      _ensurePlaceWords(selectedStop.place);
    }
    final featured = selectedStop?.featuredCall;
    final others = selectedStop?.otherCalls ?? const <HablarCallItem>[];
    final voiceTest = widget.voiceTestLabel;
    final compactCta = mq.size.height <= hablarCompactHeightBreakpoint;
    final footer = buildHablarFooter(
      context,
      featured,
      selectedStop,
      lang,
      callsEntitled: snap.callsEntitled,
      motion: motion,
      secondaryAnimation: secondaryAnimation,
      onStartCall: _startCall,
      onOpenPlans: _openPlans,
      compact: compactCta,
    );
    final footerIsLockedStatus =
        snap.callsEntitled &&
        ((featured != null &&
                !featured.canStart &&
                featured.state != HablarCallState.soon &&
                featured.statusLine.isNotEmpty) ||
            (featured == null &&
                selectedStop != null &&
                selectedStop.state != HablarCallState.soon &&
                selectedStop.statusLine.isNotEmpty));
    final showLockHint =
        snap.reachedStops.isNotEmpty &&
        snap.nextLockedStop != null &&
        _lockHintPlace != null;
    final showFooterBlock = _lockedCallHint != null || footer != null;

    final body = MediaQuery(
      data: mq.copyWith(disableAnimations: reduce),
      child: Directionality(
        textDirection: textDirection,
        child: ColoredBox(
          color: NocheColors.ground,
          child: DefaultTextStyle.merge(
            style: NocheType.body.copyWith(color: NocheColors.text),
            child: Padding(
              padding: EdgeInsetsDirectional.only(
                top: pad.top,
                bottom: NocheSize.aboveTabBar + pad.bottom,
              ),
              child: ClipRect(
                child: CustomScrollView(
                  key: const Key('speak-scroll'),
                  slivers: [
                    SliverToBoxAdapter(
                      child: HablarRouteFade(
                        secondaryAnimation: secondaryAnimation,
                        motion: motion,
                        opacityKey: const ValueKey('speak-outgoing-opacity'),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _header(
                              context,
                              lang,
                              snap.openWords,
                              courseLocale,
                            ),
                            KeyedSubtree(
                              key: _placeSectionKey,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (snap.reachedStops.isNotEmpty)
                                    _placePills(
                                      context,
                                      snap,
                                      selectedStop,
                                      lang,
                                      courseLocale,
                                    ),
                                  if (showLockHint)
                                    Padding(
                                      padding: const EdgeInsetsDirectional.only(
                                        top: NocheSize.grid,
                                      ),
                                      child: CustomSingleChildLayout(
                                        delegate: _AnchoredHintLayoutDelegate(
                                          anchorX: _lockHintAnchorX,
                                          horizontalInset: 16,
                                          textDirection: textDirection,
                                        ),
                                        child: _lockedPlaceHint(
                                          _lockHintPlace!,
                                          lang,
                                          courseLocale,
                                        ),
                                      ),
                                    ),
                                  KeyedSubtree(
                                    key: ValueKey(_followEpoch),
                                    child: NocheFollow(
                                      key: const Key('speak-place-follow'),
                                      contentKey: selectedStop?.place.id ?? '',
                                      side: _placeFollowSide,
                                      distance: NocheMotion.tab,
                                      child: ListView(
                                        shrinkWrap: true,
                                        primary: false,
                                        physics:
                                            const NeverScrollableScrollPhysics(),
                                        padding: EdgeInsetsDirectional.zero,
                                        children: [
                                          if (featured != null)
                                            HablarNextCallCard(
                                              featured: featured,
                                              previewWords: snap
                                                  .previewWordsFor(
                                                    _placeWords[selectedStop
                                                        ?.place
                                                        .id],
                                                    language: lang,
                                                  ),
                                              lang: lang,
                                              courseLocale: courseLocale,
                                              callsEntitled: snap.callsEntitled,
                                              onShowLockedCallHint:
                                                  _showLockedCallHint,
                                            ),
                                          if (others.isNotEmpty)
                                            HablarOtherCallsGrid(
                                              others: others,
                                              lang: lang,
                                              courseLocale: courseLocale,
                                              onStartCall: _startCall,
                                              onShowLockedCallHint:
                                                  _showLockedCallHint,
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  if (_note != null)
                                    Padding(
                                      padding:
                                          const EdgeInsetsDirectional.fromSTEB(
                                            16,
                                            16,
                                            16,
                                            0,
                                          ),
                                      child: NocheCard(
                                        child: Text(
                                          _note!,
                                          style: NocheType.body.copyWith(
                                            color: NocheColors.label,
                                          ),
                                        ),
                                      ),
                                    ),
                                  if (voiceTest != null)
                                    Padding(
                                      padding:
                                          const EdgeInsetsDirectional.fromSTEB(
                                            16,
                                            16,
                                            16,
                                            0,
                                          ),
                                      child: NocheCard(
                                        onPressed: () =>
                                            s.nav.go(const VoiceTestRoute()),
                                        semanticLabel: voiceTest,
                                        child: Align(
                                          alignment:
                                              AlignmentDirectional.centerStart,
                                          child: Text(
                                            voiceTest,
                                            style: NocheType.rowTitle.copyWith(
                                              color: NocheColors.text,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  const SizedBox(height: 16),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (showFooterBlock)
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: Align(
                          alignment: AlignmentDirectional.bottomCenter,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (_lockedCallHint != null) ...[
                                HablarLockedCallHintBanner(
                                  hint: _lockedCallHint!,
                                  courseLocale: courseLocale,
                                  secondaryAnimation: secondaryAnimation,
                                  motion: motion,
                                  bottomPadding:
                                      (!footerIsLockedStatus && footer != null)
                                      ? 0
                                      : hablarFooterBottomGap,
                                ),
                                if (!footerIsLockedStatus) ?footer,
                              ] else
                                ?footer,
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return body;
  }
}

/// Positions the locked-place popover centered under [anchorX] and clamped
/// inside [horizontalInset] margins.
class _AnchoredHintLayoutDelegate extends SingleChildLayoutDelegate {
  const _AnchoredHintLayoutDelegate({
    required this.anchorX,
    required this.horizontalInset,
    required this.textDirection,
  });

  final double? anchorX;
  final double horizontalInset;
  final TextDirection textDirection;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final maxWidth = (constraints.maxWidth - 2 * horizontalInset).clamp(
      0.0,
      double.infinity,
    );
    return BoxConstraints(
      minWidth: 0,
      maxWidth: maxWidth,
      minHeight: 0,
      maxHeight: constraints.maxHeight,
    );
  }

  @override
  Size getSize(BoxConstraints constraints) => Size(constraints.maxWidth, 40.0);

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final minX = horizontalInset;
    final maxX = (size.width - horizontalInset - childSize.width).clamp(
      minX,
      double.infinity,
    );
    final targetX = anchorX != null
        ? anchorX! - childSize.width / 2
        : (textDirection == TextDirection.rtl ? maxX : minX);
    return Offset(targetX.clamp(minX, maxX), 0);
  }

  @override
  bool shouldRelayout(_AnchoredHintLayoutDelegate oldDelegate) =>
      anchorX != oldDelegate.anchorX ||
      horizontalInset != oldDelegate.horizontalInset ||
      textDirection != oldDelegate.textDirection;
}
