import 'dart:async';

import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_town/src/motion.dart';
import 'package:feature_town/src/play/first_quest_tip.dart';
import 'package:feature_town/src/play/room_views.dart';
import 'package:feature_town/src/room/first_quest_card.dart';
import 'package:feature_town/src/room/first_quest_tips.dart';
import 'package:feature_town/src/room/room_screen_parts.dart';
import 'package:feature_town/src/room/room_stage_view.dart';
import 'package:feature_town/src/town_npc_poses.dart';
import 'package:feature_town/src/town_room_art.dart';
import 'package:material_ui/material_ui.dart';

class FirstQuestOverlay extends StatefulWidget {
  const FirstQuestOverlay({
    super.key,
    required this.parts,
    required this.geometry,
  });

  final RoomScreenParts parts;
  final RoomStageGeometry geometry;

  @override
  State<FirstQuestOverlay> createState() => _FirstQuestOverlayState();
}

class _FirstQuestOverlayState extends State<FirstQuestOverlay> {
  RoomScreenParts get parts => widget.parts;
  late final FirstQuestTips tips = parts.session.tips!;
  Timer? _delay, _greeting, _note;
  Duration _untilGreeting = TownMotion.idleNudgeDelay;
  Duration _untilTip = TownMotion.greetingTipDelay;
  int? _started;
  bool _ready = false;
  Rect? _ring, _subtitle, _hand;

  @override
  void initState() {
    super.initState();
    tips.restartIdle = _restart;
  }

  @override
  void dispose() {
    _delay?.cancel();
    _greeting?.cancel();
    _note?.cancel();
    if (tips.restartIdle == _restart) tips.restartIdle = null;
    super.dispose();
  }

  void _restart() {
    if (!tips.awaitingGreeting || _started == null) return;
    _pause();
    _untilGreeting = TownMotion.idleNudgeDelay;
    _resume();
  }

  void _pause() {
    if (_started == null) return;
    final ms = parts.host.services.clock.nowMs() - _started!;
    final elapsed = Duration(milliseconds: ms); // non-motion
    _untilGreeting -= elapsed;
    _untilTip -= elapsed;
    _started = null;
    _delay?.cancel();
    _greeting?.cancel();
  }

  void _resume() {
    if (_started != null) return;
    _started = parts.host.services.clock.nowMs();
    if (!_ready) _delay = Timer(_untilTip, () => setState(() => _ready = true));
    _greeting = Timer(_untilGreeting, () {
      if (!tips.awaitingGreeting ||
          _blocked ||
          parts.session.activeScript?.activeNeedCue == null) {
        return;
      }
      // Same guarded script entry as a tap, without dispatching a learner
      // action, recording a tap, or escalating the native idle nudge.
      parts.bridge.actInRoom((h) => h.tapNpc(h.script.companionId));
    });
  }

  bool get _blocked {
    final s = parts.session;
    return tips.sheetOpen ||
        s.floorPlanOpen ||
        s.itemsDrawerOpen ||
        s.sleepTransitionActive ||
        s.replayStarting ||
        s.capturing ||
        parts.wordMeaning.selectedWordMeaning != null ||
        parts.tray.openSurfaceId != null ||
        parts.host.audio.isBusy ||
        s.activeScript?.hasChoiceDock == true ||
        parts.host.effectiveActivePrompt != null;
  }

  void _skip() {
    setState(() {
      tips.setEnabled(false);
      _note?.cancel();
      _note = Timer(
        TownMotion.tipsOffDisplay,
        () => setState(() => _note = null),
      );
    });
  }

  /// Measure the actual HUD after layout. The caption wraps and the speaking
  /// row changes height with the device and the learner's text scale.
  void _measure() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final root = context.findRenderObject() as RenderBox;
      Rect? bounds(GlobalKey key) {
        final box = key.currentContext?.findRenderObject() as RenderBox?;
        if (box == null || !box.hasSize || box.size.isEmpty) return null;
        return root.globalToLocal(box.localToGlobal(Offset.zero)) & box.size;
      }

      final ring = bounds(parts.ringAnchor);
      final subtitle = bounds(parts.subtitleAnchor);
      final hand = bounds(parts.handAnchor);
      if (ring == _ring && subtitle == _subtitle && hand == _hand) return;
      setState(() {
        _ring = ring;
        _subtitle = subtitle;
        _hand = hand;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final visible =
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.isCurrentOf(context) ?? true);
    final s = parts.session;
    if (tips.awaitingGreeting &&
        visible &&
        !_blocked &&
        s.activeScript?.activeNeedCue != null) {
      _resume();
    } else {
      _pause();
    }
    if (!visible || _blocked || (_note == null && tips.candidate == null)) {
      tips.display(null);
      return const SizedBox.expand();
    }
    _measure();
    return ListenableBuilder(
      listenable: parts.renderer.repaint,
      builder: (context, _) {
        final note = _note != null && !tips.enabled;
        final tip = tips.candidate;
        final card = visible && !_blocked && (note || tip != null)
            ? _place(context, note ? null : tip)
            : null;
        tips.display(card == null || note ? null : tip);
        // Tips are placed in screen coordinates measured left to right,
        // like the stage, so RTL packs must not mirror them.
        return Directionality(
          textDirection: TextDirection.ltr,
          child: Stack(clipBehavior: Clip.none, children: [?card]),
        );
      },
    );
  }

  Widget? _place(BuildContext context, FirstQuestTip? tip) {
    final s = parts.session;
    final script = s.activeScript;
    final room = s.roomHost;
    final bundle = parts.loader.bundle;
    if (room == null ||
        script == null ||
        bundle == null ||
        script.roomId != bundle.layout.id) {
      return null;
    }
    final renderer = parts.renderer;
    final g = widget.geometry;
    final cam = renderer.cam;
    final sx = g.displayW / cam[2], sy = g.displayH / cam[3];
    Rect? project(TownPicRect? r) => r == null
        ? null
        : Rect.fromLTWH(
            (g.availW - g.displayW) / 2 + (r.x - cam[0]) * sx,
            (g.availH - g.displayH) / 2 + (r.y - cam[1]) * sy,
            r.w * sx,
            r.h * sy,
          );
    final badge = project(renderer.needBadge);
    final viewport = Rect.fromLTWH(
      6,
      g.padTop + 4,
      g.availW - 12,
      g.availH - g.padTop - 10,
    );
    final stage = Rect.fromLTRB(
      viewport.left,
      g.padTop + 60,
      viewport.right,
      _subtitle?.top ?? viewport.bottom,
    );
    final mic = script.speechPrompt;
    if (tip != null && mic != null && tip != FirstQuestTip.microphone) {
      return null;
    }
    Rect? litProp() {
      final id = script.highlightTargetId;
      if (id == null) return null;
      return project(
        bundle.projectedRectForItemOrTouchArea(
          id,
          corner: parts.camera.corner,
          block: parts.visit.snapshot!.timeBlock,
        ),
      );
    }

    Rect? liveProp(String id) {
      final scene = bundle.scene3d;
      return project(
        TownNpcPoses.rect3d(
          scene,
          scene.bakeFor(parts.visit.snapshot!.timeBlock, parts.camera.corner),
          id,
          propStates: script.propStates,
        ),
      );
    }

    String? nameOf(String? id) =>
        room.pack.npcs[id]?.name.split(' (').first.trim();
    String? name = '';
    Rect? target, lit;
    switch (tip) {
      case FirstQuestTip.greeting:
        if (!_ready || badge == null || !stage.contains(badge.center)) {
          return null;
        }
        name = nameOf(script.companionId);
        target = project(renderer.npcHitRects[script.companionId]);
      case FirstQuestTip.microphone:
        if (mic?.isMicRevealTutorial != true ||
            !room.speaksInStories ||
            !room.isSpeechAvailable ||
            s.quietMode ||
            parts.host.audio.playingOrLoading ||
            s.micState != NocheMicState.ready) {
          return null;
        }
        name = nameOf(script.companionId);
        target = _subtitle?.shift(const Offset(-28, 0));
      case FirstQuestTip.word || FirstQuestTip.wordRetry:
        if (!parts.titles.captionVisible ||
            !parts.titles.captionMounted ||
            s.replayLine?.line.lineKey != tip!.line) {
          return null;
        }
        target = _subtitle;
        if (target != null && tip == FirstQuestTip.word) {
          target = target.shift(Offset(-target.width * 0.18, 0));
        }
      case FirstQuestTip.need:
        final glass = litProp();
        if (glass == null || !stage.contains(glass.center)) return null;
        lit = glass;
        name = nameOf(script.activeNeedCue?.targetId);
        target = badge;
      case FirstQuestTip.ownNeed:
        if (script.highlightTargetId != null || script.activeNeedCue == null) {
          return null;
        }
        target = badge;
      case FirstQuestTip.useHeld:
        if (script.heldItem?.canConsume != true) return null;
        target = _hand;
      case FirstQuestTip.cleanup:
        final cue = script.activeNeedCue;
        final id = script.highlightTargetId;
        if (cue?.icon != RoomNeedIcon.messy ||
            id == null ||
            cue!.targetId != id) {
          return null;
        }
        lit = liveProp(id);
        if (lit == null || !stage.contains(lit.center)) return null;
        target = badge;
      case FirstQuestTip.bed:
        target = litProp();
      case FirstQuestTip.ring:
        if (s.questJustDone != null) return null;
        target = _ring;
      case null:
        target = _ring;
    }
    if (target == null || name == null || !viewport.contains(target.center)) {
      return null;
    }
    if (tip == FirstQuestTip.need ||
        tip == FirstQuestTip.cleanup ||
        tip == FirstQuestTip.ownNeed ||
        tip == FirstQuestTip.greeting ||
        tip == FirstQuestTip.bed) {
      if (!stage.contains(target.center)) return null;
    }
    return FirstQuestCard.place(
      context: context,
      tip: tip,
      name: name,
      target: target,
      viewport: tip == null ? viewport : stage,
      avoid: [
        ?badge,
        ?lit,
        if (tip == FirstQuestTip.ownNeed ||
            tip == FirstQuestTip.greeting ||
            tip == FirstQuestTip.useHeld ||
            tip == FirstQuestTip.cleanup) ...[
          ?project(renderer.playerHitRect),
          for (final actor in renderer.npcHitRects.values) ?project(actor),
        ],
      ],
      skip: _skip,
      close: () => setState(tips.dismiss),
    );
  }
}
