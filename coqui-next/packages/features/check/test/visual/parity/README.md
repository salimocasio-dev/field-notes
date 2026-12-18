# Visual parity: Level Check and A1 Stage Exam (#1790)

Each image is a side-by-side composite: Flutter on the left, Next on the right, labelled.
Images exist at 393x852 (phone) and 1280x800 (desktop) under `<viewport>/<state>.png`.

## States

- `393x852/exam-entrance.png` and `1280x800/exam-entrance.png`
- `393x852/exam-leave-sheet.png` and `1280x800/exam-leave-sheet.png`
- `393x852/exam-listening-end.png` and `1280x800/exam-listening-end.png`
- `393x852/exam-listening-task-3-back.png` and `1280x800/exam-listening-task-3-back.png`
- `393x852/exam-listening-task-3-next.png` and `1280x800/exam-listening-task-3-next.png`
- `393x852/exam-listening-task-3.png` and `1280x800/exam-listening-task-3.png`
- `393x852/exam-objective-question.png` and `1280x800/exam-objective-question.png`
- `393x852/exam-paper-end.png` and `1280x800/exam-paper-end.png`
- `393x852/exam-reading-task-2-back.png` and `1280x800/exam-reading-task-2-back.png`
- `393x852/exam-reading-task-2-next.png` and `1280x800/exam-reading-task-2-next.png`
- `393x852/exam-reading-task-2.png` and `1280x800/exam-reading-task-2.png`
- `393x852/exam-result.png` and `1280x800/exam-result.png`
- `393x852/exam-speaking-prep.png` and `1280x800/exam-speaking-prep.png`
- `393x852/exam-speaking-talk.png` and `1280x800/exam-speaking-talk.png`
- `393x852/exam-writing-end.png` and `1280x800/exam-writing-end.png`
- `393x852/exam-writing-form.png` and `1280x800/exam-writing-form.png`
- `393x852/level-leave-sheet.png` and `1280x800/level-leave-sheet.png`
- `393x852/level-listening-sound-test.png` and `1280x800/level-listening-sound-test.png`
- `393x852/level-listening-task.png` and `1280x800/level-listening-task.png`
- `393x852/level-reading-gap-back.png` and `1280x800/level-reading-gap-back.png`
- `393x852/level-reading-gap.png` and `1280x800/level-reading-gap.png`
- `393x852/level-reading-task.png` and `1280x800/level-reading-task.png`
- `393x852/level-results.png` and `1280x800/level-results.png`
- `393x852/level-skill-end.png` and `1280x800/level-skill-end.png`
- `393x852/level-speaking-mic-test.png` and `1280x800/level-speaking-mic-test.png`
- `393x852/level-speaking-prompt.png` and `1280x800/level-speaking-prompt.png`
- `393x852/level-start-fresh.png` and `1280x800/level-start-fresh.png`
- `393x852/level-start-progress.png` and `1280x800/level-start-progress.png`
- `393x852/level-writing-task.png` and `1280x800/level-writing-task.png`
- `393x852/level-writing-typed.png` and `1280x800/level-writing-typed.png`

## Remaining differences

- Pencil/no-entry icon before the word count line in the writing dock is not shown.
- Level reading wide layout (1160px at 1000px wide and up) is not implemented; the column stays centred at 720px.
- The exam speaking dock keeps an outline Finish button that Flutter does not have (kept for engine parity).
- The level reading go-to-question strip and the early mid-task Finish task are absent, as in Flutter.
- Exam result: group cards do not draw the progress bar with the pass-line tick; the score and points-under text sit in a different arrangement.
- Exam entrance group cards, practice rows and some font sizes are approximate.
- Timers differ by a few seconds (Next uses a fake clock, Flutter a real one).
- Speaking sound and mic tests are separate engine phases; the UI shows the combined look and auto-starts the mic test.
- Orange vs listening accent: this deliberately differs from Flutter, because coqui-next's Noche rule keeps orange (`--noche-next`) for the one next action. In-progress lines, the where-you-start label, passed labels, arrows, highlight card borders, level badges, open exam chips and scale bands use the listening accent instead.
- Level results Start in a stage and Keep learning go to the map tab, as Flutter does; the exam result Start A2 goes to the town tab, as Flutter does.
- Touch size: every control is at least 44 x 44 CSS px (the capture script fails `test:visual` on any smaller control and on any horizontal overflow, and on any runner footer control (Back, Next, Finish, the pinned primary) not fully inside the viewport, and on a selected fill-gap gap that leaves the passage scroller (the `level-reading-gap-tap` and `-back` states tap gap 4 after scrolling, then Back), and on a new question whose prompt is outside the viewport or whose dock is not scrolled to the top (the `-next` and `-back` states press Next and Back after scrolling the dock); none at the last run). So the passage tabs scroll sideways instead of shrinking their text, and the nine accent keys wrap into two rows at 393 wide, where Flutter shrinks them.
- Exam match tasks (reading task 2, listening task 3) follow Flutter's layout: the shared options as cards in the body (the EXAMPLE label on the worked example's card), a pinned dock with the question, compact letter keys, the example note and the Back / Next pills. Differences: Next's card and key text is regular weight where Flutter's is bold, the keys are a labelled group of toggle buttons (Flutter's are plain pressables), and on the 1280 wide view Next keeps the 720px column where Flutter's dock spans the whole width.
- Level fill-gap tasks: the dock is capped at 56% of the screen so the passage stays readable; Flutter's dock is shorter because its option cards are tighter.
- The harness fixtures use a zero-width space for empty prompts, so a fill-gap dock shows a blank line under its unit label.
