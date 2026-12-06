import 'package:feature_town/src/quests/town_room_quest.dart';

/// Declarative, composable predicate evaluated against [TownRoomPlaySnapshot].
abstract final class TownStateCondition {
  const TownStateCondition();

  const factory TownStateCondition.always() = _AlwaysCondition;

  const factory TownStateCondition.flag(String key, {Object? equals}) =
      _FlagCondition;

  const factory TownStateCondition.flagNotSet(String key) =
      _FlagNotSetCondition;

  const factory TownStateCondition.questDone(String questId) =
      _QuestDoneCondition;

  const factory TownStateCondition.fixtureState(
    String fixtureId,
    String state,
  ) = _FixtureStateCondition;

  const factory TownStateCondition.fixtureLocked(
    String fixtureId,
    bool locked,
  ) = _FixtureLockedCondition;

  const factory TownStateCondition.thingOnSurface(
    String thingId,
    String surfaceId,
  ) = _ThingOnSurfaceCondition;

  const factory TownStateCondition.thingHeld(String thingId) =
      _ThingHeldCondition;

  const factory TownStateCondition.thingVisible(
    String thingId, {
    bool visible,
  }) = _ThingVisibleCondition;

  const factory TownStateCondition.thingLiquid(
    String thingId,
    String? liquidId,
  ) = _ThingLiquidCondition;

  const factory TownStateCondition.thingPours(
    String thingId, {
    int? equals,
    int? atMost,
    int? atLeast,
  }) = _ThingPoursCondition;

  const factory TownStateCondition.guestLocation(
    String npcId,
    String location,
  ) = _GuestLocationCondition;

  const factory TownStateCondition.guestVisible(String npcId, {bool visible}) =
      _GuestVisibleCondition;

  const factory TownStateCondition.mamaMode(
    TownMamaMode mode, {
    String? busySpotId,
  }) = _MamaModeCondition;

  const factory TownStateCondition.cosmeticActive(String cosmeticId) =
      _CosmeticActiveCondition;

  const factory TownStateCondition.counterAtLeast(String counterKey, int min) =
      _CounterAtLeastCondition;

  const factory TownStateCondition.all(List<TownStateCondition> conditions) =
      _AllCondition;

  const factory TownStateCondition.any(List<TownStateCondition> conditions) =
      _AnyCondition;

  const factory TownStateCondition.not(TownStateCondition condition) =
      _NotCondition;

  const factory TownStateCondition.custom(
    bool Function(TownRoomPlaySnapshot) predicate,
  ) = _CustomCondition;

  bool evaluate(TownRoomPlaySnapshot state);
}

final class _AlwaysCondition extends TownStateCondition {
  const _AlwaysCondition();

  @override
  bool evaluate(TownRoomPlaySnapshot state) => true;
}

final class _FlagCondition extends TownStateCondition {
  const _FlagCondition(this.key, {this.equals = true});

  final String key;
  final Object? equals;

  @override
  bool evaluate(TownRoomPlaySnapshot state) => state.flags[key] == equals;
}

final class _FlagNotSetCondition extends TownStateCondition {
  const _FlagNotSetCondition(this.key);

  final String key;

  @override
  bool evaluate(TownRoomPlaySnapshot state) {
    final v = state.flags[key];
    return v == null || v == false;
  }
}

final class _QuestDoneCondition extends TownStateCondition {
  const _QuestDoneCondition(this.questId);

  final String questId;

  @override
  bool evaluate(TownRoomPlaySnapshot state) =>
      state.doneQuestIds.contains(questId);
}

final class _FixtureStateCondition extends TownStateCondition {
  const _FixtureStateCondition(this.fixtureId, this.state);

  final String fixtureId;
  final String state;

  @override
  bool evaluate(TownRoomPlaySnapshot state) =>
      state.fixtures[fixtureId]?.state == this.state;
}

final class _FixtureLockedCondition extends TownStateCondition {
  const _FixtureLockedCondition(this.fixtureId, this.locked);

  final String fixtureId;
  final bool locked;

  @override
  bool evaluate(TownRoomPlaySnapshot state) =>
      state.fixtures[fixtureId]?.locked == locked;
}

final class _ThingOnSurfaceCondition extends TownStateCondition {
  const _ThingOnSurfaceCondition(this.thingId, this.surfaceId);

  final String thingId;
  final String surfaceId;

  @override
  bool evaluate(TownRoomPlaySnapshot state) {
    final thing = state.things[thingId];
    return thing != null &&
        thing.visible &&
        !thing.isHeld &&
        thing.surfaceId == surfaceId;
  }
}

final class _ThingHeldCondition extends TownStateCondition {
  const _ThingHeldCondition(this.thingId);

  final String thingId;

  @override
  bool evaluate(TownRoomPlaySnapshot state) => state.heldThingId == thingId;
}

final class _ThingVisibleCondition extends TownStateCondition {
  const _ThingVisibleCondition(this.thingId, {this.visible = true});

  final String thingId;
  final bool visible;

  @override
  bool evaluate(TownRoomPlaySnapshot state) =>
      (state.things[thingId]?.visible ?? false) == visible;
}

final class _ThingLiquidCondition extends TownStateCondition {
  const _ThingLiquidCondition(this.thingId, this.liquidId);

  final String thingId;
  final String? liquidId;

  @override
  bool evaluate(TownRoomPlaySnapshot state) =>
      state.things[thingId]?.liquidId == liquidId;
}

final class _ThingPoursCondition extends TownStateCondition {
  const _ThingPoursCondition(
    this.thingId, {
    this.equals,
    this.atMost,
    this.atLeast,
  });

  final String thingId;
  final int? equals;
  final int? atMost;
  final int? atLeast;

  @override
  bool evaluate(TownRoomPlaySnapshot state) {
    final thing = state.things[thingId];
    if (thing == null) return false;
    final p = thing.poursLeft;
    if (equals != null && p != equals) return false;
    if (atMost != null && p > atMost!) return false;
    if (atLeast != null && p < atLeast!) return false;
    return true;
  }
}

final class _GuestLocationCondition extends TownStateCondition {
  const _GuestLocationCondition(this.npcId, this.location);

  final String npcId;
  final String location;

  @override
  bool evaluate(TownRoomPlaySnapshot state) =>
      state.guests[npcId]?.location == location;
}

final class _GuestVisibleCondition extends TownStateCondition {
  const _GuestVisibleCondition(this.npcId, {this.visible = true});

  final String npcId;
  final bool visible;

  @override
  bool evaluate(TownRoomPlaySnapshot state) =>
      (state.guests[npcId]?.visible ?? false) == visible;
}

final class _MamaModeCondition extends TownStateCondition {
  const _MamaModeCondition(this.mode, {this.busySpotId});

  final TownMamaMode mode;
  final String? busySpotId;

  @override
  bool evaluate(TownRoomPlaySnapshot state) {
    if (state.mama.mode != mode) return false;
    if (busySpotId != null && state.mama.busySpotId != busySpotId) {
      return false;
    }
    return true;
  }
}

final class _CosmeticActiveCondition extends TownStateCondition {
  const _CosmeticActiveCondition(this.cosmeticId);

  final String cosmeticId;

  @override
  bool evaluate(TownRoomPlaySnapshot state) =>
      state.activeCosmetics.contains(cosmeticId);
}

final class _CounterAtLeastCondition extends TownStateCondition {
  const _CounterAtLeastCondition(this.counterKey, this.min);

  final String counterKey;
  final int min;

  @override
  bool evaluate(TownRoomPlaySnapshot state) =>
      (state.counters[counterKey] ?? 0) >= min;
}

final class _AllCondition extends TownStateCondition {
  const _AllCondition(this.conditions);

  final List<TownStateCondition> conditions;

  @override
  bool evaluate(TownRoomPlaySnapshot state) {
    for (final c in conditions) {
      if (!c.evaluate(state)) return false;
    }
    return true;
  }
}

final class _AnyCondition extends TownStateCondition {
  const _AnyCondition(this.conditions);

  final List<TownStateCondition> conditions;

  @override
  bool evaluate(TownRoomPlaySnapshot state) {
    for (final c in conditions) {
      if (c.evaluate(state)) return true;
    }
    return false;
  }
}

final class _NotCondition extends TownStateCondition {
  const _NotCondition(this.condition);

  final TownStateCondition condition;

  @override
  bool evaluate(TownRoomPlaySnapshot state) => !condition.evaluate(state);
}

final class _CustomCondition extends TownStateCondition {
  const _CustomCondition(this.predicate);

  final bool Function(TownRoomPlaySnapshot) predicate;

  @override
  bool evaluate(TownRoomPlaySnapshot state) => predicate(state);
}
