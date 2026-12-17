import type { Rng } from "@coqui/contracts";
import {
  MAX_STORY_NEW_WORDS,
  type ReadingVocabulary,
  meetsReadingCoverage,
  readingCoverage,
  readingKey,
  readingLines,
} from "./reading.ts";
import { STORY_PLOTS, type StoryPlot } from "./story-plots.ts";

export interface StoryDraft {
  readonly title: string;
  readonly body: string;
}

export interface StoryGenerateOptions {
  readonly vocabulary: ReadingVocabulary;
  readonly focus: readonly string[];
  readonly due: Iterable<string>;
  readonly previous: ReadonlySet<string>;
  readonly rng: Rng;
}

export interface StoryCanWriteOptions {
  readonly vocabulary: ReadingVocabulary;
  readonly due: Iterable<string>;
  readonly previous: ReadonlySet<string>;
}

export class StoryGenerator {
  constructor(readonly plots: readonly StoryPlot[] = STORY_PLOTS) {}

  static load(): Promise<StoryGenerator> {
    return Promise.resolve(new StoryGenerator(STORY_PLOTS));
  }

  static fromJson(json: { readonly plots: readonly StoryPlot[] }): StoryGenerator {
    return new StoryGenerator(json.plots);
  }

  private *drafts(): Iterable<StoryDraft> {
    for (const plot of this.plots) {
      for (const lines of this.combine(plot.beats, 0)) {
        yield { title: plot.title, body: lines.join("\n") };
      }
    }
  }

  private *combine(
    beats: readonly (readonly string[])[],
    index: number,
  ): Iterable<string[]> {
    if (index === beats.length) {
      yield [];
      return;
    }
    const beat = beats[index];
    if (beat === undefined) return;
    for (const option of beat) {
      for (const tail of this.combine(beats, index + 1)) {
        yield [option, ...tail];
      }
    }
  }

  private eligibleUnknown(
    draft: StoryDraft,
    vocabulary: ReadingVocabulary,
    previous: ReadonlySet<string>,
  ): ReadonlyMap<string, number> | null {
    if (previous.has(draft.body)) return null;
    const cov = readingCoverage(draft.body, vocabulary);
    const unknown = cov.unknown;
    if (!meetsReadingCoverage(cov) || unknown.size > MAX_STORY_NEW_WORDS) {
      return null;
    }
    for (const count of unknown.values()) {
      if (count < 2) return null;
    }
    return unknown;
  }

  canWrite(options: StoryCanWriteOptions): boolean {
    for (const draft of this.drafts()) {
      if (this.eligibleUnknown(draft, options.vocabulary, options.previous) !== null) {
        return true;
      }
    }
    return false;
  }

  generate(options: StoryGenerateOptions): StoryDraft | null {
    const language = options.vocabulary.language;
    const targets = new Set(
      options.focus
        .map((word) => readingKey(word, language))
        .filter((word) => word.length > 0),
    );
    const review = new Set(
      [...options.due]
        .map((word) => readingKey(word, language))
        .filter((word) => word.length > 0),
    );
    const best: StoryDraft[] = [];
    let bestScore: { readonly review: number; readonly newWords: number } | null = null;

    for (const draft of this.drafts()) {
      const unknown = this.eligibleUnknown(draft, options.vocabulary, options.previous);
      if (unknown === null) continue;

      const searchable = readingLines(draft.body).map(
        (line) => ` ${readingKey(line, language)} `,
      );
      const includes = (word: string): boolean =>
        searchable.some((line) => line.includes(` ${word} `));
      let allTargetsIncluded = true;
      for (const target of targets) {
        if (!includes(target)) {
          allTargetsIncluded = false;
          break;
        }
      }
      if (!allTargetsIncluded) continue;

      let reviewCount = 0;
      for (const r of review) {
        if (includes(r)) reviewCount += 1;
      }
      const score = { review: reviewCount, newWords: unknown.size };
      const old = bestScore;
      const higher =
        old === null ||
        score.review > old.review ||
        (score.review === old.review && score.newWords > old.newWords);
      if (higher) {
        best.length = 0;
        bestScore = score;
      }
      if (
        higher ||
        (score.review === old.review && score.newWords === old.newWords)
      ) {
        best.push(draft);
      }
    }

    if (best.length === 0) return null;
    const idx = Math.min(
      best.length - 1,
      Math.max(0, Math.floor(options.rng.next() * best.length)),
    );
    return best[idx] ?? null;
  }

  writeStory(options: StoryGenerateOptions): Promise<StoryDraft | null> {
    return Promise.resolve(this.generate(options));
  }
}
