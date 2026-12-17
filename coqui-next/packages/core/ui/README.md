# @coqui/ui

The Noche design system in React: tokens, fonts, icons and the pieces every screen is built from.
It is a port of the Flutter package `coqui_ui`, and the board is the source of truth.

## Use

Wrap the app in `NocheRoot` (the dark ground, the interface language and its direction) and each
screen in `NocheScreen`. Import only from the package root (`src/index.ts`).

```tsx
<NocheRoot dir="ltr">
  <NocheScreen>
    <NocheNextButton label="Go" course={{ lang: "es" }} onPress={go} />
  </NocheScreen>
</NocheRoot>
```

## Pieces

- Buttons and marks: `NocheNextButton`, `NocheTextButton`, `NocheOutlineButton`, `NocheIconButton`, `NochePill`, `NocheMapDisc`, `NocheTag`, `NocheMic`.
- Text on screen: `NocheCaption` (with its word popover), `NocheSheet`, `CourseText`.
- Containers: `NocheCard` (standard, highlight, dashed; a button when it has `onPress`) and `NocheChip` (not touchable).
- Rows: `NocheSectionLabel` and `NocheSwitchRow` (the whole row is one switch).
- Choice and progress: `NocheSegmented` (radio group or tab list, one sliding thumb) and `NocheProgressBar`.
- Chrome: `NocheTabBar` (five tabs, the raised Map disc, never mirrored) and `NocheScreen`, which takes `clearsTabBar` to leave 104 px at the bottom.

## Rules the code enforces

- **One orange per screen.** `NocheNextButton`, a `next` tag and a `ready` mic ask the screen's
  next-action store for it. The first claim wins; the others draw quiet and, in development, log
  once. The one exception is `NocheMapDisc`, which is always orange and claims nothing.
  Each `NocheScreen` and each `NocheSheet` is its own scope. A `highlight` `NocheCard` is an outline,
  not an action: it makes no claim on the next action and takes no orange from a next button. A
  `next` progress bar is the same, so a screen must not put both beside its one orange button.
- **Touch.** Every control is at least 48 by 48 CSS px. Each tappable caption word is a real 48 by 48 box of its own, so no two hit areas overlap.
- **Course text** (the language being learned) always carries `lang`, `dir` and `translate="no"`.
  Use `CourseText` or `courseAttributes`. Words from the course never live in `src/`.
- **Captions** are a centred, wrapping row. Words keep their natural width (at least 48), the real spaces stay in the text for copying, and the gap is each word's 3.5 px padding. A caption never takes a third row (the type steps
  down 28, 22, 18, 16, 14 and then scrolls inside two rows), and open a popover with the meaning.
  The replay button comes right after its word in the Tab order and nowhere else, and in a sheet Tab
  stays in the sheet.
- **Direction.** CSS uses logical properties only. The popover is placed with physical
  coordinates from script, because the word is where it is on screen. Pointing icons mirror in rtl.
- **Motion.** Every transition and animation is inside `prefers-reduced-motion: no-preference`.
  No `requestAnimationFrame`, no `.animate()`.
  The sheet's dialog clips and never scrolls, so the focus cannot cancel the slide.
- **A sheet that cannot be dismissed.** `dismissible={false}` removes the close button and makes Escape, the scrim and a drag do nothing, even Chrome's second Escape. Only the caller closes it, by setting `open` to false.
- **No red.** There is no error colour. A miss is an outline and a word.
- Accessible names are English; the course words are announced in their own language.

## Where the web differs from Flutter on purpose

- The focus ring is the text colour, not orange. A screen has one orange.
- Reduced motion is instant. Flutter shows a 140 ms fade instead.
- A sheet leaves at once. It slides in, but it does not slide out.
- The book covers, the bar chart, the dashes, the play bar and play disc, the lesson frame and the Town pieces live in the features that use them, not here.

## Fonts

`fonts/` holds the 16 subsetted TTFs used by the Flutter app, byte for byte, with their licences
(SIL Open Font License 1.1) and `manifest.json` (sha256 of each file). `test/fonts.test.ts` checks them.

## Gallery and tests

```sh
pnpm --filter @coqui/ui build     # builds dev/gallery into dist/
pnpm --filter @coqui/ui tokens    # regenerates src/tokens/tokens.css from the TypeScript tokens
pnpm --filter @coqui/ui test      # unit tests, and the layout test in headless Chrome
```

The layout test needs Chrome (`CHROME_PATH` to point at it). It is skipped with a message when
Chrome is missing, and fails instead when `CI` is set.
