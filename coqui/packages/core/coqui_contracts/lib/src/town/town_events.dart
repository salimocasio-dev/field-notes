import 'package:coqui_contracts/src/town/town_enums.dart';
import 'package:coqui_contracts/src/town/town_codec.dart';
import 'package:coqui_contracts/src/town/town_entities.dart';
import 'package:coqui_contracts/src/town/town_state.dart';
import 'package:coqui_contracts/src/town/town_commands.dart';
import 'package:coqui_contracts/src/town/town_engine.dart';

/// Events emitted synchronously by [TownEngine.dispatch].
sealed class TownEvent {
  const TownEvent();
}

/// Command produced no state transition or feedback event.
final class TownNoOpEvent extends TownEvent {
  const TownNoOpEvent({this.reason});

  final String? reason;

  @override
  bool operator ==(Object other) =>
      other is TownNoOpEvent && other.reason == reason;

  @override
  int get hashCode => Object.hash(TownNoOpEvent, reason);

  @override
  String toString() => 'TownNoOpEvent(reason: $reason)';
}

/// An interactive room object reacted to a tap.
final class TownObjectReactedEvent extends TownEvent {
  const TownObjectReactedEvent({
    required this.touchAreaId,
    this.itemId,
    this.clipId,
    this.label,
  });

  final String touchAreaId;
  final String? itemId;
  final String? clipId;
  final String? label;

  @override
  bool operator ==(Object other) =>
      other is TownObjectReactedEvent &&
      other.touchAreaId == touchAreaId &&
      other.itemId == itemId &&
      other.clipId == clipId &&
      other.label == label;

  @override
  int get hashCode =>
      Object.hash(TownObjectReactedEvent, touchAreaId, itemId, clipId, label);

  @override
  String toString() => 'TownObjectReactedEvent($touchAreaId, item: $itemId)';
}

/// An NPC spoke a line of dialogue.
final class TownDialogueEvent extends TownEvent {
  const TownDialogueEvent({
    required this.speakerId,
    required this.text,
    this.clipId,
    this.ruleId,
    this.dueWordId,
  });

  final String speakerId;
  final String text;
  final String? clipId;
  final String? ruleId;
  final String? dueWordId;

  @override
  bool operator ==(Object other) =>
      other is TownDialogueEvent &&
      other.speakerId == speakerId &&
      other.text == text &&
      other.clipId == clipId &&
      other.ruleId == ruleId &&
      other.dueWordId == dueWordId;

  @override
  int get hashCode => Object.hash(
    TownDialogueEvent,
    speakerId,
    text,
    clipId,
    ruleId,
    dueWordId,
  );

  @override
  String toString() => 'TownDialogueEvent($speakerId: $text)';
}

/// Result of a listening comprehension pick.
final class TownListeningOutcomeEvent extends TownEvent {
  const TownListeningOutcomeEvent({
    required this.targetWordId,
    required this.pickedItemId,
    required this.correct,
    this.correctionClipId,
  });

  final String targetWordId;
  final String pickedItemId;
  final bool correct;
  final String? correctionClipId;

  @override
  bool operator ==(Object other) =>
      other is TownListeningOutcomeEvent &&
      other.targetWordId == targetWordId &&
      other.pickedItemId == pickedItemId &&
      other.correct == correct &&
      other.correctionClipId == correctionClipId;

  @override
  int get hashCode => Object.hash(
    TownListeningOutcomeEvent,
    targetWordId,
    pickedItemId,
    correct,
    correctionClipId,
  );

  @override
  String toString() =>
      'TownListeningOutcomeEvent($targetWordId, picked: $pickedItemId, correct: $correct)';
}

/// Result of a spoken prompt attempt.
final class TownSpeechOutcomeEvent extends TownEvent {
  const TownSpeechOutcomeEvent({
    required this.targetWordId,
    required this.kind,
    this.matchedItemId,
    this.spokenText,
    this.responseText,
    this.clipId,
  });

  final String targetWordId;
  final TownSpeechOutcomeKind kind;
  final String? matchedItemId;
  final String? spokenText;
  final String? responseText;
  final String? clipId;

  @override
  bool operator ==(Object other) =>
      other is TownSpeechOutcomeEvent &&
      other.targetWordId == targetWordId &&
      other.kind == kind &&
      other.matchedItemId == matchedItemId &&
      other.spokenText == spokenText &&
      other.responseText == responseText &&
      other.clipId == clipId;

  @override
  int get hashCode => Object.hash(
    TownSpeechOutcomeEvent,
    targetWordId,
    kind,
    matchedItemId,
    spokenText,
    responseText,
    clipId,
  );

  @override
  String toString() =>
      'TownSpeechOutcomeEvent($targetWordId, kind: ${kind.name})';
}

/// Quiet-mode reply progression (dialogue only, zero mastery credit).
final class TownQuietReplyEvent extends TownEvent {
  const TownQuietReplyEvent({
    required this.optionId,
    required this.text,
    this.clipId,
  });

  final String optionId;
  final String text;
  final String? clipId;

  @override
  bool operator ==(Object other) =>
      other is TownQuietReplyEvent &&
      other.optionId == optionId &&
      other.text == text &&
      other.clipId == clipId;

  @override
  int get hashCode => Object.hash(TownQuietReplyEvent, optionId, text, clipId);

  @override
  String toString() => 'TownQuietReplyEvent($optionId)';
}

/// Learner travelled from one building to another along street segments.
final class TownTravelledEvent extends TownEvent {
  const TownTravelledEvent({
    required this.fromBuildingId,
    required this.toBuildingId,
    required this.roomId,
    this.routeStreetIds = const [],
  });

  final String fromBuildingId;
  final String toBuildingId;
  final String roomId;
  final List<String> routeStreetIds;

  @override
  bool operator ==(Object other) =>
      other is TownTravelledEvent &&
      other.fromBuildingId == fromBuildingId &&
      other.toBuildingId == toBuildingId &&
      other.roomId == roomId &&
      townStringListEq.equals(other.routeStreetIds, routeStreetIds);

  @override
  int get hashCode => Object.hash(
    TownTravelledEvent,
    fromBuildingId,
    toBuildingId,
    roomId,
    townStringListEq.hash(routeStreetIds),
  );

  @override
  String toString() =>
      'TownTravelledEvent($fromBuildingId -> $toBuildingId, room: $roomId)';
}

/// Simulation clock moved to a new time block or town day.
final class TownDayAdvancedEvent extends TownEvent {
  const TownDayAdvancedEvent({
    required this.townDay,
    required this.timeBlock,
    this.passedOut = false,
  });

  final int townDay;
  final TownTimeBlock timeBlock;
  final bool passedOut;

  @override
  bool operator ==(Object other) =>
      other is TownDayAdvancedEvent &&
      other.townDay == townDay &&
      other.timeBlock == timeBlock &&
      other.passedOut == passedOut;

  @override
  int get hashCode =>
      Object.hash(TownDayAdvancedEvent, townDay, timeBlock, passedOut);

  @override
  String toString() =>
      'TownDayAdvancedEvent(day: $townDay, ${timeBlock.name}, passedOut: $passedOut)';
}

/// Player inventory or home placement changed.
final class TownInventoryChangedEvent extends TownEvent {
  const TownInventoryChangedEvent({
    required this.itemId,
    required this.money,
    required this.placed,
    this.spotId,
  });

  final String itemId;
  final int money;
  final bool placed;
  final String? spotId;

  @override
  bool operator ==(Object other) =>
      other is TownInventoryChangedEvent &&
      other.itemId == itemId &&
      other.money == money &&
      other.placed == placed &&
      other.spotId == spotId;

  @override
  int get hashCode =>
      Object.hash(TownInventoryChangedEvent, itemId, money, placed, spotId);

  @override
  String toString() =>
      'TownInventoryChangedEvent($itemId, money: $money, placed: $placed)';
}

/// Player character appearance changed.
final class TownAppearanceUpdatedEvent extends TownEvent {
  const TownAppearanceUpdatedEvent({required this.appearance});

  final CharacterAppearance appearance;

  @override
  bool operator ==(Object other) =>
      other is TownAppearanceUpdatedEvent && other.appearance == appearance;

  @override
  int get hashCode => Object.hash(TownAppearanceUpdatedEvent, appearance);

  @override
  String toString() => 'TownAppearanceUpdatedEvent($appearance)';
}

/// A [SchedulePlan] was accepted. [plan] carries the resolved day and time
/// block.
final class TownPlanScheduledEvent extends TownEvent {
  const TownPlanScheduledEvent({required this.plan});

  final TownPlan plan;

  @override
  bool operator ==(Object other) =>
      other is TownPlanScheduledEvent && other.plan == plan;

  @override
  int get hashCode => Object.hash(TownPlanScheduledEvent, plan);

  @override
  String toString() => 'TownPlanScheduledEvent(${plan.id})';
}

/// An active [TownPlan] resolved upon arrival or expiration.
final class TownPlanResolvedEvent extends TownEvent {
  const TownPlanResolvedEvent({
    required this.plan,
    required this.remembered,
    required this.gradedOnRealClock,
  });

  final TownPlan plan;
  final bool remembered;
  final bool gradedOnRealClock;

  @override
  bool operator ==(Object other) =>
      other is TownPlanResolvedEvent &&
      other.plan == plan &&
      other.remembered == remembered &&
      other.gradedOnRealClock == gradedOnRealClock;

  @override
  int get hashCode =>
      Object.hash(TownPlanResolvedEvent, plan, remembered, gradedOnRealClock);

  @override
  String toString() =>
      'TownPlanResolvedEvent(${plan.id}, remembered: $remembered)';
}
