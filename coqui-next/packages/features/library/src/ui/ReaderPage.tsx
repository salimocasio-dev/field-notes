import { type CSSProperties, type ReactElement, useMemo } from "react";
import { type Language, type WordToken, languageTokens } from "@coqui/contracts";
import { courseAttributes, CourseText, type CourseLanguage, typeClass } from "@coqui/ui";
import type {
  ReaderChapterDoc,
  ReaderDocument,
  ReaderEarIndex,
  ReaderSettings,
  WordMarkKind,
} from "../reader-model.ts";
import {
  type PageParagraphSlice,
  type ReaderPage,
  firstGraphemeEnd,
} from "../reader-pagination.ts";
import type { ReaderParagraph } from "../reading.ts";
import "./reader.css";

/** What a tap on a word tells the reader: the word and where it sits, and its button for the bubble. */
export interface TappedWordSite {
  readonly chapterIndex: number;
  readonly paragraphIndex: number;
  /** Start of the whole word in its paragraph. */
  readonly offset: number;
}

export type WordTapHandler = (
  word: string,
  paragraph: ReaderParagraph,
  site: TappedWordSite,
  anchor: HTMLElement,
) => void;

interface BlockContext {
  readonly course: CourseLanguage;
  readonly chapterIndex: number;
  readonly paragraphIndex: number;
  readonly paragraph: ReaderParagraph;
  readonly paragraphText: string;
  readonly tokens: readonly WordToken[];
  readonly earIndex: ReaderEarIndex;
  readonly underlineWords: boolean;
  readonly selected: TappedWordSite | null;
  readonly litRange: { readonly start: number; readonly end: number } | null;
  readonly onTapWord: WordTapHandler;
}

function wordClass(mark: WordMarkKind, underline: boolean, selected: boolean, lit: boolean): string {
  const classes = ["library-word"];
  if (underline && mark === "neverHeard") classes.push("library-word--new");
  else if (underline && mark === "learning") classes.push("library-word--learning");
  if (selected) classes.push("library-word--selected");
  if (lit) classes.push("library-word--lit");
  return classes.join(" ");
}

function overlaps(range: { readonly start: number; readonly end: number } | null, start: number, end: number): boolean {
  return range !== null && start < range.end && end > range.start;
}

/** A run of one paragraph, `[start, end)`: words are buttons, the rest is plain text. */
function TextBlock({
  context,
  start,
  end,
  indent,
  fontClass,
}: {
  readonly context: BlockContext;
  readonly start: number;
  readonly end: number;
  readonly indent: boolean;
  readonly fontClass: string;
}): ReactElement {
  const { paragraphText, tokens, litRange, selected } = context;
  const parts: ReactElement[] = [];
  let cursor = start;
  const plain = (from: number, to: number): void => {
    if (from >= to) return;
    parts.push(
      <span key={`t${String(from)}`} className={overlaps(litRange, from, to) ? "library-word--lit" : undefined}>
        {paragraphText.slice(from, to)}
      </span>,
    );
  };
  tokens.forEach((token, index) => {
    if (token.end <= start || token.start >= end) return;
    plain(cursor, Math.max(cursor, token.start));
    const from = Math.max(token.start, start);
    const to = Math.min(token.end, end);
    const mark = context.earIndex.markForTokenAt(tokens, index);
    if (mark === "none") {
      plain(from, to);
      cursor = to;
      return;
    }
    const isSelected =
      selected !== null &&
      selected.chapterIndex === context.chapterIndex &&
      selected.paragraphIndex === context.paragraphIndex &&
      selected.offset === token.start;
    parts.push(
      <button
        key={`w${String(token.start)}:${String(from)}`}
        type="button"
        className={wordClass(mark, context.underlineWords, isSelected, overlaps(litRange, from, to))}
        aria-label={token.text}
        onClick={(event) => {
          context.onTapWord(
            token.text,
            context.paragraph,
            {
              chapterIndex: context.chapterIndex,
              paragraphIndex: context.paragraphIndex,
              offset: token.start,
            },
            event.currentTarget,
          );
        }}
      >
        {paragraphText.slice(from, to)}
      </button>,
    );
    cursor = to;
  });
  plain(cursor, end);
  return (
    <p
      className={`library-reader-paragraph ${fontClass}`}
      data-indent={indent ? "true" : undefined}
      {...courseAttributes(context.course)}
    >
      {parts}
    </p>
  );
}

/** One page slice. A slice with a drop cap sets its first letter beside the first lines. */
function Slice({
  context,
  slice,
  fontClass,
  settings,
}: {
  readonly context: BlockContext;
  readonly slice: PageParagraphSlice;
  readonly fontClass: string;
  readonly settings: ReaderSettings;
}): ReactElement {
  const text = context.paragraphText;
  const beside = slice.dropCapBesideEnd;
  if (slice.hasDropCap && beside !== undefined && beside !== null) {
    const firstEnd = Math.min(Math.max(1, firstGraphemeEnd(text)), slice.charEnd);
    const besideEnd = Math.min(Math.max(beside, firstEnd), slice.charEnd);
    const first = context.tokens[0];
    const word = first !== undefined && first.start === 0 ? first : { text: text.slice(0, firstEnd), start: 0, end: firstEnd };
    const mark =
      first !== undefined && first.start === 0
        ? context.earIndex.markForTokenAt(context.tokens, 0)
        : context.earIndex.markFor(word.text);
    const dropStyle = {
      "--library-drop-size": `${String(settings.dropCapFontSize)}px`,
      "--library-drop-line": `${String(settings.dropCapLineHeight)}px`,
    } as CSSProperties;
    const selected =
      context.selected !== null &&
      context.selected.chapterIndex === context.chapterIndex &&
      context.selected.paragraphIndex === context.paragraphIndex &&
      context.selected.offset === 0;
    const dropClasses = [
      "library-dropcap",
      typeClass("dropCap"),
      ...(mark === "none" ? ["library-dropcap--static"] : []),
      ...(context.underlineWords && !selected && mark === "neverHeard" ? ["library-word--new"] : []),
      ...(context.underlineWords && !selected && mark === "learning" ? ["library-word--learning"] : []),
    ].join(" ");
    return (
      <div className="library-reader-slice">
        <div className="library-reader-dropcap-row">
          {mark === "none" ? (
            <span
              className={dropClasses}
              data-testid="reader-drop-cap"
              style={dropStyle}
              {...courseAttributes(context.course)}
            >
              {text.slice(0, firstEnd)}
            </span>
          ) : (
            <button
              type="button"
              className={dropClasses}
              data-selected={selected ? "true" : undefined}
              data-testid="reader-drop-cap"
              style={dropStyle}
              aria-label={word.text}
              {...courseAttributes(context.course)}
              onClick={(event) => {
                context.onTapWord(
                  word.text,
                  context.paragraph,
                  { chapterIndex: context.chapterIndex, paragraphIndex: context.paragraphIndex, offset: 0 },
                  event.currentTarget,
                );
              }}
            >
              {text.slice(0, firstEnd)}
            </button>
          )}
          <TextBlock context={context} start={firstEnd} end={besideEnd} indent={false} fontClass={fontClass} />
        </div>
        {besideEnd < slice.charEnd ? (
          <TextBlock context={context} start={besideEnd} end={slice.charEnd} indent={false} fontClass={fontClass} />
        ) : null}
      </div>
    );
  }
  return (
    <TextBlock
      context={context}
      start={slice.charStart}
      end={slice.charEnd}
      indent={slice.hasIndent}
      fontClass={fontClass}
    />
  );
}

function ChapterHeader({ chapter, course }: { readonly chapter: ReaderChapterDoc; readonly course: CourseLanguage }): ReactElement | null {
  const label = chapter.label?.trim() ?? "";
  const title = chapter.title.trim();
  if (label === "" && title === "") return null;
  return (
    <div className="library-reader-chapter">
      {label !== "" ? (
        <CourseText course={course} type="label" as="span" className="library-reader-chapter-label">
          {chapter.label}
        </CourseText>
      ) : null}
      {title !== "" ? (
        <CourseText course={course} type="bookTitle" as="h2" className="library-reader-chapter-title">
          {chapter.title}
        </CourseText>
      ) : null}
      <span className="library-reader-chapter-rule" />
    </div>
  );
}

export interface ReaderPageViewProps {
  readonly document: ReaderDocument;
  readonly page: ReaderPage;
  readonly settings: ReaderSettings;
  readonly language: Language;
  readonly course: CourseLanguage;
  readonly earIndex: ReaderEarIndex;
  readonly fontClass: string;
  readonly litSentence: string | null;
  readonly selected: TappedWordSite | null;
  readonly onTapWord: WordTapHandler;
}

/**
 * `ReaderPageView`: 28 px at the sides, the chapter header on a chapter's first page, then the page's
 * slices. The first page of a book also shows its title.
 */
export function ReaderPageView({
  document: doc,
  page,
  settings,
  language,
  course,
  earIndex,
  fontClass,
  litSentence,
  selected,
  onTapWord,
}: ReaderPageViewProps): ReactElement {
  const chapter = doc.chapters[page.chapterIndex];
  const paragraphs = useMemo(
    () =>
      page.slices.map((slice) => {
        const paragraph = chapter?.paragraphs[slice.paragraphIndex];
        if (paragraph === undefined) return null;
        const text = paragraph.text;
        const lit =
          litSentence === null || litSentence === ""
            ? null
            : (paragraph.sentenceRanges.find((range) => range.sentence.text === litSentence) ?? null);
        return {
          slice,
          paragraph,
          text,
          tokens: languageTokens(language, text),
          litRange: lit === null ? null : { start: lit.start, end: lit.end },
        };
      }),
    [chapter, language, litSentence, page.slices],
  );
  if (chapter === undefined) return <div className="library-reader-pageview" />;
  const showHeader = page.isChapterStart;
  return (
    <div className="library-reader-pageview" data-testid="reader-page">
      {showHeader ? <ChapterHeader chapter={chapter} course={course} /> : null}
      {paragraphs.map((entry, index) => {
        if (entry === null) return null;
        const context: BlockContext = {
          course,
          chapterIndex: entry.slice.chapterIndex,
          paragraphIndex: entry.slice.paragraphIndex,
          paragraph: entry.paragraph,
          paragraphText: entry.text,
          tokens: entry.tokens,
          earIndex,
          underlineWords: settings.underlineWords,
          selected,
          litRange: entry.litRange,
          onTapWord,
        };
        return (
          <Slice
            key={`${String(entry.slice.paragraphIndex)}:${String(entry.slice.charStart)}:${String(index)}`}
            context={context}
            slice={entry.slice}
            fontClass={fontClass}
            settings={settings}
          />
        );
      })}
    </div>
  );
}
