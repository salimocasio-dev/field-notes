import { describe, expect, it } from "vitest";
import { a11yLabel, nocheA11y, nocheA11yEnglish } from "../src/a11y/labels.ts";

describe("accessibility labels", () => {
  it("has an English label for every role", () => {
    for (const role of Object.values(nocheA11y)) expect(nocheA11yEnglish[role].length, role).toBeGreaterThan(0);
    expect(Object.keys(nocheA11yEnglish).sort()).toEqual(Object.keys(nocheA11y).sort());
  });

  it("matches the Flutter table", () => {
    expect(nocheA11yEnglish).toMatchObject({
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
    });
  });

  it("fills placeholders", () => {
    expect(a11yLabel("partProgress", { args: { current: "2", total: "9" } })).toBe("Part 2 of 9");
    expect(a11yLabel("pageProgress", { args: { current: "1", total: "30" } })).toBe("Page 1 of 30");
    expect(a11yLabel("minutesRemaining", { args: { minutes: "4" } })).toBe("4 min remaining in chapter");
  });

  it("stays English unless asked, and falls back to English", () => {
    const courseWords = { close: "cerrar", mic: "" };
    expect(a11yLabel("close", { courseWords })).toBe("Close story");
    expect(a11yLabel("close", { courseWords, inCourseLanguage: true })).toBe("cerrar");
    expect(a11yLabel("mic", { courseWords, inCourseLanguage: true })).toBe("Microphone");
    expect(a11yLabel("listen", { courseWords, inCourseLanguage: true })).toBe("Listen");
  });

  it("keeps no state between calls", () => {
    a11yLabel("close", { courseWords: { close: "x" }, inCourseLanguage: true });
    expect(a11yLabel("close")).toBe("Close story");
  });
});
