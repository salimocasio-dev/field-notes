import { z } from 'zod';
import { glossarySchema, type ValidatedPack } from './pack.ts';

export const rubricVersion = 1;
export const rubricNames = ['clarity', 'spanish-naturalness', 'learning'] as const;
export const lineSchema = z.strictObject({
  path: z.array(z.union([z.string(), z.int()])),
  text: z.string(),
  vocabIds: z.array(z.string()),
  glossary: glossarySchema,
});
export type LineCase = z.infer<typeof lineSchema>;
export const rubricFindingSchema = z.strictObject({
  rule: z.enum(rubricNames), message: z.string().min(1),
});
export type RubricFinding = z.infer<typeof rubricFindingSchema>;

export function questLines(pack: ValidatedPack): LineCase[] {
  return pack.quest.steps.flatMap(({ lines }, i) => lines.map(({ text, vocabIds }, j) => ({
    path: ['steps', i, 'lines', j, 'text'], text, vocabIds, glossary: pack.qa.glossary,
  })));
}

export function words(value: string) {
  return value.toLocaleLowerCase('es').normalize('NFC').match(/\p{L}+/gu) ?? [];
}

function naturalness(text: string, tokens: readonly string[]) {
  // Narrow textual checks with actionable repairs. Lexical frequency is handled by QF03.
  if (tokens.some((word, i) => i > 0 && word === tokens[i - 1])) return 'Remove the adjacent repeated word.';
  if (/\b(?:the|with|this|please|click|refrigerator|stove)\b/iu.test(text)) {
    return 'Replace the English instruction or gloss with a Spanish line.';
  }
  for (const [opening, closing] of [['¿', '?'], ['¡', '!']] as const) {
    let open = false;
    for (const character of text) {
      if (character === opening) {
        if (open) return `Close the prior ${opening} phrase before opening another.`;
        open = true;
      }
      if (character === closing) {
        if (!open) return `Open the phrase with ${opening} before using ${closing}.`;
        open = false;
      }
    }
    if (open) return `Close the phrase with ${closing}.`;
  }
  return undefined;
}

export function scoreLine({ text, vocabIds, glossary }: LineCase): RubricFinding[] {
  const findings: RubricFinding[] = [];
  const tokens = words(text);
  const sentences = text.split(/[.!?…]+/u).map(words).filter((sentence) => sentence.length > 0);
  if (tokens.length < 2 || !/[.!?…]$/u.test(text.trim()) ||
    sentences.some((sentence) => sentence.length > 18) || /[\r\n<>]|\{\{|\[TODO\]/iu.test(text)) {
    findings.push({ rule: 'clarity', message: 'Use complete, punctuated sentences of at most 18 words and remove authoring placeholders.' });
  }
  const unnatural = naturalness(text, tokens);
  if (unnatural) findings.push({ rule: 'spanish-naturalness', message: unnatural });
  const normalized = ` ${tokens.join(' ')} `;
  for (const id of vocabIds) {
    const entry = glossary[id];
    if (!entry || !normalized.includes(` ${words(entry.word).join(' ')} `)) {
      findings.push({ rule: 'learning', message: `Use the tagged glossary word ${id} in the Spanish line.` });
    }
  }
  if (vocabIds.length > 2) {
    findings.push({ rule: 'learning', message: 'Focus this beginner line on at most two tagged words.' });
  }
  return findings;
}
