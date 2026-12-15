import 'dart:async';

import 'package:feature_town/src/motion.dart';
import 'package:feature_town/src/room/room_screen_host.dart';
import 'package:feature_town/src/room/room_session.dart';
import 'package:flutter/scheduler.dart';

/// The room's title plate and the caption card: whether each shows, and when
/// the card folds into its replay chip and the chip goes away.
///
/// A line that asks the learner to do something stays open until a call on the
/// script changes the room. Any other line folds
/// by itself after [TownMotion.captionHold]. The chip then stays for
/// [TownMotion.captionChipDisplay]. The times are the same with reduced motion.
final class RoomTitleCaption {
  RoomTitleCaption(this.host, this.session, {this.onFold});

  final RoomScreenHost host;
  final RoomSession session;
  final VoidCallback? onFold;

  String? roomTitleText;
  bool roomTitleVisible = false;
  bool roomTitleMounted = false;
  Timer? _roomTitleTimer;

  /// The card is open.
  bool captionVisible = true;

  /// The card or its chip is on screen. With [captionVisible] false it is the
  /// chip.
  bool captionMounted = true;
  Timer? _foldTimer;
  Timer? _chipTimer;
  bool _frozen = false;
  int _lineSerial = 0;

  /// Raised each time a line opens the card.
  int get lineSerial => _lineSerial;

  /// Stops all pending changes.
  void cancelTimers() {
    _roomTitleTimer?.cancel();
    _foldTimer?.cancel();
    _chipTimer?.cancel();
  }

  /// Keeps the caption from folding on its own.
  void cancelCaptionFade() => _foldTimer?.cancel();

  void showRoomTitle(String title, {bool persistent = false}) {
    _roomTitleTimer?.cancel();
    roomTitleText = title;
    roomTitleVisible = title.isNotEmpty;
    roomTitleMounted = title.isNotEmpty;
    if (!roomTitleMounted) return;
    _roomTitleTimer = Timer(TownMotion.roomTitleDisplay, () {
      if (!host.mounted) return;
      host.update(() {
        roomTitleVisible = false;
        if (!persistent && host.services.reduceMotion) {
          roomTitleMounted = false;
        }
      });
    });
  }

  /// Whether the line on screen waits for the learner: it asks for an action,
  /// or a prompt is open.
  bool get holdsOpen =>
      session.captionAsksForAction || host.effectiveActivePrompt != null;

  /// Opens the card for a line that has just begun.
  void showCaption({bool scheduleFadeNow = false}) {
    _foldTimer?.cancel();
    _chipTimer?.cancel();
    _lineSerial++;
    captionVisible = true;
    captionMounted = true;
    scheduleCaptionAutoFade();
  }

  /// Starts the wait before the card folds. Nothing starts for a line that
  /// holds the card open or while a word bubble is open.
  void scheduleCaptionAutoFade() {
    _foldTimer?.cancel();
    if (_frozen || holdsOpen || !captionVisible) return;
    _foldTimer = Timer(TownMotion.captionHold(_wordCount()), _fold);
  }

  /// The learner opened a word bubble: the card stays until it closes.
  void freezeFold() {
    _frozen = true;
    _foldTimer?.cancel();
  }

  /// The word bubble closed: the card gets a little longer.
  void resumeFold() {
    if (!_frozen) return;
    _frozen = false;
    _foldTimer?.cancel();
    if (!captionVisible || holdsOpen) return;
    _foldTimer = Timer(TownMotion.captionResumeExtra, _fold);
  }

  /// A call on the room's script changed it: the line the call began from
  /// folds, unless a newer line has opened since.
  void noteStateChange(int serialBefore) {
    if (_lineSerial == serialBefore) _foldHeld();
  }

  void clearCaption() {
    _foldTimer?.cancel();
    _chipTimer?.cancel();
    captionVisible = false;
    captionMounted = false;
    _frozen = false;
    session.clearCaption();
  }

  /// Missing the target does not dismiss the instruction.
  void noteStageTap() {
    if (!session.captionAsksForAction) _foldHeld();
  }

  /// The chip was tapped: the card opens again.
  void reopen() {
    if (!captionMounted) return;
    _chipTimer?.cancel();
    host.update(() => captionVisible = true);
    scheduleCaptionAutoFade();
  }

  void _foldHeld() {
    if (captionVisible && captionMounted && holdsOpen) _fold();
  }

  void _fold() {
    if (!host.mounted || !captionVisible) return;
    _foldTimer?.cancel();
    onFold?.call();
    host.update(() => captionVisible = false);
    _chipTimer?.cancel();
    _chipTimer = Timer(TownMotion.captionChipDisplay, () {
      if (!host.mounted) return;
      host.update(() => captionMounted = false);
    });
  }

  int _wordCount() {
    final text =
        session.speechFeedbackText ??
        host.effectiveActivePrompt?.text ??
        session.dialogueText ??
        session.companionPokeText ??
        session.freeTapLabel ??
        session.lockedInteractionHint ??
        '';
    return text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
  }

  void handleRoomTitleFadeEnd() {
    if (!host.mounted || roomTitleVisible || !roomTitleMounted) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (!host.mounted || roomTitleVisible || !roomTitleMounted) return;
        host.update(() => roomTitleMounted = false);
      });
      return;
    }
    host.update(() => roomTitleMounted = false);
  }
}
