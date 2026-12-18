import { type Language, languageTokens } from "@coqui/contracts";
import { ReaderDocument, type ReaderChapterDoc, type ReaderSettings } from "./reader-model.ts";
import { type PageMeasurer, packSlice, wordEnds } from "./reader-measured-pack.ts";
import { PERSONAL_BOOK_PREFIX, type ReadingText } from "./reading.ts";

export interface PageParagraphSlice {
  readonly chapterIndex: number;
  readonly paragraphIndex: number;
  readonly charStart: number;
  readonly charEnd: number;
  readonly hasDropCap: boolean;
  readonly dropCapBesideEnd?: number | null | undefined;
  readonly hasIndent: boolean;
}

export interface ReaderPage {
  readonly pageIndex: number;
  readonly chapterIndex: number;
  readonly isChapterStart: boolean;
  readonly slices: readonly PageParagraphSlice[];
  readonly wordsRemainingInChapter: number;
  readonly minutesLeftInChapter: number;
}

const STARTS_WITH_LETTER_RE = /^\p{L}/u;
const FIRST_GRAPHEME_RE = /^.\p{M}*/u;

export function isDropCapEligible(options: {
  readonly paragraphIndex: number;
  readonly charStart: number;
  readonly paragraphText: string;
  readonly language: Language;
}): boolean {
  if (options.paragraphIndex !== 0 || options.charStart !== 0) return false;
  if (options.language.script !== "Latn") return false;
  if (options.paragraphText.length < 2) return false;
  if (!STARTS_WITH_LETTER_RE.test(options.paragraphText)) return false;
  return languageTokens(options.language, options.paragraphText).length >= 2;
}

export function firstGraphemeEnd(text: string): number {
  if (text.length === 0) return 0;
  const match = FIRST_GRAPHEME_RE.exec(text);
  return match !== null ? match[0].length : 1;
}

function measureChapterHeaderHeight(
  chapter: ReaderChapterDoc,
  contentWidth: number,
  language: Language,
): number {
  const label = chapter.label ?? null;
  const hasLabel = label !== null && label.trim().length > 0;
  const hasTitle = chapter.title.trim().length > 0;
  if (!hasLabel && !hasTitle) return 0;
  let height = 20;
  if (hasLabel) {
    const labelLines = Math.max(1, Math.ceil((label.length * 8) / Math.max(80, contentWidth)));
    height += labelLines * 14;
    if (hasTitle) height += 8;
  }
  if (hasTitle) {
    const charsPerLine = Math.max(12, Math.floor(contentWidth / (language.script === "Arab" ? 15 : 13)));
    const titleLines = Math.max(1, Math.ceil(chapter.title.length / charsPerLine));
    height += titleLines * 32;
  }
  height += 20 + 1 + 24;
  return height;
}

function measureRenderedHeader(
  chapter: ReaderChapterDoc,
  contentWidth: number,
  measure: (label: string | null, title: string, width: number) => number,
): number {
  const label = chapter.label?.trim() ?? "";
  const title = chapter.title.trim();
  if (label === "" && title === "") return 0;
  return measure(label === "" ? null : label, title, contentWidth);
}

function wrapLineStarts(text: string, charsPerLine: number): number[] {
  const starts: number[] = [0];
  if (text.length <= charsPerLine) return starts;
  let pos = 0;
  while (pos + charsPerLine < text.length) {
    const limit = pos + charsPerLine;
    let split = text.lastIndexOf(" ", limit);
    if (split <= pos) {
      const nextSpace = text.indexOf(" ", limit);
      split = nextSpace > pos ? nextSpace : limit;
    }
    let nextPos = split;
    while (nextPos < text.length && text.charAt(nextPos) === " ") {
      nextPos += 1;
    }
    if (nextPos <= pos) {
      nextPos = Math.min(text.length, pos + charsPerLine);
    }
    if (nextPos >= text.length) break;
    starts.push(nextPos);
    pos = nextPos;
  }
  return starts;
}

export interface PaginateDocumentInput {
  readonly doc: ReaderDocument;
  readonly contentWidth: number;
  readonly contentHeight: number;
  readonly settings: ReaderSettings;
  readonly language: Language;
  readonly textScale?: number | undefined;
  /**
   * Measure the rendered text instead of estimating it from character counts. The reader passes its
   * hidden measuring element; without one (tests, first paint) the estimate is used.
   */
  readonly measurer?: PageMeasurer | undefined;
}

export function paginateDocument(input: PaginateDocumentInput): ReaderPage[] {
  const { doc, contentWidth, contentHeight, settings, language, measurer } = input;
  const textScale = input.textScale ?? 1.0;
  if (contentWidth <= 0 || contentHeight <= 0 || doc.chapters.length === 0) {
    return [];
  }

  const rawFontSize =
    language.script === "Arab" ? settings.bodyFontSize + 2 : settings.bodyFontSize;
  const fontSize = rawFontSize * textScale;
  const lineHeight =
    (language.script === "Arab"
      ? Math.round((rawFontSize * 1.7) / 4) * 4 * settings.bodyLineHeight / settings.bodyFontSize
      : settings.bodyLineHeight) * textScale;
  const charAdvance = fontSize * (language.script === "Arab" ? 0.54 : 0.5);
  const charsPerLine = Math.max(14, Math.floor(contentWidth / Math.max(6, charAdvance)));
  // The page sets paragraphs flush, so measured pages have no gap; the estimate keeps its own.
  const paragraphGap = measurer === undefined ? fontSize * 0.65 : 0;
  const dropCapLinesExtra = 2;
  const MEASURED_SAFETY_PX = 2;

  const pages: ReaderPage[] = [];
  // Word boundaries are found once per paragraph; the last page-limited slice guesses the next fit.
  const endsCache = new Map<string, readonly number[]>();
  let hintChars: number | null = null;

  for (let chapterIdx = 0; chapterIdx < doc.chapters.length; chapterIdx += 1) {
    const chapter = doc.chapters[chapterIdx];
    if (chapter === undefined) continue;
    const headerHeight =
      measurer?.chapterHeaderHeight !== undefined
        ? measureRenderedHeader(chapter, contentWidth, measurer.chapterHeaderHeight.bind(measurer))
        : measureChapterHeaderHeight(chapter, contentWidth, language);

    if (chapter.paragraphs.length === 0) {
      pages.push({
        pageIndex: pages.length,
        chapterIndex: chapterIdx,
        isChapterStart: true,
        slices: [],
        wordsRemainingInChapter: 0,
        minutesLeftInChapter: 1,
      });
      continue;
    }

    let pIdx = 0;
    let charOffset = 0;
    let isFirstPageOfChapter = true;
    const chapterPageStart = pages.length;

    while (pIdx < chapter.paragraphs.length) {
      let availableHeight = isFirstPageOfChapter
        ? Math.max(0, contentHeight - headerHeight)
        : contentHeight;
      const slices: PageParagraphSlice[] = [];

      while (pIdx < chapter.paragraphs.length) {
        const paragraph = chapter.paragraphs[pIdx];
        if (paragraph === undefined) break;
        const paragraphText = paragraph.text;
        if (charOffset >= paragraphText.length) {
          pIdx += 1;
          charOffset = 0;
          continue;
        }

        if (slices.length > 0) {
          if (availableHeight < paragraphGap + lineHeight) break;
          availableHeight -= paragraphGap;
        }

        const dropCap = isDropCapEligible({
          paragraphIndex: pIdx,
          charStart: charOffset,
          paragraphText,
          language,
        });
        const hasIndent = pIdx > 0 && charOffset === 0;
        let sliceEnd: number;
        let besideEnd: number | null;
        let usedHeight: number;
        const firstEnd = dropCap ? firstGraphemeEnd(paragraphText) : 0;

        if (measurer !== undefined) {
          const endsKey = `${String(chapterIdx)}:${String(pIdx)}`;
          let ends = endsCache.get(endsKey);
          if (ends === undefined) {
            ends = wordEnds(paragraphText, 0);
            endsCache.set(endsKey, ends);
          }
          const packed = packSlice({
            text: paragraphText,
            ends,
            hintChars,
            start: charOffset,
            measurer,
            available: availableHeight - MEASURED_SAFETY_PX,
            width: contentWidth,
            hasIndent,
            textSize: fontSize,
            lineHeight,
            face: settings.font,
            dropCap: dropCap
              ? { firstEnd, size: settings.dropCapFontSize, lineHeight: settings.dropCapLineHeight }
              : null,
            force: slices.length === 0 && !(isFirstPageOfChapter && headerHeight > 0),
          });
          if (packed === null) break;
          if (packed.end < paragraphText.length) hintChars = packed.end - charOffset;
          sliceEnd = packed.end;
          besideEnd = packed.besideEnd;
          usedHeight = packed.height;
        } else {
          const remainingText = paragraphText.slice(charOffset);
          const lineStarts = wrapLineStarts(
            remainingText,
            hasIndent ? Math.max(12, charsPerLine - 3) : charsPerLine,
          );
          const linesAvailable = Math.floor(availableHeight / Math.max(1, lineHeight));
          const minNeededLines = dropCap ? Math.min(lineStarts.length, dropCapLinesExtra) : 1;

          if (linesAvailable < minNeededLines) {
            if (slices.length > 0 || (isFirstPageOfChapter && headerHeight > 0)) {
              break;
            }
          }

          const fitLines = Math.max(1, Math.min(lineStarts.length, Math.max(1, linesAvailable)));
          const nextLineRelStart =
            fitLines < lineStarts.length ? lineStarts[fitLines] : remainingText.length;
          const rawEnd = charOffset + (nextLineRelStart ?? remainingText.length);
          sliceEnd = Math.max(charOffset + 1, Math.min(paragraphText.length, rawEnd));
          while (sliceEnd > charOffset + 1 && sliceEnd < paragraphText.length && paragraphText.charAt(sliceEnd - 1) === " ") {
            sliceEnd -= 1;
          }
          besideEnd = dropCap ? (lineStarts[Math.min(2, lineStarts.length)] ?? sliceEnd) : null;
          usedHeight =
            fitLines * lineHeight + (dropCap ? Math.max(0, 2 - fitLines) * lineHeight : 0);
        }

        slices.push({
          chapterIndex: chapterIdx,
          paragraphIndex: pIdx,
          charStart: charOffset,
          charEnd: sliceEnd,
          hasDropCap: dropCap,
          dropCapBesideEnd:
            dropCap && besideEnd !== null ? Math.max(firstEnd, Math.min(sliceEnd, besideEnd)) : null,
          hasIndent,
        });

        availableHeight -= usedHeight;

        if (sliceEnd >= paragraphText.length) {
          pIdx += 1;
          charOffset = 0;
        } else {
          let nextOffset = sliceEnd;
          while (nextOffset < paragraphText.length && paragraphText.charAt(nextOffset) === " ") {
            nextOffset += 1;
          }
          charOffset = nextOffset;
          break;
        }
      }

      if (
        slices.length === 0 &&
        !(isFirstPageOfChapter && headerHeight > 0) &&
        pIdx < chapter.paragraphs.length
      ) {
        const para = chapter.paragraphs[pIdx];
        if (para !== undefined) {
          slices.push({
            chapterIndex: chapterIdx,
            paragraphIndex: pIdx,
            charStart: charOffset,
            charEnd: para.text.length,
            hasDropCap: false,
            hasIndent: pIdx > 0 && charOffset === 0,
          });
        }
        pIdx += 1;
        charOffset = 0;
      }

      pages.push({
        pageIndex: pages.length,
        chapterIndex: chapterIdx,
        isChapterStart: isFirstPageOfChapter,
        slices,
        wordsRemainingInChapter: 0,
        minutesLeftInChapter: 1,
      });
      isFirstPageOfChapter = false;
    }

    const resultPages: ReaderPage[] = new Array<ReaderPage>(pages.length - chapterPageStart);
    let cumulativeWords = 0;
    for (let i = pages.length - 1; i >= chapterPageStart; i -= 1) {
      const page = pages[i];
      if (page === undefined) continue;
      let pageWords = 0;
      for (const slice of page.slices) {
        const para = chapter.paragraphs[slice.paragraphIndex];
        if (para === undefined) continue;
        const sliceText = para.text.slice(slice.charStart, slice.charEnd);
        pageWords += languageTokens(language, sliceText).length;
      }
      cumulativeWords += pageWords;
      const minutesLeft =
        cumulativeWords <= 0 ? 1 : Math.floor((cumulativeWords + 119) / 120);
      resultPages[i - chapterPageStart] = {
        pageIndex: page.pageIndex,
        chapterIndex: page.chapterIndex,
        isChapterStart: page.isChapterStart,
        slices: page.slices,
        wordsRemainingInChapter: cumulativeWords,
        minutesLeftInChapter: minutesLeft,
      };
    }
    pages.splice(chapterPageStart, resultPages.length, ...resultPages);
  }

  return pages;
}

export function pageForAnchor(
  pages: readonly ReaderPage[],
  anchor: {
    readonly chapterIndex: number;
    readonly paragraphIndex: number;
    readonly charOffset: number;
  },
): number {
  if (pages.length === 0) return 0;
  for (const page of pages) {
    if (page.chapterIndex !== anchor.chapterIndex) continue;
    for (const slice of page.slices) {
      if (
        slice.paragraphIndex === anchor.paragraphIndex &&
        anchor.charOffset >= slice.charStart &&
        anchor.charOffset < slice.charEnd
      ) {
        return page.pageIndex;
      }
    }
  }
  for (const page of pages) {
    if (page.chapterIndex === anchor.chapterIndex) return page.pageIndex;
  }
  return 0;
}

export function estimateBookPages(doc: ReaderDocument, language: Language): number {
  let words = 0;
  let paragraphs = 0;
  for (const chapter of doc.chapters) {
    for (const paragraph of chapter.paragraphs) {
      paragraphs += 1;
      for (const sentence of paragraph.sentences) {
        words += languageTokens(language, sentence.text).length;
      }
    }
  }
  const pages = Math.ceil((words + paragraphs * 12) / 180);
  return pages < 1 ? 1 : pages;
}

export function estimateBookPagesFromText(text: ReadingText, language: Language): number {
  return estimateBookPages(ReaderDocument.fromPersonal(text), language);
}

export function makePreviewReadingText(
  title: string,
  body: string,
  chapters?: readonly { readonly label?: string | null | undefined; readonly title: string; readonly paragraphs: readonly string[] }[] | null,
  author?: string | null,
): ReadingText {
  return {
    id: `${PERSONAL_BOOK_PREFIX}preview`,
    title,
    author: author ?? null,
    body,
    generated: false,
    chapters: chapters ?? null,
  };
}
