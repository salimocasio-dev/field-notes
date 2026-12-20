import { type Language, languageTokens } from "@coqui/contracts";
import { estimateBookPagesFromText, makePreviewReadingText } from "../reader-pagination.ts";
import type { ReadingChapter } from "../reading.ts";
import { LibraryWording } from "../wording.ts";
import { ImportFailure, type PlainTextDocumentAst } from "./document-ast.ts";
import { parsePastedToAst } from "./text-parser.ts";

const LEXICAL_LETTER_RE = /\p{L}/u;

export interface ParsedBook {
  readonly title: string;
  readonly author?: string | null | undefined;
  readonly paragraphs: readonly string[];
  readonly body: string;
  readonly chapters?: readonly ReadingChapter[] | null | undefined;
  readonly format: string;
  readonly byteSize: number;
  readonly estimatedPages: number;
  readonly skippedScannedPages: number;
}

export function astToParsedBook(
  ast: PlainTextDocumentAst,
  language: Language,
): ParsedBook {
  const readingChapters: ReadingChapter[] = [];
  const flatParagraphs: string[] = [];

  for (const ch of ast.chapters) {
    const paragraphs: string[] = [];
    for (const block of ch.blocks) {
      const trimmed = block.text.trim();
      if (trimmed.length > 0) {
        paragraphs.push(trimmed);
        flatParagraphs.push(trimmed);
      }
    }
    if (paragraphs.length > 0) {
      readingChapters.push({
        label: ch.label ?? null,
        title: ch.title,
        paragraphs,
      });
    }
  }

  const hasLexicalToken = flatParagraphs.some((paragraph) =>
    languageTokens(language, paragraph).some((token) => LEXICAL_LETTER_RE.test(token.text)),
  );
  if (!hasLexicalToken) {
    throw new ImportFailure(LibraryWording.errorEmptyText);
  }

  const chapters = readingChapters.length > 1 ? readingChapters : null;
  const body = flatParagraphs.join("\n\n");
  const estimatedPages = estimateBookPagesFromText(
    makePreviewReadingText(ast.title, body, chapters, ast.author),
    language,
  );

  return {
    title: ast.title,
    author: ast.author ?? null,
    paragraphs: flatParagraphs,
    body,
    chapters,
    format: ast.format,
    byteSize: ast.byteSize,
    estimatedPages,
    skippedScannedPages: ast.skippedScannedPages,
  };
}

export function parsePastedBook(options: {
  readonly rawText: string;
  readonly title?: string | null | undefined;
  readonly language: Language;
}): ParsedBook {
  const ast = parsePastedToAst(options.rawText, options.title);
  return astToParsedBook(ast, options.language);
}
