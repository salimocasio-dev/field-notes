// Comprehensive tests for issue #416: ¿Qué significa?, the scored meaning game.
import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_review/src/logic/lesson_base.dart';
import 'package:feature_review/src/logic/repaso_plan.dart';
import 'package:feature_review/src/logic/repaso_session.dart';
import 'package:feature_review/src/logic/review_session.dart' show OptionRing;
import 'package:feature_review/src/logic/word_picture.dart';
import 'package:feature_review/src/ui/book_image.dart';
import 'package:feature_review/src/ui/noche_lesson_parts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'repaso_fixes_test.dart' show geometry;
import 'repaso_session_test.dart' show Bench;
import 'support/repaso_course.dart';
import 'support/repaso_screen_rig.dart';

class _ForbidPictures implements PictureSource {
  @override
  Widget of(
    PictureRef ref, {
    int width = 196,
    int height = 104,
    bool animated = false,
  }) => fail('ScenePictures.of($ref) must never be called by ¿Qué significa?');

  @override
  Future<void> warm(Iterable<PictureRef> refs) async =>
      fail('ScenePictures.warm($refs) must never be called by ¿Qué significa?');
}

RepasoData _data = realRepaso;
final _course = RepasoTestCourse();

class _MissTrackingStore extends FakeProgressStore {
  _MissTrackingStore({required super.clock, required super.json});

  @override
  SkillRecord answer(
    String w,
    Skill skill, {
    required bool ok,
    int? ms,
    bool intro = false,
  }) {
    final e = super.answer(w, skill, ok: ok, ms: ms, intro: intro);
    if (!intro) {
      final fallos = ok ? 0 : e.fallos + 1;
      e.fallos = fallos;
      final wordMap = (raw['palabras'] as Map)[w] as Map;
      (wordMap[skill.name] as Map)['fallos'] = fallos;
    }
    return e;
  }
}

FakeProgressStore _learner(String json, {int now = curseNow}) =>
    _MissTrackingStore(clock: FakeClock(now), json: json);

String _withEar(
  String json,
  String w,
  void Function(Map<String, dynamic> e) f,
) {
  final j = jsonDecode(json) as Map<String, dynamic>;
  f(((j['palabras'] as Map)[w] as Map)['ear'] as Map<String, dynamic>);
  return jsonEncode(j);
}

void main() {
  testWidgets(
    '1. Written-meaning item: shows word written, plays solo clip alone, 3 English choices, instruction, no self-report, no tile speakers',
    (t) async {
      final sc = Screen(
        t,
        json: everythingJson(_data),
        pictures: _ForbidPictures(),
      );
      await sc.open();
      final w = _data.word('puerta')!;
      final item = sc.s.planner.meaningItem(w);
      expect(item.usePictures, isFalse);
      expect(item.solo, w.solo);
      expect(item.clip, w.solo);
      expect(item.words, hasLength(3));
      expect(item.meanings, hasLength(3));
      expect(item.meanings[item.answer], 'door');

      sc.s.queue = [QueueEntry.scored(item)];
      await t.tap(find.byType(NochePlayDisc));
      await sc.settle();
      await sc.vt.runUntil(() => sc.s.yourTurn);
      await sc.settle();

      expect(find.text(gameInstruction(GameKind.meaning)), findsOneWidget);
      expect(gameInstruction(GameKind.meaning), 'Listen. Touch what it means.');
      expect(find.byKey(const ValueKey('meaning-prompt')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('meaning-prompt')),
          matching: find.text('puerta'),
        ),
        findsOneWidget,
      );
      expect(find.byType(NocheWordTile), findsNWidgets(3));
      for (final m in item.meanings) {
        expect(find.text(m), findsOneWidget);
      }
      // Plays solo clip alone, no sentence clip.
      expect([for (final p in sc.clips.plays) p['id']], [w.solo]);
      // No tile speakers and no self-report ("I said it") button.
      expect(find.bySemanticsLabel('Hear the word'), findsNothing);
      expect(find.text('I said it'), findsNothing);
      expect(find.text('I knew it'), findsNothing);
      expect([for (final c in sc.s.choices) c.clip], [null, null, null]);
    },
  );

  testWidgets(
    '2. Choice form selection: all 3 pictures when target + >=2 fair met wrong words have single pictures; falls back to 3 written meanings otherwise; never a mix; never uses story crops or ScenePictures',
    (t) async {
      final img = await wordAssetStandIn(t, color: NocheColors.right);
      // Only 2 words total with usable single pictures (target + 1 wrong): must fall back to written meanings.
      final twoOnly = {
        'casa': const WordPictureAsset(
          word: 'casa',
          yesAsset: 'word_assets/casa.png',
        ),
        'puerta': const WordPictureAsset(
          word: 'puerta',
          yesAsset: 'word_assets/puerta.png',
        ),
        // Unpicturable or story-crop assets must not count.
        'ventana': const WordPictureAsset(
          word: 'ventana',
          yesAsset: 'word_assets/ventana.png',
          picturable: false,
        ),
        'abuela': const WordPictureAsset(
          word: 'abuela',
          yesAsset: 'img/la-lluvia-1.png',
        ),
      };
      final p = _learner(everythingJson(_data));
      final plTwo = RepasoPlanner(
        data: _data,
        progress: p,
        pairs: _course.pairs,
        rng: Mulberry32(3),
        wordAssets: twoOnly,
      );
      expect(plTwo.canServeMeaningWithPictures(_data.word('casa')!), isFalse);
      final fallback = plTwo.meaningItem(_data.word('casa')!);
      expect(fallback.usePictures, isFalse);
      expect(fallback.pictures, isNull);

      // Target lacks single picture even when many wrong words have them -> written meanings.
      final targetLacks = {
        'puerta': const WordPictureAsset(
          word: 'puerta',
          yesAsset: 'word_assets/puerta.png',
        ),
        'ventana': const WordPictureAsset(
          word: 'ventana',
          yesAsset: 'word_assets/ventana.png',
        ),
        'silla': const WordPictureAsset(
          word: 'silla',
          yesAsset: 'word_assets/silla.png',
        ),
      };
      final plNoTarget = RepasoPlanner(
        data: _data,
        progress: p,
        pairs: _course.pairs,
        rng: Mulberry32(3),
        wordAssets: targetLacks,
      );
      final noTargetItem = plNoTarget.meaningItem(_data.word('casa')!);
      expect(noTargetItem.usePictures, isFalse);
      expect(noTargetItem.pictures, isNull);

      // 3 fair words with single pictures -> all 3 pictures, never a mix, zero ScenePictures calls.
      final threePlus = {
        ...targetLacks,
        'casa': const WordPictureAsset(
          word: 'casa',
          yesAsset: 'word_assets/casa.png',
        ),
      };
      final requested = <String>[];
      final sc = Screen(
        t,
        json: everythingJson(_data),
        pictures: _ForbidPictures(),
        wordAssets: threePlus,
      );
      await sc.open(
        imageProvider: (url) {
          requested.add(url);
          return img;
        },
      );
      final picItem = sc.s.planner.meaningItem(_data.word('casa')!);
      expect(picItem.usePictures, isTrue);
      expect(picItem.pictures, hasLength(3));
      expect(picItem.pictures!.every(isDedicatedWordAssetPath), isTrue);
      expect(picItem.pictures!.toSet(), hasLength(3));

      sc.s.queue = [QueueEntry.scored(picItem)];
      await t.tap(find.byType(NochePlayDisc));
      await sc.settle();
      await sc.vt.runUntil(() => sc.s.yourTurn);
      await sc.settle();
      expect(find.byType(NochePictureChoice), findsNWidgets(3));
      expect(find.byType(BookImage), findsNWidgets(3));
      expect(find.byType(NocheWordTile), findsNothing);
      expect(requested.every((u) => u.contains('word_assets/')), isTrue);
    },
  );

  test('3. Distractor fairness over ALL 167 words in repaso.json: met only, non-empty meaning, apart/meaningApart respected both ways, 3 distinct meanings (este/esta never together), same-place preference, random answer position', () {
    final all = _learner(everythingJson(_data));
    var checked = 0;
    for (final seed in [1, 2, 3]) {
      final pl = RepasoPlanner(
        data: _data,
        progress: all,
        pairs: _course.pairs,
        rng: Mulberry32(seed),
      );
      for (final w in _data.words) {
        if (!pl.canServeMeaning(w)) continue;
        checked++;
        final item = pl.meaningItem(w);
        expect(item.words, hasLength(3));
        expect(item.words.toSet(), hasLength(3));
        expect(item.words[item.answer], w.word);
        expect(
          item.meanings.every((m) => m.trim().isNotEmpty),
          isTrue,
          reason: w.word,
        );
        expect(
          item.meanings.map((m) => m.trim().toLowerCase()).toSet(),
          hasLength(3),
          reason: '${w.word}: ${item.meanings}',
        );
        // Every pair in chosen words is mutually fair (apart & meaningApart both ways).
        final chosenWords = [for (final cw in item.words) _data.word(cw)!];
        for (var i = 0; i < chosenWords.length; i++) {
          for (var j = i + 1; j < chosenWords.length; j++) {
            final a = chosenWords[i];
            final b = chosenWords[j];
            expect(
              a.apart,
              isNot(contains(b.word)),
              reason: '${a.word}/${b.word}',
            );
            expect(
              b.apart,
              isNot(contains(a.word)),
              reason: '${a.word}/${b.word}',
            );
            expect(
              a.meaningApart,
              isNot(contains(b.word)),
              reason: '${a.word}/${b.word}',
            );
            expect(
              b.meaningApart,
              isNot(contains(a.word)),
              reason: '${a.word}/${b.word}',
            );
          }
        }
        // Same-place preference when the place has a mutually fair pair.
        final wrongChoices = pl.meaningWrongChoices(w);
        final samePlace = [
          for (final m in wrongChoices)
            if (m.place == w.place) m,
        ];
        var hasSamePlacePair = false;
        for (var i = 0; i < samePlace.length && !hasSamePlacePair; i++) {
          for (var j = i + 1; j < samePlace.length; j++) {
            final a = samePlace[i], b = samePlace[j];
            if (!a.apart.contains(b.word) &&
                !b.apart.contains(a.word) &&
                !a.meaningApart.contains(b.word) &&
                !b.meaningApart.contains(a.word) &&
                a.meaning!.trim().toLowerCase() !=
                    b.meaning!.trim().toLowerCase()) {
              hasSamePlacePair = true;
              break;
            }
          }
        }
        if (hasSamePlacePair) {
          final pickedWrong = [
            for (var i = 0; i < chosenWords.length; i++)
              if (i != item.answer) chosenWords[i],
          ];
          expect(pickedWrong.every((x) => x.place == w.place), isTrue);
        }
      }
    }
    // 165 non-cognate words * 3 seeds.
    expect(checked, 165 * 3);

    // Explicitly verify este & esta (both meaning "this") are never offered together.
    final este = _data.word('este')!;
    final esta = _data.word('esta')!;
    expect(este.meaning, 'this');
    expect(esta.meaning, 'this');
    for (var seed = 1; seed <= 30; seed++) {
      final pl = RepasoPlanner(
        data: _data,
        progress: all,
        pairs: _course.pairs,
        rng: Mulberry32(seed),
      );
      final mEste = pl.meaningItem(este);
      expect(mEste.words, isNot(contains('esta')));
      final mEsta = pl.meaningItem(esta);
      expect(mEsta.words, isNot(contains('este')));
    }

    // Same-place fallback to another place when target's place lacks 2 fair met choices.
    final thinDb = jsonDecode(seedJson('vacio')) as Map<String, dynamic>;
    for (final w in ['puerta', 'uno', 'dos']) {
      (thinDb['palabras'] as Map)[w] = {
        'w': w,
        'ear': {
          'etapa': 1,
          'n': 0,
          'bien': 0,
          'fallos': 0,
          'due': 1,
          'ultima': 0,
        },
        'mouth': {'n': 0, 'bien': 0, 'fallos': 0, 'due': 0, 'ultima': 0},
      };
    }
    final thinPl = RepasoPlanner(
      data: _data,
      progress: _learner(jsonEncode(thinDb)),
      pairs: _course.pairs,
      rng: Mulberry32(1),
    );
    final puerta = _data.word('puerta')!;
    final wrong = thinPl.meaningWrongChoices(puerta);
    expect(wrong.map((x) => x.word).toSet(), {'uno', 'dos'});
    final item = thinPl.meaningItem(puerta);
    expect(item.words.toSet(), {'puerta', 'uno', 'dos'});

    // Right choice appears at all 3 positions across seeds.
    final positions = <int>{};
    for (var seed = 1; seed <= 30; seed++) {
      final pl = RepasoPlanner(
        data: _data,
        progress: all,
        pairs: _course.pairs,
        rng: Mulberry32(seed),
      );
      positions.add(pl.meaningItem(puerta).answer);
    }
    expect(positions, {0, 1, 2});
  });

  test('4. Exact-spelling cognates (no, chocolate): skipped in written-meaning mode, served in picture mode when 3 pictures exist, allowed as wrong choices for other words', () {
    final p = _learner(everythingJson(_data));
    final plText = RepasoPlanner(
      data: _data,
      progress: p,
      pairs: _course.pairs,
      rng: Mulberry32(1),
    );
    final noWord = _data.word('no')!;
    final chocWord = _data.word('chocolate')!;
    expect(plText.canServeMeaningWithText(noWord), isFalse);
    expect(plText.canServeMeaningWithText(chocWord), isFalse);
    expect(plText.canServeMeaning(noWord), isFalse);
    expect(plText.canServeMeaning(chocWord), isFalse);
    expect(plText.scoredKinds(noWord), isNot(contains(GameKind.meaning)));
    expect(plText.scoredKinds(chocWord), isNot(contains(GameKind.meaning)));

    // Allowed as wrong choices for other words.
    final puerta = _data.word('puerta')!;
    final casa = _data.word('casa')!;
    expect(
      plText.meaningWrongChoices(puerta).map((w) => w.word),
      contains('no'),
    );
    expect(
      plText.meaningWrongChoices(casa).map((w) => w.word),
      contains('chocolate'),
    );

    // Picture mode serves chocolate when 3 dedicated pictures exist.
    final chocAssets = {
      'chocolate': const WordPictureAsset(
        word: 'chocolate',
        yesAsset: 'word_assets/chocolate.png',
      ),
      'jugo': const WordPictureAsset(
        word: 'jugo',
        yesAsset: 'word_assets/jugo.png',
      ),
      'agua': const WordPictureAsset(
        word: 'agua',
        yesAsset: 'word_assets/agua.png',
      ),
    };
    final plPic = RepasoPlanner(
      data: _data,
      progress: p,
      pairs: _course.pairs,
      rng: Mulberry32(2),
      wordAssets: chocAssets,
    );
    expect(plPic.canServeMeaningWithPictures(chocWord), isTrue);
    expect(plPic.canServeMeaning(chocWord), isTrue);
    expect(plPic.scoredKinds(chocWord), contains(GameKind.meaning));
    final item = plPic.meaningItem(chocWord);
    expect(item.usePictures, isTrue);
    expect(item.pictures, hasLength(3));
  });

  test('5. Miss behavior: wrong tile gets bad ring + cross, right tile gets pointing hand (no green ring until touched), replays solo once, writes Ear miss once, returns 3 items later rearranged & unscored', () async {
    final b = Bench(seed: 3);
    final at = b.s.queue.indexWhere((q) => q.item is MeaningItem);
    expect(at, isNot(-1));
    final firstItem = b.s.queue[at].item! as MeaningItem;
    final firstIndex = b.s.index;
    expect(firstIndex, 0);

    await b.reach(at);
    final r = b.s.choices.indexWhere((c) => c.right);
    final w = r == 0 ? 1 : 0;
    final playsBeforeWrong = b.clips.plays.length;

    b.s.touch(w);
    await b.vt.settle();
    expect(b.s.choices[w].ring, OptionRing.bad);
    expect(b.s.choices[w].cross, isTrue);

    await b.vt.runUntil(() => b.s.choices.any((c) => c.sign));
    // Replays solo clip once more on wrong touch.
    expect(b.clips.plays.skip(playsBeforeWrong).map((p) => p['id']), [
      firstItem.solo,
    ]);
    expect(b.s.choices[r].sign, isTrue);
    expect(b.s.choices[r].ring, OptionRing.none);
    expect(b.s.choices[r].check, isFalse);

    // Wrote Ear miss once.
    final earWrites = b
        .answersOf(Skill.ear)
        .where((c) => (c['args'] as List)[0] == firstItem.word)
        .toList();
    expect(earWrites, hasLength(1));
    expect((earWrites.single['args'] as List)[2], isFalse);

    // Touching right one completes the item.
    b.s.touch(r);
    await b.vt.runUntil(() => b.s.canNext);
    expect(b.s.choices[r].ring, OptionRing.ok);
    expect(b.s.choices[r].check, isTrue);

    // Continue playing through the rest of the session and capture the return.
    await b.play();
    final backEntries = b.s.played
        .where((q) => q.again && q.item!.word == firstItem.word)
        .toList();
    expect(backEntries, hasLength(1));
    final backIdx = b.s.played.indexOf(backEntries.single);
    final origIdx = b.s.played.indexWhere(
      (q) => !q.again && q.item!.word == firstItem.word,
    );
    expect(backIdx - origIdx, 3);
    final backItem = backEntries.single.item! as MeaningItem;
    expect(backItem.solo, firstItem.solo);
    expect(backItem.meanings, isNot(firstItem.meanings));
    expect(backItem.meanings.toSet(), firstItem.meanings.toSet());
    expect(
      backItem.meanings[backItem.answer],
      firstItem.meanings[firstItem.answer],
    );

    // Unscored: still only 1 Ear write for this word, and 1 entry in secondAnswers.
    final earAfter = b
        .answersOf(Skill.ear)
        .where((c) => (c['args'] as List)[0] == firstItem.word)
        .toList();
    expect(earAfter, hasLength(1));
    expect(
      b.s.secondAnswers.where((a) => a.word == firstItem.word),
      hasLength(1),
    );
  });

  test('6. Silence timeout: 6 s replays solo; tapping round speaker resets 6 s timer; 6 s more shows hand, records auto miss, returns 3 items later', () async {
    final b = Bench(seed: 3);
    final at = b.s.queue.indexWhere((q) => q.item is MeaningItem);
    expect(at, isNot(-1));
    await b.reach(at);
    final item = b.s.item! as MeaningItem;
    final clip = item.solo;
    final before = b.clips.plays.where((p) => p['id'] == clip).length;

    // Tap round speaker at 4 s -> resets the 6 s silence timer.
    await b.vt.advance(4000);
    b.s.replay();
    await b.vt.settle();
    expect(b.clips.plays.where((p) => p['id'] == clip).length, before + 1);

    // 4 s after speaker tap (8 s total): still no silence replay yet because speaker reset it.
    await b.vt.advance(4000);
    expect(b.clips.plays.where((p) => p['id'] == clip).length, before + 1);
    expect(b.s.choices.any((c) => c.sign), isFalse);

    // Next silence check cycle (at tEnd + 12 s) -> silence replay triggers.
    await b.vt.advance(4100);
    expect(b.clips.plays.where((p) => p['id'] == clip).length, before + 2);

    // 6 s more without touch -> answer shown + auto miss recorded.
    await b.vt.runUntil(() => b.s.choices.any((c) => c.sign));
    final r = b.s.choices.indexWhere((c) => c.right);
    expect(b.s.choices[r].sign, isTrue);
    final ans = b.s.answers.last;
    expect(
      (ans.word, ans.kind, ans.ok, ans.auto),
      (item.word, GameKind.meaning, false, true),
    );
    // Touch the shown answer and advance -> returns 3 items later.
    b.s.touch(r);
    await b.vt.runUntil(() => b.s.canNext);
    b.s.pressNext();
    await b.vt.settle();
    expect(
      b.s.queue.where((q) => q.again && q.item!.word == item.word),
      hasLength(1),
    );
    await b.leave();
  });

  test('7. Scoring & multi-session turn rotation: (cual, hear, meaning) by ear.n % games.length; miss forces cual else meaning else hear; next 3 sessions verified', () {
    final all = everythingJson(_data);
    final puerta = _data.word(
      'puerta',
    )!; // has cual, hear, meaning when asset provided
    final puertaAsset = {
      'puerta': const WordPictureAsset(
        word: 'puerta',
        yesAsset: 'word_assets/puerta.png',
        noAsset: 'word_assets/ventana.png',
      ),
    };

    // (a) 3 games [cual, hear, meaning] rotation and miss forcing cual:
    // For misses at n=0, n=1, n=2, record miss via progress.answer and simulate 3 sessions.
    final results3 = <int, List<GameKind>>{};
    for (final startN in [0, 1, 2]) {
      final store = _learner(_withEar(all, 'puerta', (e) => e['n'] = startN));
      final pl = RepasoPlanner(
        data: _data,
        progress: store,
        pairs: _course.pairs,
        rng: Mulberry32(1),
        wordAssets: puertaAsset,
      );
      expect(pl.scoredKinds(puerta), [
        GameKind.cual,
        GameKind.hear,
        GameKind.meaning,
      ]);
      // Miss happens in current session:
      store.answer('puerta', Skill.ear, ok: false, ms: 800, intro: false);
      final next3 = <GameKind>[];
      for (var session = 0; session < 3; session++) {
        final kind = pl.scoredKind(puerta);
        next3.add(kind);
        store.answer('puerta', Skill.ear, ok: true, ms: 800, intro: false);
      }
      results3[startN] = next3;
    }
    expect(results3[0], [GameKind.cual, GameKind.meaning, GameKind.cual]);
    expect(results3[1], [GameKind.cual, GameKind.cual, GameKind.hear]);
    expect(results3[2], [GameKind.cual, GameKind.hear, GameKind.meaning]);

    // (b) 2 games [hear, meaning] (no cual) rotation and miss forcing meaning:
    final results2 = <int, List<GameKind>>{};
    for (final startN in [0, 1]) {
      final store = _learner(_withEar(all, 'puerta', (e) => e['n'] = startN));
      final pl = RepasoPlanner(
        data: _data,
        progress: store,
        pairs: _course.pairs,
        rng: Mulberry32(1),
      );
      expect(pl.scoredKinds(puerta), [GameKind.hear, GameKind.meaning]);
      store.answer('puerta', Skill.ear, ok: false, ms: 800, intro: false);
      final next3 = <GameKind>[];
      for (var session = 0; session < 3; session++) {
        final kind = pl.scoredKind(puerta);
        next3.add(kind);
        store.answer('puerta', Skill.ear, ok: true, ms: 800, intro: false);
      }
      results2[startN] = next3;
    }
    expect(results2[0], [GameKind.meaning, GameKind.hear, GameKind.meaning]);
    expect(results2[1], [GameKind.meaning, GameKind.meaning, GameKind.hear]);

    // (c) Parked miss (aparcada == ultima + 7d, fallos == 0) also forces cual / meaning.
    final parked3 = _learner(
      _withEar(all, 'puerta', (e) {
        e['n'] = 2;
        e['ultima'] = 1000;
        e['aparcada'] = 1000 + 7 * 86400000;
        e['fallos'] = 0;
      }),
    );
    expect(
      RepasoPlanner(
        data: _data,
        progress: parked3,
        pairs: _course.pairs,
        rng: Mulberry32(1),
        wordAssets: puertaAsset,
      ).scoredKind(puerta),
      GameKind.cual,
    );
    expect(
      RepasoPlanner(
        data: _data,
        progress: parked3,
        pairs: _course.pairs,
        rng: Mulberry32(1),
      ).scoredKind(puerta),
      GameKind.meaning,
    );
  });

  test('8. ¿de qué color? and hace calor (puntua == nada): servable == true, scoredKind == GameKind.meaning, served cleanly with MeaningItem', () {
    final p = _learner(everythingJson(_data));
    final pl = RepasoPlanner(
      data: _data,
      progress: p,
      pairs: _course.pairs,
      rng: Mulberry32(4),
    );
    for (final word in ['¿de qué color?', 'hace calor']) {
      final w = _data.word(word)!;
      expect(w.scoring, RepasoScoring.none);
      expect(pl.cualLines(w), isEmpty);
      expect(pl.hearSentences(w), isEmpty);
      expect(pl.servable(w), isTrue, reason: word);
      expect(pl.scoredKinds(w), [GameKind.meaning], reason: word);
      expect(pl.scoredKind(w), GameKind.meaning, reason: word);
      final it = pl.scoredItem(w);
      expect(it, isA<MeaningItem>(), reason: word);
      final m = it as MeaningItem;
      expect(m.word, word);
      expect(m.solo, w.solo);
      expect(m.meanings[m.answer], w.meaning);
    }
  });

  test('9. Shared canServeMeaning drops words lacking 2 fair met wrong words before the cap', () {
    // Learner has met ¿de qué color?, hace calor, and only 1 fair distractor (este).
    // Only 1 fair distractor exists, so neither can form a pair of wrong choices -> dropped before cap.
    final db = jsonDecode(seedJson('vacio')) as Map<String, dynamic>;
    for (final w in ['¿de qué color?', 'hace calor', 'este']) {
      (db['palabras'] as Map)[w] = {
        'w': w,
        'ear': {
          'etapa': 1,
          'n': 0,
          'bien': 0,
          'fallos': 0,
          'due': 1,
          'ultima': 0,
        },
        'mouth': {'n': 0, 'bien': 0, 'fallos': 0, 'due': 0, 'ultima': 0},
      };
    }
    // Also make a minimal dataset where only 2 words have meanings so neither has 2 wrong choices.
    final minimalData = RepasoData(
      sentences: const [],
      words: [
        RepasoWord(
          word: '¿de qué color?',
          place: 'casa',
          scoring: RepasoScoring.none,
          solo: 'w_de_que_color',
          meaning: 'what color?',
        ),
        RepasoWord(
          word: 'hace calor',
          place: 'calle',
          scoring: RepasoScoring.none,
          solo: 'hace_calor',
          meaning: "it's hot",
        ),
      ],
    );
    final pl = RepasoPlanner(
      data: minimalData,
      progress: _learner(jsonEncode(db)),
      pairs: const [],
      rng: Mulberry32(1),
    );
    expect(pl.canServeMeaning(minimalData.words[0]), isFalse);
    expect(pl.servable(minimalData.words[0]), isFalse);
    expect(pl.sessionWords().words, isEmpty);

    // When a 3rd fair met word is added, all 3 become servable and enter sessionWords.
    final threeData = RepasoData(
      sentences: const [],
      words: [
        ...minimalData.words,
        RepasoWord(
          word: 'este',
          place: 'casa',
          scoring: RepasoScoring.none,
          solo: 'w_este',
          meaning: 'this',
        ),
      ],
    );
    final pl3 = RepasoPlanner(
      data: threeData,
      progress: _learner(jsonEncode(db)),
      pairs: const [],
      rng: Mulberry32(1),
    );
    expect(pl3.canServeMeaning(threeData.words[0]), isTrue);
    expect(pl3.sessionWords().words, hasLength(3));
  });

  testWidgets(
    '10. End screen: lists ¿Qué significa? word alone (single line, no duplicate subtitle, r.clip == solo) and tapping plays solo',
    (t) async {
      final sc = Screen(t, json: everythingJson(_data));
      await sc.open();
      final wColor = _data.word('¿de qué color?')!;
      final wPuerta = _data.word('puerta')!;
      final meaningItem = sc.s.planner.meaningItem(wColor);
      final hearItem = sc.s.planner.hearItem(
        wPuerta,
        sc.s.planner.hearSentences(wPuerta).first,
      );
      sc.s.words = [wColor, wPuerta];
      sc.s.queue = [
        QueueEntry.scored(meaningItem),
        QueueEntry.scored(hearItem),
      ];
      sc.s.makeDots(2);
      await t.tap(find.byType(NochePlayDisc));
      await sc.settle();

      // Answer MeaningItem right.
      await sc.vt.runUntil(() => sc.s.yourTurn);
      await sc.settle();
      await t.tap(find.byType(NocheWordTile).at(meaningItem.answer));
      await sc.vt.runUntil(() => sc.s.canNext);
      await sc.settle();
      await t.tap(find.text(RepasoStrings.next));
      await sc.settle();

      // Answer HearItem right.
      await sc.vt.runUntil(() => sc.s.yourTurn);
      await sc.settle();
      await t.tap(find.byType(NocheWordTile).at(hearItem.answer));
      await sc.vt.runUntil(() => sc.s.canNext);
      await sc.settle();
      await t.tap(find.text(RepasoStrings.next));
      await sc.vt.runUntil(() => sc.s.screen == LessonScreen.end);
      await t.pump(const Duration(milliseconds: 1500));
      await sc.settle();

      // MeaningItem row shows only the word once (no duplicate subtitle) and clip == solo.
      final colorRow = sc.s.end!.groups.single.rows.firstWhere(
        (r) => r.word == '¿de qué color?',
      );
      expect(colorRow.clip, wColor.solo);
      final colorCard = find.byKey(const ValueKey('end_word_¿de qué color?'));
      expect(
        find.descendant(of: colorCard, matching: find.text('¿de qué color?')),
        findsOneWidget,
      );
      // the word and when it comes back, nothing else
      final colorBack = RepasoStrings.back(colorRow.days!);
      expect(
        find.descendant(of: colorCard, matching: find.byType(Text)),
        findsNWidgets(2),
      );
      expect(
        find.descendant(of: colorCard, matching: find.text(colorBack)),
        findsOneWidget,
      );
      await t.tap(find.bySemanticsLabel('¿de qué color?, $colorBack'));
      await sc.settle();
      expect(sc.clips.plays.last['id'], wColor.solo);

      // HearItem row still shows word + sentence.
      final puertaRow = sc.s.end!.groups.single.rows.firstWhere(
        (r) => r.word == 'puerta',
      );
      expect(
        find.bySemanticsLabel(
          '${puertaRow.word}: ${puertaRow.text}, '
          '${RepasoStrings.back(puertaRow.days!)}',
        ),
        findsOneWidget,
      );
    },
  );

  for (final (name, w, h, dpr, text) in [
    ('390 x 844, text 1.0x', 390.0, 844.0, 3.0, 1.0),
    ('390 x 844, text 1.3x', 390.0, 844.0, 3.0, 1.3),
    ('390 x 844, text 1.6x', 390.0, 844.0, 3.0, 1.6),
    ('412 x 915, text 1.0x', 412.0, 915.0, 2.625, 1.0),
    ('412 x 915, text 1.3x', 412.0, 915.0, 2.625, 1.3),
    ('412 x 915, text 1.6x', 412.0, 915.0, 2.625, 1.6),
  ]) {
    testWidgets(
      '11. Layout on $name: zero overflow, zero layout shift on touch/miss/Next, speaker aligned with ¿Qué oyes?, for both written and picture forms',
      (t) async {
        final img = await wordAssetStandIn(t, color: NocheColors.right);
        final picAssets = {
          'casa': const WordPictureAsset(
            word: 'casa',
            yesAsset: 'word_assets/casa.png',
          ),
          'puerta': const WordPictureAsset(
            word: 'puerta',
            yesAsset: 'word_assets/puerta.png',
          ),
          'ventana': const WordPictureAsset(
            word: 'ventana',
            yesAsset: 'word_assets/ventana.png',
          ),
        };
        for (final usePic in [false, true]) {
          final sc = Screen(
            t,
            json: everythingJson(_data),
            wordAssets: usePic ? picAssets : const {},
          );
          await sc.open(
            w: w,
            h: h,
            dpr: dpr,
            text: text,
            imageProvider: (_) => img,
          );
          final targetWord = _data.word(usePic ? 'casa' : '¿de qué color?')!;
          final meaningIt = sc.s.planner.meaningItem(targetWord);
          expect(meaningIt.usePictures, usePic);
          final hearWord = _data.word('agua')!;
          final hearIt = sc.s.planner.hearItem(
            hearWord,
            sc.s.planner.hearSentences(hearWord).first,
          );
          sc.s.queue = [
            QueueEntry.scored(meaningIt),
            QueueEntry.scored(hearIt),
          ];
          await t.tap(find.byType(NochePlayDisc));
          await sc.settle();

          final asked = geometry(t);
          final meaningSpeaker = t.getRect(find.byType(NocheRoundSpeaker));
          void expectSameLayout(String stage) {
            final nowGeo = geometry(t);
            expect(nowGeo.length, asked.length, reason: stage);
            final dy = nowGeo.first.$2.top - asked.first.$2.top;
            for (var i = 0; i < nowGeo.length; i++) {
              final fixed = nowGeo[i].$1.startsWith('next');
              expect(
                nowGeo[i].$2,
                fixed ? asked[i].$2 : asked[i].$2.shift(Offset(0, dy)),
                reason: '$stage: ${nowGeo[i].$1} moved',
              );
            }
          }

          await sc.vt.runUntil(() => sc.s.yourTurn);
          await sc.settle();
          expectSameLayout('yourTurn $name pic=$usePic');

          // Wrong touch -> bad ring + hand: zero layout shift!
          final r = sc.s.choices.indexWhere((c) => c.right);
          final wrong = r == 0 ? 1 : 0;
          if (usePic) {
            final target = find.byType(NochePictureChoice).at(wrong);
            await t.ensureVisible(target);
            await sc.settle();
            await sc.down(target);
          } else {
            final target = find.byType(NocheWordTile).at(wrong);
            await t.ensureVisible(target);
            await sc.settle();
            await t.tap(target);
          }
          await sc.vt.runUntil(() => sc.s.choices.any((c) => c.sign));
          await sc.settle();
          expectSameLayout('after miss $name pic=$usePic');

          // Touch right -> Next: zero layout shift!
          if (usePic) {
            final target = find.byType(NochePictureChoice).at(r);
            await t.ensureVisible(target);
            await sc.settle();
            await sc.down(target);
          } else {
            final target = find.byType(NocheWordTile).at(r);
            await t.ensureVisible(target);
            await sc.settle();
            await t.tap(target);
          }
          await sc.vt.runUntil(() => sc.s.canNext);
          await sc.settle();
          expectSameLayout('after right $name pic=$usePic');

          // Advance to ¿Qué oyes? and check speaker alignment.
          await t.tap(find.text(RepasoStrings.next));
          await sc.settle();
          await sc.vt.runUntil(() => sc.s.yourTurn);
          await sc.settle();
          expect(
            t.getRect(find.byType(NocheRoundSpeaker)),
            meaningSpeaker,
            reason: 'speaker aligned on $name pic=$usePic',
          );
          final hearTile = find.byType(NocheWordTile).at(hearIt.answer);
          await t.ensureVisible(hearTile);
          await sc.settle();
          await t.tap(hearTile);
          await sc.vt.runUntil(() => sc.s.canNext);
          await sc.settle();
          await t.tap(find.text(RepasoStrings.next));
          await sc.vt.runUntil(() => sc.s.screen == LessonScreen.end);
          await sc.settle();
        }
      },
    );
  }
}
