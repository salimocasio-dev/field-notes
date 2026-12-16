/** Accessibility label roles. Labels are English; a course can supply its own words per role. */
export const nocheA11y = {
  close: "close",
  hearAgain: "hearAgain",
  mic: "mic",
  micReady: "micReady",
  micListening: "micListening",
  micThinking: "micThinking",
  micTheySpeak: "micTheySpeak",
  micRight: "micRight",
  micNotYet: "micNotYet",
  captions: "captions",
  back: "back",
  textAndPage: "textAndPage",
  closeTextAndPage: "closeTextAndPage",
  chapters: "chapters",
  sentenceAgain: "sentenceAgain",
  listen: "listen",
  pause: "pause",
  speed: "speed",
  partProgress: "partProgress",
  pageProgress: "pageProgress",
  minutesRemaining: "minutesRemaining",
  smallerText: "smallerText",
  largerText: "largerText",
  font: "font",
  lineSpacing: "lineSpacing",
  pageColour: "pageColour",
  lineSpacingTight: "lineSpacingTight",
  lineSpacingNormal: "lineSpacingNormal",
  lineSpacingLoose: "lineSpacingLoose",
  pageNight: "pageNight",
  pageSepia: "pageSepia",
  pageDay: "pageDay",
  closeSheet: "closeSheet",
  tabs: "tabs",
  locked: "locked",
  playAgain: "playAgain",
} as const;

export type NocheA11yRole = keyof typeof nocheA11y;

/** The English label of every role. `{name}` marks a place for a value. */
export const nocheA11yEnglish: Readonly<Record<NocheA11yRole, string>> = {
  close: "Close story",
  hearAgain: "Hear again",
  mic: "Microphone",
  micReady: "Microphone, ready",
  micListening: "Microphone, listening",
  micThinking: "Microphone, thinking",
  micTheySpeak: "Microphone, they speak",
  micRight: "Microphone, heard right",
  micNotYet: "Microphone, not yet",
  captions: "Text on screen",
  back: "Back to library",
  textAndPage: "Text and page",
  closeTextAndPage: "Close text and page",
  chapters: "Chapters",
  sentenceAgain: "Repeat sentence",
  listen: "Listen",
  pause: "Pause",
  speed: "Speed",
  partProgress: "Part {current} of {total}",
  pageProgress: "Page {current} of {total}",
  minutesRemaining: "{minutes} min remaining in chapter",
  smallerText: "Smaller text",
  largerText: "Larger text",
  font: "Font",
  lineSpacing: "Line spacing",
  pageColour: "Page colour",
  lineSpacingTight: "Tight",
  lineSpacingNormal: "Normal",
  lineSpacingLoose: "Loose",
  pageNight: "Night",
  pageSepia: "Sepia",
  pageDay: "Day",
  closeSheet: "Close",
  tabs: "Tabs",
  locked: "Locked",
  playAgain: "Play again",
};

export interface A11yLabelOptions {
  /** The course's own words by role. Used only when `inCourseLanguage` is true. */
  readonly courseWords?: Readonly<Partial<Record<string, string>>>;
  /** Off by default: labels stay English. */
  readonly inCourseLanguage?: boolean;
  /** Values for `{name}` places. */
  readonly args?: Readonly<Record<string, string>>;
}

/** The label for a role: the course's word when asked for and present, else English. */
export function a11yLabel(role: NocheA11yRole, options: A11yLabelOptions = {}): string {
  const { courseWords, inCourseLanguage = false, args } = options;
  const own = inCourseLanguage ? courseWords?.[role] : undefined;
  let text = own !== undefined && own !== "" ? own : nocheA11yEnglish[role];
  if (args) {
    for (const [key, value] of Object.entries(args)) text = text.replaceAll(`{${key}}`, value);
  }
  return text;
}
