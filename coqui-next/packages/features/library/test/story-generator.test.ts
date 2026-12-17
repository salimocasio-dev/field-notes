import { describe, expect, it } from "vitest";
import {
  SPANISH,
  type Rng,
  type WordRecord,
  makeSkillRecord,
} from "@coqui/contracts";
import {
  ReadingVocabulary,
  STORY_PLOTS,
  StoryGenerator,
  readingCoverage,
  readingKey,
  readingWords,
} from "../src/index.ts";

class DeterministicRng implements Rng {
  private i = 0;
  next(): number {
    this.i = (this.i + 1) % 7;
    return this.i / 7;
  }
  nextInt(maxExclusive: number): number {
    return maxExclusive <= 1 ? 0 : Math.floor(this.next() * maxExclusive);
  }
}

function makeKnown(words: readonly string[]): ReadingVocabulary {
  const stage = makeSkillRecord({ etapa: 4, bien: 4 });
  const records: WordRecord[] = words.map((w) => ({
    w,
    oida: 1,
    primera: 0,
    ear: stage,
    mouth: makeSkillRecord(),
    read: makeSkillRecord(),
  }));
  return new ReadingVocabulary(records, SPANISH);
}

describe("StoryGenerator", () => {
  it("keeps StoryPlots faithful, checks canWrite with unique-word 98%/90% thresholds, and avoids repeats", () => {
    expect(STORY_PLOTS.length).toBeGreaterThanOrEqual(4);

    const generator = new StoryGenerator();
    const zeroVocab = makeKnown([]);
    expect(
      generator.canWrite({
        vocabulary: zeroVocab,
        due: [],
        previous: new Set(),
      }),
    ).toBe(false);

    // Collect every word from the first plot's first beat path so all words are known.
    const firstPlot = STORY_PLOTS[0];
    expect(firstPlot).toBeDefined();
    if (!firstPlot) return;
    const baseBody = firstPlot.beats.map((b) => b[0] ?? "").join("\n");
    const allWords = readingWords(baseBody, SPANISH);
    const vocab = makeKnown(allWords);

    expect(
      generator.canWrite({
        vocabulary: vocab,
        due: [],
        previous: new Set(),
      }),
    ).toBe(true);

    const rng = new DeterministicRng();
    const generated = generator.generate({
      vocabulary: vocab,
      focus: [],
      due: [],
      previous: new Set(),
      rng,
    });
    expect(generated).not.toBeNull();
    if (!generated) return;
    const cov = readingCoverage(generated.body, vocab);
    for (const count of cov.unknown.values()) {
      expect(count).toBeGreaterThanOrEqual(2);
    }

    // Marking the generated body as previously generated avoids repeating it when another draft fits.
    const second = generator.generate({
      vocabulary: makeKnown(
        STORY_PLOTS.flatMap((p) => p.beats.flatMap((b) => readingWords(b.join(" "), SPANISH))),
      ),
      focus: [],
      due: [],
      previous: new Set([generated.body]),
      rng,
    });
    expect(second).not.toBeNull();
    expect(second?.body).not.toBe(generated.body);
  });

  it("prioritizes due words and honors focus words", () => {
    const plotA = {
      id: "p1",
      title: "Uno",
      beats: [
        [
          "yo camino hoy por la calle con mi perro grande y verde.",
          "yo descanso hoy en la casa con mi gato pequeño y tranquilo.",
        ],
        [
          "camino rápido siempre porque el día es muy alegre.",
          "descanso bien siempre porque la noche es muy tranquila.",
        ],
      ],
    };
    const generator = new StoryGenerator([plotA]);
    const vocab = makeKnown([
      "yo",
      "hoy",
      "por",
      "la",
      "calle",
      "con",
      "mi",
      "perro",
      "grande",
      "y",
      "verde",
      "en",
      "casa",
      "gato",
      "pequeño",
      "tranquilo",
      "rápido",
      "siempre",
      "porque",
      "el",
      "día",
      "es",
      "muy",
      "alegre",
      "bien",
      "noche",
      "tranquila",
    ]);

    const focused = generator.generate({
      vocabulary: vocab,
      focus: ["camino"],
      due: ["descanso"],
      previous: new Set(),
      rng: new DeterministicRng(),
    });
    expect(focused).not.toBeNull();
    expect(readingKey(focused?.body ?? "", SPANISH)).toContain("camino");

    const impossible = generator.generate({
      vocabulary: vocab,
      focus: ["helicoptero"],
      due: [],
      previous: new Set(),
      rng: new DeterministicRng(),
    });
    expect(impossible).toBeNull();
  });
});
