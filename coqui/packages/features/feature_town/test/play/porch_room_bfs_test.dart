import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/play/house_loop_save.dart';
import 'package:feature_town/src/play/porch_room_script.dart';
import 'package:feature_town/src/play/room_script.dart';
import 'package:feature_town/src/rooms/specs/front.dart';
import 'package:feature_town/src/town_angled_prop_pack.dart';
import 'package:feature_town/src/town_point_pack_loader.dart';
import 'package:feature_town/src/town_room_visuals.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:flutter_test/flutter_test.dart';

import '../repo_root.dart';
import '../town_shots_support.dart';

typedef _P = PorchRoomScript;

/// Saved fields left out of the state key.
///
/// They only choose which line is spoken and never gate a state change, so two
/// saves that differ in them alone have the same transitions apart from the
/// chosen line. Merging them is therefore a sound abstraction of the search.
const _lineOnly = ['pickedUp', 'windowChatSaid', 'entered'];

const _questCount = 6;

/// Counts what one step asked of its host.
class _Ctx implements RoomCtx {
  int lines = 0;
  final List<String> finished = [];
  final Set<String> lineKeys = {};
  final HouseLoopSave _houseSave = HouseLoopSave();

  void reset() {
    lines = 0;
    finished.clear();
  }

  /// The beats the Spanish pack really has; `hasLine` answers from it.
  Set<String> packBeats = const {};

  @override
  bool hasLine(String lineKey) => packBeats.contains(lineKey);

  @override
  void say(
    String lineKey, {
    String? speakerId,
    bool asksForAction = false,
    bool recordOnComplete = true,
  }) {
    lines++;
    lineKeys.add(lineKey);
  }

  @override
  WordPhase wordPhase(String itemId) => WordPhase.fresh;
  @override
  bool openForSpeaking(String itemId) => false;
  @override
  int mouthAttempts(String itemId) => 0;
  @override
  int mouthCorrect(String itemId) => 0;
  @override
  bool get speaksInStories => true;
  @override
  bool get isQuietMode => false;
  @override
  bool get isSpeechAvailable => true;
  @override
  void gradeMouth(String itemId, {required bool ok}) {}
  @override
  void sayUnrecognized(String speakerId) {}
  @override
  void playNeutralTone() {}
  @override
  void playRightTone() {}
  @override
  void resetReportedQuests() {}
  @override
  void taught(String itemId) {}
  @override
  void metContext(String itemId, {bool hear = true}) {}
  @override
  void heardInLine(String itemId) {}
  @override
  void sleepAtHome() {}
  @override
  void checked(String itemId, {required bool passed, bool spoken = false}) {}
  @override
  void cancelCheckForQuest(String itemId) {}
  @override
  HouseLoopSave get houseSave => _houseSave;
  @override
  CharacterSex get learnerSex => CharacterSex.male;

  @override
  void done(String questId) => finished.add(questId);
  @override
  void enterDoor(String doorwayId) {}
  @override
  Future<bool?> ask(String promptKey) async => null;
  @override
  RoomWorld get world => throw UnsupportedError('the porch reads no world');
}

typedef _Action = ({
  String name,
  bool isTap,
  String? npcId,
  void Function(_P s, _Ctx c) run,
});

List<_Action> _actions() {
  _Action tap(String name, void Function(_P, _Ctx) run, {String? npcId}) =>
      (name: name, isTap: true, npcId: npcId, run: run);
  _Action other(String name, void Function(_P, _Ctx) run) =>
      (name: name, isTap: false, npcId: null, run: run);
  return [
    for (final t in _P().targets.values)
      if (t.kind == RoomTargetKind.prop)
        tap('prop ${t.id}', (s, c) => s.onTapProp(c, t.id)),
    for (final chair in [_P.kidChairFixtureId, _P.mamaChairFixtureId])
      tap('chair $chair', (s, c) => s.onTapChair(c, chair)),
    for (final npc in [_P.companionMamaId, _P.guestAbuelaId])
      tap('npc $npc', (s, c) => s.onTapNpc(c, npc), npcId: npc),
    tap('door', (s, c) => s.onTapDoor(c, _P.livingDoorwayId)),
    other('self', (s, c) => s.onTapSelf(c)),
    other('drink', (s, c) => s.onDrinkHeld(c)),
    other('put down', (s, c) => s.onPutDownHeld(c)),
    other('idle', (s, c) => s.onIdle(c)),
  ];
}

/// Whether a point is walkable in the built porch scene.
bool Function(TownPoint) _porchWalkable() {
  final content = TownShotContent.load('es');
  final room = content.rooms[_P.porchRoomId]!;
  final bundle = TownRoomVisualBundle.build(
    layout: room,
    pack: content.castPack(room, const ['mama']),
    isHomeBuilding: true,
    worldSprites: TownWorldSpritePack.decode(
      File('assets/town_world_manifest.json').readAsStringSync(),
      File('assets/town_world_sprites.bin').readAsBytesSync(),
    ),
    pointPack: TownPointPackLoader.decode(
      File('assets/town_props.tpp').readAsBytesSync(),
    ),
    angledPropPack: TownAngledPropPack.decode(
      File('assets/town_props_angled_manifest.json').readAsStringSync(),
      File('assets/town_props_angled_sprites.bin').readAsBytesSync(),
    ),
    initialBlock: TownTimeBlock.morning,
  );
  return (TownPoint p) => bundle.runtime.isWalkable(p.x, p.y);
}

/// The key one state is known by, made from its [save], which it consumes.
String _key(Map<String, Object?> save) {
  _lineOnly.forEach(save.remove);
  return jsonEncode(save);
}

void main() {
  test('every reachable porch state is sound and can still be finished', () {
    final watch = Stopwatch()..start();
    final walkable = _porchWalkable();
    final seatIds = {for (final s in familyHouseFront3dSpec.seats) s.id};
    final actions = _actions();
    final ctx = _Ctx();
    final dir = '${repoRoot().path}/content/town/es';
    final rules =
        (jsonDecode(File('$dir/dialogue_rules.json').readAsStringSync())
                as Map<String, dynamic>)['rules']
            as List<dynamic>;
    final packItemIds = {
      for (final i
          in (jsonDecode(File('$dir/items.json').readAsStringSync())
                  as Map<String, dynamic>)['items']
              as List<dynamic>)
        (i as Map<String, dynamic>)['id'] as String,
    };
    ctx.packBeats = {
      for (final r in rules.cast<Map<String, dynamic>>())
        if (r['clipId'] != null) (r['criteria'] as Map)['beat'] as String?,
    }.whereType<String>().toSet();
    final wanted = <String>{};
    final heldItemIds = <String>{};

    final ids = <String, int>{};
    final saves = <String>[];
    final goals = <int>[];
    // The done quests each state's `quests` view shows, one bit per quest.
    final shown = <int>[];
    final questBits = <String, int>{};
    int bitOf(String quest) =>
        questBits.putIfAbsent(quest, () => 1 << questBits.length);
    // `actions.length` targets per state, in state order.
    final edges = <int>[];

    void checkViews(_P s) {
      for (final npc in s.npcs.values) {
        final spot = npc.spotId;
        if (spot != null) {
          final point = familyHouseFrontSafeSpots[spot];
          if (point == null || !walkable(point)) {
            fail('${npc.npcId} stands on a bad spot: $spot');
          }
        }
        if (npc.seatId != null && !seatIds.contains(npc.seatId)) {
          fail('${npc.npcId} sits on no seat: ${npc.seatId}');
        }
        final wants = npc.wants;
        if (wants != null) {
          if (!packItemIds.contains(wants)) {
            fail('${npc.npcId} wants no pack item: $wants');
          }
          wanted.add(wants);
        }
      }
      final held = s.heldItem?.itemId;
      if (held != null) heldItemIds.add(held);
      if (s.playerSeatId != null && !seatIds.contains(s.playerSeatId)) {
        fail('the kid sits on no seat: ${s.playerSeatId}');
      }
    }

    int idOf(_P s) => ids.putIfAbsent(_key(s.save()), () {
      checkViews(s);
      var done = 0;
      var finished = 0;
      for (final quest in s.quests) {
        if (!quest.isDone) continue;
        done |= bitOf(quest.id);
        finished++;
      }
      if (finished == _questCount) goals.add(saves.length);
      shown.add(done);
      saves.add(jsonEncode(s.save()));
      return saves.length - 1;
    });

    idOf(_P());
    for (var state = 0; state < saves.length; state++) {
      final data = jsonDecode(saves[state]) as Map<String, dynamic>;
      final npcs = (_P()..restore(data)).npcs;
      for (final action in actions) {
        final npc = action.npcId;
        if (npc != null && !npcs[npc]!.visible) {
          edges.add(state);
          continue;
        }
        final s = _P()..restore(data);
        ctx.reset();
        action.run(s, ctx);
        final to = idOf(s);
        var called = 0;
        for (final quest in ctx.finished) {
          final bit = bitOf(quest);
          if (called & bit != 0) fail('${action.name} finished $quest twice');
          called |= bit;
        }
        // A quest turns done exactly when this step called done() for it.
        if (shown[state] & called != 0 || shown[to] != shown[state] | called) {
          fail(
            '${action.name}: done() ${ctx.finished} does not match the '
            'quests from ${saves[state]} to ${saves[to]}',
          );
        }
        edges.add(to);
      }
    }

    // Search backwards from the finished states.
    final count = saves.length;
    final start = Int32List(count + 1);
    for (final to in edges) {
      start[to + 1]++;
    }
    for (var i = 0; i < count; i++) {
      start[i + 1] += start[i];
    }
    final filled = Int32List(count);
    final from = Int32List(edges.length);
    for (var e = 0; e < edges.length; e++) {
      final to = edges[e];
      from[start[to] + filled[to]++] = e ~/ actions.length;
    }
    final finishable = Uint8List(count);
    final queue = [...goals];
    for (final goal in goals) {
      finishable[goal] = 1;
    }
    for (var i = 0; i < queue.length; i++) {
      final to = queue[i];
      for (var e = start[to]; e < start[to + 1]; e++) {
        final source = from[e];
        if (finishable[source] != 0) continue;
        finishable[source] = 1;
        queue.add(source);
      }
    }
    printOnFailure('${goals.length} finished states');
    expect(goals, isNotEmpty);
    final deadEnds = [
      for (var i = 0; i < count; i++)
        if (finishable[i] == 0) i,
    ];
    expect(
      deadEnds,
      isEmpty,
      reason: deadEnds.isEmpty ? null : saves[deadEnds.first],
    );

    // Every line and word the search heard exists in the Spanish pack.
    final spoken = {
      for (final r in rules.cast<Map<String, dynamic>>())
        if (r['clipId'] != null) (r['criteria'] as Map)['beat'],
    };
    expect(ctx.lineKeys.difference(spoken), isEmpty);
    // Every thing an NPC waits for is one the kid can hold.
    expect(wanted, isNotEmpty);
    expect(wanted.difference(heldItemIds), isEmpty);

    stdout.writeln(
      'porch BFS: $count states, ${goals.length} finished, '
      '${watch.elapsed.inSeconds}s',
    );
  }, timeout: const Timeout(Duration(minutes: 5)));
}
