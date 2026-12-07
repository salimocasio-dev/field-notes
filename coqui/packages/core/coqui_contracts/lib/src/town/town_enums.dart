import 'package:coqui_contracts/src/town/town_layout.dart';
import 'package:coqui_contracts/src/town/town_state.dart';

/// A 2D point in Town layout or room coordinates.
typedef TownPoint = ({double x, double y});

/// Common European Framework of Reference (CEFR) proficiency levels in Town.
enum CefrLevel { a1, a2, b1, b2 }

/// Pedagogical item kind for Town vocabulary and patterns.
enum ItemKind { word, phrase, pattern, verbForm }

/// Whether an item is expected for active speech production or receptive first.
enum SpeakingTier { active, receptiveFirst }

/// The five personal/household need areas tracked in Town.
enum NeedArea { hungry, tired, messyHome, bills, lonely }

/// Scheduling cadence for a Town plan.
///
/// [laterToday] is the next time block today, or the morning of the next day
/// when it is already night. [tomorrow] is the morning of the next day.
/// [recurring] is the same time block on the next day.
enum TownPlanKind { laterToday, tomorrow, recurring }

/// Time-of-day blocks in the Town simulation clock.
enum TownTimeBlock { morning, midday, afternoon, evening, night }

/// Qualitative severity of a [NeedArea] exposed in [TownSnapshot].
enum NeedSeverity { none, low, medium, high }

/// Qualitative slump state exposed in [TownSnapshot].
enum SlumpTier { none, mild, heavy, passedOut }

/// Interaction prompt modes surfaced by [TownActivePrompt].
enum TownPromptKind {
  dialogue,
  listening,
  speaking,
  quietChoice,
  wrongItemConfirm,
}

/// Outcome classification for a learner speech turn in Town.
enum TownSpeechOutcomeKind { accepted, wrongValidItem, unrecognized, missed }

/// Sex selection for a character in Town.
enum CharacterSex { male, female }

/// The learner's life stage in Town, in progression order.
///
/// The ids are the values stored in `TownSave.worldFlags['lifeStage']`.
enum TownLifeStage {
  a1Kid('a1_kid'),
  a2Adult('a2_adult');

  const TownLifeStage(this.id);

  /// The id written to JSON and to the world flag.
  final String id;

  /// Reads an id; throws [ArgumentError] on anything unknown.
  static TownLifeStage fromJson(Object? raw) {
    for (final stage in values) {
      if (stage.id == raw) return stage;
    }
    throw ArgumentError.value(raw, 'raw', 'Unknown TownLifeStage');
  }

  /// The id written to JSON.
  String toJson() => id;
}

/// Where a [TownRoomDoorway] leads.
enum TownDoorwayTargetKind { room, townMap }

/// The direction a [TownRoomDoorway] points the learner.
enum TownDoorwayDirection { north, south, east, west, exit }
