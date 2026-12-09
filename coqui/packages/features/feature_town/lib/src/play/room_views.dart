/// One quest as the quest sheet shows it.
final class QuestCard {
  const QuestCard({
    required this.id,
    required this.labelKey,
    this.iconItemIds = const [],
    required this.isDone,
    this.isCheeky = false,
    required this.stepsDone,
    required this.stepsTotal,
    this.provesWordIds = const [],
  });

  final String id;

  /// A pack sign key: the quest sentence is `pack.signs[labelKey]`.
  final String labelKey;
  final List<String> iconItemIds;
  final bool isDone;
  final bool isCheeky;
  final int stepsDone;
  final int stepsTotal;

  /// Words marked as met when the quest is done.
  final List<String> provesWordIds;
}

/// How one NPC stands on the stage right now.
final class NpcStageView {
  const NpcStageView({
    required this.npcId,
    this.visible = true,
    this.location,
    this.spotId,
    this.seatId,
    this.pose = 'idle',
    this.backTurned = false,
    this.showsMusicNote = false,
    this.wants,
    this.wantMet = false,
  });

  final String npcId;
  final bool visible;

  /// Guest location (`inside`, `at_window`, `porch`, `holding_door`); null for
  /// the companion.
  final String? location;

  /// Safe-spot id where the NPC stands.
  final String? spotId;

  /// 3D seat id while the NPC sits.
  final String? seatId;

  /// `idle`, `kneeling_point`, `laughing` or `scolding_warm`.
  final String pose;
  final bool backTurned;
  final bool showsMusicNote;

  /// Prop id the NPC is waiting for.
  final String? wants;

  /// Whether what the kid holds is in a state this NPC accepts right now
  /// (the bubble turns gold).
  final bool wantMet;
}

/// The thing in the kid's hand.
final class HeldItemView {
  const HeldItemView({
    required this.id,
    required this.itemId,
    this.liquidId,
    this.poursLeft,
    this.maxPours,
    this.canDrink = false,
  });

  final String id;
  final String itemId;
  final String? liquidId;
  final int? poursLeft;
  final int? maxPours;
  final bool canDrink;
}

/// One line for the audio channel.
final class RoomLine {
  const RoomLine({
    this.speakerId,
    this.lineKey,
    this.wordId,
    this.text,
    this.clipId,
    this.provesWordIds = const [],
    this.asksForAction = false,
  });

  final String? speakerId;

  /// Set when the line is a dialogue rule.
  final String? lineKey;

  /// Set when the line is a single word.
  final String? wordId;
  final String? text;
  final String? clipId;

  /// Words the audio channel marks as met when the line starts.
  final List<String> provesWordIds;

  /// The line asks the learner to do something.
  final bool asksForAction;
}
