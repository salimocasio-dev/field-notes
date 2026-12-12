part of 'v4_house_loop_playthrough_test.dart';

final class _RecordedPack extends _EsV4Pack implements RecordedClipsTownPack {
  _RecordedPack(_EsV4Pack source, Set<String> beats)
    : recordedClipIds = {
        for (final rule in source.dialogueRules)
          if (beats.contains(rule.criteria['beat']) && rule.clipId != null)
            rule.clipId!,
      },
      super._(
        base: source.base,
        dialogueRules: source.dialogueRules,
        signs: source.signs,
        houseTurns: source.houseTurns,
      );

  @override
  final Set<String> recordedClipIds;
}

void _build31Cases(_EsV4Pack pack) {
  const front = FamilyHouseBeats.frontRoomId;
  const living = FamilyHouseBeats.livingRoomId;
  const kitchen = FamilyHouseBeats.kitchenRoomId;
  const patio = FamilyHouseBeats.patioRoomId;
  const bath = FamilyHouseBeats.bathroomRoomId;
  const door = 'door_to_living';

  _PlayRunner resume(
    FamilyHouseStep step,
    String room, {
    void Function(FamilyHouseState)? arrange,
    TownPack? content,
  }) {
    final state = FamilyHouseState();
    FamilyHouseQuestHelpers.advanceStep(state, step);
    arrange?.call(state);
    final run = _PlayRunner(
      pack: content ?? pack,
      store: _TownProgressFakeStore(),
      sex: CharacterSex.female,
    );
    run.worldFlags = {
      HouseLoopSave.worldFlagKey: HouseLoopSave(
        questNumber: state.quest,
        scriptState: state.toJson(),
      ).toJson(),
    };
    run.bootRoom(room);
    return run;
  }

  for (final (step, destination) in [
    (FamilyHouseStep.q9CheckAbuela, kitchen),
    (FamilyHouseStep.q11NeedMessy, living),
  ]) {
    for (final room in FamilyHouseBeats.allRoomIds.where(
      (r) => r != destination,
    )) {
      test('cold $step returns from $room without skipping the task', () {
        final run = resume(step, room);
        for (var i = 0; i < 2 && run.currentRoomId != destination; i++) {
          final via = run.script.guidedDoorwayId;
          expect(via, isNotNull);
          expect(run.script.hiddenDoorwayIds, isNot(contains(via)));
          expect(run.host.tapDoor(via!), isTrue);
        }
        expect(run.currentRoomId, destination);
        expect(run.script.debugState.step, step);
        expect(run.spokenBeats, isNotEmpty);
      });
    }
  }
  for (final (step, right) in [
    (FamilyHouseStep.q10GoFrontJuice, 'door_to_front'),
    (FamilyHouseStep.q12GoFrontWater, 'door_to_front'),
    (FamilyHouseStep.q13NeedHungry, 'door_to_kitchen'),
    (FamilyHouseStep.q15NeedMessySelf, 'door_to_bathroom'),
  ]) {
    test('$step rejects a wrong exit and guides the next attempt', () {
      final run = resume(step, living);
      run.host.tapDoor('door_to_bedroom');
      expect(run.currentRoomId, living);
      expect(run.script.debugState.doorWasHelped, isTrue);
      expect(run.script.guidedDoorwayId, right);
      expect(run.host.tapDoor(right), isTrue);
      expect(run.currentRoomId, isNot(living));
    });
  }

  for (final (step, room, beat) in [
    (FamilyHouseStep.q6JuiceOffer, front, 'q06_4_u1'),
    (FamilyHouseStep.q9HungryChoice, kitchen, 'q09_3_u1'),
    (FamilyHouseStep.q9AnotherGuineo, kitchen, 'q09_6_u1'),
    (FamilyHouseStep.q12WantPlay, patio, 'q12_5_u1'),
  ]) {
    test('$step accepts once from the presentation of the question', () {
      final run = resume(step, room);
      run.script.restore(run.script.save());
      run.host.enter();
      expect(run.script.hasChoiceDock, isFalse);
      expect(run.host.pickChoice('yes'), isFalse);
      final question = run._queue.singleWhere(
        (l) => l.lineKey!.startsWith(beat),
      );
      run.host.beatStarted(question.lineKey!);
      expect(run.script.hasChoiceDock, isTrue);
      expect(run.host.pickChoice('no'), isTrue);
      expect(run.script.hasChoiceDock, isFalse);
      expect(run.host.pickChoice('yes'), isFalse);
      if (step == FamilyHouseStep.q6JuiceOffer) {
        expect(run.host.tapNpc('abuela'), isFalse);
        expect(run.script.debugState.q06ChoseYes, isFalse);
        run._queue.clear();
        run.bootRoom(front);
        expect(run.script.debugState.step, FamilyHouseStep.q7PickGlass);
        expect(run.script.debugState.q06ChoseYes, isFalse);
        expect(run.script.heldItem, isNull);
      }
    });
  }

  test(
    'water request starts before pickup and credits each completed line once',
    () {
      final run = resume(FamilyHouseStep.q2CloseDoor, front);
      final h = run.host;
      final key = pack.items['verb_want_1sg']!.progressKey;
      int exposures() => run.store.word(key)?.oida ?? 0;
      expect(h.tapDoor(door), isTrue);
      expect(h.tapProp('porch_table_water'), isFalse);
      expect(run.script.highlightTargetId, isNull);
      h.beatStarted('q03_1_u1');
      expect(exposures(), 0);
      expect(h.tapProp('porch_table_water'), isFalse);
      h.beatCompleted('q03_1_u1');
      h.beatCompleted('q03_1_u1');
      expect(exposures(), 1);
      h.beatStarted('q03_1_u2');
      expect(h.tapProp('porch_table_water'), isTrue);
      expect(run._queue.last.lineKey, 'q03_2_u1');
      expect(run._queue.last.asksForAction, isTrue);
      expect(h.tapNpc('abuela'), isTrue);
      expect(h.tapProp('porch_table_water'), isFalse);
      h.beatStarted('q03_3_u1');
      expect(h.tapProp('porch_table_water'), isTrue);
      expect(h.tapNpc('abuela'), isTrue);
      for (final (request, drink, recipient) in [
        ('q04_1_u2', 'juice', 'abuela'),
        ('q04_2_u3', 'juice', 'mama'),
        ('q04_5_u1', 'water', 'mama'),
      ]) {
        final prop = 'porch_table_$drink';
        expect(h.tapProp(prop), isFalse, reason: request);
        h.beatStarted(request);
        expect(h.tapProp(prop), isTrue, reason: request);
        expect(run._queue.last.asksForAction, isTrue);
        expect(h.tapNpc(recipient), isTrue);
      }
      expect(h.tapProp('porch_table_water'), isFalse);
      h.beatStarted('q05_1_u1');
      expect(h.tapProp('porch_table_water'), isTrue);
      expect(h.tapProp('plant_big_planter'), isFalse);
      h.beatStarted('q05_2_u1');
      expect(h.tapProp('plant_big_planter'), isTrue);
    },
  );

  for (final started in [true, false]) {
    test('Q05 reload keeps uncredited teaching once, started=$started', () {
      final run = resume(FamilyHouseStep.q5PickWater1, front);
      expect(run.host.tapProp('porch_table_water'), isTrue);
      final beat = run._queue.last.lineKey!;
      if (started) run.host.beatStarted(beat);
      final key = pack.items['adj_big']!.progressKey;
      expect(run.store.isMet(key), isFalse);
      run._queue.clear();
      run.bootRoom(front);
      expect(run.store.word(key)?.oida, 1);
      expect(run.host.houseSave.taughtLedger[key]?.quest, 5);
      run.bootRoom(front);
      expect(run.host.tapProp('plant_big_planter'), isTrue);
      expect(run.store.word(key)?.oida, 1);
    });
  }

  test('Q05 mid-line plant taps teach both sizes exactly once for Q12', () {
    final run = resume(
      FamilyHouseStep.q5PickWater1,
      front,
      content: _RecordedPack(pack, {
        'q12_6_u1',
        'q12_6_u2',
        'q12_7_u1',
        'q12_7_u2',
      }),
    );
    final h = run.host;
    expect(h.tapProp('porch_table_water'), isTrue);
    for (final (beat, prop, word) in [
      ('q05_2_u1', 'plant_big_planter', 'adj_big'),
      ('q05_3_u1', 'plant_small_pot_1', 'adj_small'),
    ]) {
      final key = pack.items[word]!.progressKey;
      expect(run._queue.last.lineKey, beat);
      expect(h.tapProp(prop), isFalse);
      h.beatStarted(beat);
      expect(run.store.isMet(key), isFalse);
      expect(h.tapProp(prop), isTrue);
      expect(run.store.isMet(key), isTrue);
      expect(h.houseSave.taughtLedger[key]?.quest, 5);
      expect(run.store.word(key)?.oida, 1);
      h.beatCompleted(beat);
      expect(run.store.word(key)?.oida, 1);
    }
    // Incidental vocabulary still needs the full line.
    expect(run.store.word(pack.items['verb_knock']!.progressKey), isNull);

    // Skip to the recorded ball rounds with the very same ledger and store.
    final balls = FamilyHouseState()..q12Draw = 'GP';
    FamilyHouseQuestHelpers.advanceStep(balls, FamilyHouseStep.q12Ball1);
    h.houseSave.setQuestNumber(12);
    h.houseSave.scriptState
      ..clear()
      ..addAll(balls.toJson());
    run.worldFlags = {HouseLoopSave.worldFlagKey: h.houseSave.toJson()};
    run._queue.clear();
    run.bootRoom(patio);
    for (final size in ['big', 'small']) {
      expect(run.host.tapProp('patio_ball_$size'), isTrue);
      expect(run.store.word(pack.items['adj_$size']!.progressKey)?.ear.n, 1);
      run.pumpAudio();
    }
  });

  test('Q03 wrong pickup and interrupted request earn no teaching credit', () {
    final run = resume(FamilyHouseStep.q2CloseDoor, front);
    final h = run.host;
    h.tapDoor(door);
    h.beatStarted('q03_1_u2');
    expect(h.tapProp('porch_table_juice'), isTrue);
    run.script.onBeatsInterrupted({'q03_1_u2'});
    expect(h.tapProp('porch_table_water'), isTrue);
    expect(run.store.isMet(pack.items['item_water']!.progressKey), isFalse);
  });

  test('Q05 the completed request and subsequent tap share one credit', () {
    final run = resume(FamilyHouseStep.q5PickWater1, front);
    run.host.tapProp('porch_table_water');
    run.pumpAudio();
    final key = pack.items['adj_big']!.progressKey;
    expect(run.store.word(key)?.oida, 1);
    expect(run.host.tapProp('plant_big_planter'), isTrue);
    expect(run.store.word(key)?.oida, 1);
  });

  test('Q14.6 repeats Abuela’s line and keeps Mamá’s help separate', () {
    final run = resume(FamilyHouseStep.q14NeedThirstJuice, front);
    for (final helped in [false, true]) {
      run.script.debugState.helpShown = helped;
      final line = FamilyHouseBeats.promptLineForStep(
        run.script.debugState,
        front,
      )!;
      final rule = pack.dialogueRules.singleWhere(
        (r) => r.criteria['beat'] == line.lineKey,
      );
      expect(line.speakerId, rule.criteria['speaker']);
    }
  });

  for (final index in [1, 2]) {
    test(
      'Q05 waters pot $index and restores only that pot without split cues',
      () {
        final run = resume(FamilyHouseStep.q5TapSmall, front);
        expect(run.host.tapProp('plant_small_pot_$index'), isTrue);
        expect(run.host.tapProp('porch_table_water'), isFalse);
        run.pumpAudio();
        expect(run.host.tapProp('porch_table_water'), isTrue);
        expect(run.script.softOutlineTargetIds, isEmpty);
        expect(run.host.tapProp('plant_small_pot_$index'), isTrue);
        expect(run.script.highlightTargetId, isNull);
        expect(run.script.activeNeedCue, isNull);
        run.script.restore(run.script.save());
        expect(run.script.propStates['plant_small_pot_$index'], 'watered');
        expect(
          run.script.propStates['plant_small_pot_${3 - index}'],
          'drooping',
        );
        expect(run.script.activeNeedCue, isNull);
      },
    );
  }

  test(
    'Q08 facade includes its door, then a single presented request opens it',
    () {
      final run = resume(FamilyHouseStep.q8TapHouse, front);
      expect(run.host.tapDoor(door), isTrue);
      expect(run.script.debugState.step, FamilyHouseStep.q8CheckPuerta);
      expect(run.script.debugState.helpShown, isFalse);
      final open = resume(FamilyHouseStep.q8OpenDoorPapi, front);
      expect(open.host.tapDoor(door), isTrue);
      expect(open.host.tapDoor(door), isFalse);
      open.host.beatStarted('q08_5_u1');
      expect(open.host.tapDoor(door), isTrue);
      expect(open.currentRoomId, living);
    },
  );

  for (final (step, room, beat) in [
    (FamilyHouseStep.q8OpenDoorPapi, front, 'q08_4_u1'),
    (FamilyHouseStep.q9CheckAbuela, kitchen, 'q09_2_u1'),
    (FamilyHouseStep.q14CheckCasa, front, 'q14_3_u1'),
    (FamilyHouseStep.q14CheckSilla, front, 'q14_7_u1'),
    (FamilyHouseStep.q14CheckVaso, front, 'q14_8_u1'),
    (FamilyHouseStep.q15CheckAbre, front, 'q15_1_u1'),
  ]) {
    test('$step repeats a neutral instruction on resume and timeout', () {
      final run = resume(step, room);
      expect(run.spokenBeats.last, beat);
      run.host.checkTimeout();
      expect(run._queue.single.lineKey, beat);
      expect(run._queue.single.recordOnComplete, isFalse);
      expect(run.script.debugState.helpShown, isFalse);
    });
  }
  for (final (step, room) in [
    (FamilyHouseStep.q14NeedTired, front),
    (FamilyHouseStep.q12GoFrontWater, living),
    (FamilyHouseStep.q13NeedHungry, bath),
  ]) {
    test('$step first lap has a visible need and a four second wait', () {
      final run = resume(step, room);
      expect(run.script.checkTimeout, const Duration(seconds: 4));
      expect(run.script.activeNeedCue, isNotNull);
    });
  }
  test(
    'thirst, carried juice, and cleanup follow Papi through Q10 and Q11',
    () {
      final run = resume(FamilyHouseStep.q10GoFrontJuice, living);
      expect(run.script.activeNeedCue?.icon, RoomNeedIcon.thirstGrey);
      expect(run.script.activeNeedCue?.targetId, 'papa');
      expect(run.script.guidedDoorwayId, 'door_to_front');
      run.host.tapDoor('door_to_front');
      expect(run.host.tapProp('porch_table_juice'), isTrue);
      run.host.idle();
      expect(run._queue.last.lineKey, 'q10_4_u1');
      run.pumpAudio();
      run.host.tapDoor(door);
      expect(run.host.tapNpc('papa'), isTrue);
      expect(run.script.propStates['living_empty_glass'], 'on_sofa');
      expect(run.host.tapProp('living_empty_glass'), isFalse);
      run.host.beatStarted('q11_1_u1');
      expect(run.host.tapProp('living_empty_glass'), isTrue);
      expect(run.script.propStates['living_empty_glass'], 'held');
      expect(run.host.tapProp('living_table'), isTrue);
      expect(run.script.propStates['living_empty_glass'], 'on_table');
    },
  );
  test(
    'Q14 leaves the glass on the table through praise and grants water once',
    () {
      final run = resume(
        FamilyHouseStep.q14CheckVaso,
        front,
        arrange: (s) => s.porchChairEmptyGlass = 'on_chair',
      );
      expect(run.host.tapProp('porch_chair_empty_glass'), isTrue);
      expect(run.host.tapProp('porch_chair_empty_glass'), isFalse);
      expect(run.script.propStates['porch_chair_empty_glass'], 'on_table');
      expect(run.script.heldItem, isNull);
      run.pumpAudio();
      expect(run.script.heldItem?.itemId, 'item_water');
      expect(run.spokenBeats.last, 'q14_9_u1');
    },
  );
  for (final (step, room, seat) in [
    (FamilyHouseStep.q11KidSofa, living, 'living_sofa'),
    (FamilyHouseStep.q14NeedTired, front, 'porch_chair_kid'),
    (FamilyHouseStep.q15CheckSeSienta, living, 'living_sofa'),
    (FamilyHouseStep.q15CheckSeSienta, living, 'living_chair'),
  ]) {
    test('$step $seat stays occupied during praise', () {
      final run = resume(step, room);
      expect(run.host.tapChair(seat), isTrue);
      final praise = run._queue.first.lineKey!;
      run.host.beatStarted(praise);
      expect(run.script.playerSeatId, isNotNull);
      expect(run.script.npcs['mama']?.seatId, isNot(run.script.playerSeatId));
      run.host.beatCompleted(praise);
      expect(run.script.playerSeatId, isNull);
    });
  }
  test(
    'Q15 shutters describe only real changes and opening waits for praise',
    () {
      final run = resume(
        FamilyHouseStep.q15CheckAbre,
        front,
        arrange: (s) => s.porchShutters = 'open',
      );
      run.host.tapProp(FamilyHouseBeats.shutterPropId);
      run.host.tapProp(FamilyHouseBeats.shutterPropId);
      expect(run._queue.map((l) => l.lineKey), ['q15_1_h1', 'q15_1_u1']);
      expect(run.host.tapDoor(door), isTrue);
      expect(run.host.tapDoor(door), isFalse);
      expect(run.currentRoomId, front);
      run.pumpAudio();
      expect(run.currentRoomId, living);
    },
  );

  test('migrated Q13 preserves the allocated fruit and points at Eat', () {
    final run = resume(FamilyHouseStep.q13WashHands, bath);
    run.script.restore({'scriptVersion': 3, 'step': 'q13WashHands'});
    run.host.enter();
    run.pumpAudio();
    expect(run.script.debugState.guineoBunch, 1);
    expect(run.host.tapProp('bathroom_sink'), isTrue);
    run.pumpAudio();
    run.host.tapDoor(door);
    run.host.tapDoor('door_to_kitchen');
    expect(run.script.debugState.guineoBunch, 1);
    expect(run.host.tapProp('kitchen_guineo'), isTrue);
    expect(run.script.highlightTargetId, RoomHighlight.heldItem);
    expect(run._queue.last.asksForAction, isTrue);
    expect(run.script.checkTimeout, const Duration(seconds: 4));
    expect(run.host.drinkHeld(), isTrue);
    expect(run.script.heldItem, isNull);
  });
  for (final both in [false, true]) {
    test(
      'Q12 grades size contrasts only with both recordings (both=$both)',
      () {
        final content = _RecordedPack(pack, {
          'q12_6_u1',
          'q12_7_u1',
          if (both) ...['q12_6_u2', 'q12_7_u2'],
        });
        final run = resume(
          FamilyHouseStep.q12Ball1,
          patio,
          content: content,
          arrange: (s) => s.q12Draw = 'GP',
        );
        for (final size in ['big', 'small']) {
          final key = pack.items['adj_$size']!.progressKey;
          (run.store as _TownProgressFakeStore).markMet(key);
          expect(run.host.tapProp('patio_ball_$size'), isTrue);
          expect(run.store.word(key)?.ear.n ?? 0, both ? 1 : 0);
          run.pumpAudio();
        }
      },
    );
  }
  test(
    'typed tutorial success is distinct from misses, help and a late result',
    () {
      final run = resume(FamilyHouseStep.q0SayMami, front);
      final h = run.host;
      final wrong = pack.items['item_chair']!.lemma;
      expect(h.tapNpc('mama'), isTrue);
      run.pumpAudio();
      expect(
        h.speechOutcome(transcript: '', recognized: false),
        ScriptSpeechOutcome.unusable,
      );
      run.pumpAudio();
      expect(
        h.speechOutcome(transcript: wrong, recognized: true),
        ScriptSpeechOutcome.retry,
      );
      expect(
        h.speechOutcome(transcript: wrong, recognized: true),
        ScriptSpeechOutcome.cancelled,
      );
      run.pumpAudio();
      expect(
        h.speechOutcome(transcript: wrong, recognized: true),
        ScriptSpeechOutcome.assisted,
      );
      final next = resume(FamilyHouseStep.q0SayMami, front);
      next.host.tapNpc('mama');
      next.pumpAudio();
      expect(
        next.host.speechOutcome(
          transcript: pack.items['item_mom']!.lemma,
          recognized: true,
        ),
        ScriptSpeechOutcome.correct,
      );
    },
  );
  for (final (step, reminder, initial) in [
    (FamilyHouseStep.q8OpenDoorPapi, 'q08_4_u1', 'open'),
    (FamilyHouseStep.q14CheckCierra, 'q14_4_u1', 'closed'),
  ]) {
    test('repeated shutter tap at $step uses a neutral line', () {
      final run = resume(
        step,
        front,
        arrange: (s) => s.porchShutters = initial,
      );
      run.host.tapProp(FamilyHouseBeats.shutterPropId);
      final changed = run.script.debugState.porchShutters;
      expect(changed, isNot(initial));
      run.host.tapProp(FamilyHouseBeats.shutterPropId);
      expect(run.script.debugState.porchShutters, changed);
      expect(run._queue.last.lineKey, reminder);
      expect(run._queue.last.recordOnComplete, isFalse);
    });
  }
}
