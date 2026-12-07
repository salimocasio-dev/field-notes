import 'package:feature_town/src/quests/town_state_condition.dart';

export 'package:feature_town/src/quests/town_state_condition.dart';

/// Universal player verbs in a Town room-play sandbox.
enum TownPlayVerb {
  take,
  put,
  give,
  useFixture,
  pour,
  drink,
  tapMama,
  enterDoorway,
}

/// Visual and behavioral kind of a room fixture.
enum TownFixtureKind { door, shutters, plant, chair, generic }

/// Outcome of an explicit NPC give rule when the kid hands over a held thing.
enum TownGiveOutcome { accept, refuse, refill }

/// Current accompaniment mode of the A1 companion (Mamá) inside the room.
enum TownMamaMode { withYou, busy }

/// Domain events emitted by [TownRoomPlayController] during room-play actions.
enum TownRoomPlayEventKind {
  roomEntered,
  firstPickup,
  tookThing,
  putThing,
  gaveAccepted,
  gaveRefused,
  gaveRefilled,
  usedFixture,
  pouredIntoThing,
  pouredOnFixture,
  pourDry,
  drankLiquid,
  bottleSplashed,
  troubleCaught,
  troubleMissed,
  troubleGiveUp,
  mamaDiscoveredTrouble,
  mamaModeChanged,
  mamaHintPointed,
  mamaHintLaughed,
  mamaSteppedInHelp,
  questRevealed,
  questCompleted,
  doorwayUnlocked,
  doorwayBlocked,
  doorwayEntered,
}

/// Result status returned by every player action on [TownRoomPlayController].
enum TownPlayActionOutcome {
  succeeded,
  caughtByMama,
  gaveUpByMama,
  refused,
  refilled,
  splashed,
  bottleEmpty,
  glassEmpty,
  handsEmpty,
  handsFull,
  alreadyHoldingItem,
  targetAlreadyFull,
  invalidTarget,
  surfaceFull,
  doorwayBlocked,
  unavailable,
}

const Object _unset = Object();

/// Static definition of an interactive prop/item inside a room-play script.
final class TownRoomThingSpec {
  const TownRoomThingSpec({
    required this.id,
    required this.itemId,
    this.carryable = true,
    this.initialSurfaceId,
    this.initialVisible = true,
    this.maxPours,
    int? initialPoursLeft,
    this.pourLiquidId,
    this.canReceiveLiquid = false,
    this.drinkable = false,
    this.initialLiquidId,
    this.drinkCosmeticByLiquid = const <String, String>{},
    this.ownerNpcId,
    this.firstPickupLineKey,
    this.provesWordIds = const <String>[],
    this.persistent = false,
  }) : initialPoursLeft = initialPoursLeft ?? maxPours ?? 0;

  final String id;
  final String itemId;
  final bool carryable;
  final String? initialSurfaceId;
  final bool initialVisible;
  final int? maxPours;
  final int initialPoursLeft;
  final String? pourLiquidId;
  final bool canReceiveLiquid;
  final bool drinkable;
  final String? initialLiquidId;
  final Map<String, String> drinkCosmeticByLiquid;
  final String? ownerNpcId;
  final String? firstPickupLineKey;
  final List<String> provesWordIds;
  final bool persistent;
}

/// Mutable-equivalent immutable state snapshot of a [TownRoomThingSpec].
final class TownRoomThingState {
  const TownRoomThingState({
    required this.id,
    required this.itemId,
    required this.visible,
    required this.surfaceId,
    required this.isHeld,
    required this.poursLeft,
    required this.maxPours,
    required this.liquidId,
  });

  final String id;
  final String itemId;
  final bool visible;
  final String? surfaceId;
  final bool isHeld;
  final int poursLeft;
  final int? maxPours;
  final String? liquidId;

  TownRoomThingState copyWith({
    bool? visible,
    Object? surfaceId = _unset,
    bool? isHeld,
    int? poursLeft,
    Object? maxPours = _unset,
    Object? liquidId = _unset,
  }) => TownRoomThingState(
    id: id,
    itemId: itemId,
    visible: visible ?? this.visible,
    surfaceId: identical(surfaceId, _unset)
        ? this.surfaceId
        : surfaceId as String?,
    isHeld: isHeld ?? this.isHeld,
    poursLeft: poursLeft ?? this.poursLeft,
    maxPours: identical(maxPours, _unset) ? this.maxPours : maxPours as int?,
    liquidId: identical(liquidId, _unset) ? this.liquidId : liquidId as String?,
  );

  @override
  bool operator ==(Object other) =>
      other is TownRoomThingState &&
      other.id == id &&
      other.itemId == itemId &&
      other.visible == visible &&
      other.surfaceId == surfaceId &&
      other.isHeld == isHeld &&
      other.poursLeft == poursLeft &&
      other.maxPours == maxPours &&
      other.liquidId == liquidId;

  @override
  int get hashCode => Object.hash(
    TownRoomThingState,
    id,
    itemId,
    visible,
    surfaceId,
    isHeld,
    poursLeft,
    maxPours,
    liquidId,
  );
}

/// What a bound touch area acts on in a room-play script.
enum TownRoomTouchKind { thing, fixture, surface }

/// Binds one touch area id to a thing, fixture, or surface of the script.
final class TownRoomTouchBinding {
  const TownRoomTouchBinding({
    required this.kind,
    required this.targetId,
    this.standSpotId,
  });

  final TownRoomTouchKind kind;
  final String targetId;

  /// Spot the kid walks to when the touch area itself has no stand spot.
  final String? standSpotId;
}

/// Static definition of an in-room fixture (door, shutters, plant, chair).
final class TownRoomFixtureSpec {
  const TownRoomFixtureSpec({
    required this.id,
    required this.itemId,
    this.kind = TownFixtureKind.generic,
    required this.initialState,
    this.toggleStates = const <String>[],
    this.acceptsPour = false,
    this.pouredState,
    this.acceptedPourLiquids = const <String>{},
    this.canSit = false,
    this.persistent = false,
    this.initiallyLocked = false,
    this.lockedUseState,
    this.provesWordIds = const <String>[],
  });

  final String id;
  final String itemId;
  final TownFixtureKind kind;
  final String initialState;
  final List<String> toggleStates;
  final bool acceptsPour;
  final String? pouredState;
  final Set<String> acceptedPourLiquids;
  final bool canSit;
  final bool persistent;
  final bool initiallyLocked;
  final String? lockedUseState;
  final List<String> provesWordIds;
}

/// Immutable state snapshot of a [TownRoomFixtureSpec].
final class TownRoomFixtureState {
  const TownRoomFixtureState({
    required this.id,
    required this.itemId,
    required this.kind,
    required this.state,
    required this.locked,
  });

  final String id;
  final String itemId;
  final TownFixtureKind kind;
  final String state;
  final bool locked;

  TownRoomFixtureState copyWith({String? state, bool? locked}) =>
      TownRoomFixtureState(
        id: id,
        itemId: itemId,
        kind: kind,
        state: state ?? this.state,
        locked: locked ?? this.locked,
      );

  @override
  bool operator ==(Object other) =>
      other is TownRoomFixtureState &&
      other.id == id &&
      other.itemId == itemId &&
      other.kind == kind &&
      other.state == state &&
      other.locked == locked;

  @override
  int get hashCode =>
      Object.hash(TownRoomFixtureState, id, itemId, kind, state, locked);
}

/// Static definition of a placement surface (table, counter, tray, floor).
final class TownRoomSurfaceSpec {
  const TownRoomSurfaceSpec({
    required this.id,
    required this.itemId,
    this.capacity = 4,
    this.allowedThingIds = const <String>{},
  });

  final String id;
  final String itemId;
  final int capacity;
  final Set<String> allowedThingIds;
}

/// Static definition of a non-companion NPC appearing in or outside a room.
final class TownRoomGuestSpec {
  const TownRoomGuestSpec({
    required this.npcId,
    required this.initialLocation,
    this.initialVisible = false,
    this.spotId,
    this.refillableThingIds = const <String>{},
    this.refillAllowedLocations = const <String>{},
  });

  final String npcId;
  final String initialLocation;
  final bool initialVisible;
  final String? spotId;
  final Set<String> refillableThingIds;
  final Set<String> refillAllowedLocations;
}

/// Immutable state snapshot of a [TownRoomGuestSpec].
final class TownRoomGuestState {
  const TownRoomGuestState({
    required this.npcId,
    required this.location,
    required this.visible,
    this.spotId,
    this.pose = 'idle',
  });

  final String npcId;
  final String location;
  final bool visible;
  final String? spotId;
  final String pose;

  TownRoomGuestState copyWith({
    String? location,
    bool? visible,
    Object? spotId = _unset,
    String? pose,
  }) => TownRoomGuestState(
    npcId: npcId,
    location: location ?? this.location,
    visible: visible ?? this.visible,
    spotId: identical(spotId, _unset) ? this.spotId : spotId as String?,
    pose: pose ?? this.pose,
  );

  @override
  bool operator ==(Object other) =>
      other is TownRoomGuestState &&
      other.npcId == npcId &&
      other.location == location &&
      other.visible == visible &&
      other.spotId == spotId &&
      other.pose == pose;

  @override
  int get hashCode =>
      Object.hash(TownRoomGuestState, npcId, location, visible, spotId, pose);
}

/// An idle spot where Mamá can transition into [TownMamaMode.busy].
final class TownMamaIdleSpot {
  const TownMamaIdleSpot({
    required this.id,
    required this.spotId,
    this.backTurned = true,
    this.showsMusicNote = true,
    this.availableWhen,
    this.enterLineKey,
  });

  final String id;
  final String spotId;
  final bool backTurned;
  final bool showsMusicNote;
  final TownStateCondition? availableWhen;
  final String? enterLineKey;
}

/// Immutable state snapshot of Mamá inside a room-play session.
final class TownMamaState {
  const TownMamaState({
    this.mode = TownMamaMode.withYou,
    this.busySpotId,
    this.backTurned = false,
    this.showsMusicNote = false,
    this.facingKid = true,
    this.currentSpotId,
    this.pose = 'idle',
    this.pointedTargetId,
    this.consecutiveFailedAttempts = 0,
  });

  final TownMamaMode mode;
  final String? busySpotId;
  final bool backTurned;
  final bool showsMusicNote;
  final bool facingKid;
  final String? currentSpotId;
  final String pose;
  final String? pointedTargetId;
  final int consecutiveFailedAttempts;

  TownMamaState copyWith({
    TownMamaMode? mode,
    Object? busySpotId = _unset,
    bool? backTurned,
    bool? showsMusicNote,
    bool? facingKid,
    Object? currentSpotId = _unset,
    String? pose,
    Object? pointedTargetId = _unset,
    int? consecutiveFailedAttempts,
  }) => TownMamaState(
    mode: mode ?? this.mode,
    busySpotId: identical(busySpotId, _unset)
        ? this.busySpotId
        : busySpotId as String?,
    backTurned: backTurned ?? this.backTurned,
    showsMusicNote: showsMusicNote ?? this.showsMusicNote,
    facingKid: facingKid ?? this.facingKid,
    currentSpotId: identical(currentSpotId, _unset)
        ? this.currentSpotId
        : currentSpotId as String?,
    pose: pose ?? this.pose,
    pointedTargetId: identical(pointedTargetId, _unset)
        ? this.pointedTargetId
        : pointedTargetId as String?,
    consecutiveFailedAttempts:
        consecutiveFailedAttempts ?? this.consecutiveFailedAttempts,
  );

  @override
  bool operator ==(Object other) =>
      other is TownMamaState &&
      other.mode == mode &&
      other.busySpotId == busySpotId &&
      other.backTurned == backTurned &&
      other.showsMusicNote == showsMusicNote &&
      other.facingKid == facingKid &&
      other.currentSpotId == currentSpotId &&
      other.pose == pose &&
      other.pointedTargetId == pointedTargetId &&
      other.consecutiveFailedAttempts == consecutiveFailedAttempts;

  @override
  int get hashCode => Object.hash(
    TownMamaState,
    mode,
    busySpotId,
    backTurned,
    showsMusicNote,
    facingKid,
    currentSpotId,
    pose,
    pointedTargetId,
    consecutiveFailedAttempts,
  );
}

/// Rule defining how an NPC responds when the player gives them a held thing.
final class TownNpcGiveRule {
  const TownNpcGiveRule({
    required this.npcId,
    this.thingId,
    this.liquidId,
    this.matchEmptyLiquid = false,
    this.requireEmptyBottle = false,
    required this.outcome,
    this.when,
    this.setFlag,
    this.setFlagValue = true,
    this.lineKey,
    this.speakerNpcId,
    this.consumeThing = false,
    this.placeOnSurfaceId,
    this.provesWordIds = const <String>[],
  });

  final String npcId;
  final String? thingId;
  final String? liquidId;
  final bool matchEmptyLiquid;
  final bool requireEmptyBottle;
  final TownGiveOutcome outcome;
  final TownStateCondition? when;
  final String? setFlag;
  final Object? setFlagValue;
  final String? lineKey;
  final String? speakerNpcId;
  final bool consumeThing;
  final String? placeOnSurfaceId;
  final List<String> provesWordIds;
}

/// Rule governing mischievous/trouble actions while Mamá is watching or busy.
final class TownTroubleRule {
  const TownTroubleRule({
    required this.id,
    required this.verbs,
    this.targetId,
    this.targetFixtureStateAfter,
    this.when,
    this.caughtWhenWithYou = true,
    this.caughtWhenBusy = false,
    this.maxCatchesBeforeGiveUp,
    this.restoreOnCatch = true,
    this.catchLineKey,
    this.giveUpLineKey,
    this.setFlagOnSuccess,
    this.discoveryWhen,
    this.discoveryLineKey,
    this.discoveryReactionFlag,
    this.provesWordIds = const <String>[],
  });

  final String id;
  final Set<TownPlayVerb> verbs;
  final String? targetId;
  final String? targetFixtureStateAfter;
  final TownStateCondition? when;
  final bool caughtWhenWithYou;
  final bool caughtWhenBusy;
  final int? maxCatchesBeforeGiveUp;
  final bool restoreOnCatch;
  final String? catchLineKey;
  final String? giveUpLineKey;
  final String? setFlagOnSuccess;
  final TownStateCondition? discoveryWhen;
  final String? discoveryLineKey;
  final String? discoveryReactionFlag;
  final List<String> provesWordIds;
}

/// One step in a quest's ordered hint guide when the player taps Mamá.
final class TownQuestHintStep {
  const TownQuestHintStep({
    required this.until,
    required this.targetId,
    this.lineKey,
  });

  final TownStateCondition until;
  final String targetId;
  final String? lineKey;
}

/// One state-based room quest shown on a Quest Card.
final class TownRoomQuest {
  TownRoomQuest({
    required this.id,
    required this.labelKey,
    List<String> iconItemIds = const <String>[],
    this.isCosy = true,
    this.isCheeky = false,
    this.isPrankOnMama = false,
    this.revealWhen = const TownStateCondition.always(),
    required this.doneWhen,
    List<TownQuestHintStep> hintSteps = const <TownQuestHintStep>[],
    List<TownRoomReaction> reactions = const <TownRoomReaction>[],
    List<String> provesWordIds = const <String>[],
    this.onDoneLineKey,
    this.onDoneSpeakerNpcId,
    Map<String, Object?> onDoneSetFlags = const <String, Object?>{},
    Map<String, String> onDoneGuestLocations = const <String, String>{},
    List<String> onDoneRevealThings = const <String>[],
    List<String> onDoneUnlockFixtures = const <String>[],
  }) : iconItemIds = List.unmodifiable(iconItemIds.take(2)),
       hintSteps = List.unmodifiable(hintSteps),
       reactions = List.unmodifiable(reactions),
       provesWordIds = List.unmodifiable(provesWordIds),
       onDoneSetFlags = Map.unmodifiable(onDoneSetFlags),
       onDoneGuestLocations = Map.unmodifiable(onDoneGuestLocations),
       onDoneRevealThings = List.unmodifiable(onDoneRevealThings),
       onDoneUnlockFixtures = List.unmodifiable(onDoneUnlockFixtures);

  final String id;
  final String labelKey;
  final List<String> iconItemIds;
  final bool isCosy;
  final bool isCheeky;
  final bool isPrankOnMama;
  final TownStateCondition revealWhen;
  final TownStateCondition doneWhen;
  final List<TownQuestHintStep> hintSteps;
  final List<TownRoomReaction> reactions;
  final List<String> provesWordIds;
  final String? onDoneLineKey;
  final String? onDoneSpeakerNpcId;
  final Map<String, Object?> onDoneSetFlags;
  final Map<String, String> onDoneGuestLocations;
  final List<String> onDoneRevealThings;
  final List<String> onDoneUnlockFixtures;
}

/// One domain event recorded during room play.
final class TownRoomPlayEvent {
  const TownRoomPlayEvent({
    required this.kind,
    this.verb,
    this.subjectId,
    this.targetId,
    this.stateValue,
    required this.timestampMs,
  });

  final TownRoomPlayEventKind kind;
  final TownPlayVerb? verb;
  final String? subjectId;
  final String? targetId;
  final String? stateValue;
  final int timestampMs;
}

/// Scripted NPC / world reaction triggered by matching [TownRoomPlayEvent]s.
final class TownRoomReaction {
  const TownRoomReaction({
    required this.id,
    required this.eventKind,
    this.subjectId,
    this.targetId,
    this.stateValue,
    this.when,
    this.once = false,
    this.actorNpcId,
    this.walkToSpotId,
    this.pose,
    this.setFlags = const <String, Object?>{},
    this.setFixtureStates = const <String, String>{},
    this.setGuestLocations = const <String, String>{},
    this.revealThingIds = const <String>[],
    this.unlockFixtureIds = const <String>[],
    this.setMamaBusySpotId,
    this.returnMamaToWithYou = false,
    this.lineKey,
    this.speakerNpcId,
    this.provesWordIds = const <String>[],
  });

  final String id;
  final TownRoomPlayEventKind eventKind;
  final String? subjectId;
  final String? targetId;
  final String? stateValue;
  final TownStateCondition? when;
  final bool once;
  final String? actorNpcId;
  final String? walkToSpotId;
  final String? pose;
  final Map<String, Object?> setFlags;
  final Map<String, String> setFixtureStates;
  final Map<String, String> setGuestLocations;
  final List<String> revealThingIds;
  final List<String> unlockFixtureIds;
  final String? setMamaBusySpotId;
  final bool returnMamaToWithYou;
  final String? lineKey;
  final String? speakerNpcId;
  final List<String> provesWordIds;
}

/// Complete declarative sandbox script for one Town room.
final class TownRoomPlayScript {
  TownRoomPlayScript({
    required this.roomId,
    this.companionNpcId = 'mama',
    List<TownRoomGuestSpec> guests = const <TownRoomGuestSpec>[],
    List<TownMamaIdleSpot> mamaIdleSpots = const <TownMamaIdleSpot>[],
    List<TownRoomThingSpec> things = const <TownRoomThingSpec>[],
    List<TownRoomFixtureSpec> fixtures = const <TownRoomFixtureSpec>[],
    List<TownRoomSurfaceSpec> surfaces = const <TownRoomSurfaceSpec>[],
    List<TownNpcGiveRule> giveRules = const <TownNpcGiveRule>[],
    List<TownTroubleRule> troubleRules = const <TownTroubleRule>[],
    List<TownRoomReaction> onFirstEntry = const <TownRoomReaction>[],
    List<TownRoomReaction> reactions = const <TownRoomReaction>[],
    List<TownRoomQuest> quests = const <TownRoomQuest>[],
    this.gatedDoorwayId,
    List<String> gatedDoorwayRequiredQuestIds = const <String>[],
    this.gatedDoorwayUnlockWhen,
    this.gatedDoorwayBlockedLineKey,
    Map<String, TownRoomTouchBinding> touchBindings =
        const <String, TownRoomTouchBinding>{},
    this.gatedDoorFixtureId,
    this.gatedDoorTouchAreaId,
    Map<TownPlayVerb, String> verbLineKeys = const <TownPlayVerb, String>{},
    this.helpStepInLineKey,
    this.prankHintLaughLineKey,
    this.splashLineKey,
  }) : guests = List.unmodifiable(guests),
       mamaIdleSpots = List.unmodifiable(mamaIdleSpots),
       things = List.unmodifiable(things),
       fixtures = List.unmodifiable(fixtures),
       surfaces = List.unmodifiable(surfaces),
       giveRules = List.unmodifiable(giveRules),
       troubleRules = List.unmodifiable(troubleRules),
       onFirstEntry = List.unmodifiable(onFirstEntry),
       reactions = List.unmodifiable(reactions),
       quests = List.unmodifiable(quests),
       gatedDoorwayRequiredQuestIds = List.unmodifiable(
         gatedDoorwayRequiredQuestIds,
       ),
       touchBindings = Map.unmodifiable(touchBindings),
       verbLineKeys = Map.unmodifiable(verbLineKeys);

  final String roomId;
  final String companionNpcId;
  final List<TownRoomGuestSpec> guests;
  final List<TownMamaIdleSpot> mamaIdleSpots;
  final List<TownRoomThingSpec> things;
  final List<TownRoomFixtureSpec> fixtures;
  final List<TownRoomSurfaceSpec> surfaces;
  final List<TownNpcGiveRule> giveRules;
  final List<TownTroubleRule> troubleRules;
  final List<TownRoomReaction> onFirstEntry;
  final List<TownRoomReaction> reactions;
  final List<TownRoomQuest> quests;
  final String? gatedDoorwayId;
  final List<String> gatedDoorwayRequiredQuestIds;
  final TownStateCondition? gatedDoorwayUnlockWhen;
  final String? gatedDoorwayBlockedLineKey;

  /// Touch area id to the thing, fixture, or surface it acts on.
  final Map<String, TownRoomTouchBinding> touchBindings;

  /// The fixture of the gated doorway; a tap bound to it walks to the doorway.
  final String? gatedDoorFixtureId;

  /// The touch area shown reacting when the locked gated door is tried.
  final String? gatedDoorTouchAreaId;
  final Map<TownPlayVerb, String> verbLineKeys;
  final String? helpStepInLineKey;
  final String? prankHintLaughLineKey;
  final String? splashLineKey;
}

/// One resolved spoken dialogue beat produced by [TownRoomPlayController].
final class TownSpokenBeat {
  TownSpokenBeat({
    required this.speakerNpcId,
    required this.lineKey,
    this.ruleId,
    this.text,
    this.clipId,
    List<String> provesWordIds = const <String>[],
    required this.timestampMs,
    this.marksWords = true,
  }) : provesWordIds = List.unmodifiable(provesWordIds);

  final String speakerNpcId;
  final String lineKey;
  final String? ruleId;
  final String? text;
  final String? clipId;
  final List<String> provesWordIds;
  final int timestampMs;

  /// False when [provesWordIds] must not be marked met by whoever plays this
  /// beat (an ambient line that only carries the words).
  final bool marksWords;
}

/// Structured result returned by every action on [TownRoomPlayController].
final class TownPlayActionResult {
  TownPlayActionResult({
    required this.outcome,
    List<TownRoomPlayEvent> events = const <TownRoomPlayEvent>[],
    List<TownSpokenBeat> spokenBeats = const <TownSpokenBeat>[],
    List<String> newlyRevealedQuestIds = const <String>[],
    List<String> newlyCompletedQuestIds = const <String>[],
  }) : events = List.unmodifiable(events),
       spokenBeats = List.unmodifiable(spokenBeats),
       newlyRevealedQuestIds = List.unmodifiable(newlyRevealedQuestIds),
       newlyCompletedQuestIds = List.unmodifiable(newlyCompletedQuestIds);

  final TownPlayActionOutcome outcome;
  final List<TownRoomPlayEvent> events;
  final List<TownSpokenBeat> spokenBeats;
  final List<String> newlyRevealedQuestIds;
  final List<String> newlyCompletedQuestIds;
}

/// Immutable read-only snapshot of a room-play session's state.
final class TownRoomPlaySnapshot {
  TownRoomPlaySnapshot({
    required this.roomId,
    required this.heldThingId,
    required Map<String, TownRoomThingState> things,
    required Map<String, TownRoomFixtureState> fixtures,
    required Map<String, TownRoomGuestState> guests,
    required this.mama,
    required Set<String> activeCosmetics,
    required List<String> revealedQuestIds,
    required List<String> doneQuestIds,
    required Map<String, Object?> flags,
    required Map<String, int> counters,
    required this.isGatedDoorwayUnlocked,
    required this.latestSpeech,
    required this.activeHighlightTargetId,
    required this.elapsedMs,
  }) : things = Map.unmodifiable(Map.of(things)),
       fixtures = Map.unmodifiable(Map.of(fixtures)),
       guests = Map.unmodifiable(Map.of(guests)),
       activeCosmetics = Set.unmodifiable(Set.of(activeCosmetics)),
       revealedQuestIds = List.unmodifiable(revealedQuestIds),
       doneQuestIds = List.unmodifiable(doneQuestIds),
       flags = Map.unmodifiable(Map.of(flags)),
       counters = Map.unmodifiable(Map.of(counters));

  final String roomId;
  final String? heldThingId;
  final Map<String, TownRoomThingState> things;
  final Map<String, TownRoomFixtureState> fixtures;
  final Map<String, TownRoomGuestState> guests;
  final TownMamaState mama;
  final Set<String> activeCosmetics;
  final List<String> revealedQuestIds;
  final List<String> doneQuestIds;
  final Map<String, Object?> flags;
  final Map<String, int> counters;
  final bool isGatedDoorwayUnlocked;
  final TownSpokenBeat? latestSpeech;
  final String? activeHighlightTargetId;
  final int elapsedMs;
}
