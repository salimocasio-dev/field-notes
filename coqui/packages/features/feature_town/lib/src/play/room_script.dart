import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/play/room_views.dart';

/// What kind of thing a touch area stands for.
enum RoomTargetKind { prop, chair, door }

/// Highlight ids that name a screen part rather than a touch area.
abstract final class RoomHighlight {
  /// The hand badge: the thing the kid holds.
  static const String heldItem = 'held_item';
}

/// What a touch area means to a room script.
final class RoomTarget {
  const RoomTarget(this.kind, this.id, {this.standSpotId});

  final RoomTargetKind kind;

  /// Prop id, chair (seat) id, or doorway id.
  final String id;

  /// Safe-spot id the kid walks to, when the touch area's own point will not do.
  final String? standSpotId;
}

/// Read-only world the script may look at.
final class RoomWorld {
  const RoomWorld({required this.pack, this.flags = const {}});

  final TownPack pack;

  /// `TownSave.worldFlags`, read-only.
  final Map<String, Object?> flags;
}

/// What a room script may ask its host to do.
abstract interface class RoomCtx {
  /// Queues the dialogue line named [lineKey]. [asksForAction] marks a line
  /// that asks the learner to do something, so the caption stays open.
  void say(String lineKey, {String? speakerId, bool asksForAction = false});

  /// Queues the single word [wordId].
  void sayWord(String wordId, {String? speakerId, bool asksForAction = false});

  /// Whether the pack has a quest line for [lineKey] in this room.
  bool hasLine(String lineKey);

  /// Reports that quest [questId] was just completed.
  void done(String questId);

  /// Walks the kid through doorway [doorwayId].
  void enterDoor(String doorwayId);

  /// Asks a prompt through the room's prompt controller. Until that controller
  /// exists the host answers null.
  Future<bool?> ask(String promptKey);

  RoomWorld get world;
}

/// The rules of one room, in plain Dart.
///
/// Handlers return true only for a real, successful change (pick up, put down,
/// pour, drink, open or close, sit, accepted give, refill, enter). Hints, word
/// taps, refusals, catches and no-ops return false. The getters are pure views.
abstract class RoomScript {
  String get roomId;
  String get companionId;

  void onEnter(RoomCtx c);
  bool onTapProp(RoomCtx c, String propId);
  bool onTapChair(RoomCtx c, String chairId);
  bool onTapNpc(RoomCtx c, String npcId);
  bool onTapDoor(RoomCtx c, String doorwayId);
  bool onTapSelf(RoomCtx c);
  bool onDrinkHeld(RoomCtx c);
  bool onPutDownHeld(RoomCtx c);
  void onIdle(RoomCtx c);

  /// The learner tapped the picture [itemId] on the quest sheet: the companion
  /// walks to its place and points. Returns true when it was handled.
  bool onPointAt(RoomCtx c, String itemId) => false;

  /// Revealed quests, in declared order.
  List<QuestCard> get quests;
  Map<String, NpcStageView> get npcs;
  HeldItemView? get heldItem;
  Set<String> get playerCosmetics;
  Map<String, String> get propStates;
  Set<String> get hiddenDoorwayIds;

  /// Surface prop id to the prop ids that rest on it, in tray order. A prop is
  /// on the surface when its [propStates] value is not `held`.
  Map<String, List<String>> get surfaceProps => const {};

  /// The ids of the surfaces and of the things that lie on them.
  Set<String> get surfacePropIds => {
    for (final e in surfaceProps.entries) ...[e.key, ...e.value],
  };

  /// Touch-area id to what it stands for.
  Map<String, RoomTarget> get targets;

  /// The target the companion is pointing at.
  String? get highlightTargetId;

  /// Seat id while the kid sits.
  String? get playerSeatId;

  /// A JSON-safe copy of everything the room remembers.
  Map<String, Object?> save();

  /// Replaces the room's memory with [data] from [save].
  void restore(Map<String, Object?> data);
}
