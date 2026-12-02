/// The level check on screen: nivel.html, built on Noche tokens and lesson parts. The session
/// (logic/level_check.dart) decides everything; this draws it and passes touches on.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_review/src/logic/lesson_base.dart';
import 'package:feature_review/src/logic/level_check.dart';
import 'package:feature_review/src/ui/block_layout.dart';
import 'package:feature_review/src/ui/host_wait.dart';
import 'package:feature_review/src/ui/lesson_parts.dart';
import 'package:feature_review/src/ui/noche_lesson_parts.dart';
import 'package:material_ui/material_ui.dart';

class LevelCheckScreen extends StatefulWidget {
  const LevelCheckScreen({
    super.key,
    required this.services,
    this.options = const LevelOptions(),
    this.captions = CaptionMode.during,
    this.wait,
  });

  final Services services;
  final LevelOptions options;
  final CaptionMode captions;

  /// The host's wait. Left out, a timer is used; tests and the dev entry give a virtual clock's.
  final Wait? wait;

  @override
  State<LevelCheckScreen> createState() => LevelCheckScreenState();
}

class LevelCheckScreenState extends State<LevelCheckScreen> {
  late final LevelCheckSession session;
  HostWait? _host;
  final Expando<Widget> _pictures = Expando<Widget>();

  Services get _s => widget.services;

  bool get _still => _s.reduceMotion || MediaQuery.disableAnimationsOf(context);

  @override
  void initState() {
    super.initState();
    final wait = widget.wait ?? (_host = HostWait()).call;
    session = LevelCheckSession(
      rng: _s.rng,
      clock: _s.clock,
      course: _s.course,
      progress: _s.progress,
      clips: _s.clips,
      wait: wait,
      captions: widget.captions,
      options: widget.options,
      warm: (refs) => unawaited(_s.pictures.warm(refs)),
    );
    session.prepare();
    session.addListener(_changed);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    session.removeListener(_changed);
    session.dispose();
    _host?.cancelAll();
    super.dispose();
  }

  void _start() {
    if (session.screen != LessonScreen.start) return;
    unawaited(_s.clips.unlock());
    unawaited(session.run());
  }

  /// The start disc pressed, for a dev entry or a test that cannot reach it by touch.
  Future<void> pressStart() async => _start();

  // `#close`: the page it was opened from (nivel.js has no SALIDA: origen())
  void _close() {
    session.leave();
    _s.nav.back();
  }

  void _toggleSound() => setState(() => _s.clips.muted = !_s.clips.muted);

  // `#next`: "To the map"
  void _toMap() {
    session.leave();
    _s.nav.go(const TabRoute('map'));
  }

  Widget _picture(LevelPanel p, CellRect r, double dpr) {
    final child = _pictures[p] ??= _s.pictures.of(
      p.ref,
      width: levelCellWidth,
      height: levelCellHeight,
      animated: true,
    );
    // Size the inner box to an integer art-pixel multiple `k` so RenderPixelView
    // fills it completely instead of painting only the top-left subset of its
    // box; FittedBox(fit: BoxFit.contain) then uniformly scales the
    // FilterQuality.none pixel art to fill the cell.
    final k = math.max(1, (r.width * dpr / levelCellWidth + 1e-6).floor());
    final innerW = levelCellWidth * k / dpr;
    final innerH = levelCellHeight * k / dpr;
    return SizedBox(
      width: r.width,
      height: r.height,
      child: ClipRect(
        child: FittedBox(
          fit: BoxFit.contain,
          child: SizedBox(width: innerW, height: innerH, child: child),
        ),
      ),
    );
  }

  Widget _choices(LessonBox box) {
    final s = session;
    final panels = s.panels!;
    return PictureBlock(
      fit: box.fitLevel(),
      cell: (context, k, r) => k >= panels.length
          ? const SizedBox.shrink()
          : OptionTouch(
              index: k,
              onTouch: s.touch,
              child: NochePictureChoice(
                ring: choiceRing(s.rings[k]),
                inside: true,
                child: _picture(panels[k], r, box.dpr),
              ),
            ),
    );
  }

  Widget _replayButton() {
    const room = NocheRoundSpeaker.size + 2 * NocheRoundSpeaker.pulse;
    return SizedBox(
      height: NocheRoundSpeaker.size,
      child: Center(
        child: OverflowBox(
          minWidth: 0,
          minHeight: 0,
          maxWidth: room,
          maxHeight: room,
          child: NocheRoundSpeaker(
            key: const Key('level-check-replay-button'),
            onTap: session.replay,
            playing: session.sentencePlaying,
            replayCount: session.replayCount,
            still: _still,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final box = LessonBox.of(context, constraints);
      final s = session;
      final start = s.screen == LessonScreen.start;
      final end = s.screen == LessonScreen.end;
      final showPictures = s.screen == LessonScreen.play && s.panels != null;
      return NocheLessonFrame(
        onClose: _close,
        onSound: _toggleSound,
        muted: _s.clips.muted,
        progress: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: nocheLessonColumnMax),
            child: NocheDashes.progress(
              count: s.barSegments,
              done: s.barLit,
              onLessonGround: true,
              gap: s.barSegments > 24 ? 1 : 4,
              semanticLabel: 'Progress: ${s.barLit} of ${s.barSegments}',
            ),
          ),
        ),
        picture: showPictures ? _choices(box) : null,
        caption: showPictures && s.caption.isNotEmpty ? s.caption : null,
        speaking: showPictures && s.sentencePlaying,
        language: _s.course.language,
        overlay: (start || end) && s.screenTitle.isNotEmpty
            ? LessonTextScreen(
                box: box,
                title: s.screenTitle,
                lines: s.screenLines,
              )
            : null,
        bottom: [
          if (start)
            Padding(
              padding: const EdgeInsetsDirectional.only(bottom: 16),
              child: NochePlayDisc(
                key: const Key('review-start-disc'),
                size: nocheLessonStartDisc,
                icon: NocheIcons.play,
                semanticLabel: 'Start',
                onPressed: _start,
              ),
            ),
          if (showPictures) _replayButton(),
          if (end)
            NochePrimaryButton(
              key: const Key('level-check-end-action'),
              label: ReviewStrings.toTheMap,
              onPressed: _toMap,
            ),
        ],
        startState: start,
      );
    },
  );
}
