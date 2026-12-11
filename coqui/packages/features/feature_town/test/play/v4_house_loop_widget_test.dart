import 'dart:convert';
import 'dart:io';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart' show TownPointPack;
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/play/family_house_beats.dart';
import 'package:feature_town/src/play/family_house_script.dart';
import 'package:feature_town/src/play/family_house_state.dart';
import 'package:feature_town/src/play/house_loop_save.dart';
import 'package:feature_town/src/town_angled_prop_pack.dart';
import 'package:feature_town/src/town_point_pack_loader.dart';
import 'package:feature_town/src/town_room_screen.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../repo_root.dart';
import '../town_porch_helpers.dart';
import '../town_room_test_helpers.dart';
import '../town_shots_support.dart';

final class _EsV4Pack implements TownPack, HouseTurnsTownPack {
  _EsV4Pack._({
    required this.base,
    required this.dialogueRules,
    required this.signs,
    required this.houseTurns,
  });

  static _EsV4Pack load() {
    final base = TownShotContent.load('es');
    final dir = '${repoRoot().path}/content/town/es';
    Map<String, dynamic> readJson(String name) =>
        jsonDecode(File('$dir/$name').readAsStringSync())
            as Map<String, dynamic>;

    final rules = <TownDialogueRule>[
      for (final r in readJson('dialogue_rules.json')['rules'] as List<dynamic>)
        TownDialogueRule.fromJson(r as Map<String, dynamic>),
    ];
    final signsRaw = readJson('signs.json');
    final signs = <String, String>{
      for (final e in signsRaw.entries)
        if (e.value is String) e.key: e.value as String,
    };
    final turns = HouseTurns.fromJson(readJson('house_v4_turns.json'));
    return _EsV4Pack._(
      base: base.pack,
      dialogueRules: rules,
      signs: signs,
      houseTurns: turns,
    );
  }

  final FakeTownPack base;
  @override
  final List<TownDialogueRule> dialogueRules;
  @override
  final Map<String, String> signs;
  @override
  final HouseTurns houseTurns;

  @override
  Language get language => base.language;
  @override
  TownLayout get layout => base.layout;
  @override
  Map<String, TownItem> get items => base.items;
  @override
  Map<String, TownRoomLayout> get rooms => base.rooms;
  @override
  Map<String, TownNpc> get npcs => base.npcs;
  @override
  Map<int, Map<String, String>> get countWords => base.countWords;
  @override
  Map<String, String> get digitWords => base.digitWords;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TownWorldSpritePack world;
  late CreatorSpritePack creators;
  late TownPointPack pointPack;
  late TownAngledPropPack angledProps;
  late _EsV4Pack pack;

  setUpAll(() {
    world = TownWorldSpritePack.decode(
      File('assets/town_world_manifest.json').readAsStringSync(),
      File('assets/town_world_sprites.bin').readAsBytesSync(),
    );
    creators = CreatorSpritePack.decode(
      File('assets/creator_manifest.json').readAsStringSync(),
      File('assets/creator_sprites.bin').readAsBytesSync(),
    );
    pointPack = TownPointPackLoader.decode(
      File('assets/town_props.tpp').readAsBytesSync(),
    );
    angledProps = TownAngledPropPack.decode(
      File('assets/town_props_angled_manifest.json').readAsStringSync(),
      File('assets/town_props_angled_sprites.bin').readAsBytesSync(),
    );
    pack = _EsV4Pack.load();
  });

  Future<TownRoomScreenState> pumpFrontWithState(
    WidgetTester tester,
    FamilyHouseState houseState, {
    FakeSpeechListener? speech,
  }) async {
    setPhoneViewport(tester);
    final store = FakeKeyValueStore();
    await TownSaveStore.persistWorldFlags(
      store: store,
      worldFlags: {
        HouseLoopSave.worldFlagKey: HouseLoopSave(
          questNumber: houseState.quest,
          scriptState: houseState.toJson(),
        ).toJson(),
      },
      clock: FakeClock(),
    );
    await tester.pumpWidget(
      wrapRoom(
        TownRoomScreen(
          key: UniqueKey(),
          services: makeRoomServices(
            engine: FakeTownEngine(initialState: porchSnapshot()),
            pack: pack,
            clips: FakeClipPlayer(),
            speech: speech,
            townStore: store,
            reduceMotion: true,
          ),
          spritePack: creators,
          worldSprites: world,
          pointPack: pointPack,
          angledPropPack: angledProps,
          lifeStage: TownSaveStore.lifeStageKid,
          onOpenMap: () {},
        ),
      ),
    );
    await tester.pump();
    final state = tester.state<TownRoomScreenState>(
      find.byType(TownRoomScreen),
    );
    state.setCameraZoom(1, pin: true);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    return state;
  }

  testWidgets(
    'real house_v4 rules place abuela and papa in npcHitRects at Q01.3, Q03.2, Q08.3, and Q14.10',
    (tester) async {
      // Q01.3: Abuela at window with shutters open
      final q01State = FamilyHouseState()
        ..step = FamilyHouseStep.q1MeetAbuela
        ..quest = 1
        ..porchShutters = 'open'
        ..abuelaAt = 'at_window'
        ..abuelaSpot = 'guest_abuela_spot';
      final sQ01 = await pumpFrontWithState(tester, q01State);
      expect(sQ01.roomHost?.script, isA<FamilyHouseScript>());
      expect(sQ01.npcHitRects['abuela'], isNotNull);
      expect(sQ01.npcHitRects['abuela']!.w, greaterThan(0));
      expect(sQ01.npcHitRects['abuela']!.h, greaterThan(0));

      // Q03.2: Abuela on porch with held water glass
      final q03State = FamilyHouseState()
        ..step = FamilyHouseStep.q3GiveAbuela1
        ..quest = 3
        ..porchDoor = 'closed'
        ..porchShutters = 'open'
        ..abuelaAt = 'porch'
        ..abuelaSpot = 'guest_abuela_spot'
        ..porchTableWater = 'hidden'
        ..setHeld(
          itemId: 'item_water',
          propId: 'porch_water_glass_full',
          liquidId: 'water',
        );
      final sQ03 = await pumpFrontWithState(tester, q03State);
      expect(sQ03.npcHitRects['abuela'], isNotNull);
      expect(sQ03.npcHitRects['abuela']!.w, greaterThan(0));
      expect(sQ03.npcHitRects['abuela']!.h, greaterThan(0));

      // Q08.3: Papá at window with shutters open
      final q08State = FamilyHouseState()
        ..step = FamilyHouseStep.q8GreetPapi
        ..quest = 8
        ..porchShutters = 'open'
        ..papaAt = 'at_window';
      final sQ08 = await pumpFrontWithState(tester, q08State);
      expect(sQ08.npcHitRects['papa'], isNotNull);
      expect(sQ08.npcHitRects['papa']!.w, greaterThan(0));
      expect(sQ08.npcHitRects['papa']!.h, greaterThan(0));

      // Q14.10: Abuela at window at dusk & Mami seated in porch chair
      final q14State = FamilyHouseState()
        ..step = FamilyHouseStep.q14AbuelaRests
        ..quest = 14
        ..porchDoor = 'closed'
        ..porchShutters = 'open'
        ..abuelaAt = 'at_window'
        ..mamaSeatRoomId = FamilyHouseBeats.frontRoomId
        ..mamaSeatId = 'porch_chair_mama';
      final sQ14 = await pumpFrontWithState(tester, q14State);
      expect(sQ14.npcHitRects['abuela'], isNotNull);
      expect(sQ14.npcHitRects['abuela']!.w, greaterThan(0));
      expect(sQ14.npcHitRects['mama'], isNotNull);
      expect(sQ14.npcHitRects['mama']!.w, greaterThan(0));

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'room entry probes speech availability so Q00 uses non-mic completion path',
    (tester) async {
      final state = await pumpFrontWithState(
        tester,
        FamilyHouseState(),
        speech: FakeSpeechListener(isAvailable: false),
      );
      state.roomHost!.tapNpc('mama');
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
      final script = state.roomHost!.script as FamilyHouseScript;
      expect(script.debugState.step, FamilyHouseStep.q1TapDoor);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'transient speech.available() == false recovers on next probeAvailability while fatal speech error latches session unavailable',
    (tester) async {
      final speech = FakeSpeechListener(
        isAvailable: false,
        instant: true,
        scriptedResults: [SpeechResult(error: 'audio-capture')],
      );
      final state = await pumpFrontWithState(
        tester,
        FamilyHouseState(),
        speech: speech,
      );

      // Initial probe on room entry saw available == false without latching session unavailable.
      expect(state.parts.session.speechProbedAvailable, isFalse);
      expect(state.parts.session.speechUnavailableThisSession, isFalse);
      expect(state.roomHost!.isSpeechAvailable, isFalse);

      // Transient offline blip clears -> subsequent probeAvailability recovers live speech availability.
      speech.isAvailable = true;
      await state.parts.speech.probeAvailability();
      expect(state.parts.session.speechProbedAvailable, isTrue);
      expect(state.parts.session.speechUnavailableThisSession, isFalse);
      expect(state.roomHost!.isSpeechAvailable, isTrue);

      // If speechProbedAvailable was false and mic recovers on press without re-entering,
      // _runMicTurn sets speechProbedAvailable = true immediately.
      state.parts.session.speechProbedAvailable = false;
      speech.scriptedResults!.insert(0, SpeechResult(error: 'aborted'));
      final recoverMicFuture = state.parts.speech.handleMicPressed();
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      await recoverMicFuture;
      expect(state.parts.session.speechProbedAvailable, isTrue);
      expect(state.parts.session.speechUnavailableThisSession, isFalse);
      expect(state.roomHost!.isSpeechAvailable, isTrue);

      // Fatal 'audio-capture' watchdog/error during a live speech turn latches session unavailable.
      state.roomHost!.tapNpc('mama');
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
      expect(state.activeScript?.speechPrompt, isNotNull);
      final micFuture = state.parts.speech.handleMicPressed();
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      await micFuture;
      expect(state.parts.session.speechUnavailableThisSession, isTrue);
      expect(state.roomHost!.isSpeechAvailable, isFalse);

      // Once latched fatally, later available == true does not re-enable speech in this session.
      await state.parts.speech.probeAvailability();
      expect(state.roomHost!.isSpeechAvailable, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
