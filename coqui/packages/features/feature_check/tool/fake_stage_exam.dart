import 'package:coqui_contracts/coqui_contracts.dart';

/// A neutral English fake of the A1 stage exam with the real shape (DELE A1):
/// reading 5 + 6 + 6 + 8, listening 5 + 5 + 8 + 7, a writing form with a short
/// text, and three speaking tasks. Every task opens with a worked example.
/// Clip ids are `fake-exam-*`.
CheckTest buildFakeStageExam({CheckLevel stage = CheckLevel.a1}) {
  return CheckTest(
    id: 'fake-stage-exam-${stage.name}',
    kind: CheckKind.stageExam,
    languageCode: 'en',
    stage: stage,
    papers: [_reading(), _listening(), _writing(), _speaking()],
  );
}

const _letters = 'ABCDEFGHIJKL';

CheckItem _choice(
  String id,
  String prompt,
  int right, {
  bool example = false,
  String? passage,
  String? clip,
  bool pictures = false,
}) => CheckItem(
  id: id,
  prompt: prompt,
  isExample: example,
  passageId: passage,
  clipId: clip,
  points: example ? 0 : 1,
  options: [
    for (var i = 0; i < 3; i++)
      CheckOption(
        id: _letters[i].toLowerCase(),
        label: _letters[i],
        text: pictures ? null : 'Answer $id ${_letters[i]}',
        picture: pictures ? 'word_assets/fake-$id-${_letters[i]}.png' : null,
      ),
  ],
  answerKey: CheckAnswerKey(correctOptionId: _letters[right].toLowerCase()),
);

// A task of `count` scored questions after one worked example.
List<CheckItem> _choiceItems(
  String p,
  int count, {
  String? passage,
  bool clips = false,
  bool pictures = false,
}) => [
  _choice(
    '$p-ex',
    'Example: who is writing?',
    1,
    example: true,
    passage: passage,
    clip: clips ? 'fake-exam-$p-ex' : null,
    pictures: pictures,
  ),
  for (var i = 1; i <= count; i++)
    _choice(
      '$p-q$i',
      'Question $p $i?',
      i % 3,
      passage: passage,
      clip: clips ? 'fake-exam-$p-q$i' : null,
      pictures: pictures,
    ),
];

// Match items: one letter each; the example takes the first letter.
List<CheckItem> _matchItems(String p, int count, {bool clips = false}) => [
  CheckItem(
    id: '$p-ex',
    prompt: 'Example: statement $p 0',
    isExample: true,
    clipId: clips ? 'fake-exam-$p-ex' : null,
    points: 0,
    answerKey: CheckAnswerKey(correctOptionId: 'A'),
  ),
  for (var i = 1; i <= count; i++)
    CheckItem(
      id: '$p-q$i',
      prompt: 'Statement $p $i',
      clipId: clips ? 'fake-exam-$p-q$i' : null,
      answerKey: CheckAnswerKey(correctOptionId: _letters[i]),
    ),
];

CheckPaper _reading() {
  final cards = [
    for (var i = 0; i < 10; i++)
      CheckPassage(
        id: 'rp$i',
        title: '${_letters[i]}. Place ${_letters[i]}',
        text: 'Short notice number ${i + 1} about a place in town.',
      ),
  ];
  final labels = [
    for (var i = 0; i < 10; i++)
      CheckOption(
        id: _letters[i],
        label: _letters[i],
        text: 'Notice ${_letters[i]}',
      ),
  ];
  CheckTask match(String id, int n, String title) => CheckTask(
    id: id,
    number: n,
    kind: CheckTaskKind.match,
    title: title,
    instructions: 'Read the ten notices and match each question to a notice.',
    passages: cards,
    sharedOptions: labels,
    items: _matchItems('r$n', 6),
    allowBackNavigation: true,
  );
  return CheckPaper(
    id: 'fake-exam-reading',
    skill: CheckSkill.reading,
    timeLimitSeconds: 2700,
    maxPoints: 25,
    allowsTaskNavigation: true,
    tasks: [
      CheckTask(
        id: 'r1',
        number: 1,
        kind: CheckTaskKind.threeOptions,
        title: 'An email',
        instructions: 'Read the email and choose the best answer.',
        passages: [
          CheckPassage(
            id: 'r1p',
            title: 'Email from Sam',
            text: 'Hello, Ana! Today my aunt comes to my house. We buy bread.',
          ),
        ],
        items: _choiceItems('r1', 5, passage: 'r1p'),
      ),
      match('r2', 2, 'Messages'),
      match('r3', 3, 'Ads'),
      CheckTask(
        id: 'r4',
        number: 4,
        kind: CheckTaskKind.threeOptions,
        title: 'A programme',
        instructions: 'Read the programme and choose the best answer.',
        passages: [
          CheckPassage(
            id: 'r4p',
            title: 'Weekend programme',
            text: 'Friday: music at five.\nSaturday: food at noon.',
          ),
        ],
        items: _choiceItems('r4', 8, passage: 'r4p'),
      ),
    ],
  );
}

CheckPaper _listening() {
  return CheckPaper(
    id: 'fake-exam-listening',
    skill: CheckSkill.listening,
    timeLimitSeconds: 1500,
    maxPoints: 25,
    requiresAudioCheck: true,
    tasks: [
      CheckTask(
        id: 'l1',
        number: 1,
        kind: CheckTaskKind.pictureOptions,
        title: 'Conversations',
        instructions: 'Listen to each conversation twice and choose a picture.',
        maxPlays: 2,
        items: _choiceItems('l1', 5, clips: true, pictures: true),
      ),
      CheckTask(
        id: 'l2',
        number: 2,
        kind: CheckTaskKind.match,
        title: 'Messages',
        instructions:
            'Listen to five messages twice and match each to a picture.',
        maxPlays: 2,
        sharedOptions: [
          for (var i = 0; i < 9; i++)
            CheckOption(
              id: _letters[i],
              label: _letters[i],
              picture: 'word_assets/fake-l2-${_letters[i]}.png',
            ),
        ],
        items: _matchItems('l2', 5, clips: true),
      ),
      CheckTask(
        id: 'l3',
        number: 3,
        kind: CheckTaskKind.match,
        title: 'People',
        instructions: 'Listen twice and match each person to a sentence.',
        clipId: 'fake-exam-l3',
        maxPlays: 2,
        sharedOptions: [
          for (var i = 0; i < 12; i++)
            CheckOption(
              id: _letters[i],
              label: _letters[i],
              text: '${_letters[i]}. Does thing number ${i + 1}.',
            ),
        ],
        items: _matchItems('l3', 8),
      ),
      CheckTask(
        id: 'l4',
        number: 4,
        kind: CheckTaskKind.optionBank,
        title: 'Complete the sentences',
        instructions: 'You have thirty seconds to read. Listen twice and finish each sentence.',
        clipId: 'fake-exam-l4',
        maxPlays: 2,
        preReadSeconds: 30,
        sharedOptions: [
          for (var i = 0; i < 9; i++)
            CheckOption(
              id: _letters[i],
              label: _letters[i],
              text: '${_letters[i]}. goes to place ${i + 1}.',
            ),
        ],
        items: [
          for (final item in _matchItems('l4', 7))
            CheckItem(
              id: item.id,
              prompt: '${item.prompt} ____.',
              isExample: item.isExample,
              points: item.points,
              answerKey: item.answerKey,
            ),
        ],
      ),
    ],
  );
}

CheckItem _field(String id, String label, String sample) => CheckItem(
  id: id,
  prompt: label,
  passageId: 'w1p',
  selectCount: 0,
  points: 0.5,
  answerKey: CheckAnswerKey(minWords: 1, maxWords: 5, sampleAnswers: [sample]),
);

CheckItem _answer(
  String id,
  String prompt,
  int lo,
  int hi,
  List<String> required,
  String sample,
  num points,
) => CheckItem(
  id: id,
  prompt: prompt,
  passageId: 'w1p',
  selectCount: 0,
  points: points,
  answerKey: CheckAnswerKey(
    minWords: lo,
    maxWords: hi,
    requiredPoints: required,
    sampleAnswers: [sample],
  ),
);

CheckPaper _writing() {
  return CheckPaper(
    id: 'fake-exam-writing',
    skill: CheckSkill.writing,
    timeLimitSeconds: 1500,
    maxPoints: 25,
    allowsTaskNavigation: true,
    tasks: [
      CheckTask(
        id: 'w1',
        number: 1,
        kind: CheckTaskKind.writtenAnswer,
        title: 'Class form',
        instructions: 'You want to join a cooking class. Fill in the form.',
        passages: [
          CheckPassage(
            id: 'w1p',
            title: 'Cooking classes at the plaza school',
            text: 'Fill in the form with your name and three answers.',
          ),
        ],
        items: [
          _field('w1-f1', 'Name', 'Elena'),
          _field('w1-f2', 'Surname', 'Rivera'),
          _field('w1-f3', 'Age', 'Twenty years'),
          _field('w1-f4', 'City', 'Ponce'),
          _field('w1-f5', 'Country', 'Puerto Rico'),
          _field('w1-f6', 'Email address', 'elena@mail.example'),
          _answer(
            'w1-a1',
            'What food do you want to cook, and why?',
            5,
            10,
            ['What food', 'Why'],
            'I like rice and I want to cook it.',
            3,
          ),
          _answer(
            'w1-a2',
            'Which days and what time can you come?',
            5,
            10,
            ['Which days', 'What time'],
            'I can come on Tuesday and Thursday at five.',
            3,
          ),
          _answer(
            'w1-a3',
            'What food do you make at home, and who eats with you?',
            10,
            15,
            ['What food', 'Who eats'],
            'At home I make chicken with rice and I eat with my family.',
            3.5,
          ),
        ],
      ),
      CheckTask(
        id: 'w2',
        number: 2,
        kind: CheckTaskKind.writtenAnswer,
        title: 'A message to a friend',
        instructions: 'You invite a friend to a party at your house. Write a message with the four points. Write 30 to 40 words.',
        passages: [
          CheckPassage(
            id: 'w2p',
            title: 'Party message',
            text: 'Write a message to your friend Tito. Use the four points:',
            points: [
              'say the day and the time of the party',
              'say where your house is',
              'say what food and drink there is',
              'ask which drink Tito wants',
            ],
          ),
        ],
        items: [
          CheckItem(
            id: 'w2-q1',
            prompt: 'Your message (30 to 40 words)',
            passageId: 'w2p',
            selectCount: 0,
            answerKey: CheckAnswerKey(
              minWords: 30,
              maxWords: 40,
              requiredPoints: ['the day and the time', 'where your house is'],
              sampleAnswers: [
                'Hello Tito. I invite you to my party this Saturday at four in the afternoon. My white house is near the park, in front of the shop. We have rice with beans, chicken and juice. Which drink do you want to have?',
              ],
            ),
          ),
        ],
      ),
    ],
  );
}

CheckPaper _speaking() {
  return CheckPaper(
    id: 'fake-exam-speaking',
    skill: CheckSkill.speaking,
    timeLimitSeconds: 600,
    prepSeconds: 600,
    maxPoints: 25,
    requiresAudioCheck: true,
    tasks: [
      CheckTask(
        id: 's1',
        number: 1,
        kind: CheckTaskKind.spokenAnswer,
        title: 'Introduce yourself',
        instructions: 'Talk about yourself for one or two minutes.',
        prepSeconds: 300,
        responseSeconds: 120,
        passages: [
          CheckPassage(
            id: 's1c',
            title: 'Card 1: about you',
            text: 'You can talk about:',
            points: [
              'your name and age',
              'your country and city',
              'where you live',
              'your family',
              'what you do every day',
              'the languages you speak',
            ],
          ),
        ],
        items: [
          CheckItem(
            id: 's1-q1',
            prompt: 'Talk about yourself.',
            passageId: 's1c',
            selectCount: 0,
            points: 8,
            answerKey: CheckAnswerKey(
              requiredPoints: ['your name and age', 'where you live'],
              sampleAnswers: [
                'Hello, my name is Elena and I am twenty years old. I am from Puerto Rico and I live in Ponce with my family. My house is white and it has a big yard. Every day I go to school in the morning. I speak English and Spanish.',
              ],
            ),
          ),
        ],
      ),
      CheckTask(
        id: 's2',
        number: 2,
        kind: CheckTaskKind.spokenAnswer,
        title: 'Choose a card',
        instructions: 'Choose one card. Talk about three of its five options.',
        prepSeconds: 300,
        responseSeconds: 180,
        choosePromptCount: 1,
        passages: [
          CheckPassage(
            id: 's2c1',
            title: 'Card 1: my food',
            points: [
              'what you eat in the morning',
              'food you like',
              'food you do not like',
              'what is in your kitchen',
              'where your family buys food',
            ],
          ),
          CheckPassage(
            id: 's2c2',
            title: 'Card 2: my weekend',
            points: [
              'when you get up on Saturday',
              'where you go with your family',
              'what you do at the park',
              'what music you hear',
              'when you go to bed',
            ],
          ),
        ],
        items: [
          CheckItem(
            id: 's2-q1',
            prompt: 'Talk about three options of your card.',
            selectCount: 0,
            points: 8,
            answerKey: CheckAnswerKey(
              requiredPoints: ['three options'],
              sampleAnswers: [
                'I talk about card one. In the morning I want coffee with milk and bread with butter. I like rice and beans and chicken very much, but I do not like eggs. My family buys fruit and food at the shop near the plaza.',
                'I talk about card two. Every Saturday I get up at eight. I go to the park with my family and I play with my friends. I hear music in the afternoon and I go to bed late.',
              ],
            ),
          ),
        ],
      ),
      CheckTask(
        id: 's3',
        number: 3,
        kind: CheckTaskKind.spokenAnswer,
        title: 'Talk with the examiner',
        instructions: 'Answer the examiner and then ask two questions.',
        responseSeconds: 240,
        passages: [
          CheckPassage(
            id: 's3c1',
            title: 'Questions for card 1',
            clipId: 'fake-exam-s3-1',
            points: ['Who cooks at your house?', 'What drink do you like?'],
          ),
          CheckPassage(
            id: 's3c2',
            title: 'Questions for card 2',
            clipId: 'fake-exam-s3-2',
            points: ['Do you like the park?', 'Who do you visit on Sunday?'],
          ),
        ],
        items: [
          CheckItem(
            id: 's3-answer',
            prompt: 'Answer the examiner.',
            selectCount: 0,
            points: 5,
            answerKey: CheckAnswerKey(
              requiredPoints: ['answer the examiner'],
              sampleAnswers: [
                'At my house my father cooks every day. With the food I want cold water or orange juice. Yes, I like to eat at the restaurant in the plaza because the food is good.',
              ],
            ),
          ),
          CheckItem(
            id: 's3-ask',
            prompt: 'Ask the examiner two questions.',
            selectCount: 0,
            points: 4,
            answerKey: CheckAnswerKey(
              requiredPoints: ['question one', 'question two'],
              sampleAnswers: [
                'What food do you like more? Do you like to cook at home every Sunday?',
              ],
            ),
          ),
        ],
      ),
    ],
  );
}
