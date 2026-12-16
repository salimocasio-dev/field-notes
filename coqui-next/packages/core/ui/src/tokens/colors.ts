/** Book cover palette pair. */
export interface NocheCoverColors {
  readonly spine: string;
  readonly face: string;
  readonly mark: string;
}

/**
 * Noche colour tokens, same names as the Flutter `NocheColors`. There is no red here on purpose,
 * and `next` (orange) is for the one next action, plus the Map disc.
 */
export const nocheColors = {
  ground: "#0C1926",
  panel: "#152A3D",
  chip: "#213D57",
  line: "#33506B",
  bar: "#4A6C8C",
  text: "#EEF3F7",
  label: "#A7B8C8",
  dimLine: "#8FA2B5",

  lessonGround: "#12171D",
  lessonLine: "#37424D",
  lessonBorder: "#4A5663",
  lessonLabel: "#8C99A6",
  lessonPanel: "#1B232C",
  litSentence: "#24313F",

  onAccent: "#14110F",
  next: "#E69F00",
  callHalo: "#3D2E0F",
  listening: "#56B4E9",
  listeningSoft: "#1D3A52",
  other: "#CC79A7",
  otherSoft: "#3A2433",
  right: "#009E73",
  micResting: "#28323C",
  // The Flutter token is ARGB 0xB80C1926, which is 72% of the ground colour.
  scrim: "rgb(12 25 38 / 0.72)",

  sepiaPage: "#F2E8D5",
  sepiaText: "#2E2519",
  sepiaLabel: "#6B5B45",
  sepiaRule: "#B9A682",
  dayPage: "#FAF8F3",
  dayText: "#1B1B1B",
  nightText: "#D8DEE4",
  dayLabel: "#5C5C5C",
  dayRule: "#C9C4B8",
  dayLit: "#E9E4D8",
  sepiaLit: "#E4D6BA",
} as const;

export const nocheCoverColors = {
  coverPlum: { spine: "#6B4059", face: "#3A2433", mark: "#CC79A7" },
  coverBlue: { spine: "#4A6C8C", face: "#213D57", mark: "#E69F00" },
} as const satisfies Record<string, NocheCoverColors>;

export type NocheColorName = keyof typeof nocheColors;
export type NocheCoverName = keyof typeof nocheCoverColors;
