import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/town_frame.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_town/src/play/room_script.dart';
import 'package:feature_town/src/play/room_script_host.dart';
import 'package:feature_town/src/room/room_audio_channel.dart';
import 'package:feature_town/src/room/room_prompt_controller.dart';
import 'package:feature_town/src/room/room_screen_host.dart';
import 'package:feature_town/src/room/room_screen_parts.dart';
import 'package:feature_town/src/rooms/town_room_3d.dart';
import 'package:feature_town/src/town_room_visuals.dart';

/// The room screen as its controllers see it: answered from the screen's
/// [parts], plus the few things only the screen's State can do.
final class RoomScreenHostAdapter implements RoomScreenHost {
  RoomScreenHostAdapter({
    required this.servicesOf,
    required this.isMounted,
    required this.rebuild,
    required this.speechTimeoutOf,
    required this.idleNudgeDelayOf,
    required this.onOpenMapOf,
    required this.onOpenClosetOf,
    required this.openQuestSheet,
    required this.onRecordPlayActivity,
    required this.onFlushPlayTime,
    required this.onSyncPlayTimeVisibility,
  });

  final Services Function() servicesOf;
  final bool Function() isMounted;
  final void Function(void Function() change) rebuild;
  final Duration Function() speechTimeoutOf;
  final Duration Function() idleNudgeDelayOf;
  final void Function()? Function() onOpenMapOf;
  final void Function()? Function() onOpenClosetOf;
  final Future<void> Function(RoomScriptHost roomHost, TownPack pack)
  openQuestSheet;
  final void Function() onRecordPlayActivity;
  final void Function() onFlushPlayTime;
  final void Function() onSyncPlayTimeVisibility;

  /// Set by the screen as soon as the parts exist.
  late final RoomScreenParts parts;

  @override
  Services get services => servicesOf();
  @override
  bool get mounted => isMounted();
  @override
  Duration get speechTimeout => speechTimeoutOf();
  @override
  TownSnapshot? get snapshot => parts.visit.snapshot;
  @override
  set snapshot(TownSnapshot? next) => parts.visit.snapshot = next;
  @override
  RoomPromptController get prompts => parts.prompts;
  @override
  RoomAudioChannel get audio => parts.voice.audio;
  @override
  List<TownTouchArea> get roomTouchAreas =>
      parts.loader.bundle?.layout.touchAreas ?? const <TownTouchArea>[];
  @override
  Set<String> get lockedTouchAreaIds => parts.visit.lockedTouchAreaIds;
  @override
  void update(void Function() change) => rebuild(change);
  @override
  void render({bool notifyPaint = true}) =>
      parts.renderer.render(notifyPaint: notifyPaint);
  @override
  void showCaption({bool scheduleFadeNow = false}) =>
      parts.titles.showCaption(scheduleFadeNow: scheduleFadeNow);
  @override
  void sayClip(
    String? id, {
    String? fallbackClipId,
    String? fallbackText,
    bool replay = false,
  }) => parts.voice.sayClip(
    id,
    fallbackClipId: fallbackClipId,
    fallbackText: fallbackText,
    replay: replay,
  );
  @override
  Duration get idleNudgeDelay => idleNudgeDelayOf();
  @override
  RoomScriptHost? get roomHost => parts.session.roomHost;
  @override
  bool get hasActiveScript => parts.session.hasActiveScript;
  @override
  RoomScript? get activeScript => parts.session.activeScript;
  @override
  TownRoomVisualBundle? get currentVisualBundle => parts.loader.bundle;
  @override
  bool get isA1KidMode => parts.companion.isA1KidMode;
  @override
  String? get activeCompanionId => parts.companion.activeCompanionId;
  @override
  TownActivePrompt? get effectiveActivePrompt =>
      parts.companion.effectiveActivePrompt;
  @override
  bool get isSleepTransitionActive => parts.session.sleepTransitionActive;
  @override
  bool get isItemsDrawerOpen => parts.session.itemsDrawerOpen;
  @override
  TownPlan? get activeArrivalPlan => parts.session.activeArrivalPlan;
  @override
  String? get loadedRoomKey => parts.loader.loadedRoomKey;
  @override
  Set<String> get unlockedStages => parts.visit.unlockedStages;
  @override
  Map<String, Object?> get worldFlags =>
      parts.session.cachedSave?.worldFlags ?? const {};
  @override
  TownLifeStage resolvedLifeStage() => parts.companion.resolvedLifeStage();
  @override
  TownNpc? activeCompanionNpc(TownPack pack) =>
      parts.companion.activeCompanionNpc(pack);
  @override
  void refreshA1UnlockCache() => parts.visit.refreshA1UnlockCache();
  @override
  void syncCompanionToRoomPlay(TownRoomVisualBundle bundle) =>
      parts.bridge.syncCompanionToRoomPlay(bundle);
  @override
  void leadCompanionToTarget({
    required TownRoomVisualBundle bundle,
    String? targetItemId,
    String? targetDoorwayId,
  }) => parts.companion.leadCompanionToTarget(
    bundle: bundle,
    targetItemId: targetItemId,
    targetDoorwayId: targetDoorwayId,
  );
  @override
  void scheduleCaptionAutoFade() => parts.titles.scheduleCaptionAutoFade();
  @override
  void cancelCaptionFade() => parts.titles.cancelCaptionFade();
  @override
  void syncRoomAndRender({required bool notifyPaint}) =>
      parts.visit.syncRoomAndRender(notifyPaint: notifyPaint);
  @override
  TownRoomLayout? resolveRoomLayout(TownSnapshot? snapshot, TownPack? pack) =>
      parts.visit.resolveRoomLayout(snapshot, pack);
  @override
  bool isHomeBuilding(TownSnapshot snapshot, TownPack pack) =>
      parts.visit.isHomeBuilding(snapshot, pack);
  @override
  void Function()? get onOpenMap => onOpenMapOf();
  @override
  void Function()? get onOpenCloset => onOpenClosetOf();
  @override
  Future<void> showQuestSheet(RoomScriptHost roomHost, TownPack pack) =>
      openQuestSheet(roomHost, pack);
  @override
  StoryFrame get currentFrame => parts.renderer.frame;
  @override
  List<int> get currentCamera => List.unmodifiable(parts.renderer.cam);
  @override
  TownRoomCorner get activeRoomCorner => parts.camera.corner;
  @override
  Map<String, TownDrawnFigure> get npcDrawn => parts.renderer.npcDrawn;
  @override
  Map<String, TownPicRect> get npcHitRects => parts.renderer.npcHitRects;
  @override
  bool get isCompanionWalking => parts.npc.target != null;
  @override
  void notifyActivitySettled() => parts.idleNudge.onActivitySettled();
  @override
  void recordPlayActivity() => onRecordPlayActivity();
  @override
  void flushPlayTime() => onFlushPlayTime();
  @override
  void syncPlayTimeVisibility() => onSyncPlayTimeVisibility();
}
