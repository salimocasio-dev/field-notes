import { type CSSProperties, type ReactElement, type ReactNode, useId } from "react";
import {
  CourseText,
  type CourseLanguage,
  NocheIcon,
  NocheNextButton,
  typeClass,
} from "@coqui/ui";
import {
  type ReadingPlace,
  type ReadingText,
  keepReadingEyebrow,
} from "../reading.ts";
import { LibraryWording } from "../wording.ts";
import { LibraryCover, isTallBook } from "./LibraryCover.tsx";
import { NewTag, ProgressBar, ReadBadge, SectionLabel, ShelfPlank } from "./LibraryPieces.tsx";
import { useRemoveGesture } from "./useRemoveGesture.ts";
import "./library.css";

/** A shelf item: a cover that opens, and that asks to remove when it can be removed. */
interface ShelfButtonProps {
  readonly id: string;
  readonly label: string;
  readonly className: string;
  readonly onOpen: () => void;
  readonly onRemove?: (() => void) | undefined;
  readonly children: ReactNode;
}

function ShelfButton({ id, label, className, onOpen, onRemove, children }: ShelfButtonProps): ReactElement {
  const hintId = useId();
  const gesture = useRemoveGesture(onRemove);
  return (
    <>
      <button
        type="button"
        className={className}
        data-testid={`library-book:${id}`}
        aria-label={label}
        aria-describedby={onRemove ? hintId : undefined}
        onClick={() => {
          if (gesture.consumeLongPress()) return;
          onOpen();
        }}
        onPointerDown={gesture.onPointerDown}
        onPointerMove={gesture.onPointerMove}
        onPointerUp={gesture.onPointerUp}
        onPointerCancel={gesture.onPointerCancel}
        onPointerLeave={gesture.onPointerLeave}
        onContextMenu={gesture.onContextMenu}
        onKeyDown={gesture.onKeyDown}
      >
        {children}
      </button>
      {onRemove ? (
        <span id={hintId} className="noche-visually-hidden">
          {LibraryWording.removeHint}
        </span>
      ) : null}
    </>
  );
}

/** `_BookShelfItem`: an even-hash book is 96 x 132, the others 90 x 120. */
export function BookShelfItem({
  id,
  title,
  course,
  isRead,
  onOpen,
  onRemove,
}: {
  readonly id: string;
  readonly title: string;
  readonly course: CourseLanguage;
  readonly isRead: boolean;
  readonly onOpen: () => void;
  readonly onRemove?: (() => void) | undefined;
}): ReactElement {
  return (
    <ShelfButton
      id={id}
      label={isRead ? `${title}, ${LibraryWording.readBadge}` : title}
      className="library-book-item"
      onOpen={onOpen}
      onRemove={onRemove}
    >
      <span className="library-book-box" data-tall={isTallBook(id) ? "true" : "false"}>
        <LibraryCover bookId={id} title={title} course={course} />
        {isRead ? (
          <span className="library-book-badge">
            <ReadBadge id={id} />
          </span>
        ) : null}
      </span>
    </ShelfButton>
  );
}

/** `_StoryShelfItem`: a 104 x 120 tile with the library mark, and the title below it. */
export function StoryShelfItem({
  story,
  course,
  isRead,
  fresh,
  onInsertDone,
  onOpen,
  onRemove,
}: {
  readonly story: ReadingText;
  readonly course: CourseLanguage;
  readonly isRead: boolean;
  readonly fresh: boolean;
  readonly onInsertDone?: (() => void) | undefined;
  readonly onOpen: () => void;
  readonly onRemove: () => void;
}): ReactElement {
  const isNew = story.isNew === true;
  const parts = [story.title, ...(isNew ? [LibraryWording.newStoryTag] : []), ...(isRead ? [LibraryWording.readBadge] : [])];
  const item = (
    <ShelfButton
      id={story.id}
      label={parts.join(", ")}
      className="library-story-item"
      onOpen={onOpen}
      onRemove={onRemove}
    >
      <span className="library-story-tile" aria-hidden="true">
        <NocheIcon icon="library" size={28} />
        {isNew ? (
          <span className="library-story-new">
            <NewTag id={story.id} />
          </span>
        ) : null}
        {isRead ? (
          <span className="library-story-read">
            <ReadBadge id={story.id} />
          </span>
        ) : null}
      </span>
      <CourseText course={course} type="button" as="span" className="library-story-title">
        {story.title}
      </CourseText>
    </ShelfButton>
  );
  if (!fresh) return item;
  return (
    <div
      className="library-story-insert"
      data-fresh="true"
      data-testid={`library-story-insert:${story.id}`}
      onAnimationEnd={(event) => {
        if (event.animationName === "library-fresh-in") {
          onInsertDone?.();
        }
      }}
    >
      {item}
    </div>
  );
}

function DashedSlotBorder(): ReactElement {
  return (
    <svg
      className="library-write-slot-border"
      viewBox="0 0 132 120"
      width={132}
      height={120}
      aria-hidden="true"
      focusable="false"
    >
      <path
        d="M 12.5 0.5 H 119.5 A 12 12 0 0 1 131.5 12.5 V 117.5 A 2 2 0 0 1 129.5 119.5 H 2.5 A 2 2 0 0 1 0.5 117.5 V 12.5 A 12 12 0 0 1 12.5 0.5 Z"
        fill="none"
        stroke="currentColor"
        strokeWidth={1}
        strokeDasharray="4 3"
      />
    </svg>
  );
}

/** `_NewStorySlot`: 132 x 120, dashed. Locked until the learner knows enough words. */
export function NewStorySlot({
  canWrite,
  onPress,
}: {
  readonly canWrite: boolean;
  readonly onPress: () => void;
}): ReactElement {
  const text = canWrite ? LibraryWording.newStoryOpen : LibraryWording.newStoryLocked;
  const mark = canWrite ? <NocheIcon icon="plus" size={22} strokeWidth={2.5} /> : <NocheIcon icon="lock" size={22} />;
  return canWrite ? (
    <button
      type="button"
      className="library-write-slot"
      data-testid="library-write-story"
      aria-label={LibraryWording.newStoryOpen}
      onClick={onPress}
    >
      <DashedSlotBorder />
      {mark}
      <span className={`library-write-text ${typeClass("bodySmall")}`}>{text}</span>
    </button>
  ) : (
    <div
      className="library-write-slot"
      data-locked="true"
      data-testid="library-write-story"
      role="group"
      aria-label={`${LibraryWording.writeMyStory}. ${LibraryWording.newStoryLocked}`}
    >
      <DashedSlotBorder />
      {mark}
      <span className={`library-write-text ${typeClass("bodySmall")}`}>{text}</span>
    </div>
  );
}

/** A horizontal shelf row: hidden scrollbar, 12 gaps, the end padded, the start inset by the home. */
export function ShelfScroller({
  height,
  align,
  grow = false,
  testId,
  children,
}: {
  readonly height: number;
  readonly align: "start" | "end";
  /** Flutter's `minHeight`: the row is at least `height` and as tall as its cards. */
  readonly grow?: boolean;
  readonly testId?: string;
  readonly children: ReactNode;
}): ReactElement {
  const style = { "--library-shelf-height": `${String(height)}px` } as CSSProperties;
  return (
    <div className="library-shelf-scroll" data-align={align} data-grow={grow ? "true" : undefined} style={style} data-testid={testId}>
      <div className="library-shelf-row">{children}</div>
    </div>
  );
}

/** The Stories shelf: the write slot, then the stories newest first, on a plank. */
export function StoriesShelf({
  hasKeepBook,
  canWrite,
  stories,
  course,
  placesById,
  freshStoryId,
  onFreshStoryDone,
  onOpenWrite,
  onOpenBook,
  onRequestRemove,
}: {
  readonly hasKeepBook: boolean;
  readonly canWrite: boolean;
  readonly stories: readonly ReadingText[];
  readonly course: CourseLanguage;
  readonly placesById: ReadonlyMap<string, ReadingPlace>;
  readonly freshStoryId: string | null;
  readonly onFreshStoryDone?: (() => void) | undefined;
  readonly onOpenWrite: () => void;
  readonly onOpenBook: (id: string) => void;
  readonly onRequestRemove: (story: ReadingText) => void;
}): ReactElement {
  return (
    <section
      className="library-shelf"
      data-testid="library-stories-shelf"
      data-top={hasKeepBook ? "24" : "8"}
      aria-label={LibraryWording.storiesSection}
    >
      <SectionLabel text={LibraryWording.storiesSection} bottomGap={12} />
      <div className="library-shelf-stack">
        <div className="library-shelf-plank-at-top" aria-hidden="true">
          <ShelfPlank />
        </div>
        <ShelfScroller height={132} align="start" grow testId="library-stories-scroll">
          <NewStorySlot canWrite={canWrite} onPress={onOpenWrite} />
          {stories.map((story) => (
            <StoryShelfItem
              key={story.id}
              story={story}
              course={course}
              isRead={placesById.get(story.id)?.finished === true}
              fresh={story.id === freshStoryId}
              onInsertDone={story.id === freshStoryId ? onFreshStoryDone : undefined}
              onOpen={() => {
                onOpenBook(story.id);
              }}
              onRemove={() => {
                onRequestRemove(story);
              }}
            />
          ))}
        </ShelfScroller>
      </div>
    </section>
  );
}

export interface ShelfBook {
  readonly id: string;
  readonly title: string;
  readonly removable: ReadingText | null;
  readonly isRead: boolean;
}

/** The Books shelf: the learner's own books, then the course books that can be read. */
export function BooksShelf({
  books,
  loading,
  course,
  onOpenBook,
  onRequestRemove,
}: {
  readonly books: readonly ShelfBook[];
  readonly loading: boolean;
  readonly course: CourseLanguage;
  readonly onOpenBook: (id: string) => void;
  readonly onRequestRemove: (book: ReadingText) => void;
}): ReactElement {
  return (
    <section className="library-shelf" data-testid="library-books-shelf" data-top="24" aria-label={LibraryWording.booksSection}>
      <SectionLabel text={LibraryWording.booksSection} bottomGap={12} />
      {books.length === 0 && loading ? (
        <div className="library-shelf-loading" />
      ) : books.length === 0 ? (
        <p className={`library-shelf-empty ${typeClass("body")}`}>{LibraryWording.emptyShelfBooks}</p>
      ) : (
        <>
          <ShelfScroller height={132} align="end">
            {books.map((book) => {
              const removable = book.removable;
              return (
                <BookShelfItem
                  key={book.id}
                  id={book.id}
                  title={book.title}
                  course={course}
                  isRead={book.isRead}
                  onOpen={() => {
                    onOpenBook(book.id);
                  }}
                  onRemove={
                    removable === null
                      ? undefined
                      : () => {
                          onRequestRemove(removable);
                        }
                  }
                />
              );
            })}
          </ShelfScroller>
          <ShelfPlank />
        </>
      )}
    </section>
  );
}

/** `_ReadingNowShelf` and the small primary button under it. */
export function ContinueReading({
  bookId,
  title,
  course,
  chapter,
  chapterCount,
  progress,
  fraction,
  onOpen,
}: {
  readonly bookId: string;
  readonly title: string;
  readonly course: CourseLanguage;
  readonly chapter: number;
  readonly chapterCount: number;
  readonly progress: { readonly page: number; readonly totalPages: number; readonly minutesLeft: number };
  readonly fraction: number;
  readonly onOpen: () => void;
}): ReactElement {
  return (
    <>
      <section className="library-continue" aria-label={LibraryWording.continueReading}>
        <button type="button" className="library-continue-button" data-testid="library-continue" onClick={onOpen}>
          <span className="library-continue-cover">
            <LibraryCover bookId={bookId} title={title} course={course} />
          </span>
          <span className="library-continue-text">
            <span className={`library-continue-eyebrow ${typeClass("label")}`}>
              {keepReadingEyebrow(chapter, chapterCount)}
            </span>
            <CourseText course={course} type="cardTitle" as="span" className="library-continue-title">
              {title}
            </CourseText>
            <span className={`library-continue-line ${typeClass("bodySmall")}`}>
              {LibraryWording.keepReadingPageProgress(progress)}
            </span>
            <ProgressBar
              value={fraction}
              label={LibraryWording.keepReadingPageSemantic(progress)}
            />
          </span>
        </button>
        <ShelfPlank />
      </section>
      <div className="library-continue-action">
        <NocheNextButton label={LibraryWording.continueReading} small onPress={onOpen} />
      </div>
    </>
  );
}
