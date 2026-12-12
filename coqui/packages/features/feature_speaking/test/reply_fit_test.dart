import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_speaking/src/reply_fit.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/call_rig.dart';

class _Course extends FakeCourseCatalog {
  @override
  RepasoData get repaso => RepasoData(
    sentences: [],
    words: [
      RepasoWord.fromJson({
        'w': 'jugo',
        'lugar': 'casa',
        'puntua': 'dilo',
        'dilo': [
          {
            'clip': 'drink',
            'cuento': 'home',
            'text': 'Quiero jugo, por favor.',
            'formas': ['jugo'],
            'antes': 'offer',
          },
        ],
      }),
    ],
  );
}

void main() {
  final fit = ReplyFit(FakeCourseCatalog(), ['agua', 'jugo', 'bien']);
  test('a single offer takes a direct answer, a choice needs a selection', () {
    for (final answer in ['Sí, por favor.', 'No, gracias.', 'Quiero agua.']) {
      expect(fit.answeredQuestion('¿Quieres agua?', answer), 'quieres agua');
    }
    for (final answer in [
      'Quiero jugo, por favor.',
      'Agua',
      'Prefiero agua.',
    ]) {
      expect(
        fit.answeredQuestion('¡Hola! ¿Quieres agua o jugo?', answer),
        'quieres agua o jugo',
      );
    }
    expect(fit.answeredQuestion('¿Quieres agua o jugo?', 'Sí.'), isNull);
    expect(
      fit.answeredQuestion('¡Hola! ¿Cómo estás?', 'Muy bien, gracias.'),
      'como estas',
    );
    expect(fit.answeredQuestion('¿Cómo estás?', 'Quiero agua.'), isNull);
  });

  test('an open request requires a full course example, not a keyword', () {
    final authored = ReplyFit(_Course(), []);
    expect(
      authored.answeredQuestion('¿Qué quieres?', 'Quiero jugo, por favor.'),
      'que quieres',
    );
    expect(authored.answeredQuestion('¿Qué quieres?', 'Jugo.'), isNull);
    expect(
      fit.answeredQuestion('¿Qué quieres?', 'Quiero jugo, por favor.'),
      isNull,
    );
  });

  test('missing evidence, unknown words and other languages stay ungraded', () {
    expect(fit.answeredQuestion('Quieres agua.', 'Sí.'), isNull);
    expect(fit.answeredQuestion('¿Quieres un ovni?', 'Sí.'), isNull);
    expect(fit.answeredQuestion('¿Dónde está el agua?', 'Sí.'), isNull);
    expect(fit.answeredQuestion('¿Quieres agua o agua?', 'Agua.'), isNull);
    final ar = ReplyFit(FakeCourseCatalog.arabic(), ['agua']);
    expect(ar.answeredQuestion('¿Quieres agua?', 'Sí.'), isNull);
  });

  testWidgets('only a fitting response grades the relevant question, once', (
    tester,
  ) async {
    final rig = await CallRig.create(stub: {'manual'});
    for (final word in ['agua', 'jugo']) {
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
    for (final wrong in [
      'No entiendo.',
      'Sí, pero no entiendo.',
      'Otra vez, por favor.',
      'I want water.',
      'Quiero jugo.',
      'Agua.',
      '¿Quieres agua?',
      'Quieres agua.',
      'Sí, quiero agua y no sé.',
      'Sí?',
      'Quiero agua 我',
      'No sé.',
    ]) {
      rig.call.emit(const AgentLine('¿Quieres agua?'));
      rig.call.emit(Heard(wrong));
      await tester.pump();
      expect(ear(), isEmpty, reason: wrong);
    }
    // A second utterance cannot repair an unverified turn on its own.
    rig.call.emit(const Heard('Sí.'));
    await tester.pump();
    expect(ear(), isEmpty);
    for (var i = 0; i < 2; i++) {
      rig.call.emit(const AgentLine('Tengo jugo. ¿Quieres agua?'));
      rig.call.emit(const Heard('Quiero agua, por favor.'));
      await tester.pump();
    }
    expect(ear(), [
      ['agua', 'ear', true, null],
    ]);
    rig.call.emit(const AgentLine('¿Dónde está el jugo?'));
    await tester.pump();
    c.help();
    expect(ear().last, ['jugo', 'ear', false, null]);
    expect(c.helped, ['jugo']);
    c.closeX();
    rig.dispose();
  });
}
