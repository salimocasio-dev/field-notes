// Tests for tool/speech_eval/* and suites/es_pr_gate3.json.
//
// Run at coqui/: dart test tool/test/speech_eval_test.dart

import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import '../speech_eval/matcher.dart';
import '../speech_eval/models.dart';
import '../speech_eval/normalizer.dart';
import '../speech_eval/reporter.dart';
import '../speech_eval/scorer.dart';

EvalSuite _loadCheckedInSuite() {
  final file = File('tool/speech_eval/suites/es_pr_gate3.json');
  return EvalSuite.fromJson(jsonDecode(file.readAsStringSync()));
}

EvalSuite _minimalSuite({
  List<EvalPrompt>? prompts,
  Map<String, List<String>>? sharedDistractors,
}) {
  return EvalSuite(
    schemaVersion: 1,
    id: 'mini_suite',
    languageCode: 'es',
    locale: 'es-US',
    digitWords: const {'1': 'uno', '2': 'dos', '3': 'tres'},
    sharedDistractors:
        sharedDistractors ??
        const {
          'pollo': ['pollo'],
          'bollo': ['bollo'],
        },
    prompts:
        prompts ??
        [
          EvalPrompt(
            id: 't1',
            category: EvalCategory.minimalPair,
            intent: EvalTrialIntent.target,
            targetId: 'pollo',
            promptDisplay: 'pollo',
            acceptedForms: ['pollo'],
          ),
          EvalPrompt(
            id: 'n1',
            category: EvalCategory.minimalPair,
            intent: EvalTrialIntent.wrongItem,
            targetId: 'pollo',
            promptDisplay: 'pollo (foil: bollo)',
            acceptedForms: ['pollo'],
          ),
        ],
  );
}

void main() {
  group('normalizer', () {
    test(
      'normalizes Latin accents, ñ, ü, ç, combining marks, and punctuation',
      () {
        expect(normalizeText('¡Zafacón, Güagüita!'), 'zafacon guaguita');
        expect(normalizeText('Niño & Garçon — Café'), 'nino garcon cafe');
        expect(
          normalizeText('a\u{0301}rbol ca\u{0301}fe\u{0301}'),
          'arbol cafe',
        );
        expect(normalizeText('   ...   '), '');
        expect(normalizeText(null), '');
      },
    );

    test('maps digits only at the whole-token level', () {
      const digits = {'1': 'uno', '3': 'tres'};
      expect(tokenizeNormalized('3', digitWords: digits), ['tres']);
      expect(tokenizeNormalized('Quiero 3!', digitWords: digits), [
        'quiero',
        'tres',
      ]);
      expect(tokenizeNormalized('13 y 30 y 3', digitWords: digits), [
        '13',
        'y',
        '30',
        'y',
        'tres',
      ]);
    });

    test('supports Arab script and rejects unknown scripts', () {
      expect(
        normalizeText('مَرْحَبًا أَحْمَدُ — الكِتَابُ', script: 'Arab'),
        'مرحبا احمد الكتاب',
      );
      expect(normalizeText('آإأٱ', script: 'Arab'), 'اااا');
      expect(
        () => normalizeText('hello', script: 'Cyrl'),
        throwsUnsupportedError,
      );
    });

    test('containsTokenSequence matches only contiguous slices', () {
      expect(
        containsTokenSequence(['quiero', 'tres', 'panes'], ['tres']),
        isTrue,
      );
      expect(
        containsTokenSequence(
          ['cubo', 'de', 'basura'],
          ['cubo', 'de', 'basura'],
        ),
        isTrue,
      );
      expect(
        containsTokenSequence(['cubo', 'basura'], ['cubo', 'de', 'basura']),
        isFalse,
      );
      expect(containsTokenSequence(['plan'], ['pan']), isFalse);
      expect(containsTokenSequence(['pollo'], const []), isFalse);
    });

    test('normalizeConfidence mirrors SpeechResult.normalizeConfidence', () {
      expect(normalizeConfidence(null), isNull);
      expect(normalizeConfidence(0.0), isNull);
      expect(normalizeConfidence(-0.2), isNull);
      expect(normalizeConfidence(double.nan), isNull);
      expect(normalizeConfidence(double.infinity), isNull);
      expect(normalizeConfidence(0.85, hasRating: false), isNull);
      expect(normalizeConfidence(0.55), 0.55);
      expect(normalizeConfidence(1.25), 1.0);
    });
  });

  group('Top1SpeechMatcher', () {
    late EvalSuite suite;
    late Top1SpeechMatcher matcher;

    setUp(() {
      suite = _loadCheckedInSuite();
      matcher = Top1SpeechMatcher(suite);
    });

    test('strictly uses alternatives.first and ignores alternatives[1..]', () {
      final targetHitInAlt2 = matcher.evaluateTrial(
        sessionId: 's1',
        platform: 'ios',
        trial: RecordedTrial(
          promptId: 'mp_pollo_target',
          alternatives: ['bollo', 'pollo'],
          confidence: 0.9,
        ),
      );
      expect(targetHitInAlt2.topGuess, 'bollo');
      expect(targetHitInAlt2.outcome, SpeechEvalOutcome.wrongValidItem);
      expect(targetHitInAlt2.matchedItemId, 'bollo');
      expect(targetHitInAlt2.isTrueAccept, isFalse);
      expect(targetHitInAlt2.isFalseReject, isTrue);

      final foilHitInAlt2 = matcher.evaluateTrial(
        sessionId: 's1',
        platform: 'ios',
        trial: RecordedTrial(
          promptId: 'mp_pan_foil_plan',
          alternatives: ['plan', 'pan'],
          confidence: 0.9,
        ),
      );
      expect(foilHitInAlt2.outcome, SpeechEvalOutcome.wrongValidItem);
      expect(foilHitInAlt2.isFalseAccept, isFalse);
    });

    test('supports topGuess fallback when alternatives is omitted in JSON', () {
      final fromTopGuess = RecordedTrial.fromJson({
        'promptId': 'mp_pollo_target',
        'topGuess': 'pollo',
        'confidence': 0.85,
      });
      expect(fromTopGuess.alternatives, ['pollo']);

      final explicitEmpty = RecordedTrial.fromJson({
        'promptId': 'mp_pollo_target',
        'alternatives': <String>[],
        'topGuess': 'pollo',
      });
      expect(explicitEmpty.alternatives, isEmpty);
    });

    test('evaluates all 4 minimal pairs in both directions without partial matches', () {
      const pairs = [
        ('mp_pollo_target', 'mp_pollo_foil_bollo', 'pollo', 'bollo'),
        ('mp_bollo_target', 'mp_bollo_foil_pollo', 'bollo', 'pollo'),
        ('mp_pan_target', 'mp_pan_foil_plan', 'pan', 'plan'),
        ('mp_plan_target', 'mp_plan_foil_pan', 'plan', 'pan'),
        ('mp_pera_target', 'mp_pera_foil_perra', 'pera', 'perra'),
        ('mp_perra_target', 'mp_perra_foil_pera', 'perra', 'pera'),
        ('mp_sopa_target', 'mp_sopa_foil_ropa', 'sopa', 'ropa'),
        ('mp_ropa_target', 'mp_ropa_foil_sopa', 'ropa', 'sopa'),
      ];
      for (final (targetPrompt, foilPrompt, targetWord, foilWord) in pairs) {
        final targetOk = matcher.evaluateTrial(
          sessionId: 's',
          platform: 'android',
          trial: RecordedTrial(
            promptId: targetPrompt,
            alternatives: [targetWord],
          ),
        );
        expect(
          targetOk.outcome,
          SpeechEvalOutcome.accepted,
          reason: targetPrompt,
        );
        expect(targetOk.isTrueAccept, isTrue);

        final targetGotFoil = matcher.evaluateTrial(
          sessionId: 's',
          platform: 'android',
          trial: RecordedTrial(
            promptId: targetPrompt,
            alternatives: [foilWord],
          ),
        );
        expect(
          targetGotFoil.outcome,
          SpeechEvalOutcome.wrongValidItem,
          reason: '$targetPrompt heard $foilWord',
        );
        expect(targetGotFoil.matchedItemId, foilWord);
        expect(targetGotFoil.isFalseReject, isTrue);

        final foilCorrectlyRejected = matcher.evaluateTrial(
          sessionId: 's',
          platform: 'android',
          trial: RecordedTrial(promptId: foilPrompt, alternatives: [foilWord]),
        );
        expect(
          foilCorrectlyRejected.isFalseAccept,
          isFalse,
          reason: foilPrompt,
        );

        final foilFalseAccept = matcher.evaluateTrial(
          sessionId: 's',
          platform: 'android',
          trial: RecordedTrial(
            promptId: foilPrompt,
            alternatives: [targetWord],
          ),
        );
        expect(foilFalseAccept.isFalseAccept, isTrue, reason: foilPrompt);
      }
    });

    test(
      'evaluates spoken numbers 1-5 with digit mapping and carrier phrases',
      () {
        expect(
          matcher
              .evaluateTrial(
                sessionId: 's',
                platform: 'android',
                trial: RecordedTrial(promptId: 'num_1', alternatives: ['1']),
              )
              .isTrueAccept,
          isTrue,
        );
        expect(
          matcher
              .evaluateTrial(
                sessionId: 's',
                platform: 'android',
                trial: RecordedTrial(promptId: 'num_1', alternatives: ['un']),
              )
              .isTrueAccept,
          isTrue,
        );
        expect(
          matcher
              .evaluateTrial(
                sessionId: 's',
                platform: 'android',
                trial: RecordedTrial(
                  promptId: 'num_3',
                  alternatives: ['Quiero 3'],
                ),
              )
              .isTrueAccept,
          isTrue,
        );
        final thirteen = matcher.evaluateTrial(
          sessionId: 's',
          platform: 'android',
          trial: RecordedTrial(promptId: 'num_3', alternatives: ['13']),
        );
        expect(thirteen.outcome, SpeechEvalOutcome.unrecognized);
        expect(thirteen.unrecognizedReason, UnrecognizedReason.noMatch);

        final foil2 = matcher.evaluateTrial(
          sessionId: 's',
          platform: 'android',
          trial: RecordedTrial(promptId: 'num_3_foil_2', alternatives: ['2']),
        );
        expect(foil2.outcome, SpeechEvalOutcome.wrongValidItem);
        expect(foil2.matchedItemId, 'dos');
        expect(foil2.isFalseAccept, isFalse);
      },
    );

    test('evaluates all 6 PR vocab words and synonyms', () {
      const cases = [
        ('pr_guineo', 'guineo'),
        ('pr_guineo', 'banana'),
        ('pr_guineo', 'plátano'),
        ('pr_china', 'china'),
        ('pr_china', 'naranja'),
        ('pr_espejuelos', 'espejuelos'),
        ('pr_espejuelos', 'gafas'),
        ('pr_espejuelos', 'lentes'),
        ('pr_zafacon', 'zafacón'),
        ('pr_zafacon', 'cubo de basura'),
        ('pr_zafacon', 'bote de basura'),
        ('pr_mahones', 'mahones'),
        ('pr_mahones', 'vaqueros'),
        ('pr_mahones', 'jeans'),
        ('pr_guagua', 'guagua'),
        ('pr_guagua', 'autobús'),
        ('pr_guagua', 'bus'),
      ];
      for (final (promptId, spoken) in cases) {
        final eval = matcher.evaluateTrial(
          sessionId: 's',
          platform: 'ios',
          trial: RecordedTrial(promptId: promptId, alternatives: [spoken]),
        );
        expect(eval.isTrueAccept, isTrue, reason: '$promptId -> $spoken');
      }
    });

    test(
      'handles unintelligible trials, errors, confidence gate, and ambiguity',
      () {
        final asrErr = matcher.evaluateTrial(
          sessionId: 's',
          platform: 'android',
          trial: RecordedTrial(promptId: 'noise_silence', error: 'no-speech'),
        );
        expect(asrErr.outcome, SpeechEvalOutcome.unrecognized);
        expect(asrErr.unrecognizedReason, UnrecognizedReason.asrError);
        expect(asrErr.isUnintelligibleHandled, isTrue);

        final lowConf = matcher.evaluateTrial(
          sessionId: 's',
          platform: 'ios',
          trial: RecordedTrial(
            promptId: 'noise_mumble',
            alternatives: ['pollo'],
            confidence: 0.20,
          ),
        );
        expect(lowConf.outcome, SpeechEvalOutcome.unrecognized);
        expect(lowConf.unrecognizedReason, UnrecognizedReason.lowConfidence);
        expect(lowConf.isUnintelligibleHandled, isTrue);
        expect(lowConf.isFalseAccept, isFalse);

        // 0.0 / null confidence means no rating (e.g. Android Chrome / Safari) -> NOT rejected.
        final nullConfTarget = matcher.evaluateTrial(
          sessionId: 's',
          platform: 'chrome',
          trial: RecordedTrial(
            promptId: 'mp_pollo_target',
            alternatives: ['pollo'],
            confidence: 0.0,
            hasConfidenceRating: false,
          ),
        );
        expect(nullConfTarget.confidence, isNull);
        expect(nullConfTarget.isTrueAccept, isTrue);

        final gibberish = matcher.evaluateTrial(
          sessionId: 's',
          platform: 'android',
          trial: RecordedTrial(
            promptId: 'noise_background_chatter',
            alternatives: ['blarg'],
          ),
        );
        expect(gibberish.outcome, SpeechEvalOutcome.unrecognized);
        expect(gibberish.unrecognizedReason, UnrecognizedReason.noMatch);
        expect(gibberish.isUnintelligibleHandled, isTrue);

        final falseMiss = matcher.evaluateTrial(
          sessionId: 's',
          platform: 'android',
          trial: RecordedTrial(
            promptId: 'noise_silence',
            alternatives: ['bollo'],
          ),
        );
        expect(falseMiss.outcome, SpeechEvalOutcome.wrongValidItem);
        expect(falseMiss.isUnintelligibleFalseMiss, isTrue);

        final ambiguous = matcher.evaluateTrial(
          sessionId: 's',
          platform: 'android',
          trial: RecordedTrial(
            promptId: 'mp_pollo_target',
            alternatives: ['pollo bollo'],
          ),
        );
        expect(ambiguous.outcome, SpeechEvalOutcome.unrecognized);
        expect(ambiguous.unrecognizedReason, UnrecognizedReason.ambiguousMatch);
        expect(ambiguous.isFalseReject, isTrue);
      },
    );
  });

  group('SpeechEvalScorer & thresholds', () {
    const scorer = SpeechEvalScorer();

    test('computes exact boundary pass (5.0% FA and 85.0% TA) vs fail (5.01% FA / 84.99% TA)', () {
      final suite = _minimalSuite();

      List<RecordedTrial> buildTrials({
        required int targetOk,
        required int targetTotal,
        required int negFa,
        required int negTotal,
      }) {
        return [
          for (var i = 0; i < targetTotal; i++)
            RecordedTrial(
              promptId: 't1',
              alternatives: [i < targetOk ? 'pollo' : 'mmm'],
            ),
          for (var i = 0; i < negTotal; i++)
            RecordedTrial(
              promptId: 'n1',
              alternatives: [i < negFa ? 'pollo' : 'bollo'],
            ),
        ];
      }

      // Exact pass: 17/20 = 85.0% TA, 1/20 = 5.0% FA
      final passCard = scorer.score(
        suite: suite,
        sessions: [
          RecordedSession(
            schemaVersion: 1,
            sessionId: 'a',
            platform: 'android',
            trials: buildTrials(
              targetOk: 17,
              targetTotal: 20,
              negFa: 1,
              negTotal: 20,
            ),
          ),
          RecordedSession(
            schemaVersion: 1,
            sessionId: 'i',
            platform: 'ios',
            trials: buildTrials(
              targetOk: 17,
              targetTotal: 20,
              negFa: 1,
              negTotal: 20,
            ),
          ),
        ],
      );
      expect(passCard.recommendation, GateRecommendation.goPlatformSpeech);
      expect(passCard.byPlatform.map((p) => p.verdict), [
        PlatformVerdict.pass,
        PlatformVerdict.pass,
      ]);

      // Just over FA threshold: 501 / 10000 = 5.01%
      final failFaCard = scorer.score(
        suite: suite,
        sessions: [
          RecordedSession(
            schemaVersion: 1,
            sessionId: 'a',
            platform: 'android',
            trials: buildTrials(
              targetOk: 20,
              targetTotal: 20,
              negFa: 501,
              negTotal: 10000,
            ),
          ),
          RecordedSession(
            schemaVersion: 1,
            sessionId: 'i',
            platform: 'ios',
            trials: buildTrials(
              targetOk: 20,
              targetTotal: 20,
              negFa: 0,
              negTotal: 20,
            ),
          ),
        ],
      );
      expect(
        failFaCard.recommendation,
        GateRecommendation.noGoSwitchToOnDevice,
      );

      // Just under TA threshold: 8499 / 10000 = 84.99%
      final failTaCard = scorer.score(
        suite: suite,
        sessions: [
          RecordedSession(
            schemaVersion: 1,
            sessionId: 'a',
            platform: 'android',
            trials: buildTrials(
              targetOk: 8499,
              targetTotal: 10000,
              negFa: 0,
              negTotal: 20,
            ),
          ),
          RecordedSession(
            schemaVersion: 1,
            sessionId: 'i',
            platform: 'ios',
            trials: buildTrials(
              targetOk: 20,
              targetTotal: 20,
              negFa: 0,
              negTotal: 20,
            ),
          ),
        ],
      );
      expect(
        failTaCard.recommendation,
        GateRecommendation.noGoSwitchToOnDevice,
      );
    });

    test(
      'handles incomplete, fail-fast required platform, and advisory warnings',
      () {
        final suite = _minimalSuite();

        // Missing iOS while Android passed -> incomplete
        final missingIos = scorer.score(
          suite: suite,
          sessions: [
            RecordedSession(
              schemaVersion: 1,
              sessionId: 'a',
              platform: 'android',
              trials: [
                RecordedTrial(promptId: 't1', alternatives: ['pollo']),
                RecordedTrial(promptId: 'n1', alternatives: ['bollo']),
              ],
            ),
          ],
        );
        expect(missingIos.recommendation, GateRecommendation.incomplete);

        // Android already failed even though iOS is missing -> NO-GO
        final androidFailed = scorer.score(
          suite: suite,
          sessions: [
            RecordedSession(
              schemaVersion: 1,
              sessionId: 'a',
              platform: 'android',
              trials: [
                RecordedTrial(promptId: 't1', alternatives: ['pollo']),
                RecordedTrial(promptId: 'n1', alternatives: ['pollo']),
              ],
            ),
          ],
        );
        expect(
          androidFailed.recommendation,
          GateRecommendation.noGoSwitchToOnDevice,
        );

        // Missing negative trials -> platform incomplete
        final missingNegatives = scorer.score(
          suite: suite,
          sessions: [
            RecordedSession(
              schemaVersion: 1,
              sessionId: 'a',
              platform: 'android',
              trials: [
                RecordedTrial(promptId: 't1', alternatives: ['pollo']),
              ],
            ),
            RecordedSession(
              schemaVersion: 1,
              sessionId: 'i',
              platform: 'ios',
              trials: [
                RecordedTrial(promptId: 't1', alternatives: ['pollo']),
                RecordedTrial(promptId: 'n1', alternatives: ['bollo']),
              ],
            ),
          ],
        );
        expect(
          missingNegatives.byPlatform.first.verdict,
          PlatformVerdict.incomplete,
        );
        expect(missingNegatives.recommendation, GateRecommendation.incomplete);

        // Non-required chrome failure becomes advisory warning when android+ios pass
        final advisoryCard = scorer.score(
          suite: suite,
          sessions: [
            RecordedSession(
              schemaVersion: 1,
              sessionId: 'a',
              platform: 'android',
              trials: [
                RecordedTrial(promptId: 't1', alternatives: ['pollo']),
                RecordedTrial(promptId: 'n1', alternatives: ['bollo']),
              ],
            ),
            RecordedSession(
              schemaVersion: 1,
              sessionId: 'i',
              platform: 'ios',
              trials: [
                RecordedTrial(promptId: 't1', alternatives: ['pollo']),
                RecordedTrial(promptId: 'n1', alternatives: ['bollo']),
              ],
            ),
            RecordedSession(
              schemaVersion: 1,
              sessionId: 'c',
              platform: 'chrome',
              trials: [
                RecordedTrial(promptId: 't1', alternatives: ['pollo']),
                RecordedTrial(promptId: 'n1', alternatives: ['pollo']),
              ],
            ),
          ],
        );
        expect(
          advisoryCard.recommendation,
          GateRecommendation.goPlatformSpeech,
        );
        expect(advisoryCard.advisoryWarnings, hasLength(1));
        expect(advisoryCard.advisoryWarnings.first, contains('chrome'));
      },
    );

    test('rejects unknown promptId, bad schemaVersion, duplicate prompt IDs, and empty prompts', () {
      final suite = _minimalSuite();
      expect(
        () => scorer.score(
          suite: suite,
          sessions: [
            RecordedSession(
              schemaVersion: 1,
              sessionId: 's',
              platform: 'android',
              trials: [RecordedTrial(promptId: 'unknown_id')],
            ),
          ],
        ),
        throwsFormatException,
      );

      expect(
        () => EvalSuite.fromJson({
          'schemaVersion': 2,
          'id': 'bad',
          'languageCode': 'es',
          'locale': 'es-US',
          'prompts': [],
        }),
        throwsFormatException,
      );

      expect(
        () => EvalSuite.fromJson({
          'schemaVersion': 1,
          'id': 'empty',
          'languageCode': 'es',
          'locale': 'es-US',
          'prompts': [],
        }),
        throwsFormatException,
      );

      expect(
        () => EvalSuite.fromJson({
          'schemaVersion': 1,
          'id': 'dup',
          'languageCode': 'es',
          'locale': 'es-US',
          'prompts': [
            {
              'id': 'p1',
              'category': 'minimal_pair',
              'intent': 'target',
              'targetId': 'pollo',
              'promptDisplay': 'pollo',
              'acceptedForms': ['pollo'],
            },
            {
              'id': 'p1',
              'category': 'minimal_pair',
              'intent': 'target',
              'targetId': 'bollo',
              'promptDisplay': 'bollo',
              'acceptedForms': ['bollo'],
            },
          ],
        }),
        throwsFormatException,
      );

      expect(
        () => RecordedSession.fromJson({
          'schemaVersion': 99,
          'sessionId': 'bad',
          'platform': 'android',
          'trials': [],
        }),
        throwsFormatException,
      );
    });
  });

  group('CLI score.dart & reporter.dart', () {
    test('reporter renders Markdown, JSON, and device checklist directly', () {
      final suite = _loadCheckedInSuite();
      const scorer = SpeechEvalScorer();
      final card = scorer.score(
        suite: suite,
        sessions: [
          RecordedSession(
            schemaVersion: 1,
            sessionId: 'direct_test',
            platform: 'android',
            trials: [
              RecordedTrial(
                promptId: 'mp_pollo_target',
                alternatives: ['pollo'],
              ),
              RecordedTrial(
                promptId: 'mp_pollo_foil_bollo',
                alternatives: ['pollo'],
              ),
            ],
          ),
        ],
      );
      final md = renderMarkdownScorecard(card, suite: suite);
      expect(md, contains('# Speech Accuracy Scorecard (Go/No-Go Gate #3)'));
      expect(md, contains('FAIL / NO-GO'));
      expect(md, contains('mp_pollo_foil_bollo'));

      final jsonStr = renderJsonScorecard(card);
      final decoded = jsonDecode(jsonStr) as Map<String, Object?>;
      expect(decoded['suiteId'], suite.id);

      final checklist = renderDeviceChecklist(suite);
      expect(checklist, contains('32 Prompts'));
      expect(checklist, contains('mp_pollo_target'));
    });

    test('scores pass fixture with exit 0 and FAIL fixture with exit 1 under --exit-on-fail', () async {
      final passProc = await Process.run('dart', [
        'run',
        'tool/speech_eval/score.dart',
        '--exit-on-fail',
        'tool/test/fixtures/speech_eval/pass_android_ios.json',
      ]);
      expect(passProc.exitCode, 0, reason: passProc.stderr.toString());
      expect(passProc.stdout.toString(), contains('PASS / GO'));

      final failProc = await Process.run('dart', [
        'run',
        'tool/speech_eval/score.dart',
        '--exit-on-fail',
        'tool/test/fixtures/speech_eval/fail_high_false_accept.json',
      ]);
      expect(failProc.exitCode, 1);
      final failOut = failProc.stdout.toString();
      expect(failOut, contains('FAIL / NO-GO'));
      expect(failOut, contains('mp_pollo_foil_bollo'));
      expect(failOut, contains('mp_pan_foil_plan'));
    });

    test('supports --format both, --out-md, --out-json, --print-checklist, and exit 2 on usage error', () async {
      final tmp = Directory.systemTemp.createTempSync('speech_eval_cli_');
      try {
        final outMd = '${tmp.path}/score.md';
        final outJson = '${tmp.path}/score.json';
        final proc = await Process.run('dart', [
          'run',
          'tool/speech_eval/score.dart',
          '--format',
          'both',
          '--out-md',
          outMd,
          '--out-json',
          outJson,
          'tool/test/fixtures/speech_eval/pass_android_ios.json',
        ]);
        expect(proc.exitCode, 0, reason: proc.stderr.toString());
        expect(File(outMd).existsSync(), isTrue);
        expect(File(outJson).existsSync(), isTrue);
        final parsedJson = jsonDecode(
          File(outJson).readAsStringSync(),
        ) as Map<String, Object?>;
        expect(parsedJson['recommendation'], 'go_platform_speech');
        expect(parsedJson['sessionCount'], 2);

        final checklistProc = await Process.run('dart', [
          'run',
          'tool/speech_eval/score.dart',
          '--print-checklist',
        ]);
        expect(checklistProc.exitCode, 0);
        expect(checklistProc.stdout.toString(), contains('32 Prompts'));

        final badProc = await Process.run('dart', [
          'run',
          'tool/speech_eval/score.dart',
          '--max-false-accept',
          '1.5',
          'tool/test/fixtures/speech_eval/pass_android_ios.json',
        ]);
        expect(badProc.exitCode, 2);
      } finally {
        tmp.deleteSync(recursive: true);
      }
    });
  });

  group('Integrity checks', () {
    test('es_pr_gate3.json covers all 32 prompts and excludes articles from sharedDistractors', () {
      final suite = _loadCheckedInSuite();
      expect(suite.prompts, hasLength(32));
      expect(
        suite.prompts.where((p) => p.category == EvalCategory.minimalPair),
        hasLength(16),
      );
      expect(
        suite.prompts.where((p) => p.category == EvalCategory.spokenNumber),
        hasLength(6),
      );
      expect(
        suite.prompts.where((p) => p.category == EvalCategory.prVocab),
        hasLength(6),
      );
      expect(
        suite.prompts.where((p) => p.category == EvalCategory.unintelligible),
        hasLength(4),
      );
      expect(suite.sharedDistractors.keys, hasLength(19));
      for (final forms in suite.sharedDistractors.values) {
        expect(forms, isNot(contains('un')));
        expect(forms, isNot(contains('una')));
      }
    });

    test('capture_bench.html embeds matching prompt IDs and count as es_pr_gate3.json', () {
      final suite = _loadCheckedInSuite();
      final html = File('tool/speech_eval/capture_bench.html')
          .readAsStringSync();
      final match = RegExp(
        r'<script id="default-suite" type="application/json">\s*([\s\S]*?)\s*</script>',
      ).firstMatch(html);
      expect(match, isNotNull);
      final embeddedSuite = EvalSuite.fromJson(jsonDecode(match!.group(1)!));
      expect(embeddedSuite.id, suite.id);
      expect(
        embeddedSuite.prompts.map((p) => p.id).toList(),
        suite.prompts.map((p) => p.id).toList(),
      );
    });

    test('zero external http/https URLs and zero print() calls in tool/speech_eval/', () {
      final dir = Directory('tool/speech_eval');
      final files = dir.listSync(recursive: true).whereType<File>().toList()
        ..sort((a, b) => a.path.compareTo(b.path));
      expect(files, isNotEmpty);

      final urlRe = RegExp(r'https?://', caseSensitive: false);
      final printRe = RegExp(r'(^|[^a-zA-Z0-9_])print\s*\(');

      for (final file in files) {
        final content = file.readAsStringSync();
        expect(
          urlRe.hasMatch(content),
          isFalse,
          reason: '${file.path} must not contain http:// or https:// URLs',
        );
        if (file.path.endsWith('.dart')) {
          expect(
            printRe.hasMatch(content),
            isFalse,
            reason: '${file.path} must not call print()',
          );
        }
      }
    });
  });
}
