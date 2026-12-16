/** Easing curves, as CSS strings and as the four numbers of the cubic. */
export const nocheCurves = {
  enter: "cubic-bezier(0.2, 0, 0, 1)",
  travel: "cubic-bezier(0.4, 0, 0.2, 1)",
  exit: "cubic-bezier(0.4, 0, 1, 1)",
} as const;

export const nocheCubics = {
  enter: [0.2, 0, 0, 1],
  travel: [0.4, 0, 0.2, 1],
  exit: [0.4, 0, 1, 1],
} as const;

export interface NocheMotionData {
  /** Milliseconds. */
  readonly press: number;
  readonly pressBack: number;
  readonly quick: number;
  readonly move: number;
  readonly pageIn: number;
  readonly pageOut: number;
  readonly settle: number;
  readonly stagger: number;
  readonly nextDelay: number;
  readonly hop: number;
  readonly enter: string;
  readonly travel: string;
  readonly exit: string;
  /** CSS px. */
  readonly row: number;
  readonly tab: number;
  readonly page: number;
  readonly pressScale: number;
  readonly pressScaleDisc: number;
  readonly pressDim: number;
  /** Milliseconds. */
  readonly followAfter: number;
  readonly swapAfter: number;
  readonly rowsAfter: number;
  readonly lockHold: number;
  readonly loops: boolean;
  readonly reduced: boolean;
}

const quick = 140;
const waits = { followAfter: 60, swapAfter: 100, rowsAfter: 120, lockHold: 1400 } as const;
const curves = { ...nocheCurves } as const;

/**
 * The Flutter `NocheMotion` numbers. `reduced` keeps the Flutter values (a 140 ms fade), but the CSS
 * of this package puts every transition and animation inside `prefers-reduced-motion: no-preference`,
 * so on the web a reduced-motion learner gets every change at once and nothing loops.
 */
export const nocheMotion = {
  normal: {
    press: 90,
    pressBack: 140,
    quick,
    move: 220,
    pageIn: 320,
    pageOut: 200,
    settle: 480,
    stagger: 30,
    nextDelay: 80,
    hop: 200,
    ...curves,
    row: 8,
    tab: 16,
    page: 24,
    pressScale: 0.97,
    pressScaleDisc: 0.94,
    pressDim: 0.1,
    ...waits,
    loops: true,
    reduced: false,
  },
  reduced: {
    press: quick,
    pressBack: quick,
    quick,
    move: quick,
    pageIn: quick,
    pageOut: quick,
    settle: quick,
    stagger: 0,
    nextDelay: 0,
    hop: 0,
    ...curves,
    row: 0,
    tab: 0,
    page: 0,
    pressScale: 1,
    pressScaleDisc: 1,
    pressDim: 0.1,
    ...waits,
    loops: false,
    reduced: true,
  },
} as const satisfies Record<string, NocheMotionData>;

/** The live-loop periods of the mic, in milliseconds. */
export const nocheLoops = { thinkingCycle: 900, levelCycle: 640 } as const;
