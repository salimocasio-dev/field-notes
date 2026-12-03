import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:feature_review/src/logic/lesson_base.dart';
import 'package:feature_review/src/logic/phone_voice.dart';
import 'package:feature_review/src/logic/repaso_plan.dart';
import 'package:feature_review/src/logic/repaso_session.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tool/support/scripted_clips.dart';
import '../tool/support/virtual_time.dart';
import 'support/recording_store.dart';
import 'support/repaso_course.dart';
import 'support/repaso_screen_rig.dart';

enum _Load { ready, missing, throws, pending }

class _PromptClips extends ScriptedClips {
  _PromptClips(
    super.vt, {
    this.load = _Load.ready,
    this.failAt = 0,
    this.throws = false,
    this.holdReplay,
  });

  _Load load;
  final int failAt;
  final bool throws;
  final Completer<bool>? holdReplay;
  final pendingLoad = Completer<List<String>>();
  String? target;
  int attempts = 0;

  @override
  Future<List<String>> preload(Iterable<String> ids) async {
    if (!ids.contains(target)) return super.preload(ids);
    return switch (load) {
      _Load.ready => super.preload(ids),
      _Load.missing => [target!],
      _Load.throws => throw StateError('preload failed'),
      _Load.pending => pendingLoad.future,
    };
  }

  @override
  Future<bool> play(String id, {Duration? limit}) async {
    if (id == target) {
      attempts++;
      if (attempts == failAt) {
        if (throws) throw StateError('play failed');
        return false;
      }
      if (attempts == 2 && holdReplay != null) return holdReplay!.future;
    }
    return super.play(id, limit: limit);
  }
}

class _Session {
  _Session({
    HeldSpeech? speech,
    _Load load = _Load.ready,
    int failAt = 0,
    bool throws = false,
    Completer<bool>? holdReplay,
  }) {
    final course = RepasoTestCourse();
    store = RecordingStore(time, clock: time, json: everythingJson(realRepaso));
    player = _PromptClips(
      time,
      load: load,
      failAt: failAt,
      throws: throws,
      holdReplay: holdReplay,
    );
    session = RepasoSession(
      data: realRepaso,
      rng: FakeRng(3),
      clock: time,
      course: course,
      progress: store,
      clips: PhoneVoiceClips(inner: player, locale: 'es', wait: time.wait),
      wait: time.wait,
      speech: speech,
      storage: storage,
    );
  }

  final VirtualTime time = VirtualTime()..now = curseNow;
  final FakeKeyValueStore storage = FakeKeyValueStore();
  late final RecordingStore store;
  late final _PromptClips player;
  late final RepasoSession session;

  List<Map<String, Object?>> get writes =>
      store.calls.where((c) => c['op'] == 'responde').toList();

  HearItem hear({String? differentFrom}) {
    final word = realRepaso.words.firstWhere(
      (w) => session.planner
          .hearSentences(w)
          .any((line) => line.clip != differentFrom),
    );
    final line = session.planner
        .hearSentences(word)
        .firstWhere((line) => line.clip != differentFrom);
    return session.planner.hearItem(word, line);
  }

  Future<void> start(List<QueueEntry> entries) async {
    session.queue = entries;
    unawaited(session.run());
    await time.settle();
  }

  void expectSkipped() {
    expect(session.barMarks.first, DashMark.skipped);
    expect(session.returns, 0);
    expect(session.streak, 0);
    expect(session.answers, isEmpty);
    expect(session.secondAnswers, isEmpty);
    expect(writes, isEmpty);
    expect(storage.writes, isEmpty);
  }
}

void main() {
  for (final load in [_Load.missing, _Load.throws, _Load.pending]) {
    test(
      'initial audio ${load.name} skips without offering an answer',
      () async {
        final b = _Session(load: load);
        final item = b.hear();
        b.player.target = item.clip;
        await b.start([QueueEntry.scored(item)]);
        b.session.touch(item.answer);
        await b.time.runUntil(() => !b.session.running);
        expect(b.session.screen, LessonScreen.end);
        expect(b.player.attempts, 0);
        b.expectSkipped();
        b.session.dispose();
      },
    );
  }

  for (final succeeds in [true, false]) {
    test(
      'Parejas waits for every speaker and handles load success=$succeeds',
      () async {
        final b = _Session(load: _Load.pending);
        final first = b.hear();
        final second = b.hear(differentFrom: first.clip);
        final match = MatchItem(
          words: [first.word, second.word],
          sentences: [first.sentence, second.sentence],
          wordOrder: [1, 0],
        );
        b.player.target = second.clip;
        await b.start([QueueEntry.play(match)]);
        expect(b.session.yourTurn, isFalse);
        b.session.touchSpeaker(0);
        b.session.touch(0);
        expect(b.session.selectedSpeaker, isNull);
        expect(b.session.barMarks.single, DashMark.none);

        if (succeeds) {
          b.player.pendingLoad.complete([]);
          await b.time.settle();
          expect(b.session.yourTurn, isTrue);
          b.session.touchSpeaker(1);
          expect(b.player.attempts, 1);
          expect(b.session.selectedSpeaker, 1);
          b.session.leave();
        } else {
          await b.time.runUntil(() => !b.session.running);
          b.expectSkipped();
          b.player.pendingLoad.complete([]);
          await b.time.settle();
          expect(b.session.screen, LessonScreen.end);
        }
        b.session.dispose();
      },
    );
  }

  for (final throws in [false, true]) {
    test('initial playback ${throws ? 'throw' : 'false'} skips', () async {
      final b = _Session(failAt: 1, throws: throws);
      final item = b.hear();
      b.player.target = item.clip;
      await b.start([QueueEntry.scored(item)]);
      await b.time.runUntil(() => !b.session.running);
      expect(b.player.attempts, 1);
      b.expectSkipped();
      b.session.dispose();
    });
  }

  for (final failure in ['preload', 'playback']) {
    test('a later prompt retries a clip after $failure failure', () async {
      final b = _Session(
        load: failure == 'preload' ? _Load.missing : _Load.ready,
        failAt: failure == 'playback' ? 1 : 0,
      );
      final first = b.hear();
      final middle = b.hear(differentFrom: first.clip);
      b.player.target = first.clip;
      await b.start([
        QueueEntry.scored(first),
        QueueEntry.scored(middle),
        QueueEntry.scored(first),
      ]);
      await b.time.runUntil(
        () => identical(b.session.item, middle) && b.session.yourTurn,
      );
      expect(b.session.barMarks.first, DashMark.skipped);
      b.player.load = _Load.ready;
      b.session.touch(middle.answer);
      await b.time.runUntil(() => b.session.canNext);
      b.session.pressNext();
      await b.time.runUntil(
        () => identical(b.session.item, first) && b.session.yourTurn,
      );
      expect(b.session.yourTurn, isTrue);
      expect(b.session.clipReady(first.clip), isTrue);
      b.session.touch(first.answer);
      await b.time.runUntil(() => b.session.canNext);
      expect(b.session.barMarks.last, DashMark.right);
      b.session.dispose();
    });
  }

  for (final manual in [false, true]) {
    test(
      '${manual ? 'manual' : 'automatic'} replay failure skips without a silence miss',
      () async {
        final b = _Session(failAt: 2, throws: manual);
        final item = b.hear();
        b.player.target = item.clip;
        await b.start([QueueEntry.scored(item)]);
        expect(b.session.canReplay, isFalse);
        await b.time.runUntil(() => b.session.yourTurn);
        expect(b.session.canReplay, isTrue);
        if (manual) b.session.replay();
        await b.time.runUntil(() => !b.session.running);
        expect(b.player.attempts, 2);
        expect(b.session.replayCount, 0);
        expect(b.session.canReplay, isFalse);
        b.expectSkipped();
        b.session.dispose();
      },
    );
  }

  test('a late replay cancellation cannot skip the next item', () async {
    final held = Completer<bool>();
    final b = _Session(holdReplay: held);
    final first = b.hear();
    final next = b.hear(differentFrom: first.clip);
    b.player.target = first.clip;
    await b.start([QueueEntry.scored(first), QueueEntry.scored(next)]);
    await b.time.runUntil(() => b.session.yourTurn);
    b.session.replay();
    await b.time.settle();
    expect(b.session.sentencePlaying, isTrue);
    b.session.touch(first.answer);
    await b.time.runUntil(() => b.session.canNext);
    b.session.pressNext();
    await b.time.runUntil(
      () => identical(b.session.item, next) && b.session.yourTurn,
    );
    held.complete(false);
    await b.time.settle();
    b.session.touch(next.answer);
    await b.time.runUntil(() => b.session.canNext);
    expect(b.session.answers.map((a) => a.ok), [true, true]);
    expect(b.session.returns, 0);
    b.session.dispose();
  });

  test('failed replay on the scored reveal disables the speaker and keeps the answer', () async {
    final b = _Session(failAt: 2);
    final item = b.hear();
    b.player.target = item.clip;
    await b.start([QueueEntry.scored(item)]);
    await b.time.runUntil(() => b.session.yourTurn);
    b.session.touch(item.answer);
    await b.time.runUntil(() => b.session.canNext);
    expect(b.session.canReplay, isTrue);
    b.session.replay();
    await b.time.settle();
    expect(b.player.attempts, 2);
    expect(b.session.canReplay, isFalse);
    expect(b.session.replayCount, 0);
    expect(b.session.answers.single.ok, isTrue);
    expect(b.writes, hasLength(1));
    b.session.dispose();
  });

  test(
    'an added written meaning stays answerable when the phone has no voice',
    () async {
      final b = _Session();
      b.store.addAddedWord(
        AddedWord(word: 'parcha', meaning: 'passion fruit', addedAt: curseNow),
      );
      b.session.prepare();
      final item = b.session.queue.first.item! as MeaningItem;
      expect(item.word, 'parcha');
      await b.start([QueueEntry.scored(item)]);
      await b.time.runUntil(() => b.session.yourTurn);
      expect(b.session.canReplay, isFalse);
      await b.time.advance(30000);
      expect(b.session.answers, isEmpty);
      b.session.touch(item.answer);
      await b.time.runUntil(() => b.session.canNext);
      expect(b.session.answers.single.ok, isTrue);
      expect(b.session.answers.single.auto, isFalse);
      expect(b.writes, hasLength(1));
      expect(b.storage.writes, isEmpty);
      b.session.dispose();
    },
  );

  for (final close in ['leave', 'dispose', "can't speak"]) {
    for (final correct in [false, true]) {
      test(
        '$close cancels a Dilo turn before a late ${correct ? 'right' : 'second wrong'} result',
        () async {
          final speech = HeldSpeech();
          final b = _Session(speech: speech);
          final word = realRepaso.words.firstWhere(
            (word) => word.say.isNotEmpty,
          );
          final item = SayItem(word: word.word, line: word.say.first);
          await b.start([QueueEntry.play(item)]);
          await b.time.runUntil(() => b.session.mic == MicState.ready);
          b.session.pressMic();
          await b.time.settle();
          if (!correct) {
            speech.hear('unrelated answer');
            await b.time.runUntil(() => b.session.mic == MicState.ready);
            b.session.pressMic();
            await b.time.settle();
          }
          expect(speech.waiting, 1);
          switch (close) {
            case 'leave':
              b.session.leave();
            case 'dispose':
              b.session.dispose();
            default:
              b.session.cantSpeak();
          }
          expect(speech.cancellations, 1);
          speech.hear(correct ? item.line.forms.first : 'still unrelated');
          await b.time.advance(30000);
          expect(b.writes, isEmpty);
          expect(b.session.mic, MicState.dead);
          expect(b.session.canNext, isFalse);
          expect(b.session.running, isFalse);
          expect(b.session.played, hasLength(1));
          expect(b.session.streak, 0);
          expect(b.store.addedMinutes, hasLength(1));
          if (close == "can't speak") {
            expect(b.session.barMarks, [DashMark.skipped]);
          } else {
            expect(b.session.end, isNull);
          }
          if (close != 'dispose') b.session.dispose();
          expect(b.store.addedMinutes, hasLength(1));
        },
      );
    }
  }
}
