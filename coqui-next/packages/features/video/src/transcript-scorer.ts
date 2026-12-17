import { parseSubtitles } from './transcripts/cue-parser.ts';

/** How one transcript reads for one learner. */
export interface ComprehensionScore {
  /** Every word in the transcript, repeats counted. */
  readonly totalTokens: number;
  /** How many of them the learner knows. */
  readonly knownTokens: number;
  /** Sentences with exactly one new word (no progress record at all). */
  readonly iPlusOneSentences: number;
  /** Share of known words, 0 to 100. An empty transcript is 0. */
  readonly knownPercent: number;
  /** The 95 to 98 per cent band that reads as comprehensible input. */
  readonly inSweetSpot: boolean;
  /** How far the score is from the sweet spot; 0 inside it. */
  readonly distanceFromSweetSpot: number;
}

export function buildComprehensionScore(
  totalTokens: number,
  knownTokens: number,
  iPlusOneSentences: number,
): ComprehensionScore {
  const knownPercent = totalTokens === 0 ? 0 : (knownTokens * 100) / totalTokens;
  const inSweetSpot = knownPercent >= 95 && knownPercent <= 98;
  const distanceFromSweetSpot =
    knownPercent < 95 ? 95 - knownPercent : knownPercent > 98 ? knownPercent - 98 : 0;
  return {
    totalTokens,
    knownTokens,
    iPlusOneSentences,
    knownPercent,
    inSweetSpot,
    distanceFromSweetSpot,
  };
}

const SENTENCE_BREAK = /[.!?¿¡؟…\n\r]+/;
const SPACE = /\s+/;

export interface TranscriptScorerOptions {
  readonly normalize: (value: string | null) => string;
  readonly knownWords: Iterable<string>;
  readonly seenWords?: Iterable<string> | undefined;
}

/** Scores a transcript against the words a learner knows. */
export class TranscriptScorer {
  private readonly normalize: (value: string | null) => string;
  private readonly known: Set<string>;
  private readonly seen: Set<string>;

  constructor(options: TranscriptScorerOptions) {
    this.normalize = options.normalize;
    this.known = TranscriptScorer.keys(options.knownWords, options.normalize);
    this.seen = new Set(this.known);
    if (options.seenWords !== undefined) {
      for (const key of TranscriptScorer.keys(options.seenWords, options.normalize)) {
        this.seen.add(key);
      }
    }
  }

  private static keys(
    words: Iterable<string>,
    normalize: (value: string | null) => string,
  ): Set<string> {
    const out = new Set<string>();
    for (const word of words) {
      const key = normalize(word).trim();
      if (key !== '') out.add(key);
    }
    return out;
  }

  /**
   * Scores a `.vtt` or `.srt` subtitle track by parsing its cues first so
   * headers, cue ids, and timestamps never count as words. Falls back to
   * `score` when `raw` has no timed cues.
   */
  scoreSubtitles(raw: string): ComprehensionScore {
    const cues = parseSubtitles(raw);
    if (cues.length > 0) {
      return this.score(cues.map((cue) => cue.text).join('\n'));
    }
    return this.score(raw);
  }

  score(transcript: string): ComprehensionScore {
    let total = 0;
    let known = 0;
    let iPlusOne = 0;
    for (const sentence of transcript.split(SENTENCE_BREAK)) {
      const tokens = this.normalize(sentence)
        .split(SPACE)
        .filter((token) => token !== '');
      if (tokens.length === 0) continue;
      total += tokens.length;
      for (const token of tokens) {
        if (this.known.has(token)) known += 1;
      }
      let unseenCount = 0;
      for (const token of tokens) {
        if (!this.seen.has(token)) unseenCount += 1;
      }
      if (unseenCount === 1) iPlusOne += 1;
    }
    return buildComprehensionScore(total, known, iPlusOne);
  }
}
