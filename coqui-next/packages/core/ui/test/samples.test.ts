import { describe, expect, it } from "vitest";
import { arabicSample, spanishSample } from "../dev/gallery/samples.ts";
import type { Sample } from "../dev/gallery/samples.ts";

const meaningsOf = (sample: Sample, text: string): (string | undefined)[] => [
  ...new Set([...sample.caption, ...sample.twelve, ...sample.long].filter((word) => word.text === text).map((word) => word.meaning)),
];

describe.each([
  ["Spanish", spanishSample],
  ["Arabic", arabicSample],
])("the %s gallery sample", (_name, sample) => {
  it("gives every word of the 12-word and the long caption a meaning", () => {
    for (const word of [...sample.twelve, ...sample.long]) expect(word.meaning, word.text).toBeTruthy();
  });

  it("gives a word one meaning wherever it appears", () => {
    const meant = [...sample.caption, ...sample.twelve, ...sample.long].filter((word) => word.meaning !== undefined);
    for (const { text } of meant) expect(meaningsOf(sample, text).filter((meaning) => meaning !== undefined), text).toHaveLength(1);
  });
});

it.each([
  [spanishSample, "abuela", "grandmother"],
  [spanishSample, "puerta", "door"],
  [spanishSample, "mar", "sea"],
  [arabicSample, "جدتي", "my grandmother"],
  [arabicSample, "باب", "door"],
])("a sample word has its own meaning: %#", (sample, text, meaning) => {
  expect(meaningsOf(sample, text)).toEqual([meaning]);
});
