import 'package:coqui_contracts/src/speech.dart';
import 'package:coqui_contracts/src/town/town_enums.dart';
import 'package:coqui_contracts/src/town/town_codec.dart';
import 'package:coqui_contracts/src/town/town_entities.dart';
import 'package:coqui_contracts/src/town/town_events.dart';
import 'package:coqui_contracts/src/town/town_engine.dart';

/// Commands dispatched by the UI/shell to [TownEngine.dispatch].
sealed class TownCommand {
  const TownCommand();
}

/// Learner tapped an interactive touch area in the current room.
final class TapObject extends TownCommand {
  const TapObject(this.touchAreaId, {this.itemId});

  final String touchAreaId;
  final String? itemId;

  @override
  bool operator ==(Object other) =>
      other is TapObject &&
      other.touchAreaId == touchAreaId &&
      other.itemId == itemId;

  @override
  int get hashCode => Object.hash(TapObject, touchAreaId, itemId);

  @override
  String toString() => 'TapObject($touchAreaId, itemId: $itemId)';
}

/// Learner tapped an NPC in the current room.
final class TapPerson extends TownCommand {
  const TapPerson(this.npcId);

  final String npcId;

  @override
  bool operator ==(Object other) => other is TapPerson && other.npcId == npcId;

  @override
  int get hashCode => Object.hash(TapPerson, npcId);

  @override
  String toString() => 'TapPerson($npcId)';
}

/// Learner picked an item during a listening prompt.
final class SubmitListeningPick extends TownCommand {
  const SubmitListeningPick(this.itemId);

  final String itemId;

  @override
  bool operator ==(Object other) =>
      other is SubmitListeningPick && other.itemId == itemId;

  @override
  int get hashCode => Object.hash(SubmitListeningPick, itemId);

  @override
  String toString() => 'SubmitListeningPick($itemId)';
}

/// Learner submitted an ASR [SpeechResult] for the active speaking prompt.
final class SubmitSpeech extends TownCommand {
  const SubmitSpeech(this.result);

  final SpeechResult result;

  @override
  bool operator ==(Object other) =>
      other is SubmitSpeech &&
      townStringListEq.equals(other.result.alternatives, result.alternatives) &&
      other.result.error == result.error &&
      other.result.msToSound == result.msToSound &&
      other.result.confidence == result.confidence;

  @override
  int get hashCode => Object.hash(
    SubmitSpeech,
    townStringListEq.hash(result.alternatives),
    result.error,
    result.msToSound,
    result.confidence,
  );

  @override
  String toString() =>
      'SubmitSpeech(top: ${result.topGuess}, error: ${result.error})';
}

/// Learner selected a Quiet-mode bubble option.
///
/// Allowed only at `A2+` when an interaction cannot be acted out with room
/// objects; rejected at `A1`. Dispatches dialogue progression only and never
/// calls `ProgressStore.answer` or awards listening/speaking/mastery credit.
final class SubmitQuietBubble extends TownCommand {
  const SubmitQuietBubble(this.optionId);

  final String optionId;

  @override
  bool operator ==(Object other) =>
      other is SubmitQuietBubble && other.optionId == optionId;

  @override
  int get hashCode => Object.hash(SubmitQuietBubble, optionId);

  @override
  String toString() => 'SubmitQuietBubble($optionId)';
}

/// Learner requested a replay of the current prompt's audio/text.
final class RepeatPrompt extends TownCommand {
  const RepeatPrompt();

  @override
  bool operator ==(Object other) => other is RepeatPrompt;

  @override
  int get hashCode => (RepeatPrompt).hashCode;

  @override
  String toString() => 'RepeatPrompt()';
}

/// Learner stepped away from the active interaction/prompt.
final class WalkAway extends TownCommand {
  const WalkAway();

  @override
  bool operator ==(Object other) => other is WalkAway;

  @override
  int get hashCode => (WalkAway).hashCode;

  @override
  String toString() => 'WalkAway()';
}

/// Learner requested travel to another building (and optional target room).
final class TravelTo extends TownCommand {
  const TravelTo(this.buildingId, {this.roomId});

  final String buildingId;
  final String? roomId;

  @override
  bool operator ==(Object other) =>
      other is TravelTo &&
      other.buildingId == buildingId &&
      other.roomId == roomId;

  @override
  int get hashCode => Object.hash(TravelTo, buildingId, roomId);

  @override
  String toString() => 'TravelTo($buildingId, roomId: $roomId)';
}

/// Learner chose to sleep at home, advancing the town day/rest cycle.
final class SleepAtHome extends TownCommand {
  const SleepAtHome();

  @override
  bool operator ==(Object other) => other is SleepAtHome;

  @override
  int get hashCode => (SleepAtHome).hashCode;

  @override
  String toString() => 'SleepAtHome()';
}

/// Learner bought an item (and optional quantity) in a shop.
final class BuyItem extends TownCommand {
  const BuyItem(this.itemId, {this.count = 1});

  final String itemId;
  final int count;

  @override
  bool operator ==(Object other) =>
      other is BuyItem && other.itemId == itemId && other.count == count;

  @override
  int get hashCode => Object.hash(BuyItem, itemId, count);

  @override
  String toString() => 'BuyItem($itemId, count: $count)';
}

/// Learner placed an owned item in their home (optionally at [spotId]).
final class PlaceHomeItem extends TownCommand {
  const PlaceHomeItem(this.itemId, {this.spotId});

  final String itemId;
  final String? spotId;

  @override
  bool operator ==(Object other) =>
      other is PlaceHomeItem &&
      other.itemId == itemId &&
      other.spotId == spotId;

  @override
  int get hashCode => Object.hash(PlaceHomeItem, itemId, spotId);

  @override
  String toString() => 'PlaceHomeItem($itemId, spotId: $spotId)';
}

/// Learner updated their character appearance.
final class UpdateAppearance extends TownCommand {
  const UpdateAppearance(this.appearance);

  final CharacterAppearance appearance;

  @override
  bool operator ==(Object other) =>
      other is UpdateAppearance && other.appearance == appearance;

  @override
  int get hashCode => Object.hash(UpdateAppearance, appearance);

  @override
  String toString() => 'UpdateAppearance($appearance)';
}

/// Learner toggled Quiet mode (mutes the mic while keeping audio on;
/// enables Quiet reply bubbles at A2+ only, never A1).
final class SetQuietMode extends TownCommand {
  const SetQuietMode(this.enabled);

  final bool enabled;

  @override
  bool operator ==(Object other) =>
      other is SetQuietMode && other.enabled == enabled;

  @override
  int get hashCode => Object.hash(SetQuietMode, enabled);

  @override
  String toString() => 'SetQuietMode($enabled)';
}

/// Learner finished a stop or errand. Moves the Town clock one time block on
/// (it stays at night).
///
/// [rewardMoney] is money handed over for it, for example by a parent for a
/// kid's errand in A1; 0 means none. When [countsAsNeed] is false the stop
/// moves the clock but clears no need.
final class CompleteStop extends TownCommand {
  const CompleteStop({
    this.clearedNeedArea,
    this.rewardMoney = 0,
    this.countsAsNeed = true,
  });

  final NeedArea? clearedNeedArea;
  final int rewardMoney;
  final bool countsAsNeed;

  @override
  bool operator ==(Object other) =>
      other is CompleteStop &&
      other.clearedNeedArea == clearedNeedArea &&
      other.rewardMoney == rewardMoney &&
      other.countsAsNeed == countsAsNeed;

  @override
  int get hashCode =>
      Object.hash(CompleteStop, clearedNeedArea, rewardMoney, countsAsNeed);

  @override
  String toString() =>
      'CompleteStop(clearedNeedArea: $clearedNeedArea, rewardMoney: $rewardMoney, countsAsNeed: $countsAsNeed)';
}

/// Learner paid an expense such as rent or a bill. An expense is paid once per
/// [expenseId].
final class PayExpense extends TownCommand {
  const PayExpense(
    this.expenseId, {
    required this.amount,
    this.clearedNeedArea,
    this.advanceTownClock = true,
  });

  final String expenseId;
  final int amount;
  final NeedArea? clearedNeedArea;
  final bool advanceTownClock;

  @override
  bool operator ==(Object other) =>
      other is PayExpense &&
      other.expenseId == expenseId &&
      other.amount == amount &&
      other.clearedNeedArea == clearedNeedArea &&
      other.advanceTownClock == advanceTownClock;

  @override
  int get hashCode => Object.hash(
    PayExpense,
    expenseId,
    amount,
    clearedNeedArea,
    advanceTownClock,
  );

  @override
  String toString() =>
      'PayExpense($expenseId, amount: $amount, clearedNeedArea: $clearedNeedArea, advanceTownClock: $advanceTownClock)';
}

/// Learner scheduled a visit to a place.
///
/// An explicit [townDay] or [timeBlock] wins over the slot that [kind]
/// implies. With none of the three, the plan is for now. A null [id] lets the
/// engine name the plan. The answer is [TownPlanScheduledEvent], or
/// [TownNoOpEvent] when the engine cannot schedule it: an engine must not throw
/// out of `dispatch` for bad input.
final class SchedulePlan extends TownCommand {
  const SchedulePlan({
    required this.wordId,
    required this.buildingId,
    this.kind,
    this.townDay,
    this.timeBlock,
    this.id,
  });

  final String wordId;
  final String buildingId;
  final TownPlanKind? kind;
  final int? townDay;
  final TownTimeBlock? timeBlock;
  final String? id;

  @override
  bool operator ==(Object other) =>
      other is SchedulePlan &&
      other.wordId == wordId &&
      other.buildingId == buildingId &&
      other.kind == kind &&
      other.townDay == townDay &&
      other.timeBlock == timeBlock &&
      other.id == id;

  @override
  int get hashCode => Object.hash(
    SchedulePlan,
    wordId,
    buildingId,
    kind,
    townDay,
    timeBlock,
    id,
  );

  @override
  String toString() =>
      'SchedulePlan($wordId, $buildingId, kind: $kind, townDay: $townDay, timeBlock: $timeBlock, id: $id)';
}
