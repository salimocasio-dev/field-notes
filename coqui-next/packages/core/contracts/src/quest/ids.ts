// Quest Factory: the shared id format and the issue formatter for agent self-repair.
// Quest files import `zod` (the only bare import in this package); see test/purity.test.ts.
import { z } from 'zod';

export const WORLD_ID_MAX_LENGTH = 128;

// U+0000 to U+001F and U+007F.
function hasControlCharacter(text: string): boolean {
  for (let index = 0; index < text.length; index += 1) {
    const code = text.charCodeAt(index);
    if (code <= 0x1f || code === 0x7f) return true;
  }
  return false;
}

// An id is a non-empty string of at most 128 characters, with no whitespace at either end and
// no control characters. There is deliberately no lowercase or ASCII rule: a vocabulary id may
// be a Spanish word key.
export const WorldIdFormatSchema = z
  .string()
  .min(1)
  .max(WORLD_ID_MAX_LENGTH)
  .refine((id) => id === id.trim(), 'must not start or end with whitespace')
  .refine((id) => !hasControlCharacter(id), 'must not contain control characters');

// One line per issue, "<path joined by '.'>: <message>", for a model to repair its reply.
export function describeIssues(error: z.ZodError): string[] {
  return error.issues.map((issue) => {
    const path = issue.path.length === 0 ? '(root)' : issue.path.map(String).join('.');
    return `${path}: ${issue.message}`;
  });
}
