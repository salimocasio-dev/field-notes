import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_check/src/logic/exam_controller.dart';
import 'package:feature_check/src/logic/exam_scoring.dart';
import 'package:feature_check/src/logic/exam_session.dart';
import 'package:feature_check/src/wording.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tool/fake_stage_exam.dart';
import 'exam_support.dart';

StageExamResult _result(CheckTest exam, int reading, int listening) =>
    buildStageExamResult(
      exam,
      finishedSession(exam, reading: reading, listening: listening),
      Language.spanish,
      1,
    );

void main() {
  final exam = buildFakeStageExam();

  group('the pass line, through the real scoring', () {
    // writing and speaking with their sample texts are 25 each
    for (final c in [
      (5, 25, 30, 50, true),
      (4, 25, 29, 50, false),
      (25, 4, 50, 29, false),
      (25, 5, 50, 30, true),
      (5, 5, 30, 30, true),
      (4, 4, 29, 29, false),
      (0, 0, 25, 25, false),
    ]) {
      test('${c.$3} and ${c.$4}', () {
        final r = _result(exam, c.$1, c.$2);
        expect(r.readingWritingGroup.points, c.$3);
        expect(r.listeningSpeakingGroup.points, c.$4);
        expect(r.passed, c.$5);
        expect(r.readingWritingGroup.pointsShort, c.$3 >= 30 ? 0 : 30 - c.$3);
        expect(
          r.listeningSpeakingGroup.pointsShort,
          c.$4 >= 30 ? 0 : 30 - c.$4,
        );
      });
    }

    test('the wording names every short group and by how much', () {
      final both = _result(exam, 4, 4);
      expect(
        ExamWording.shortLead(
          'Reading + Writing',
          both.readingWritingGroup.points,
          50,
          30,
          both.readingWritingGroup.pointsShort,
        ),
        'Reading + Writing got 29 of 50. The line is 30, so you are 1 point '
        'short.',
      );
      final one = _result(exam, 25, 0);
      expect(one.listeningSpeakingGroup.pointsShort, 5);
      expect(
        ExamWording.shortLead('Listening + Speaking', 25, 50, 30, 5),
        'Listening + Speaking got 25 of 50. The line is 30, so you are 5 '
        'points short.',
      );
    });
  });

  group('the fixed rules', () {
    final lexicon = examLexicon(exam, Language.spanish);
    double score(CheckTask task, CheckItem item, String text) =>
        scoreExamAnswer(
          item: item,
          text: text,
          lexicon: lexicon,
          language: Language.spanish,
          copySources: [item.prompt, task.instructions],
        );
    final writing = exam.paperFor(CheckSkill.writing)!;
    final message = writing.tasks[1];
    final form = writing.tasks[0];

    test('a sample answer scores in full, nothing scores nothing', () {
      final item = message.items.first;
      expect(score(message, item, item.answerKey.sampleAnswers.first), 1.0);
      expect(score(message, item, ''), 0.0);
      expect(score(message, item, '   '), 0.0);
    });

    test('a form field: in range 1, longer 0.5, empty 0', () {
      final name = form.items.first;
      expect(isExamFormField(name), isTrue);
      expect(score(form, name, 'Elena'), 1.0);
      expect(score(form, name, 'one two three four five six'), 0.5);
      expect(score(form, name, ''), 0.0);
      expect(isExamFormField(form.items[6]), isFalse);
    });

    test('words that are not the exam language score nothing', () {
      final item = message.items.first;
      expect(
        score(
          message,
          item,
          'zxqv blorp wumph kreel dastro nibbit vorpal quoz fenwick plimth '
          'gorbel snarf tuvik ahmed yelp zonk brixel quill drav mott crelb '
          'ounk piff lorg ztaf wimble horn pyke dreb sulp',
        ),
        lessThan(0.05),
      );
    });

    test('text copied from the prompt is capped', () {
      final item = message.items.first;
      expect(
        score(message, item, message.instructions),
        lessThanOrEqualTo(0.05),
      );
    });

    test('the same input always gives the same points', () {
      final item = message.items.first;
      final text = item.answerKey.sampleAnswers.first;
      expect(score(message, item, text), score(message, item, text));
    });

    test('one word said again and again scores little', () {
      final item = message.items.first;
      final text = List.filled(35, 'party').join(' ');
      expect(score(message, item, text), lessThan(0.5));
    });
  });

  group('the clock', () {
    test('a paper ends at its time and what was answered counts', () {
      final rig = examRig();
      final c = rig.controller;
      c.startClock(CheckSkill.reading);
      final reading = c.paperOf(CheckSkill.reading);
      c.update(
        CheckSkill.reading,
        (s) => s.copyWith(answers: correctAnswers(reading, 7)),
      );
      rig.clock.advance(const Duration(seconds: 2699));
      expect(c.timeIsUp(CheckSkill.reading), isFalse);
      expect(c.remainingSeconds(CheckSkill.reading), 1);
      rig.clock.advance(const Duration(seconds: 1));
      expect(c.timeIsUp(CheckSkill.reading), isTrue);
      c.finishPaper(CheckSkill.reading, timedOut: true);
      expect(c.sessionOf(CheckSkill.reading).timedOut, isTrue);
      expect(c.answeredCount(CheckSkill.reading), 7);
      final session = c.session;
      expect(pointsOf(c.test, session, CheckSkill.reading), 7);
    });

    test('time that ended while away counts at once', () {
      final rig = examRig();
      rig.controller.startClock(CheckSkill.writing);
      rig.controller.flush();
      rig.clock.advance(const Duration(hours: 5));
      final again = ExamController(
        test: exam,
        services: rig.services,
        store: StageExamStore(
          progress: rig.services.progress,
          storage: rig.storage,
          languageCode: 'en',
        ),
      );
      expect(again.timeIsUp(CheckSkill.writing), isTrue);
      expect(again.remainingSeconds(CheckSkill.writing), 0);
    });

    test('a clock set back gives no time back', () {
      final rig = examRig();
      final c = rig.controller;
      c.startClock(CheckSkill.reading);
      rig.clock.advance(const Duration(seconds: 100));
      c.tick(CheckSkill.reading);
      rig.clock.advance(const Duration(seconds: -60));
      expect(c.elapsedMs(CheckSkill.reading), 100000);
      expect(c.remainingSeconds(CheckSkill.reading), 2600);
    });

    test('a clock set back gives no preparation time back', () {
      final rig = examRig();
      final c = rig.controller;
      c.update(
        CheckSkill.speaking,
        (s) => s.copyWith(prepStartedAtMs: rig.clock.nowMs()),
      );
      expect(c.prepRemainingSeconds(), 600);
      rig.clock.advance(const Duration(seconds: 100));
      c.tick(CheckSkill.speaking);
      rig.clock.advance(const Duration(seconds: -60));
      expect(c.prepRemainingSeconds(), 500);
      rig.clock.advance(const Duration(hours: -3));
      expect(c.prepRemainingSeconds(), 500);
      rig.clock.advance(const Duration(hours: 4));
      expect(c.prepRemainingSeconds(), 0);
    });

    test(
      'the talk clock runs from the end of the preparation, away or not',
      () {
        final rig = examRig();
        final c = rig.controller;
        expect(c.talkRemainingSinceSeconds(), isNull);
        c.update(
          CheckSkill.speaking,
          (s) => s.copyWith(prepStartedAtMs: rig.clock.nowMs()),
        );
        rig.clock.advance(const Duration(seconds: 300));
        expect(c.talkRemainingSinceSeconds(), isNull);
        rig.clock.advance(const Duration(seconds: 300 + 120));
        expect(c.talkRemainingSinceSeconds(), 600 - 120);
        rig.clock.advance(const Duration(seconds: 480));
        expect(c.talkRemainingSinceSeconds(), 0);
      },
    );

    test('there is no clock before a paper starts or between papers', () {
      final rig = examRig();
      final c = rig.controller;
      rig.clock.advance(const Duration(hours: 9));
      expect(c.remainingSeconds(CheckSkill.listening), 1500);
      expect(c.timeIsUp(CheckSkill.listening), isFalse);
    });
  });

  group('the session and the result', () {
    test('the last paper builds, saves and clears exactly once', () {
      final progress = ExamProgressStore();
      final rig = examRig(progress: progress);
      final c = rig.controller;
      for (final skill in stageExamPaperOrder) {
        c.startClock(skill);
        if (skill == CheckSkill.reading) {
          c.update(
            skill,
            (s) => s.copyWith(answers: correctAnswers(c.paperOf(skill), 25)),
          );
        }
      }
      expect(
        rig.storage.values.containsKey('stage_exam_session_${exam.id}'),
        isTrue,
      );
      for (final skill in stageExamPaperOrder) {
        c.finishPaper(skill, timedOut: false);
        c.finishPaper(skill, timedOut: false);
      }
      expect(progress.saved, hasLength(1));
      expect(c.sittingResult, progress.saved.single);
      expect(
        c.sittingResult!.completedAtMs,
        c.sessionOf(CheckSkill.speaking).finishedAtMs,
      );
      expect(rig.storage.values['stage_exam_session_${exam.id}'], '');
      expect(rig.store.session(exam.id), isNull);
    });

    test('a pass marks A1 done, a store with or without exam results', () {
      for (final progress in <ProgressStore>[
        FakeProgressStore(),
        ExamProgressStore(),
      ]) {
        final rig = examRig(progress: progress);
        expect(progress.a1Done, isFalse);
        rig.store.saveResult(_result(exam, 4, 4));
        expect(progress.a1Done, isFalse);
        expect(progress.cefrLevel, 'A1');
        rig.store.saveResult(_result(exam, 5, 5));
        expect(progress.a1Done, isTrue);
        expect(progress.cefrLevel, 'A2');
        expect(rig.store.results, hasLength(2));
        rig.store.saveResult(_result(exam, 5, 5));
        expect(rig.store.results, hasLength(2));
      }
    });

    test('results of a plain store are kept in its storage', () {
      final rig = examRig();
      rig.store.saveResult(_result(exam, 4, 4));
      final raw = rig.storage.values['stage_exam_results_en']!;
      expect(jsonDecode(raw), hasLength(1));
      final again = StageExamStore(
        progress: rig.services.progress,
        storage: rig.storage,
        languageCode: 'en',
      );
      expect(again.latestResult(CheckLevel.a1)!.passed, isFalse);
    });

    test('a pass is never lost to a later result', () {
      final rig = examRig();
      final pass = buildStageExamResult(
        exam,
        finishedSession(exam, reading: 5, listening: 5),
        Language.spanish,
        1000,
      );
      final fail = buildStageExamResult(
        exam,
        finishedSession(exam, reading: 0, listening: 0),
        Language.spanish,
        2000,
      );
      rig.store
        ..saveResult(pass)
        ..saveResult(fail);
      expect(rig.store.latestResult(CheckLevel.a1), pass);
      expect(rig.store.passed(CheckLevel.a1), isTrue);
      expect(rig.store.retakeAtMs(CheckLevel.a1), isNull);
    });

    test('the retake opens a week after the result, never before', () {
      final rig = examRig();
      expect(rig.store.retakeAtMs(CheckLevel.a1), isNull);
      final fail = buildStageExamResult(
        exam,
        finishedSession(exam, reading: 0, listening: 0),
        Language.spanish,
        5000,
      );
      rig.store.saveResult(fail);
      expect(
        rig.store.retakeAtMs(CheckLevel.a1),
        5000 + stageExamRetakeDays * Duration.millisecondsPerDay,
      );
    });

    for (final saved in [true, false]) {
      test(
        'a sitting finished but never cleared is recovered (result ${saved ? 'already' : 'not yet'} saved)',
        () {
          final progress = ExamProgressStore();
          final rig = examRig(progress: progress);
          final session = finishedSession(exam, reading: 5, listening: 5);
          rig.store.saveSession(session);
          if (saved) {
            rig.store.saveResult(
              buildStageExamResult(exam, session, Language.spanish, 1),
            );
          }
          final again = ExamController(
            test: exam,
            services: rig.services,
            store: StageExamStore(
              progress: progress,
              storage: rig.storage,
              languageCode: 'en',
            ),
          );
          expect(progress.saved, hasLength(1));
          expect(progress.saved.single.completedAtMs, 1);
          expect(progress.saved.single.passed, isTrue);
          expect(progress.a1Done, isTrue);
          expect(progress.cefrLevel, 'A2');
          expect(rig.storage.values['stage_exam_session_${exam.id}'], '');
          expect(again.session.currentPaper, CheckSkill.reading);
        },
      );
    }

    test('a broken or empty session is no session', () {
      final rig = examRig();
      rig.storage.values['stage_exam_session_${exam.id}'] = '{not json';
      expect(
        StageExamStore(
          progress: rig.services.progress,
          storage: rig.storage,
          languageCode: 'en',
        ).session(exam.id),
        isNull,
      );
      rig.storage.values['stage_exam_session_${exam.id}'] = '';
      expect(
        StageExamStore(
          progress: rig.services.progress,
          storage: rig.storage,
          languageCode: 'en',
        ).session(exam.id),
        isNull,
      );
    });

    test('a session survives a round trip', () {
      final session = finishedSession(exam, reading: 3, listening: 2);
      final back = ExamSession.fromJson(
        jsonDecode(jsonEncode(session.toJson())) as Map<String, dynamic>,
      );
      expect(back.currentPaper, isNull);
      expect(
        back.paper(CheckSkill.reading).answers,
        session.paper(CheckSkill.reading).answers,
      );
      expect(back.paper(CheckSkill.speaking).choices, isNotEmpty);
    });
  });

  group('the real A1 form', () {
    final real = loadRealStageExam();
    final spanish = Language.spanish;

    ExamSession typed(String Function(CheckItem, CheckTask) text) {
      Map<String, Object?> fill(CheckPaper p) => {
        for (final t in p.tasks)
          for (final i in t.scoredItems) i.id: text(i, t),
      };
      final s = real.paperFor(CheckSkill.speaking)!;
      return ExamSession(
        testId: real.id,
        startedAtMs: 0,
        papers: {
          CheckSkill.writing: ExamPaperSession(
            finishedAtMs: 1,
            answers: fill(real.paperFor(CheckSkill.writing)!),
          ),
          CheckSkill.speaking: ExamPaperSession(
            finishedAtMs: 1,
            choices: {
              for (final t in s.tasks)
                if ((t.choosePromptCount ?? 0) > 0) t.id: t.passages.first.id,
            },
            answers: fill(s),
          ),
        },
      );
    }

    test('its own sample answers score at least 20 of 25', () {
      for (final sample in [0, 1]) {
        final session = typed((i, t) {
          final all = i.answerKey.sampleAnswers;
          return all[sample.clamp(0, all.length - 1)];
        });
        for (final skill in [CheckSkill.writing, CheckSkill.speaking]) {
          final points = buildStageExamResult(
            real,
            session,
            spanish,
            0,
          ).paperFor(skill).points;
          expect(
            points,
            greaterThanOrEqualTo(20),
            reason: '${skill.name} $sample',
          );
        }
      }
    });

    test("the exam's instructions typed as an answer score under 5", () {
      final session = typed((i, t) => t.instructions);
      for (final skill in [CheckSkill.writing, CheckSkill.speaking]) {
        final points = buildStageExamResult(
          real,
          session,
          spanish,
          0,
        ).paperFor(skill).points;
        expect(points, lessThan(5), reason: skill.name);
      }
    });

    test('an English answer scores under 5 of 25', () {
      const english =
          'Hello my friend, I would like to invite you to my house on '
          'Saturday afternoon because we are going to eat a lot of food '
          'together and then we can listen to some music in the garden.';
      final session = typed((i, t) => english);
      for (final skill in [CheckSkill.writing, CheckSkill.speaking]) {
        final points = buildStageExamResult(
          real,
          session,
          spanish,
          0,
        ).paperFor(skill).points;
        expect(points, lessThan(5), reason: skill.name);
      }
    });

    test('nothing typed scores nothing', () {
      final session = typed((i, t) => '');
      final r = buildStageExamResult(real, session, spanish, 0);
      expect(r.writing.points, 0);
      expect(r.speaking.points, 0);
    });
  });
}
