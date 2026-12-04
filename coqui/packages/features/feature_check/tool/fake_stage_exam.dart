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
        picture: pictures
            ? 'word_assets/fake-$id-${_letters[i].toLowerCase()}.png'
            : null,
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

CheckPassage _pass(
  String id,
  String title, {
  String? text,
  List<String> points = const [],
  String? clip,
}) => CheckPassage(
  id: id,
  title: title,
  text: text,
  points: points,
  clipId: clip,
);

CheckTask _task(
  String id,
  int n,
  CheckTaskKind kind,
  String title,
  String instructions,
  List<CheckItem> items, {
  List<CheckPassage> passages = const [],
  List<CheckOption> shared = const [],
  String? clip,
  int? preRead,
  int? prep,
  int? response,
  int? choose,
  int maxPlays = 0,
}) => CheckTask(
  id: id,
  number: n,
  kind: kind,
  title: title,
  instructions: instructions,
  items: items,
  passages: passages,
  sharedOptions: shared,
  clipId: clip,
  preReadSeconds: preRead,
  prepSeconds: prep,
  responseSeconds: response,
  choosePromptCount: choose,
  maxPlays: maxPlays,
);

List<CheckOption> _letterOptions(
  int n,
  String Function(int i, String l) text,
  bool picture,
) => [
  for (var i = 0; i < n; i++)
    CheckOption(
      id: _letters[i],
      label: _letters[i],
      text: picture ? null : text(i, _letters[i]),
      picture: picture
          ? 'word_assets/fake-l2-${_letters[i].toLowerCase()}.png'
          : null,
    ),
];

CheckPaper _paper(
  CheckSkill skill,
  int seconds,
  List<CheckTask> tasks, {
  int prep = 0,
  bool back = false,
  bool audio = false,
}) => CheckPaper(
  id: 'fake-exam-${skill.name}',
  skill: skill,
  timeLimitSeconds: seconds,
  prepSeconds: prep,
  maxPoints: 25,
  allowsTaskNavigation: back,
  requiresAudioCheck: audio,
  tasks: tasks,
);

CheckPaper _reading() {
  final cards = [
    for (var i = 0; i < 10; i++)
      _pass(
        'rp$i',
        '${_letters[i]}. Place ${_letters[i]}',
        text: 'Short notice number ${i + 1} about a place in town.',
      ),
  ];
  final labels = _letterOptions(10, (i, l) => 'Notice $l', false);
  CheckTask match(int n, String title) => _task(
    'r$n',
    n,
    CheckTaskKind.match,
    title,
    'Read the ten notices and match each question to a notice.',
    _matchItems('r$n', 6),
    passages: cards,
    shared: labels,
  );
  CheckTask choice(int n, int count, CheckPassage p, String title) => _task(
    'r$n',
    n,
    CheckTaskKind.threeOptions,
    title,
    'Read the text and choose the best answer.',
    _choiceItems('r$n', count, passage: p.id),
    passages: [p],
  );
  return _paper(CheckSkill.reading, 2700, back: true, [
    choice(
      1,
      5,
      _pass(
        'r1p',
        'Email from Sam',
        text: 'Hello, Ana! Today my aunt comes to my house. We buy bread.',
      ),
      'An email',
    ),
    match(2, 'Messages'),
    match(3, 'Ads'),
    choice(
      4,
      8,
      _pass(
        'r4p',
        'Weekend programme',
        text: 'Friday: music at five.\nSaturday: food at noon.',
      ),
      'A programme',
    ),
  ]);
}

CheckPaper _listening() {
  CheckTask t(
    int n,
    CheckTaskKind kind,
    String title,
    List<CheckItem> items, {
    List<CheckOption> shared = const [],
    String? clip,
    int? preRead,
  }) => _task(
    'l$n',
    n,
    kind,
    title,
    'Listen twice and answer.',
    items,
    shared: shared,
    clip: clip,
    preRead: preRead,
    maxPlays: 2,
  );
  return _paper(CheckSkill.listening, 1500, audio: true, [
    t(
      1,
      CheckTaskKind.pictureOptions,
      'Conversations',
      _choiceItems('l1', 5, clips: true, pictures: true),
    ),
    t(
      2,
      CheckTaskKind.match,
      'Messages',
      _matchItems('l2', 5, clips: true),
      shared: _letterOptions(9, (i, l) => '', true),
    ),
    t(
      3,
      CheckTaskKind.match,
      'People',
      _matchItems('l3', 8),
      shared: _letterOptions(
        12,
        (i, l) => '$l. Does thing number ${i + 1}.',
        false,
      ),
      clip: 'fake-exam-l3',
    ),
    t(
      4,
      CheckTaskKind.optionBank,
      'Complete the sentences',
      [
        for (final i in _matchItems('l4', 7))
          CheckItem(
            id: i.id,
            prompt: '${i.prompt} ____.',
            isExample: i.isExample,
            points: i.points,
            answerKey: i.answerKey,
          ),
      ],
      shared: _letterOptions(9, (i, l) => '$l. goes to place ${i + 1}.', false),
      clip: 'fake-exam-l4',
      preRead: 30,
    ),
  ]);
}

/// An open item: a short form field when [hi] is 5 or less, else an answer.
CheckItem _open(
  String id,
  String prompt,
  String sample, {
  String? passage,
  num points = 1,
  int? lo,
  int? hi,
  List<String> required = const [],
  List<String> more = const [],
}) => CheckItem(
  id: id,
  prompt: prompt,
  passageId: passage,
  selectCount: 0,
  points: points,
  answerKey: CheckAnswerKey(
    minWords: lo,
    maxWords: hi,
    requiredPoints: required,
    sampleAnswers: [sample, ...more],
  ),
);

CheckPaper _writing() {
  CheckItem field(String id, String label, String sample) =>
      _open('w1-$id', label, sample, passage: 'w1p', points: 0.5, lo: 1, hi: 5);
  CheckItem answer(
    String id,
    String q,
    String sample,
    int lo,
    int hi,
    num pts,
  ) => _open(
    'w1-$id',
    q,
    sample,
    passage: 'w1p',
    points: pts,
    lo: lo,
    hi: hi,
    required: ['What food', 'Why'],
  );
  return _paper(CheckSkill.writing, 1500, back: true, [
    _task(
      'w1',
      1,
      CheckTaskKind.writtenAnswer,
      'Class form',
      'You want to join a cooking class. Fill in the form.',
      [
        field('f1', 'Name', 'Elena'),
        field('f2', 'Surname', 'Rivera'),
        field('f3', 'Age', 'Twenty years'),
        field('f4', 'City', 'Ponce'),
        field('f5', 'Country', 'Puerto Rico'),
        field('f6', 'Email address', 'elena@mail.example'),
        answer(
          'a1',
          'What food do you want to cook, and why?',
          'I like rice and I want to cook it.',
          5,
          10,
          3,
        ),
        answer(
          'a2',
          'Which days and what time can you come?',
          'I can come on Tuesday and Thursday at five.',
          5,
          10,
          3,
        ),
        answer(
          'a3',
          'What food do you make at home, and who eats with you?',
          'At home I make chicken with rice and I eat with my family.',
          10,
          15,
          3.5,
        ),
      ],
      passages: [
        _pass(
          'w1p',
          'Cooking classes at the plaza school',
          text: 'Fill in the form with your name and three answers.',
        ),
      ],
    ),
    _task(
      'w2',
      2,
      CheckTaskKind.writtenAnswer,
      'A message to a friend',
      'You invite a friend to a party at your house. Write a message with the four points. Write 30 to 40 words.',
      [
        _open(
          'w2-q1',
          'Your message (30 to 40 words)',
          'Hello Tito. I invite you to my party this Saturday at four in the afternoon. My white house is near the park, in front of the shop. We have rice with beans, chicken and juice. Which drink do you want to have?',
          passage: 'w2p',
          lo: 30,
          hi: 40,
          required: ['the day and the time', 'where your house is'],
        ),
      ],
      passages: [
        _pass(
          'w2p',
          'Party message',
          text: 'Write a message to your friend Tito. Use the four points:',
          points: [
            'say the day and the time of the party',
            'say where your house is',
            'say what food and drink there is',
            'ask which drink Tito wants',
          ],
        ),
      ],
    ),
  ]);
}

CheckPaper _speaking() {
  return _paper(CheckSkill.speaking, 600, prep: 600, audio: true, [
    _task(
      's1',
      1,
      CheckTaskKind.spokenAnswer,
      'Introduce yourself',
      'Talk about yourself for one or two minutes.',
      [
        _open(
          's1-q1',
          'Talk about yourself.',
          'Hello, my name is Elena and I am twenty years old. I am from Puerto Rico and I live in Ponce with my family. My house is white and it has a big yard. Every day I go to school in the morning. I speak English and Spanish.',
          passage: 's1c',
          points: 8,
          required: ['your name and age', 'where you live'],
        ),
      ],
      passages: [
        _pass(
          's1c',
          'Card 1: about you',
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
      prep: 300,
      response: 120,
    ),
    _task(
      's2',
      2,
      CheckTaskKind.spokenAnswer,
      'Choose a card',
      'Choose one card. Talk about three of its five options.',
      [
        _open(
          's2-q1',
          'Talk about three options of your card.',
          'I talk about card one. In the morning I want coffee with milk and bread with butter. I like rice and beans and chicken very much, but I do not like eggs. My family buys fruit and food at the shop near the plaza.',
          points: 8,
          required: ['three options'],
          more: [
            'I talk about card two. Every Saturday I get up at eight. I go to the park with my family and I play with my friends. I hear music in the afternoon and I go to bed late.',
          ],
        ),
      ],
      passages: [
        _pass(
          's2c1',
          'Card 1: my food',
          points: [
            'what you eat in the morning',
            'food you like',
            'food you do not like',
            'what is in your kitchen',
            'where your family buys food',
          ],
        ),
        _pass(
          's2c2',
          'Card 2: my weekend',
          points: [
            'when you get up on Saturday',
            'where you go with your family',
            'what you do at the park',
            'what music you hear',
            'when you go to bed',
          ],
        ),
      ],
      prep: 300,
      response: 180,
      choose: 1,
    ),
    _task(
      's3',
      3,
      CheckTaskKind.spokenAnswer,
      'Talk with the examiner',
      'Answer the examiner and then ask two questions.',
      [
        _open(
          's3-answer',
          'Answer the examiner.',
          'At my house my father cooks every day. With the food I want cold water or orange juice. Yes, I like to eat at the restaurant in the plaza because the food is good.',
          points: 5,
          required: ['answer the examiner'],
        ),
        _open(
          's3-ask',
          'Ask the examiner two questions.',
          'What food do you like more? Do you like to cook at home every Sunday?',
          points: 4,
          required: ['question one', 'question two'],
        ),
      ],
      passages: [
        _pass(
          's3c1',
          'Questions for card 1',
          clip: 'fake-exam-s3-1',
          points: ['Who cooks at your house?', 'What drink do you like?'],
        ),
        _pass(
          's3c2',
          'Questions for card 2',
          clip: 'fake-exam-s3-2',
          points: ['Do you like the park?', 'Who do you visit on Sunday?'],
        ),
      ],
      response: 240,
    ),
  ]);
}
