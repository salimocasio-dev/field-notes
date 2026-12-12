import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_speaking/src/reply_fit.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/call_rig.dart';

void main() {
  final fit = ReplyFit(FakeCourseCatalog(), ['agua', 'jugo']);
  const choice = '¿Quieres agua o jugo?';

  test('a reply to a choice credits only the word used in the answer', () {
    for (final reply in [
      'Quiero agua.',
      'Prefiero agua.',
      'Agua, por favor.',
      'Sí, quiero agua.',
    ]) {
      expect(fit.answeredWords(choice, reply), ['agua'], reason: reply);
    }
    expect(fit.answeredWords(choice, 'Quiero jugo, por favor.'), ['jugo']);
    expect(
      fit.answeredWords('Tengo jugo. ¿Quieres agua?', 'Quiero jugo.'),
      isEmpty,
    );
    expect(fit.answeredWords('¿Quieres agua?', 'Una piragua.'), isEmpty);
  });

  test('echoes, questions and replies without the word give no credit', () {
    for (final reply in [
      'Agua.',
      'Agua o jugo',
      'QUIERES AGUA O JUGO.',
      'quieres agua',
      '¿Quiero jugo?',
      'Me das agua?',
      '¿Agua, por favor',
      '...',
    ]) {
      expect(fit.answeredWords(choice, reply), isEmpty, reason: reply);
    }
    for (final reply in [
      'Sí',
      'No.',
      'Sí, por favor.',
      'No, gracias.',
      'No entiendo.',
      'Quiero jugo.',
      'Otra vez, por favor.',
    ]) {
      expect(
        fit.answeredWords('¿Quieres agua?', reply),
        isEmpty,
        reason: reply,
      );
    }
    expect(fit.answeredWords('Hay agua.', 'Quiero agua.'), isEmpty);
    expect(
      fit.answeredWords('Quiero agua. ¿Quieres agua?', 'Quiero agua.'),
      isEmpty,
    );
  });

  test(
    'a course-authored alternate form counts with whole token boundaries',
    () {
      const prompt = '¿Tienes tres?';
      final course = FakeCourseCatalog(
        repaso: RepasoData(
          sentences: [],
          words: [
            RepasoWord(
              word: 'tres',
              place: 'casa',
              scoring: RepasoScoring.queOyes,
              say: [
                RepasoSay(
                  clip: 'count',
                  story: 'home',
                  text: 'Tengo tres.',
                  forms: ['3', ''],
                  before: 'counting',
                ),
              ],
            ),
          ],
        ),
      );
      final authored = ReplyFit(course, ['tres']);
      expect(authored.answeredWords(prompt, 'Tengo 3.'), ['tres']);
      expect(authored.answeredWords(prompt, 'Tengo 13.'), isEmpty);
      expect(authored.answeredWords(prompt, 'Tengo dos.'), isEmpty);
      expect(
        ReplyFit(FakeCourseCatalog(), [
          'tres',
        ]).answeredWords(prompt, 'Tengo 3.'),
        isEmpty,
      );
    },
  );

  test(
    'Arabic uses the active course normalization and question punctuation',
    () {
      final ar = ReplyFit(FakeCourseCatalog.arabic(), ['بيت', 'باب']);
      const prompt = 'هل هذا بيت أو باب؟';
      expect(ar.answeredWords(prompt, 'هو بَيْت.'), ['بيت']);
      expect(ar.answeredWords(prompt, 'هو بيت؟'), isEmpty);
      expect(ar.answeredWords(prompt, 'بَيْت أو باب'), isEmpty);
    },
  );

  testWidgets(
    'unchosen, untrusted and echoed words stay ungraded until a new turn',
    (tester) async {
      final rig = await CallRig.create(stub: {'manual'});
      for (final word in ['agua', 'jugo', 'private']) {
        rig.progress.put(
          WordRecord(w: word, primera: 1, ear: SkillRecord(etapa: 3, due: 1)),
        );
      }
      final c = rig.controller..open();
      unawaited(c.start());
      await tester.pump();
      rig.call.go('connect');
      await tester.pump();
      Iterable<List<Object?>> ear() =>
          rig.progress.answers.where((a) => a[1] == 'ear');
      Future<void> turn(String line, String reply) async {
        rig.call.emit(AgentLine(line));
        rig.call.emit(Heard(reply));
        await tester.pump();
      }

      await turn('¿Quieres private?', 'Quiero private.');
      await turn('¿Quieres agua?', 'Sí');
      await turn('¿Quieres agua?', 'No, gracias.');
      await turn(choice, 'Agua o jugo.');
      await turn(choice, '¿Quiero agua?');
      rig.call.emit(const Heard('Quiero agua.'));
      await tester.pump();
      expect(ear(), isEmpty);
      await turn(choice, 'Agua, por favor.');
      expect(ear(), [
        ['agua', 'ear', true, null],
      ]);
      await turn(choice, 'Quiero agua.');
      expect(ear(), hasLength(1));
      rig.call.emit(const AgentLine(choice));
      await tester.pump();
      c.help();
      expect(ear().last, ['jugo', 'ear', false, null]);
      expect(c.helped, ['jugo']);
      await turn(choice, 'Quiero jugo.');
      expect(ear(), hasLength(2));
      c.closeX();
      rig.dispose();
    },
  );
}
