// The named states, as journeys: one fresh page load per journey, then ordered steps. A step that has a
// `state` name is screenshotted when its actions finish. The same actions drive both apps.
//
// Action vocabulary (each action is an array):
//   ['whenShown', text, [actions]]  run the actions only if `text` shows within a moment (a confirm sheet some tasks raise)
//   ['tap', text, {role?}]   tap the control whose visible text / accessible name is `text`
//                            (exact, then prefix, then contains). Waits until it is shown and enabled.
//   ['wait', text]           wait until `text` is on screen          ['gone', text]  wait until it is not
//   ['pause', ms]            fixed wait (only where the UI itself takes time)
//   ['advance', ms]          move the fake clock on (for what the app waits for by the clock)
//   ['focus', labelText]     focus the text field under/near that label; then ['type', text] types into it
// The wording is Flutter's (feature_check/lib/src/wording.dart); the fixtures' own text is the content.
import { levelCheckFixture, stageExamFixture } from './fixtures.ts';

const paperOf = (form, skill) => form.papers.find((paper) => paper.skill === skill);
const taskOf = (form, skill, number) => paperOf(form, skill).tasks.find((task) => task.number === number);
const optionText = (option) => option.text ?? option.label ?? option.id;
/** The text of an option that is not the answer (null for an item with no choices to tap). */
function wrongOption(task, item) {
  const pool = item.options?.length ? item.options : task.sharedOptions ?? [];
  const right = item.answerKey.correctOptionId;
  const pick = pool.find((option) => option.id !== right);
  return pick === undefined ? null : optionText(pick);
}
function rightOption(task, item) {
  const pool = item.options?.length ? item.options : task.sharedOptions ?? [];
  const pick = pool.find((option) => option.id === item.answerKey.correctOptionId);
  return pick === undefined ? null : optionText(pick);
}

/** Level check: answer every question of a task (wrong answers end a skill early), then finish the task. */
function levelTask(skill, number, { right = false } = {}) {
  const task = taskOf(levelCheckFixture, skill, number);
  const actions = [];
  task.items.forEach((item, index) => {
    const text = right ? rightOption(task, item) : wrongOption(task, item);
    if (text !== null) actions.push(['tap', text]);
    actions.push(['tap', index === task.items.length - 1 ? 'Finish task' : 'Next']);
  });
  actions.push(['wait', 'Finish this task?'], ['tap', 'Finish task']);
  return actions;
}

const reading = ['tap', 'Reading', { role: 'button' }];
const listening = ['tap', 'Listening', { role: 'button' }];
const writing = ['tap', 'Writing', { role: 'button' }];
const speaking = ['tap', 'Speaking', { role: 'button' }];
const hearIt = ['tap', 'I can hear it: start'];
const recordingOver = ['wait', 'End of recording'];

/** Speaking, task 1: four questions, each answered with one short sentence heard (too short: the skill ends early). */
const speakTask1 = Array.from({ length: 4 }, () => [['tap', 'Answer now'], ['tap', 'Finish']]).flat();

/** One task of a stage exam objective paper: answer every text-choice question, step through the rest, then Next task. */
function examTask(skill, taskIndex, { answer = true } = {}) {
  const paper = paperOf(stageExamFixture, skill);
  const task = paper.tasks[taskIndex];
  const actions = [];
  const scored = task.items.filter((item) => !item.isExample).length;
  let ordinal = 0;
  let answered = 0;
  task.items.forEach((item, index) => {
    if (!item.isExample) ordinal += 1;
    if (answer && !item.isExample && item.options?.length && item.options[0].text !== undefined) {
      actions.push(['tap', rightOption(task, item)]);
      answered += 1;
    }
    if (index < task.items.length - 1) {
      // The next item shows "Question k of n" (an example shows its own label): expecting it makes a lost tap repeat.
      const next = task.items[index + 1];
      actions.push(['tap', 'Next', next.isExample ? {} : { expect: `Question ${String(ordinal + 1)} of ${String(scored)}` }]);
    }
  });
  actions.push(['tap', taskIndex === paper.tasks.length - 1 ? 'Finish paper' : 'Next task']);
  // With questions left open the app asks first ("Go to the next task?"): confirm it.
  if (taskIndex < paper.tasks.length - 1 && answered < scored) actions.push(['whenShown', 'Go to the next task?', [['tap', 'Next task']]]);
  return actions;
}

/** Stage exam objective paper: every task, then the finish sheet. */
function examSkim(skill, { answer = true } = {}) {
  const paper = paperOf(stageExamFixture, skill);
  const actions = paper.tasks.flatMap((_task, taskIndex) => examTask(skill, taskIndex, { answer }));
  actions.push(['wait', `Finish ${skill[0].toUpperCase()}${skill.slice(1)}?`], ['tap', 'Finish paper']);
  return actions;
}

/** After the worked example(s) of a stage exam task: the dock is scrolled down, then Next and Back must each show the new
 *  question from its top (the capture fails when the prompt is out of the viewport or the dock is not at the top). */
function examQuestionNav(skill, number) {
  const task = taskOf(stageExamFixture, skill, number);
  const scored = task.items.filter((item) => !item.isExample).length;
  const examples = task.items.length - scored;
  const toFirst = Array.from({ length: examples }, () => ['tap', 'Next']);
  return {
    toFirst: [...toFirst, ['wait', `Question 1 of ${String(scored)}`]],
    next: [['scrollDock', 600], ['tap', 'Next', { expect: `Question 2 of ${String(scored)}` }]],
    back: [['scrollDock', 600], ['tap', 'Back', { expect: `Question 1 of ${String(scored)}` }]],
  };
}

const level = (name, ...actions) => ({ scenario: 'level', steps: [{ state: name, do: actions }] });
const exam = (name, ...actions) => ({ scenario: 'exam', steps: [{ state: name, do: actions }] });

export const journeys = [
  level('level-start-fresh', ['wait', 'Start with reading']),
  level('level-reading-task', reading, ['wait', 'Question 1 of 5']),
  // Reading task 4 is the fill-gap task (right answers keep the skill going; each finished task opens the next).
  level('level-reading-gap', reading, ['wait', 'Question 1 of 5'], ...levelTask('reading', 1, { right: true }), ['tap', 'Start task 2'],
    ...levelTask('reading', 2, { right: true }), ['tap', 'Start task 3'], ...levelTask('reading', 3, { right: true }), ['tap', 'Start task 4'],
    ['wait', 'Gap 1 of 8']),
  // The passage must stay put on a gap tap, and Back to an earlier gap keeps that gap in view.
  level('level-reading-gap-tap', reading, ['wait', 'Question 1 of 5'], ...levelTask('reading', 1, { right: true }), ['tap', 'Start task 2'],
    ...levelTask('reading', 2, { right: true }), ['tap', 'Start task 3'], ...levelTask('reading', 3, { right: true }), ['tap', 'Start task 4'],
    ['wait', 'Gap 1 of 8'], ['scrollPassage', 400], ['tap', '4'], ['wait', 'Gap 4 of 8']),
  level('level-reading-gap-back', reading, ['wait', 'Question 1 of 5'], ...levelTask('reading', 1, { right: true }), ['tap', 'Start task 2'],
    ...levelTask('reading', 2, { right: true }), ['tap', 'Start task 3'], ...levelTask('reading', 3, { right: true }), ['tap', 'Start task 4'],
    ['wait', 'Gap 1 of 8'], ['scrollPassage', 400], ['tap', '4'], ['wait', 'Gap 4 of 8'], ['tap', 'Back one'], ['wait', 'Gap 3 of 8']),
  level('level-listening-sound-test', listening, ['wait', 'Sample audio playing']),
  level('level-listening-task', listening, hearIt, recordingOver),
  level('level-writing-task', writing, ['wait', 'Your answer, in Spanish']),
  level('level-speaking-mic-test', speaking, ['wait', 'The app heard you.']),
  level('level-writing-typed', writing, ['wait', 'Your answer, in Spanish'], ['focus', 'Your answer, in'],
    ['type', 'Hola Daniel, me llamo Elena. Vivo cerca del parque.']),
  level('level-speaking-prompt', speaking, ['wait', 'The app heard you.'], ['tap', 'Start speaking'], ['wait', 'End of question']),
  level('level-leave-sheet', reading, ['wait', 'Question 1 of 5'], ['tap', 'Leave the test'], ['wait', 'Leave the reading test?']),
  // One long run: Reading to its early end, Listening left midway, then every skill to the results.
  {
    scenario: 'level',
    steps: [
      { do: [reading, ['wait', 'Question 1 of 5'], ...levelTask('reading', 1)] },
      { state: 'level-skill-end', do: [['wait', "That's enough reading."]] },
      { do: [['tap', 'Back to the level check'], ['wait', 'Done']] },
      { do: [listening, ['wait', 'Sound test'], hearIt, recordingOver, ['tap', 'Leave the test'], ['wait', 'Leave the listening test?'], ['tap', 'Leave for now']] },
      { state: 'level-start-progress', do: [['wait', 'Continue listening']] },
      { do: [['tap', 'Continue listening'], ['wait', 'Question 1 of 5'], ...levelTask('listening', 1)] },
      { do: [['wait', "That's enough listening."], ['tap', 'Back to the level check'], ['wait', 'Next: writing']] },
      { do: [writing, ['wait', 'Your answer, in Spanish'], ['tap', 'Finish writing'], ['wait', 'Finish the writing test?'],
        ['tap', 'Finish writing'], ['wait', "That's all the writing."], ['tap', 'Back to the level check'], ['wait', 'Next: speaking']] },
      { do: [speaking, ['wait', 'Start speaking'], ['tap', 'Start speaking'], ...speakTask1, ['wait', "That's enough speaking."],
        ['tap', 'See your level'], ['wait', 'Your four skills']] },
      { state: 'level-results', do: [['pause', 600]] },
    ],
  },
];

const startReading = ['tap', 'Start: Reading'];
journeys.push(
  exam('exam-entrance', ['wait', 'Start: Reading']),
  exam('exam-objective-question', startReading, ['tap', 'Next'], ['wait', 'Question 1 of 5']),
  exam('exam-reading-task-2', startReading, ...examTask('reading', 0), ['wait', 'Task 2 of 4'], ['wait', 'Example']),
  exam('exam-listening-task-3', startReading, ...examSkim('reading'), ['wait', 'Reading is finished.'],
    ['tap', 'Next paper: Listening'], ['wait', 'Sound test'], ['tap', 'I can hear it: start'],
    ...examTask('listening', 0), ...examTask('listening', 1), ['wait', 'Task 3 of 4']),
  (() => {
    const nav = examQuestionNav('reading', 2);
    return {
      scenario: 'exam',
      steps: [
        { do: [startReading, ...examTask('reading', 0), ['wait', 'Task 2 of 4'], ...nav.toFirst] },
        { state: 'exam-reading-task-2-next', do: nav.next },
        { state: 'exam-reading-task-2-back', do: nav.back },
      ],
    };
  })(),
  (() => {
    const nav = examQuestionNav('listening', 3);
    return {
      scenario: 'exam',
      steps: [
        { do: [startReading, ...examSkim('reading'), ['wait', 'Reading is finished.'], ['tap', 'Next paper: Listening'], ['wait', 'Sound test'],
          ['tap', 'I can hear it: start'], ...examTask('listening', 0), ...examTask('listening', 1), ['wait', 'Task 3 of 4'], ...nav.toFirst] },
        { state: 'exam-listening-task-3-next', do: nav.next },
        { state: 'exam-listening-task-3-back', do: nav.back },
      ],
    };
  })(),
  exam('exam-leave-sheet', startReading, ['wait', 'Example'], ['tap', 'Leave the test'], ['wait', 'Leave the exam?']),
  {
    scenario: 'exam',
    steps: [
      { do: [startReading, ...examSkim('reading')] },
      { do: [['wait', 'Reading is finished.']] },
      { state: 'exam-paper-end', do: [['pause', 300]] },
      { do: [['tap', 'Next paper: Listening'], ['wait', 'Sound test'], ['tap', 'I can hear it: start'], ...examSkim('listening')] },
      { state: 'exam-listening-end', do: [['wait', 'Listening is finished.']] },
      { state: 'exam-writing-form', do: [['tap', 'Next paper: Writing'], ['wait', 'Cooking classes at the plaza school']] },
      { do: [['tap', 'Next task'], ['wait', 'Task 2 of 2'], ['tap', 'Finish paper'], ['wait', 'Finish Writing?'], ['tap', 'Finish paper'],
        ['wait', 'Writing is finished.', { timeout: 40000 }]] },
      { state: 'exam-writing-end', do: [['pause', 200]] },
      { do: [['tap', 'Next paper: Speaking'], ['wait', 'The app heard you.'], ['tap', 'Continue'], ['wait', 'Prepare tasks 1 and 2']] },
      { state: 'exam-speaking-prep', do: [['pause', 200]] },
      { do: [['tap', 'Card 1: my food'], ['tap', 'what you eat in the morning'], ['tap', 'food you like'], ['tap', 'food you do not like'],
        ['tap', 'Start speaking'], ['wait', 'Listening to you']] },
      { state: 'exam-speaking-talk', do: [['pause', 200]] },
      // Task 3 ends by the answer clock once something was heard (Flutter has no Finish button): move the clock on.
      { do: [['wait', 'Task 3 of 3'], ['pause', 12000], ['advance', 9000], ['wait', 'Speaking is finished.', { timeout: 40000 }],
        ['tap', 'See your result'], ['pause', 1500]] },
      { state: 'exam-result', do: [['pause', 600]] },
    ],
  },
);

export const states = journeys.flatMap((journey) => journey.steps.filter((step) => step.state).map((step) => step.state));
export const scenarios = Object.fromEntries(journeys.flatMap((journey) => journey.steps.filter((step) => step.state)
  .map((step) => [step.state, journey.scenario])));
void stageExamFixture;
