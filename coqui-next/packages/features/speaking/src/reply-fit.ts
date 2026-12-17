import {
  courseLanguage,
  normalizeForLanguage,
  type CourseCatalog,
  type Language,
} from '@coqui/contracts';
import { dartTrim } from './call-text.ts';

/** Cached adapter supporting both typed `RepasoCatalog` (`word(w).say[].forms`) and raw `repaso` JSON. */
export interface RepasoVocabularySource {
  hasWord(word: string): boolean;
  formsFor(word: string): readonly string[];
}

interface TypedRepasoSay {
  readonly forms?: readonly unknown[];
}

interface TypedRepasoWord {
  readonly say?: readonly TypedRepasoSay[];
}

interface TypedRepasoData {
  word(w: string): TypedRepasoWord | null | undefined;
}

function isRecord(value: unknown): value is Readonly<Record<string, unknown>> {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}

function extractStringArray(value: unknown): readonly string[] {
  if (!Array.isArray(value)) return [];
  const out: string[] = [];
  for (const item of value) {
    if (typeof item === 'string') out.push(item);
  }
  return out;
}

function buildRepasoSource(course: CourseCatalog): RepasoVocabularySource | null {
  const repaso: unknown = Reflect.get(course, 'repaso');
  if (!isRecord(repaso)) return null;

  const wordLookup = repaso['word'];
  if (typeof wordLookup === 'function') {
    const typed = repaso as unknown as TypedRepasoData;
    return {
      hasWord(word: string): boolean {
        return typed.word(word) != null;
      },
      formsFor(word: string): readonly string[] {
        const entry = typed.word(word);
        if (entry == null || !Array.isArray(entry.say)) return [];
        const forms: string[] = [];
        for (const line of entry.say) {
          if (isRecord(line)) {
            forms.push(...extractStringArray(line['forms']));
          }
        }
        return forms;
      },
    };
  }

  const palabras = repaso['palabras'];
  if (Array.isArray(palabras)) {
    const formsByWord = new Map<string, readonly string[]>();
    for (const rawEntry of palabras) {
      if (!isRecord(rawEntry)) continue;
      const word = rawEntry['w'];
      if (typeof word !== 'string' || word === '') continue;
      const dilo = rawEntry['dilo'];
      const forms: string[] = [];
      if (Array.isArray(dilo)) {
        for (const line of dilo) {
          if (!isRecord(line)) continue;
          forms.push(...extractStringArray(line['formas']));
        }
      }
      formsByWord.set(word, forms);
    }
    return {
      hasWord(word: string): boolean {
        return formsByWord.has(word);
      },
      formsFor(word: string): readonly string[] {
        return formsByWord.get(word) ?? [];
      },
    };
  }

  return null;
}

const repasoCache = new WeakMap<CourseCatalog, RepasoVocabularySource | null>();

/** Returns cached repaso form lookups for `course`, or `null` when unavailable. */
export function getRepasoVocabularySource(course: CourseCatalog): RepasoVocabularySource | null {
  if (repasoCache.has(course)) {
    return repasoCache.get(course) ?? null;
  }
  const source = buildRepasoSource(course);
  repasoCache.set(course, source);
  return source;
}

const QUESTION_MARK_PATTERN = /[?¿؟？]/;
const QUESTION_END_PATTERN = /[?؟？]$/;
const SENTENCE_SPLIT_PATTERN = /[¿.!?؟。！？]/;

/**
 * Matches only the active call's verified vocabulary and its authored Dilo forms (`reply_fit.dart`).
 */
export class ReplyFit {
  readonly #language: Language;
  readonly #forms = new Map<string, readonly string[]>();

  constructor(course: CourseCatalog, targets: Iterable<string>) {
    this.#language = courseLanguage(course);
    const repaso = getRepasoVocabularySource(course);
    for (const word of targets) {
      const normalized = new Set<string>();
      const base = normalizeForLanguage(this.#language, word);
      if (dartTrim(base) !== '') normalized.add(base);
      if (repaso !== null) {
        for (const form of repaso.formsFor(word)) {
          const normForm = normalizeForLanguage(this.#language, form);
          if (dartTrim(normForm) !== '') normalized.add(normForm);
        }
      }
      this.#forms.set(word, [...normalized]);
    }
  }

  heard(text: string): readonly string[] {
    const normalized = normalizeForLanguage(this.#language, text);
    const matches: string[] = [];
    for (const [word, forms] of this.#forms) {
      if (forms.some((form) => normalized.includes(form))) {
        matches.push(word);
      }
    }
    return matches;
  }

  /**
   * Limits credit to the final question in `line` and the subset of its words
   * the learner actually produced independently in `reply`.
   */
  answeredWords(line: string, reply: string): readonly string[] {
    const prompt = dartTrim(line);
    if (!QUESTION_END_PATTERN.test(prompt) || QUESTION_MARK_PATTERN.test(reply)) {
      return [];
    }
    const answer = normalizeForLanguage(this.#language, reply);
    if (dartTrim(answer) === '' || normalizeForLanguage(this.#language, line).includes(answer)) {
      return [];
    }
    const parts = prompt.slice(0, -1).split(SENTENCE_SPLIT_PATTERN);
    const question = parts.at(-1) ?? '';
    return this.heard(question).filter((word) => {
      const forms = this.#forms.get(word);
      return forms !== undefined && forms.some((form) => answer.includes(form));
    });
  }
}
