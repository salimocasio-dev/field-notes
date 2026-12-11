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
    this.iconOnly = false,
  });

  final String id;

  /// A pack sign key: the quest sentence is `pack.signs[labelKey]`.
  final String labelKey;
  final List<String> iconItemIds;
  final bool isDone;
  final bool isCheeky;
  final int stepsDone;
  final int stepsTotal;
  final bool iconOnly;
}

/// The single active wordless need icon floating above a stage target.
enum RoomNeedIcon {
  talk,
  thirstWater,
  thirstJuice,
  thirstGrey,
  hungry,
  tired,
  messy,
}

/// Which stage actor/prop shows [icon] right now (`'player'`, NPC id, plant id,
/// or prop id).
final class RoomNeedCue {
  const RoomNeedCue({required this.targetId, required this.icon});

  final String targetId;
  final RoomNeedIcon icon;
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
    this.pointTargetId,
    this.heldItemId,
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

  /// `idle`, `pointing`, `kneeling_point`, `laughing`, `waving`, or
  /// `scolding_warm`.
  final String pose;

  /// Prop, doorway, or actor id this NPC points toward when [pose] is
  /// `pointing` or `kneeling_point`.
  final String? pointTargetId;

  /// Optional item id currently held/offered in this NPC's outstretched hand.
  final String? heldItemId;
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
    bool? canConsume,
  }) : canConsume = canConsume ?? canDrink;

  final String id;
  final String itemId;
  final String? liquidId;
  final int? poursLeft;
  final int? maxPours;
  final bool canDrink;
  final bool canConsume;
}

/// One bubble option shown during a scripted speech turn or quiet mode check.
final class RoomSpeechBubbleOption {
  const RoomSpeechBubbleOption({
    required this.id,
    required this.itemId,
    this.npcId,
    required this.isCorrect,
  });

  final String id;
  final String itemId;

  /// Optional NPC id when the bubble represents a person (e.g. `'mama'`).
  final String? npcId;
  final bool isCorrect;
}

/// Scripted speech turn prompt state exposed to the room subtitle bar.
final class RoomSpeechPromptView {
  const RoomSpeechPromptView({
    required this.id,
    required this.targetWordId,
    required this.isCheck,
    required this.bubbleChoices,
    this.showBubblesNow = false,
    this.pulseMicLarger = false,
    this.isMicRevealTutorial = false,
    this.highlightSyllables = false,
    this.showEmptyKidMicBubble = false,
  });

  final String id;
  final String targetWordId;
  final bool isCheck;
  final List<RoomSpeechBubbleOption> bubbleChoices;
  final bool showBubblesNow;
  final bool pulseMicLarger;
  final bool isMicRevealTutorial;
  final bool highlightSyllables;
  final bool showEmptyKidMicBubble;
}

/// One line for the audio channel.
final class RoomLine {
  const RoomLine({
    this.speakerId,
    this.lineKey,
    this.text,
    this.clipId,
    this.highlightWordIds = const [],
    this.asksForAction = false,
    this.recordOnComplete = true,
  });

  final String? speakerId;

  /// Set when the line is a dialogue rule.
  final String? lineKey;
  final String? text;
  final String? clipId;

  /// Words visually highlighted in the caption (never marks SRS progress).
  final List<String> highlightWordIds;

  /// The line asks the learner to do something.
  final bool asksForAction;

  /// Whether completing this line may fire SRS writes (false on audio-only
  /// hint/walk-away replays).
  final bool recordOnComplete;
}
