import 'package:coqui_contracts/coqui_contracts.dart';

/// Builds a synthetic SIELE Global [CheckTest] with 38 scored Reading points
/// across 5 tasks and 38 scored Listening points across 6 tasks for the dev
/// runner (`tool/dev_main.dart`). Uses neutral English sample copy only.
CheckTest buildFakeLevelCheckTest() {
  return CheckTest(
    id: 'fake-level-check-v1',
    kind: CheckKind.levelCheck,
    languageCode: 'en',
    papers: [_buildReadingPaper(), _buildListeningPaper()],
  );
}

CheckPaper _buildReadingPaper() {
  return CheckPaper(
    id: 'fake-reading',
    skill: CheckSkill.reading,
    timeLimitSeconds: 3600,
    maxPoints: sieleMaxSkillPoints,
    tasks: [
      // Task 1: 5 short texts, 5 items (threeOptions)
      CheckTask(
        id: 'r1',
        number: 1,
        kind: CheckTaskKind.threeOptions,
        targetLevel: CheckLevel.a1,
        title: '5 short texts, one question each',
        instructions: 'Read each short note and choose the best answer.',
        passages: [
          CheckPassage(
            id: 'r1-p1',
            title: 'Message',
            text:
                'Hi Sam,\n'
                'I am working late at the shop tonight until six. '
                'Let us meet tomorrow morning at nine at the corner bakery '
                'before walking through the park.',
          ),
          CheckPassage(
            id: 'r1-p2',
            title: 'Notice',
            text:
                'Red bicycle for sale, suitable for a child aged six to nine. '
                'Lights included. Price is 40 dollars with a blue helmet.',
          ),
          CheckPassage(
            id: 'r1-p3',
            title: 'Building alert',
            text:
                'Water service will pause Saturday from eight in the morning '
                'until two in the afternoon to repair a pipe on the first '
                'floor. Please store water Friday evening.',
          ),
          CheckPassage(
            id: 'r1-p4',
            title: 'Appointment',
            text:
                'Dear Mr. Ortiz,\n'
                'Your clinic visit is Tuesday at ten thirty. Please arrive '
                'fifteen minutes early and bring your clinic card.',
          ),
          CheckPassage(
            id: 'r1-p5',
            title: 'Kitchen note',
            text:
                'Mom,\n'
                'I walked to the corner market for bread, milk, and eggs. '
                'The soup is already warm on the stove. I will be back in half '
                'an hour.',
          ),
        ],
        items: [
          CheckItem(
            id: 'r1-i1',
            passageId: 'r1-p1',
            prompt: 'When does the sender want to meet Sam?',
            options: const [
              CheckOption(id: 'a', text: 'Tonight at six.'),
              CheckOption(id: 'b', text: 'Tomorrow morning at nine.'),
              CheckOption(id: 'c', text: 'Tomorrow evening at six.'),
            ],
            answerKey: CheckAnswerKey(correctOptionId: 'b'),
          ),
          CheckItem(
            id: 'r1-i2',
            passageId: 'r1-p2',
            prompt: 'Who is the bicycle sized for?',
            options: const [
              CheckOption(id: 'a', text: 'An adult commuter.'),
              CheckOption(id: 'b', text: 'A toddler aged two.'),
              CheckOption(id: 'c', text: 'A seven-year-old child.'),
            ],
            answerKey: CheckAnswerKey(correctOptionId: 'c'),
          ),
          CheckItem(
            id: 'r1-i3',
            passageId: 'r1-p3',
            prompt: 'What should residents do on Friday evening?',
            options: const [
              CheckOption(id: 'a', text: 'Store some water ahead of time.'),
              CheckOption(id: 'b', text: 'Repair the pipe on the first floor.'),
              CheckOption(id: 'c', text: 'Leave the building before two.'),
            ],
            answerKey: CheckAnswerKey(correctOptionId: 'a'),
          ),
          CheckItem(
            id: 'r1-i4',
            passageId: 'r1-p4',
            prompt: 'When should Mr. Ortiz arrive?',
            options: const [
              CheckOption(id: 'a', text: 'At ten fifteen.'),
              CheckOption(id: 'b', text: 'At ten thirty.'),
              CheckOption(id: 'c', text: 'At ten forty-five.'),
            ],
            answerKey: CheckAnswerKey(correctOptionId: 'a'),
          ),
          CheckItem(
            id: 'r1-i5',
            passageId: 'r1-p5',
            prompt: 'Where is the writer right now?',
            options: const [
              CheckOption(id: 'a', text: 'At a friend’s house.'),
              CheckOption(id: 'b', text: 'In the kitchen.'),
              CheckOption(id: 'c', text: 'At the corner market.'),
            ],
            answerKey: CheckAnswerKey(correctOptionId: 'c'),
          ),
        ],
      ),

      // Task 2: 1 long text, 5 items (threeOptions)
      CheckTask(
        id: 'r2',
        number: 2,
        kind: CheckTaskKind.threeOptions,
        targetLevel: CheckLevel.a2,
        title: 'One longer letter, 5 questions',
        instructions: 'Read the letter and answer the five questions.',
        passages: [
          CheckPassage(
            id: 'r2-p1',
            title: 'Email · Subject: Settling into the coast town',
            text:
                'Dear Sofia,\n'
                'Sorry for writing so late. Moving for the new hotel desk job '
                'kept me busy all month.\n'
                'The apartment is compact, with a balcony facing the bay. The '
                'afternoon breeze is lovely, though there is no washing machine '
                'inside, so I visit the laundromat on Saturdays.\n'
                'At the hotel I reply to guest messages. A coworker named Nilda '
                'showed me the best coffee stand on day one, and we eat lunch '
                'together most weekdays.\n'
                'At first the bus took nearly an hour, so last week I bought a '
                'used car from a neighbor and now arrive in fifteen minutes.\n'
                'Sundays used to feel quiet, so I joined a morning dance class. '
                'Come visit next long weekend and we will walk down to the beach.',
          ),
        ],
        items: [
          CheckItem(
            id: 'r2-i1',
            passageId: 'r2-p1',
            prompt: 'Why is the writer sending this email?',
            options: const [
              CheckOption(id: 'a', text: 'To ask for moving boxes.'),
              CheckOption(
                id: 'b',
                text: 'To share news about her new routine.',
              ),
              CheckOption(id: 'c', text: 'To announce she quit the hotel.'),
            ],
            answerKey: CheckAnswerKey(correctOptionId: 'b'),
          ),
          CheckItem(
            id: 'r2-i2',
            passageId: 'r2-p1',
            prompt: 'What inconvenience does the apartment have?',
            options: const [
              CheckOption(id: 'a', text: 'It has no balcony.'),
              CheckOption(id: 'b', text: 'It gets too warm at dusk.'),
              CheckOption(id: 'c', text: 'It lacks a washing machine.'),
            ],
            answerKey: CheckAnswerKey(correctOptionId: 'c'),
          ),
          CheckItem(
            id: 'r2-i3',
            passageId: 'r2-p1',
            prompt: 'Who is Nilda?',
            options: const [
              CheckOption(id: 'a', text: 'A coffee stand owner.'),
              CheckOption(id: 'b', text: 'A hotel coworker.'),
              CheckOption(id: 'c', text: 'A weekend guest.'),
            ],
            answerKey: CheckAnswerKey(correctOptionId: 'b'),
          ),
          CheckItem(
            id: 'r2-i4',
            passageId: 'r2-p1',
            prompt: 'How does the writer commute now?',
            options: const [
              CheckOption(id: 'a', text: 'By city bus.'),
              CheckOption(id: 'b', text: 'In her used car.'),
              CheckOption(id: 'c', text: 'By bicycle.'),
            ],
            answerKey: CheckAnswerKey(correctOptionId: 'b'),
          ),
          CheckItem(
            id: 'r2-i5',
            passageId: 'r2-p1',
            prompt: 'Why did she start a Sunday dance class?',
            options: const [
              CheckOption(id: 'a', text: 'Sundays felt lonely at first.'),
              CheckOption(id: 'b', text: 'She wants to teach dance full time.'),
              CheckOption(id: 'c', text: 'Her neighbor asked her to join.'),
            ],
            answerKey: CheckAnswerKey(correctOptionId: 'a'),
          ),
        ],
      ),

      // Task 3: 3 tabbed texts, 8 items (match)
      CheckTask(
        id: 'r3',
        number: 3,
        kind: CheckTaskKind.match,
        targetLevel: CheckLevel.b1,
        title: 'Three profiles, 8 statements to match',
        instructions:
            'Read what three people say about switching careers. Match each '
            'statement to the right person.',
        passages: [
          CheckPassage(
            id: 'r3-pa',
            title: 'A. Marisol',
            text:
                'I spent twelve years at an office bank desk. When my second '
                'daughter was born, I opened a neighborhood bakery using small '
                'savings. Early mornings were exhausting and I nearly closed, '
                'until my mother shared her sweet-bread recipes. Now I employ '
                'four people.',
          ),
          CheckPassage(
            id: 'r3-pb',
            title: 'B. Tito',
            text:
                'I drove delivery trucks across the region until a back injury '
                'stopped me from long highway hours. A cousin told me about a '
                'free evening coding course. I barely knew how to turn on a '
                'laptop, yet I finished near the top and now work from home. I '
                'still miss roadside lunch stops.',
          ),
          CheckPassage(
            id: 'r3-pc',
            title: 'C. Yadira',
            text:
                'I studied nursing to please my parents and worked at a clinic '
                'for six years, though music was my dream. After singing at a '
                'wedding, a producer invited me to record. My family thought '
                'the leave was risky. I still work two nursing shifts a week '
                'because I enjoy both.',
          ),
        ],
        sharedOptions: const [
          CheckOption(id: 'A', label: 'A', text: 'Marisol'),
          CheckOption(id: 'B', label: 'B', text: 'Tito'),
          CheckOption(id: 'C', label: 'C', text: 'Yadira'),
        ],
        items: [
          CheckItem(
            id: 'r3-i1',
            prompt: 'Changed careers because of a health issue.',
            answerKey: CheckAnswerKey(correctOptionId: 'B'),
          ),
          CheckItem(
            id: 'r3-i2',
            prompt: 'Did not completely leave her original profession.',
            answerKey: CheckAnswerKey(correctOptionId: 'C'),
          ),
          CheckItem(
            id: 'r3-i3',
            prompt: 'Received recipes from her mother to succeed.',
            answerKey: CheckAnswerKey(correctOptionId: 'A'),
          ),
          CheckItem(
            id: 'r3-i4',
            prompt: 'Started learning a subject with no prior background.',
            answerKey: CheckAnswerKey(correctOptionId: 'B'),
          ),
          CheckItem(
            id: 'r3-i5',
            prompt: 'Almost gave up during the first hard months.',
            answerKey: CheckAnswerKey(correctOptionId: 'A'),
          ),
          CheckItem(
            id: 'r3-i6',
            prompt: 'Her family doubted the career experiment.',
            answerKey: CheckAnswerKey(correctOptionId: 'C'),
          ),
          CheckItem(
            id: 'r3-i7',
            prompt: 'Currently provides jobs to four staff members.',
            answerKey: CheckAnswerKey(correctOptionId: 'A'),
          ),
          CheckItem(
            id: 'r3-i8',
            prompt: 'Misses a small habit from his previous work.',
            answerKey: CheckAnswerKey(correctOptionId: 'B'),
          ),
        ],
      ),

      // Task 4: 2 tabbed texts with 4 gaps each, 5 fragments per text (fillGap)
      CheckTask(
        id: 'r4',
        number: 4,
        kind: CheckTaskKind.fillGap,
        targetLevel: CheckLevel.b2,
        title: 'Two texts with 4 gaps each',
        instructions:
            'Read both articles. Choose the matching sentence fragment for '
            'each gap. One fragment is unused in each text.',
        passages: [
          CheckPassage(
            id: 'r4-p1',
            title: 'Text 1 · Town markets return',
            text:
                'For decades, public markets anchored daily errands and '
                'neighborly conversation. {1} Gradually, many stalls closed and '
                'several halls fell quiet.\n'
                'Recently, however, shoppers have returned in steady numbers. '
                '{2} Young growers also welcome direct sales without '
                'middlemen.\n'
                'The revival has sparked debate around late-evening food bars. '
                '{3} Others argue that evening rent keeps the historic roof '
                'repaired.\n'
                'Town councils are testing rules to balance prepared meals '
                'with local produce stands. {4} Everyone agrees a lively hall '
                'restores everyday community.',
          ),
          CheckPassage(
            id: 'r4-p2',
            title: 'Text 2 · Working from home',
            text:
                'When offices sent teams home, the change promised zero '
                'commutes and calmer evenings. {5} Recent surveys suggest remote '
                'workers often log longer hours, not fewer.\n'
                'One reason is the loss of clear closing cues at home. {6} '
                'That subtle blur creates a quieter but stubborn fatigue.\n'
                'Informal hallway exchanges also vanish on video calls. {7} '
                'Because of that gap, many firms now blend home and office '
                'days.\n'
                'Still, parents and rural staff value the flexibility deeply. '
                '{8} Setting firm hours and stepping outside at five make both '
                'worlds manageable.',
          ),
        ],
        items: [
          for (var i = 1; i <= 4; i++)
            CheckItem(
              id: 'r4-i$i',
              passageId: 'r4-p1',
              prompt: '',
              options: const [
                CheckOption(
                  id: 'f0',
                  text:
                      'Older vendors worry higher rent and noise could push '
                      'produce stalls out.',
                ),
                CheckOption(
                  id: 'f1',
                  text:
                      'With large supermarkets opening outside town, that '
                      'habit slowly faded.',
                ),
                CheckOption(
                  id: 'f2',
                  text:
                      'As a result, most growers stopped attending weekend '
                      'markets altogether.',
                ),
                CheckOption(
                  id: 'f3',
                  text:
                      'It remains too early to know which local rule works '
                      'best long term.',
                ),
                CheckOption(
                  id: 'f4',
                  text:
                      'More families want to know where their food grows and '
                      'prefer fresh goods.',
                ),
              ],
              answerKey: CheckAnswerKey(
                correctOptionId: ['f1', 'f4', 'f0', 'f3'][i - 1],
              ),
            ),
          for (var i = 5; i <= 8; i++)
            CheckItem(
              id: 'r4-i$i',
              passageId: 'r4-p2',
              prompt: '',
              options: const [
                CheckOption(
                  id: 'g0',
                  text: 'The secret lies in building clear daily boundaries.',
                ),
                CheckOption(
                  id: 'g1',
                  text:
                      'In fact, most employees asked to commute five days '
                      'again.',
                ),
                CheckOption(
                  id: 'g2',
                  text:
                      'Yet over time, unexpected strains began to appear for '
                      'many teams.',
                ),
                CheckOption(
                  id: 'g3',
                  text:
                      'New hires who have never met colleagues feel that '
                      'distance most.',
                ),
                CheckOption(
                  id: 'g4',
                  text:
                      'At the kitchen table, the laptop stays open for one '
                      'last reply.',
                ),
              ],
              answerKey: CheckAnswerKey(
                correctOptionId: ['g2', 'g4', 'g3', 'g0'][i - 5],
              ),
            ),
        ],
      ),

      // Task 5: 1 long text with 12 gaps, 3 options per gap (fillGap)
      CheckTask(
        id: 'r5',
        number: 5,
        kind: CheckTaskKind.fillGap,
        targetLevel: CheckLevel.c1,
        title: 'One text with 12 gaps, 3 options per gap',
        instructions: 'Read the essay and pick the exact word for each gap.',
        passages: [
          CheckPassage(
            id: 'r5-p1',
            title: 'The quiet craft of daydreaming',
            text:
                'Modern schedules assume every spare minute ought to be '
                'productive. Whenever an unbooked pause appears, we promptly '
                '{1} it with a glowing screen, {2} if stillness were an '
                'indulgence nobody can afford.\n'
                'Researchers studying insight have spent years {3} the '
                'opposite. Quiet intervals let memory consolidate recent '
                'lessons so unexpected links {4} naturally, free from '
                'constant {5}.\n'
                'Earlier generations practiced unhurried evenings without '
                'calling them therapy. Sitting on a porch was not wasted time '
                '{6} a daily hinge when stories {7} from elders to children, '
                '{8} shaping shared memory.\n'
                'Nobody suggests abandoning helpful tools, yet constant alerts '
                'can spark subtle {9} whenever silence lasts ten minutes and '
                'someone must {10} a thoughtful decision.\n'
                '{11} leaving your phone in another room at dinner. Slowly, '
                '{12} the weeks pass, empty minutes begin holding curiosity '
                'again.',
          ),
        ],
        items: [
          _gapItem('r5-i1', ['fill', 'fulfill', 'supply'], 0),
          _gapItem('r5-i2', ['though', 'as', 'since'], 1),
          _gapItem('r5-i3', [
            'demonstrated',
            'demonstrate',
            'demonstrating',
          ], 2),
          _gapItem('r5-i4', ['surface', 'surfaced', 'surfacing'], 0),
          _gapItem('r5-i5', ['distractions', 'oversights', 'slips'], 0),
          _gapItem('r5-i6', ['however', 'whereas', 'but rather'], 2),
          _gapItem('r5-i7', ['pass', 'passed', 'will pass'], 1),
          _gapItem('r5-i8', ['thus', 'such', 'so'], 0),
          _gapItem('r5-i9', ['wonder', 'relief', 'unease'], 2),
          _gapItem('r5-i10', ['do', 'make', 'place'], 1),
          _gapItem('r5-i11', ['Shorten', 'Fit', 'Try'], 2),
          _gapItem('r5-i12', ['as', 'despite', 'provided'], 0),
        ],
      ),
    ],
  );
}

CheckItem _gapItem(String id, List<String> words, int correctIdx) {
  return CheckItem(
    id: id,
    passageId: 'r5-p1',
    prompt: '',
    options: [
      for (var i = 0; i < words.length; i++)
        CheckOption(id: 'o$i', text: words[i]),
    ],
    answerKey: CheckAnswerKey(correctOptionId: 'o$correctIdx'),
  );
}

CheckPaper _buildListeningPaper() {
  return CheckPaper(
    id: 'fake-listening',
    skill: CheckSkill.listening,
    timeLimitSeconds: 3300,
    maxPoints: sieleMaxSkillPoints,
    requiresAudioCheck: true,
    tasks: [
      // Task 1: optionBank, 5 items from 15 shared options
      CheckTask(
        id: 'l1',
        number: 1,
        kind: CheckTaskKind.optionBank,
        targetLevel: CheckLevel.a1,
        title: '5 statements, 15 shared options',
        instructions:
            'Listen to two friends planning a birthday gathering. Complete '
            'each statement from the list.',
        clipId: 'fake-check-l1',
        maxPlays: 2,
        sharedOptions: const [
          CheckOption(id: 'o0', label: 'A', text: 'Friday'),
          CheckOption(id: 'o1', label: 'B', text: 'Saturday'),
          CheckOption(id: 'o2', label: 'C', text: 'Sunday'),
          CheckOption(id: 'o3', label: 'D', text: 'the cake'),
          CheckOption(id: 'o4', label: 'E', text: 'flowers'),
          CheckOption(id: 'o5', label: 'F', text: 'cold drinks'),
          CheckOption(id: 'o6', label: 'G', text: 'warm soup'),
          CheckOption(id: 'o7', label: 'H', text: 'seventy'),
          CheckOption(id: 'o8', label: 'I', text: 'eighty'),
          CheckOption(id: 'o9', label: 'J', text: 'the beach'),
          CheckOption(id: 'o10', label: 'K', text: 'a cafe'),
          CheckOption(id: 'o11', label: 'L', text: "Marta's house"),
          CheckOption(id: 'o12', label: 'M', text: 'music'),
          CheckOption(id: 'o13', label: 'N', text: 'folding chairs'),
          CheckOption(id: 'o14', label: 'O', text: 'a photo album'),
        ],
        items: [
          CheckItem(
            id: 'l1-i1',
            prompt: 'The party takes place on…',
            answerKey: CheckAnswerKey(correctOptionId: 'o1'),
          ),
          CheckItem(
            id: 'l1-i2',
            prompt: 'Papo is picking up…',
            answerKey: CheckAnswerKey(correctOptionId: 'o3'),
          ),
          CheckItem(
            id: 'l1-i3',
            prompt: 'Marta is bringing…',
            answerKey: CheckAnswerKey(correctOptionId: 'o5'),
          ),
          CheckItem(
            id: 'l1-i4',
            prompt: 'Grandma is turning…',
            answerKey: CheckAnswerKey(correctOptionId: 'o8'),
          ),
          CheckItem(
            id: 'l1-i5',
            prompt: 'Everyone will gather at…',
            answerKey: CheckAnswerKey(correctOptionId: 'o11'),
          ),
        ],
      ),

      // Task 2: 5 items (threeOptions)
      CheckTask(
        id: 'l2',
        number: 2,
        kind: CheckTaskKind.threeOptions,
        targetLevel: CheckLevel.a2,
        title: 'Short radio briefs, 5 questions',
        instructions:
            'Listen to five short announcements and pick each answer.',
        clipId: 'fake-check-l2',
        maxPlays: 2,
        items: [
          _threeOpt('l2-i1', 'The plaza market opens…', [
            'Friday evening.',
            'Saturday morning.',
            'Sunday afternoon.',
          ], 0),
          _threeOpt('l2-i2', 'Tomorrow the western coast expects…', [
            'bright sun.',
            'heavy rain.',
            'strong gusts.',
          ], 1),
          _threeOpt('l2-i3', 'Oak Street is closed because…', [
            'a race passes through.',
            'a tree fell.',
            'crews are paving it.',
          ], 2),
          _threeOpt('l2-i4', 'The town library is open…', [
            'every day.',
            'Monday to Saturday.',
            'mornings only.',
          ], 1),
          _threeOpt('l2-i5', 'The local volleyball team…', [
            'won the match.',
            'lost in overtime.',
            'postponed due to rain.',
          ], 0),
        ],
      ),

      // Task 3: match, 8 items with 11 shared options
      CheckTask(
        id: 'l3',
        number: 3,
        kind: CheckTaskKind.match,
        targetLevel: CheckLevel.b1,
        title: '8 speakers matched to 11 statements',
        instructions:
            'Listen to eight people explaining how they learned to cook. Match '
            'each speaker to one statement. Three statements are unused.',
        clipId: 'fake-check-l3',
        maxPlays: 2,
        sharedOptions: const [
          CheckOption(
            id: 'm0',
            label: 'A',
            text: 'Learned by watching a grandparent.',
          ),
          CheckOption(
            id: 'm1',
            label: 'B',
            text: 'Started when moving into a first apartment.',
          ),
          CheckOption(
            id: 'm2',
            label: 'C',
            text: 'Followed short online videos.',
          ),
          CheckOption(
            id: 'm3',
            label: 'D',
            text: 'Attended a weekend culinary class.',
          ),
          CheckOption(
            id: 'm4',
            label: 'E',
            text: 'Stepped up because nobody cooked at home.',
          ),
          CheckOption(
            id: 'm5',
            label: 'F',
            text: 'Only prepares meals on weekends.',
          ),
          CheckOption(
            id: 'm6',
            label: 'G',
            text: 'Changed habits for dietary reasons.',
          ),
          CheckOption(
            id: 'm7',
            label: 'H',
            text: 'Picked it up at a first restaurant job.',
          ),
          CheckOption(
            id: 'm8',
            label: 'I',
            text: 'Cooks mainly to save money.',
          ),
          CheckOption(
            id: 'm9',
            label: 'J',
            text: 'Learned recipes from a partner.',
          ),
          CheckOption(
            id: 'm10',
            label: 'K',
            text: 'Started cooking for young children.',
          ),
        ],
        items: [
          for (var i = 0; i < 8; i++)
            CheckItem(
              id: 'l3-i${i + 1}',
              prompt: 'Speaker ${i + 1}',
              answerKey: CheckAnswerKey(
                correctOptionId: [
                  'm0',
                  'm6',
                  'm2',
                  'm9',
                  'm1',
                  'm7',
                  'm10',
                  'm4',
                ][i],
              ),
            ),
        ],
      ),

      // Task 4: 8 items (threeOptions)
      CheckTask(
        id: 'l4',
        number: 4,
        kind: CheckTaskKind.threeOptions,
        targetLevel: CheckLevel.b2,
        title: 'Radio interview, 8 questions',
        instructions:
            'Listen to an interview with a coastal biologist and answer the '
            'eight questions.',
        clipId: 'fake-check-l4',
        maxPlays: 2,
        items: [
          _threeOpt('l4-i1', 'She first joined turtle monitoring…', [
            'by chance during a vacation.',
            'through a family member.',
            'right after university.',
          ], 0),
          _threeOpt('l4-i2', 'The biggest threat to nests is…', [
            'plastic litter.',
            'bright beachfront lighting.',
            'summer storms.',
          ], 1),
          _threeOpt('l4-i3', 'About volunteers, she notes that…', [
            'more students join each spring.',
            'schedules are easy to fill.',
            'many drop out after a month.',
          ], 2),
          _threeOpt('l4-i4', 'Funding mostly comes from…', [
            'national parks.',
            'local residents and small shops.',
            'tour ticket fees.',
          ], 1),
          _threeOpt('l4-i5', 'Toward nearby hotels, she sounds…', [
            'grateful.',
            'skeptical.',
            'indifferent.',
          ], 1),
          _threeOpt('l4-i6', 'What surprised her most at first was…', [
            'the size of adult turtles.',
            'nighttime silence on the sand.',
            'how much patience is required.',
          ], 2),
          _threeOpt('l4-i7', 'Her top goal for next year is…', [
            'visiting local schools.',
            'building a visitor center.',
            'hiring full-time guards.',
          ], 0),
          _threeOpt('l4-i8', 'To newcomers who want to help, she advises…', [
            'donating gear.',
            'walking beaches alone.',
            'reading guidelines before going.',
          ], 2),
        ],
      ),

      // Task 5: 6 items (threeOptions)
      CheckTask(
        id: 'l5',
        number: 5,
        kind: CheckTaskKind.threeOptions,
        targetLevel: CheckLevel.b2,
        title: 'Six-part talk, 6 questions',
        instructions:
            'Listen to a six-part talk on music and memory, then answer each '
            'question.',
        clipId: 'fake-check-l5',
        maxPlays: 2,
        items: [
          _threeOpt('l5-i1', 'The speaker argues musical memory…', [
            'fades later than many other memories.',
            'depends on formal lessons.',
            'works identically to vocabulary.',
          ], 0),
          _threeOpt('l5-i2', 'By mentioning her grandfather, she aims to…', [
            'question earlier studies.',
            'illustrate the point with a personal story.',
            'explain her degree choice.',
          ], 1),
          _threeOpt('l5-i3', 'She views current research as…', [
            'completely settled.',
            'ignored by hospitals.',
            'promising though still narrow.',
          ], 2),
          _threeOpt('l5-i4', 'Youth songs stick strongly because…', [
            'they tie to strong emotion.',
            'radio repeats them.',
            'lyrics are simpler.',
          ], 0),
          _threeOpt('l5-i5', 'She criticizes care homes where music is…', [
            'too loud.',
            'used only as background entertainment.',
            'played without instruments.',
          ], 1),
          _threeOpt('l5-i6', 'She ends the lecture…', [
            'with a warning.',
            'saying answers are missing.',
            'proposing one practical step.',
          ], 2),
        ],
      ),

      // Task 6: optionBank multi-select (choose 6 of 12)
      CheckTask(
        id: 'l6',
        number: 6,
        kind: CheckTaskKind.optionBank,
        targetLevel: CheckLevel.c1,
        title: 'Talk on urban trees: choose 6 of 12',
        instructions:
            'Listen to a talk on city trees and select the six ideas mentioned '
            'by the speaker.',
        clipId: 'fake-check-l6',
        maxPlays: 2,
        items: [
          CheckItem(
            id: 'l6-i1',
            prompt: '',
            selectCount: 6,
            options: const [
              CheckOption(id: 't0', text: 'Street trees lower summer heat.'),
              CheckOption(
                id: 't1',
                text: 'Planting costs less than pruning later.',
              ),
              CheckOption(
                id: 't2',
                text: 'Lower-income blocks often have less shade.',
              ),
              CheckOption(
                id: 't3',
                text: 'Certain roots lift sidewalks and pipes.',
              ),
              CheckOption(
                id: 't4',
                text: 'Residents should vote on every species.',
              ),
              CheckOption(
                id: 't5',
                text: 'Post-storm replanting is often rushed.',
              ),
              CheckOption(
                id: 't6',
                text: 'Fruit trees never belong in cities.',
              ),
              CheckOption(
                id: 't7',
                text: 'Cities need a public tree inventory.',
              ),
              CheckOption(
                id: 't8',
                text: 'Heavy pruning is often done poorly.',
              ),
              CheckOption(
                id: 't9',
                text: 'Shaded streets carry less car traffic.',
              ),
              CheckOption(
                id: 't10',
                text: 'Canopy size raises nearby home values.',
              ),
              CheckOption(
                id: 't11',
                text: 'Schools should adopt park saplings.',
              ),
            ],
            answerKey: CheckAnswerKey(
              correctOptionIds: const ['t0', 't2', 't3', 't5', 't7', 't8'],
            ),
          ),
        ],
      ),
    ],
  );
}

CheckItem _threeOpt(
  String id,
  String prompt,
  List<String> opts,
  int correctIdx,
) {
  return CheckItem(
    id: id,
    prompt: prompt,
    options: [
      for (var i = 0; i < opts.length; i++)
        CheckOption(id: 'o$i', text: opts[i]),
    ],
    answerKey: CheckAnswerKey(correctOptionId: 'o$correctIdx'),
  );
}
