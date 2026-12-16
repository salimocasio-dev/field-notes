/** One shape of an icon: SVG path data, stroked, filled, or both. */
export interface NocheIconShape {
  readonly d: string;
  readonly fill: boolean;
  readonly stroke: boolean;
}

/** An icon on a square viewBox, drawn with round caps and joins. */
export interface NocheIconData {
  readonly shapes: readonly NocheIconShape[];
  readonly strokeWidth: number;
  readonly viewBox: number;
  /** Mirrors in right-to-left text, like the back chevron. */
  readonly matchTextDirection: boolean;
}

/** A `<rect x y width height rx>` as path data. */
export function svgRect(x: number, y: number, w: number, h: number, r: number): string {
  const x2 = x + w;
  const y2 = y + h;
  return (
    `M${String(x + r)} ${String(y)}H${String(x2 - r)}A${String(r)} ${String(r)} 0 0 1 ${String(x2)} ${String(y + r)}` +
    `V${String(y2 - r)}A${String(r)} ${String(r)} 0 0 1 ${String(x2 - r)} ${String(y2)}H${String(x + r)}` +
    `A${String(r)} ${String(r)} 0 0 1 ${String(x)} ${String(y2 - r)}V${String(y + r)}` +
    `A${String(r)} ${String(r)} 0 0 1 ${String(x + r)} ${String(y)}Z`
  );
}

/** A `<circle cx cy r>` as path data. */
export function svgCircle(cx: number, cy: number, r: number): string {
  return (
    `M${String(cx - r)} ${String(cy)}A${String(r)} ${String(r)} 0 1 0 ${String(cx + r)} ${String(cy)}` +
    `A${String(r)} ${String(r)} 0 1 0 ${String(cx - r)} ${String(cy)}Z`
  );
}

const stroked = (d: string): NocheIconShape => ({ d, fill: false, stroke: true });
const filled = (d: string): NocheIconShape => ({ d, fill: true, stroke: false });
const both = (d: string): NocheIconShape => ({ d, fill: true, stroke: true });

function icon(shapes: readonly NocheIconShape[], strokeWidth: number, matchTextDirection = false): NocheIconData {
  return { shapes, strokeWidth, viewBox: 24, matchTextDirection };
}

/** Every icon of the Noche boards, with the path data of the Flutter `NocheIcons`. */
export const nocheIcons = {
  library: icon([stroked("M4 5a2 2 0 0 1 2-2h13v16H6a2 2 0 0 0-2 2z"), stroked("M4 19V5")], 2),
  words: icon([stroked(svgRect(7, 4, 13, 16, 2)), stroked("M4 7v12a2 2 0 0 0 2 2h10")], 2),
  map: icon([stroked("M9 4 3 6v14l6-2 6 2 6-2V4l-6 2-6-2z"), stroked("M9 4v14M15 6v14")], 2.2),
  mic: icon([stroked(svgRect(9, 3, 6, 11, 3)), stroked("M5 11a7 7 0 0 0 14 0M12 18v3")], 2),
  me: icon([stroked(svgCircle(12, 8, 4)), stroked("M4 21a8 8 0 0 1 16 0")], 2),
  close: icon([stroked("M6 6l12 12M18 6 6 18")], 2.5),
  back: icon([stroked("M15 5l-7 7 7 7")], 2.5, true),
  chevronDown: icon([stroked("M6 9l6 6 6-6")], 2.5),
  chevronUp: icon([stroked("M6 15l6-6 6 6")], 2.5),
  flame: icon([stroked("M12 3c1 3 5 5 5 10a5 5 0 0 1-10 0c0-2 1-3 2-4 0 2 1 3 2 3 0-3-1-5 1-9z")], 2),
  play: icon([filled("M8 4v16l12-8z")], 0),
  videoPlay: icon([filled("M9 5v14l11-7z")], 0),
  pause: icon([filled("M7 5h4v14H7zM13 5h4v14h-4z")], 0),
  lock: icon([stroked(svgRect(5, 11, 14, 9, 2)), stroked("M8 11V8a4 4 0 0 1 8 0v3")], 2),
  check: icon([stroked("M4 12l6 6L20 6")], 3.5),
  plus: icon([stroked("M12 5v14M5 12h14")], 2.5),
  replay: icon([stroked("M4 12a8 8 0 1 0 3-6.2"), stroked("M4 4v5h5")], 2),
  sentenceAgain: icon([stroked("M4.5 12a7.5 7.5 0 1 0 2.6-5.7"), stroked("M4 4.5v4.6h4.6")], 2.2),
  chapters: icon([stroked("M9 6h11M9 12h11M9 18h11M4.5 6h.01M4.5 12h.01M4.5 18h.01")], 2.2),
  lineSpacingTight: icon([stroked("M5 8h14M5 12h14M5 16h14")], 2),
  lineSpacingNormal: icon([stroked("M5 6h14M5 12h14M5 18h14")], 2),
  lineSpacingLoose: icon([stroked("M5 4h14M5 12h14M5 20h14")], 2),
  speaker: icon([stroked("M4 9.5v5h3.5L12 18V6L7.5 9.5z"), stroked("M15.5 9a4.2 4.2 0 0 1 0 6M18.2 6.5a8 8 0 0 1 0 11")], 2.2),
  clock: icon([stroked(svgCircle(12, 12, 9)), stroked("M12 7v5l3 2")], 2.4),
  clipboard: icon(
    [
      stroked(svgRect(8, 3, 8, 4, 1)),
      stroked("M8 5H6a1 1 0 0 0-1 1v14a1 1 0 0 0 1 1h12a1 1 0 0 0 1-1V6a1 1 0 0 0-1-1h-2M9 12h6M9 16h4"),
    ],
    2,
  ),
  link: icon([stroked("M10 14a4 4 0 0 0 5.7 0l3-3a4 4 0 0 0-5.7-5.7l-1 1"), stroked("M14 10a4 4 0 0 0-5.7 0l-3 3a4 4 0 0 0 5.7 5.7l1-1")], 2),
  video: icon([stroked(svgRect(3, 5, 18, 14, 3)), both("M10 9.5v5l4.5-2.5z")], 2),
  search: icon([stroked(svgCircle(11, 11, 7)), stroked("M16.5 16.5 21 21")], 2.2),
  share: icon([stroked("M12 15V4M8 8l4-4 4 4"), stroked("M5 12v7a1 1 0 0 0 1 1h12a1 1 0 0 0 1-1v-7")], 2),
  externalLink: icon([stroked("M8 16 18 6M10 6h8v8")], 2.4),
  loop: icon([stroked("M17 3l3 3-3 3"), stroked("M4 11V9a3 3 0 0 1 3-3h13M7 21l-3-3 3-3"), stroked("M20 13v2a3 3 0 0 1-3 3H4")], 2.2),
  bookmark: icon([both("M6 4h12v16l-6-4-6 4z")], 2.2),
  headphones: icon([stroked("M4 14v-2a8 8 0 0 1 16 0v2"), stroked(svgRect(3, 14, 4, 6, 1.5)), stroked(svgRect(17, 14, 4, 6, 1.5))], 2),
} as const satisfies Record<string, NocheIconData>;

/** Material's pointing hand, filled. The Town's touch sign uses it; it is not a board icon. */
export const nocheTouchApp: NocheIconData = icon(
  [
    filled(
      "M9 11.24V7.5C9 6.12 10.12 5 11.5 5C12.88 5 14 6.12 14 7.5v3.74c1.21-.81 2-2.18 2-3.74" +
        "C16 5.01 13.99 3 11.5 3C9.01 3 7 5.01 7 7.5c0 1.56.79 2.93 2 3.74z" +
        "m9.84 4.63l-4.54-2.26c-.17-.07-.35-.11-.54-.11H13v-6c0-.83-.67-1.5-1.5-1.5" +
        "C10.67 6 10 6.67 10 7.5v10.74l-3.43-.72c-.08-.01-.15-.03-.24-.03-.31 0-.59.13-.79.33l-.79.8" +
        " 4.94 4.94c.27.27.65.44 1.06.44h6.79c.75 0 1.33-.55 1.44-1.28l.75-5.27c.01-.07.02-.14.02-.2" +
        " 0-.62-.38-1.16-.91-1.38z",
    ),
  ],
  0,
);

export type NocheIconName = keyof typeof nocheIcons;
