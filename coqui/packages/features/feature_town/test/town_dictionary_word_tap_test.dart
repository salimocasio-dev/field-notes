import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_town/src/creator_sprite_pack.dart';
import 'package:feature_town/src/room/room_audio_channel.dart';
import 'package:feature_town/src/room/room_caption_card.dart';
import 'package:feature_town/src/town_room_screen.dart';
import 'package:feature_town/src/town_save_store.dart';
import 'package:feature_town/src/town_word_lookup.dart';
import 'package:feature_town/src/town_world_sprite_pack.dart';
import 'package:feature_town/src/wording.dart';
import 'package:flutter_test/flutter_test.dart';

import 'room_audio_channel_fakes.dart';
import 'town_room_test_helpers.dart';

final class _FakeWordDictionary implements WordDictionary {
  _FakeWordDictionary({
    this.languageCode = 'es',
    this.entries = const {},
    this.failingWords = const {},
    Map<String, Completer<List<DictionaryMeaning>>>? pendingLookups,
  }) : pendingLookups = pendingLookups ?? {};

  @override
  final String languageCode;
  final Map<String, List<DictionaryMeaning>> entries;
  final Set<String> failingWords;
  final Map<String, Completer<List<DictionaryMeaning>>> pendingLookups;
  final List<String> queriedWords = [];

  @override
  Future<List<DictionaryMeaning>> lookup(String word) {
    queriedWords.add(word);
    if (failingWords.contains(word) ||
        failingWords.contains(word.toLowerCase())) {
      return Future<List<DictionaryMeaning>>.error(
        StateError('lookup failed for $word'),
      );
    }
    final pending = pendingLookups[word];
    if (pending != null) return pending.future;
    final direct = entries[word];
    if (direct != null) return Future.value(direct);
    final lower = word.toLowerCase();
    for (final entry in entries.entries) {
      if (entry.key.toLowerCase() == lower) {
        return Future.value(entry.value);
      }
    }
    return Future.value(const <DictionaryMeaning>[]);
  }
}

Services _makeDictionaryServices({
  required FakeTownEngine engine,
  required TownPack pack,
  ClipPlayer? clips,
  PhoneVoice? phoneVoice,
  WordDictionary? dictionary,
}) {
  final base = fakeServices(
    clips: clips,
    phoneVoice: phoneVoice,
    reduceMotion: true,
  );
  final store = FakeKeyValueStore();
  return Services(
    progress: base.progress,
    course: base.course,
    clips: base.clips,
    speech: base.speech,
    call: base.call,
    nav: base.nav,
    clock: base.clock,
    rng: base.rng,
    haptics: base.haptics,
    info: base.info,
    pictures: base.pictures,
    storage: (space) =>
        space == TownSaveStore.storageSpace ? store : base.storage(space),
    reduceMotion: base.reduceMotion,
    entitlements: base.entitlements,
    progressStores: base.progressStores,
    availableCourses: base.availableCourses,
    phoneVoice: base.phoneVoice,
    dictionary: dictionary,
    townEngine: engine,
    townPack: pack,
  );
}

FakeTownPack _makeDictionaryTestPack() {
  final base = FakeTownPack();
  final items = Map<String, TownItem>.of(base.items)
    ..['pan'] = TownItem(
      id: 'pan',
      lemma: 'pan',
      meaning: 'bread',
      kind: ItemKind.word,
      level: CefrLevel.a1,
      area: NeedArea.hungry,
      forms: const {'singular': 'pan', 'plural': 'panes'},
      tags: const {'food', 'colmado'},
      isCore: true,
    )
    ..['custom_no_meaning'] = TownItem(
      id: 'custom_no_meaning',
      lemma: 'esquina',
      meaning: null,
      kind: ItemKind.word,
      level: CefrLevel.a1,
    )
    ..['custom_clip_no_meaning'] = TownItem(
      id: 'custom_clip_no_meaning',
      lemma: 'alcapurria',
      meaning: null,
      kind: ItemKind.word,
      level: CefrLevel.a1,
      forms: const {'clipId': 'clip_alcapurria'},
    );
  return FakeTownPack(items: items);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late CreatorSpritePack spritePack;

  setUpAll(() async {
    CreatorSpritePack.resetCacheForTest();
    spritePack = await CreatorSpritePack.load();
    TownWorldSpritePack.resetCacheForTest();
    await TownWorldSpritePack.load();
  });

  group('TownWordLookup dictionary helpers', () {
    test(
      'dictionaryForPack matches pack language and rejects null/mismatch',
      () {
        final pack = FakeTownPack(language: Language.spanish);
        final esDict = _FakeWordDictionary(languageCode: 'es');
        final frDict = _FakeWordDictionary(languageCode: 'fr');

        expect(TownWordLookup.dictionaryForPack(pack, esDict), same(esDict));
        expect(TownWordLookup.dictionaryForPack(pack, null), isNull);
        expect(TownWordLookup.dictionaryForPack(pack, frDict), isNull);
      },
    );

    test(
      'formatDictionaryGloss formats 1, 2, dedupes, caps at 2, skips empty',
      () {
        expect(TownWordLookup.formatDictionaryGloss(const []), isNull);
        expect(
          TownWordLookup.formatDictionaryGloss(const [
            DictionaryMeaning(headword: '   ', meaning: 'bus'),
            DictionaryMeaning(headword: 'guagua', meaning: '   '),
          ]),
          isNull,
        );
        expect(
          TownWordLookup.formatDictionaryGloss(const [
            DictionaryMeaning(headword: ' guagua ', meaning: ' bus '),
          ]),
          'guagua — bus',
        );
        expect(
          TownWordLookup.formatDictionaryGloss(const [
            DictionaryMeaning(headword: 'ir', meaning: 'to go'),
            DictionaryMeaning(headword: 'IR', meaning: 'duplicate'),
            DictionaryMeaning(headword: 'ser', meaning: 'to be'),
            DictionaryMeaning(headword: 'estar', meaning: 'ignored third'),
          ]),
          'ir — to go · ser — to be',
        );
      },
    );
  });

  group('RoomAudioChannel PhoneVoice coordination', () {
    late ControlledClipPlayer clips;
    late Set<String> unrecorded;
    late List<String> events;
    late FakePhoneVoice voice;
    late RoomAudioChannel channel;

    setUp(() {
      clips = ControlledClipPlayer();
      unrecorded = <String>{};
      events = <String>[];
      voice = FakePhoneVoice(supportedLocales: const {'es-US'});
      channel = RoomAudioChannel(
        clips: clips,
        phoneVoice: voice,
        unrecordedClipIds: unrecorded,
        gap: const Duration(milliseconds: 1),
        onSequenceEnd: () => events.add('end'),
      );
    });

    tearDown(() => channel.dispose());

    test(
      'speaks when canSpeak is true and unmuted, queuing behind running clip',
      () async {
        unawaited(channel.say(const [RoomBeat(clipId: 'c1')]));
        await settle();
        expect(clips.active, 1);

        unawaited(channel.sayWordWithPhoneVoice(' guagua ', locale: 'es-US'));
        await settle();

        expect(clips.active, 1);
        expect(voice.spoken, isEmpty);
        expect(channel.current?.clipId, 'c1');

        clips.finish('c1');
        await settle();
        expect(voice.spoken, [(text: 'guagua', locale: 'es-US')]);

        voice.finish();
        await settle();
        expect(events, ['end']);
      },
    );

    test(
      'stopWordGloss stops phoneVoice without interrupting active clip',
      () async {
        unawaited(channel.say(const [RoomBeat(clipId: 'c1')]));
        await settle();
        expect(clips.active, 1);

        final stopsBefore = voice.stops;
        channel.stopWordGloss();
        await settle();

        expect(voice.stops, greaterThan(stopsBefore));
        expect(clips.active, 1);
      },
    );

    test(
      'silent when canSpeak is false, phoneVoice is null, or muted',
      () async {
        unawaited(channel.say(const [RoomBeat(clipId: 'c1')]));
        await settle();

        await channel.sayWordWithPhoneVoice('guagua', locale: 'fr-FR');
        expect(voice.spoken, isEmpty);
        expect(clips.active, 1);

        clips.muted = true;
        await channel.sayWordWithPhoneVoice('guagua', locale: 'es-US');
        expect(voice.spoken, isEmpty);
        expect(clips.active, 1);

        clips.muted = false;
        final noVoiceChannel = RoomAudioChannel(
          clips: clips,
          unrecordedClipIds: unrecorded,
          gap: const Duration(milliseconds: 1),
        );
        await noVoiceChannel.sayWordWithPhoneVoice('guagua', locale: 'es-US');
        expect(clips.active, 1);
        noVoiceChannel.dispose();
      },
    );

    test('cancel stops running phoneVoice', () async {
      unawaited(channel.sayWordWithPhoneVoice('guagua', locale: 'es-US'));
      await settle();
      expect(voice.spoken, [(text: 'guagua', locale: 'es-US')]);

      final stopsBefore = voice.stops;
      channel.cancel();
      await settle();
      expect(voice.stops, greaterThan(stopsBefore));
      expect(events, isEmpty);
    });

    test('sayWordGlossWithFallback plays clip or falls back to phoneVoice with zero onSequenceEnd events', () async {
      unawaited(
        channel.sayWordGlossWithFallback(
          'g1',
          fallbackText: 'guagua',
          locale: 'es-US',
        ),
      );
      await settle();
      expect(clips.played, ['g1']);
      expect(voice.spoken, isEmpty);
      clips.finish('g1');
      await settle();
      expect(events, isEmpty);

      clips.failing.add('g2');
      unawaited(
        channel.sayWordGlossWithFallback(
          'g2',
          fallbackText: 'guagua',
          locale: 'es-US',
        ),
      );
      await settle();
      expect(unrecorded, contains('g2'));
      expect(clips.played, ['g1']);
      expect(voice.spoken, [(text: 'guagua', locale: 'es-US')]);
      voice.finish();
      await settle();
      expect(events, isEmpty);
    });

    test(
      'standalone sayWordWithPhoneVoice fires zero onSequenceEnd events',
      () async {
        unawaited(channel.sayWordWithPhoneVoice('guagua', locale: 'es-US'));
        await settle();
        expect(voice.spoken, [(text: 'guagua', locale: 'es-US')]);
        voice.finish();
        await settle();
        expect(events, isEmpty);
      },
    );

    test('stopWordGloss cancels pending sayWordGlossWithFallback preload and does not interrupt subsequent say beat', () async {
      clips.slowPreload.add('g_slow');
      clips.failing.add('g_slow');

      unawaited(
        channel.sayWordGlossWithFallback(
          'g_slow',
          fallbackText: 'guagua',
          locale: 'es-US',
        ),
      );
      await settle();

      channel.stopWordGloss();
      clips.releasePreload('g_slow');
      await settle();

      expect(clips.played, isEmpty);
      expect(voice.spoken, isEmpty);
      expect(events, isEmpty);

      // Start a word gloss, then supersede it with an unrelated say(...) beat.
      unawaited(channel.sayWordWithPhoneVoice('guagua', locale: 'es-US'));
      await settle();
      unawaited(channel.say(const [RoomBeat(clipId: 'c_after')]));
      await settle();
      expect(clips.active, 1);
      expect(channel.currentClipId, 'c_after');

      final stopsBefore = voice.stops;
      channel.stopWordGloss();
      await settle();

      expect(voice.stops, greaterThan(stopsBefore));
      expect(clips.active, 1);
      expect(channel.currentClipId, 'c_after');

      clips.finish('c_after');
      await settle();
      expect(events, ['end']);
    });
  });

  group('TownRoomScreen subtitle word tap dictionary fallback', () {
    Future<void> pumpPromptRoom(
      WidgetTester tester, {
      required String promptText,
      FakeTownPack? pack,
      ClipPlayer? clips,
      PhoneVoice? phoneVoice,
      WordDictionary? dictionary,
    }) async {
      setPhoneViewport(tester);
      final resolvedPack = pack ?? _makeDictionaryTestPack();
      final engine = FakeTownEngine(
        initialState: copyTownSnapshot(
          FakeTownEngine.defaultSnapshot(),
          currentBuildingId: 'colmado',
          currentRoomId: 'colmado_interior',
          learnerLevel: CefrLevel.a2,
          activePrompt: TownActivePrompt(
            kind: TownPromptKind.listening,
            speakerId: 'don_rafa',
            text: promptText,
            options: const [],
          ),
        ),
      );
      final services = _makeDictionaryServices(
        engine: engine,
        pack: resolvedPack,
        clips: clips,
        phoneVoice: phoneVoice,
        dictionary: dictionary,
      );
      await tester.pumpWidget(
        wrapRoom(TownRoomScreen(services: services, spritePack: spritePack)),
      );
      await tester.pump();
    }

    testWidgets(
      'pack meaning wins synchronously without querying dictionary or speaking',
      (tester) async {
        final dict = _FakeWordDictionary(
          entries: const {
            'pan': [DictionaryMeaning(headword: 'pan', meaning: 'dict bread')],
          },
        );
        final voice = FakePhoneVoice(supportedLocales: const {'es-US'});

        await pumpPromptRoom(
          tester,
          promptText: 'pan guagua.',
          dictionary: dict,
          phoneVoice: voice,
        );

        await tester.tap(find.text('pan'));
        await tester.pump();

        expect(find.byKey(TownWordMeaningBubble.bubbleKey), findsOneWidget);
        expect(find.text('bread'), findsOneWidget);
        expect(dict.queriedWords, isEmpty);
        expect(voice.spoken, isEmpty);
      },
    );

    testWidgets(
      'pack item with null meaning falls back to dictionary and speaks via phoneVoice',
      (tester) async {
        final dict = _FakeWordDictionary(
          entries: const {
            'esquina': [
              DictionaryMeaning(headword: 'esquina', meaning: 'corner'),
            ],
          },
        );
        final voice = FakePhoneVoice(supportedLocales: const {'es-US'});

        await pumpPromptRoom(
          tester,
          promptText: 'esquina',
          dictionary: dict,
          phoneVoice: voice,
        );

        await tester.tap(find.text('esquina'));
        await tester.pump();
        await tester.pump();

        expect(find.byKey(TownWordMeaningBubble.bubbleKey), findsOneWidget);
        expect(find.text('esquina — corner'), findsOneWidget);
        expect(dict.queriedWords, ['esquina']);
        expect(voice.spoken, [(text: 'esquina', locale: 'es-US')]);
      },
    );

    testWidgets(
      'bubble replay of a dictionary-only word goes through the phone-voice '
      'fallback again',
      (tester) async {
        final dict = _FakeWordDictionary(
          entries: const {
            'esquina': [
              DictionaryMeaning(headword: 'esquina', meaning: 'corner'),
            ],
          },
        );
        final voice = FakePhoneVoice(supportedLocales: const {'es-US'});

        await pumpPromptRoom(
          tester,
          promptText: 'esquina',
          dictionary: dict,
          phoneVoice: voice,
        );

        await tester.tap(find.text('esquina'));
        await tester.pump();
        await tester.pump();
        expect(voice.spoken, [(text: 'esquina', locale: 'es-US')]);
        voice.finish();
        await tester.pump();

        await tester.tap(find.byKey(TownWordMeaningBubble.replayKey));
        await tester.pump();
        await tester.pump();

        expect(voice.spoken, [
          (text: 'esquina', locale: 'es-US'),
          (text: 'esquina', locale: 'es-US'),
        ]);
      },
    );

    testWidgets(
      'word not in pack with 1 headword strips punctuation, speaks, and second tap toggles off and stops voice',
      (tester) async {
        final dict = _FakeWordDictionary(
          entries: const {
            'guagua': [DictionaryMeaning(headword: 'guagua', meaning: 'bus')],
          },
        );
        final voice = FakePhoneVoice(supportedLocales: const {'es-US'});

        await pumpPromptRoom(
          tester,
          promptText: 'guagua.',
          dictionary: dict,
          phoneVoice: voice,
        );

        await tester.tap(find.text('guagua.'));
        await tester.pump();
        await tester.pump();

        expect(find.byKey(TownWordMeaningBubble.bubbleKey), findsOneWidget);
        expect(find.text('guagua — bus'), findsOneWidget);
        expect(dict.queriedWords, ['guagua']);
        expect(voice.spoken, [(text: 'guagua', locale: 'es-US')]);

        final stopsBefore = voice.stops;
        await tester.tap(find.text('guagua.'));
        await tester.pump();
        await tester.pump();

        expect(find.byKey(TownWordMeaningBubble.bubbleKey), findsNothing);
        expect(voice.stops, greaterThan(stopsBefore));
        expect(voice.spoken.length, 1);
      },
    );

    testWidgets(
      'word not in pack with 2 headwords joins glosses and speaks tapped word',
      (tester) async {
        final dict = _FakeWordDictionary(
          entries: const {
            'fue': [
              DictionaryMeaning(headword: 'ir', meaning: 'to go'),
              DictionaryMeaning(headword: 'ser', meaning: 'to be'),
            ],
          },
        );
        final voice = FakePhoneVoice(supportedLocales: const {'es-US'});

        await pumpPromptRoom(
          tester,
          promptText: 'fue',
          dictionary: dict,
          phoneVoice: voice,
        );

        await tester.tap(find.text('fue'));
        await tester.pump();
        await tester.pump();

        expect(find.byKey(TownWordMeaningBubble.bubbleKey), findsOneWidget);
        expect(find.text('ir — to go · ser — to be'), findsOneWidget);
        expect(voice.spoken, [(text: 'fue', locale: 'es-US')]);
      },
    );

    testWidgets(
      'dictionary gloss still displays when phoneVoice cannot speak locale, is null, or clips muted',
      (tester) async {
        final dict = _FakeWordDictionary(
          entries: const {
            'guagua': [DictionaryMeaning(headword: 'guagua', meaning: 'bus')],
          },
        );

        // 1. Unsupported locale
        final unsupportedVoice = FakePhoneVoice(supportedLocales: const {});
        await pumpPromptRoom(
          tester,
          promptText: 'guagua',
          dictionary: dict,
          phoneVoice: unsupportedVoice,
        );
        await tester.tap(find.text('guagua'));
        await tester.pump();
        await tester.pump();
        expect(find.text('guagua — bus'), findsOneWidget);
        expect(unsupportedVoice.spoken, isEmpty);

        // 2. Null phoneVoice
        await pumpPromptRoom(
          tester,
          promptText: 'guagua',
          dictionary: dict,
          phoneVoice: null,
        );
        await tester.tap(find.text('guagua'));
        await tester.pump();
        await tester.pump();
        expect(find.text('guagua — bus'), findsOneWidget);

        // 3. Muted clips
        final mutedClips = FakeClipPlayer()..muted = true;
        final mutedVoice = FakePhoneVoice(supportedLocales: const {'es-US'});
        await pumpPromptRoom(
          tester,
          promptText: 'guagua',
          clips: mutedClips,
          dictionary: dict,
          phoneVoice: mutedVoice,
        );
        await tester.tap(find.text('guagua'));
        await tester.pump();
        await tester.pump();
        expect(find.text('guagua — bus'), findsOneWidget);
        expect(mutedVoice.spoken, isEmpty);
      },
    );

    testWidgets(
      'word not found in dictionary shows TownWording.wordNotInDictionary and stays silent',
      (tester) async {
        final dict = _FakeWordDictionary(entries: const {});
        final voice = FakePhoneVoice(supportedLocales: const {'es-US'});

        await pumpPromptRoom(
          tester,
          promptText: 'zumbido.',
          dictionary: dict,
          phoneVoice: voice,
        );

        await tester.tap(find.text('zumbido.'));
        await tester.pump();
        await tester.pump();

        expect(dict.queriedWords, ['zumbido']);
        expect(find.byKey(TownWordMeaningBubble.bubbleKey), findsOneWidget);
        expect(find.text(TownWording.wordNotInDictionary), findsOneWidget);
        expect(voice.spoken, isEmpty);
      },
    );

    testWidgets(
      'missing dictionary (null) shows TownWording.wordNotInDictionary and stays silent',
      (tester) async {
        final voice = FakePhoneVoice(supportedLocales: const {'es-US'});

        await pumpPromptRoom(
          tester,
          promptText: 'zumbido.',
          dictionary: null,
          phoneVoice: voice,
        );

        await tester.tap(find.text('zumbido.'));
        await tester.pump();

        expect(find.byKey(TownWordMeaningBubble.bubbleKey), findsOneWidget);
        expect(find.text(TownWording.wordNotInDictionary), findsOneWidget);
        expect(voice.spoken, isEmpty);
      },
    );

    testWidgets(
      'mismatched dictionary language does not query dictionary and shows not-in-dictionary gloss',
      (tester) async {
        final frDict = _FakeWordDictionary(
          languageCode: 'fr',
          entries: const {
            'fue': [DictionaryMeaning(headword: 'ir', meaning: 'to go')],
          },
        );
        final voice = FakePhoneVoice(supportedLocales: const {'es-US'});

        await pumpPromptRoom(
          tester,
          promptText: 'fue',
          dictionary: frDict,
          phoneVoice: voice,
        );

        await tester.tap(find.text('fue'));
        await tester.pump();

        expect(frDict.queriedWords, isEmpty);
        expect(find.byKey(TownWordMeaningBubble.bubbleKey), findsOneWidget);
        expect(find.text(TownWording.wordNotInDictionary), findsOneWidget);
        expect(voice.spoken, isEmpty);
      },
    );

    testWidgets(
      'stale async dictionary lookup superseded by pack word tap does not overwrite chip or speak',
      (tester) async {
        final pending = Completer<List<DictionaryMeaning>>();
        final dict = _FakeWordDictionary(pendingLookups: {'guagua': pending});
        final voice = FakePhoneVoice(supportedLocales: const {'es-US'});

        await pumpPromptRoom(
          tester,
          promptText: 'guagua pan',
          dictionary: dict,
          phoneVoice: voice,
        );

        await tester.tap(find.text('guagua'));
        await tester.pump();
        expect(dict.queriedWords, ['guagua']);

        // Supersede the in-flight dictionary lookup by tapping a pack word.
        await tester.tap(find.text('pan'));
        await tester.pump();
        expect(find.text('bread'), findsOneWidget);

        // Now resolve the stale lookup; it must be ignored.
        pending.complete(const [
          DictionaryMeaning(headword: 'guagua', meaning: 'bus'),
        ]);
        await tester.pump();
        await tester.pump();

        expect(find.text('bread'), findsOneWidget);
        expect(find.text('guagua — bus'), findsNothing);
        expect(voice.spoken, isEmpty);
      },
    );

    testWidgets(
      'dictionary lookup error falls back to not-in-dictionary gloss and stays silent',
      (tester) async {
        final dict = _FakeWordDictionary(failingWords: const {'guagua'});
        final voice = FakePhoneVoice(supportedLocales: const {'es-US'});

        await pumpPromptRoom(
          tester,
          promptText: 'guagua.',
          dictionary: dict,
          phoneVoice: voice,
        );

        await tester.tap(find.text('guagua.'));
        await tester.pump();
        await tester.pump();

        expect(dict.queriedWords, ['guagua']);
        expect(find.byKey(TownWordMeaningBubble.bubbleKey), findsOneWidget);
        expect(find.text(TownWording.wordNotInDictionary), findsOneWidget);
        expect(voice.spoken, isEmpty);
      },
    );

    testWidgets(
      'pack item with null meaning and clipId plays recorded clip, stops clip on toggle off, and falls back to phoneVoice on preload failure',
      (tester) async {
        final dict = _FakeWordDictionary(
          entries: const {
            'alcapurria': [
              DictionaryMeaning(headword: 'alcapurria', meaning: 'fritter'),
            ],
          },
        );
        final clips = ControlledClipPlayer();
        final voice = FakePhoneVoice(supportedLocales: const {'es-US'});

        await pumpPromptRoom(
          tester,
          promptText: 'alcapurria',
          clips: clips,
          dictionary: dict,
          phoneVoice: voice,
        );

        await tester.tap(find.text('alcapurria'));
        await tester.pump();
        await tester.pump();

        expect(find.byKey(TownWordMeaningBubble.bubbleKey), findsOneWidget);
        expect(find.text('alcapurria — fritter'), findsOneWidget);
        expect(clips.played, contains('clip_alcapurria'));
        expect(clips.active, 1);
        expect(voice.spoken, isEmpty);

        final stopsBefore = clips.stopCalls;
        await tester.tap(find.widgetWithText(RoomCaptionWord, 'alcapurria'));
        await tester.pump();
        await tester.pump();

        expect(find.byKey(TownWordMeaningBubble.bubbleKey), findsNothing);
        expect(clips.stopCalls, greaterThan(stopsBefore));
        expect(clips.active, 0);

        final failingClips = ControlledClipPlayer()
          ..failing.add('clip_alcapurria');
        final fallbackVoice = FakePhoneVoice(supportedLocales: const {'es-US'});

        await pumpPromptRoom(
          tester,
          promptText: 'alcapurria',
          clips: failingClips,
          dictionary: dict,
          phoneVoice: fallbackVoice,
        );

        await tester.tap(find.text('alcapurria'));
        await tester.pump();
        await tester.pump();

        expect(find.byKey(TownWordMeaningBubble.bubbleKey), findsOneWidget);
        expect(find.text('alcapurria — fritter'), findsOneWidget);
        expect(failingClips.played, isNot(contains('clip_alcapurria')));
        expect(fallbackVoice.spoken, [(text: 'alcapurria', locale: 'es-US')]);
      },
    );
  });
}
