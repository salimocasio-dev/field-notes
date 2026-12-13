import 'dart:convert';
import 'dart:io';

import 'package:coqui_contracts/coqui_contracts.dart';

import '../tool/fake_level_check.dart';

/// Full fake SIELE Global level check (Reading, Listening, Writing, Speaking).
CheckTest buildTestLevelCheck() => buildFakeLevelCheckTest();

/// Reads the published Spanish level-check form from the repository.
CheckTest loadRealSpanishLevelCheck() {
  const path = 'content/check/es/level_check_form1.json';
  var dir = Directory.current;
  while (!File('${dir.path}/$path').existsSync()) {
    final parent = dir.parent;
    if (parent.path == dir.path) throw StateError('repo root not found');
    dir = parent;
  }
  final json = File('${dir.path}/$path').readAsStringSync();
  return CheckTest.fromJson(jsonDecode(json) as Map<String, dynamic>);
}

/// Partial fake SIELE Global level check containing only Reading and Listening
/// papers, used to verify the `Coming soon` sheet for unavailable skills.
CheckTest buildReadingAndListeningOnlyCheckTest() {
  final full = buildFakeLevelCheckTest();
  return CheckTest(
    id: '${full.id}-partial',
    kind: full.kind,
    languageCode: full.languageCode,
    papers: [
      full.paperFor(CheckSkill.reading)!,
      full.paperFor(CheckSkill.listening)!,
    ],
  );
}

/// Builds a [CheckTest] where every single per-item question has `'o0'` as its
/// authored correct option, to prove balanced shuffling prevents fixed-spot
/// tapping from passing Task 1.
CheckTest buildBiasedLevelCheckTest() {
  CheckTask biasedThreeOptionTask(String id, int number, {String? clipId}) {
    return CheckTask(
      id: id,
      number: number,
      kind: CheckTaskKind.threeOptions,
      title: 'Biased task $number',
      instructions: 'Choose the best answer.',
      clipId: clipId,
      maxPlays: clipId == null ? 0 : 2,
      preReadSeconds: clipId == null ? null : 1,
      passages: clipId == null
          ? [CheckPassage(id: '$id-p', title: 'Note', text: 'Sample text.')]
          : const [],
      items: [
        for (var i = 1; i <= 5; i++)
          CheckItem(
            id: '$id-i$i',
            passageId: clipId == null ? '$id-p' : null,
            prompt: 'Question $i',
            options: const [
              CheckOption(id: 'o0', text: 'Option zero'),
              CheckOption(id: 'o1', text: 'Option one'),
              CheckOption(id: 'o2', text: 'Option two'),
            ],
            answerKey: CheckAnswerKey(correctOptionId: 'o0'),
          ),
      ],
    );
  }

  return CheckTest(
    id: 'biased-check-v1',
    kind: CheckKind.levelCheck,
    languageCode: 'en',
    papers: [
      CheckPaper(
        id: 'biased-r',
        skill: CheckSkill.reading,
        timeLimitSeconds: 600,
        maxPoints: sieleMaxSkillPoints,
        tasks: [
          biasedThreeOptionTask('br1', 1),
          biasedThreeOptionTask('br2', 2),
        ],
      ),
      CheckPaper(
        id: 'biased-l',
        skill: CheckSkill.listening,
        timeLimitSeconds: 600,
        maxPoints: sieleMaxSkillPoints,
        requiresAudioCheck: true,
        tasks: [
          biasedThreeOptionTask('bl1', 1, clipId: 'clip-bl1'),
          biasedThreeOptionTask('bl2', 2, clipId: 'clip-bl2'),
        ],
      ),
    ],
  );
}

/// Builds a [CheckTest] exercising `pictureOptions` and `isExample` items.
CheckTest buildPictureAndExampleCheckTest() {
  return CheckTest(
    id: 'picture-example-check-v1',
    kind: CheckKind.levelCheck,
    languageCode: 'en',
    papers: [
      CheckPaper(
        id: 'pic-r',
        skill: CheckSkill.reading,
        timeLimitSeconds: 600,
        maxPoints: sieleMaxSkillPoints,
        tasks: [
          CheckTask(
            id: 'pr1',
            number: 1,
            kind: CheckTaskKind.pictureOptions,
            title: 'Picture matching',
            instructions: 'Pick the picture that matches the sentence.',
            passages: [
              CheckPassage(
                id: 'pr1-p',
                title: 'Scene',
                text: 'Read the caption and pick the matching scene.',
              ),
            ],
            items: [
              CheckItem(
                id: 'pr1-ex',
                isExample: true,
                prompt: 'Example: sunny beach.',
                options: const [
                  CheckOption(id: 'ex0', label: 'A', picture: 'beach'),
                  CheckOption(id: 'ex1', label: 'B', picture: 'kitchen'),
                ],
                answerKey: CheckAnswerKey(correctOptionId: 'ex0'),
              ),
              CheckItem(
                id: 'pr1-i1',
                prompt: 'Item 1: morning coffee.',
                options: const [
                  CheckOption(
                    id: 'p0',
                    label: 'A',
                    picture: 'word_assets/cafe.png',
                  ),
                  CheckOption(id: 'p1', label: 'B', picture: 'park'),
                  CheckOption(id: 'p2', label: 'C', picture: 'train'),
                ],
                answerKey: CheckAnswerKey(correctOptionId: 'p0'),
              ),
              CheckItem(
                id: 'pr1-i2',
                prompt: 'Item 2: quiet park bench.',
                options: const [
                  CheckOption(id: 'p0', label: 'A', picture: 'cafe'),
                  CheckOption(id: 'p1', label: 'B', picture: 'park'),
                  CheckOption(id: 'p2', label: 'C', picture: 'train'),
                ],
                answerKey: CheckAnswerKey(correctOptionId: 'p1'),
              ),
            ],
          ),
        ],
      ),
    ],
  );
}
