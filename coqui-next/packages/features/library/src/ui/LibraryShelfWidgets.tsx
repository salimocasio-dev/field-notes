import { type ReactElement, useState } from "react";
import {
  CourseText,
  type CourseLanguage,
  NocheIcon,
  NocheNextButton,
  NocheOutlineButton,
  NocheSheet,
  NocheTextButton,
  typeClass,
} from "@coqui/ui";
import { LibraryWording } from "../wording.ts";

export function coverToneForKey(key: string): "plum" | "blue" {
  let hash = 0;
  for (let i = 0; i < key.length; i += 1) {
    hash = (hash * 31 + key.charCodeAt(i)) | 0;
  }
  return Math.abs(hash) % 2 === 0 ? "plum" : "blue";
}

export function ShelfPlank(): ReactElement {
  return <div className="library-shelf-plank" aria-hidden="true" />;
}

export interface BookCoverCardProps {
  readonly id: string;
  readonly title: string;
  readonly course: CourseLanguage;
  readonly subtitle: string;
  readonly read?: boolean;
  readonly isNew?: boolean;
  readonly locked?: boolean;
  readonly onOpen?: () => void;
  readonly onRequestRemove?: () => void;
}

export function BookCoverCard({
  id,
  title,
  course,
  subtitle,
  read = false,
  isNew = false,
  locked = false,
  onOpen,
  onRequestRemove,
}: BookCoverCardProps): ReactElement {
  const tone = coverToneForKey(id);
  const coverClass = [
    "library-book-cover",
    tone === "plum" ? "library-book-cover--plum" : "library-book-cover--blue",
    locked ? "library-book-cover--locked" : "",
  ]
    .filter(Boolean)
    .join(" ");

  return (
    <div className="library-book-slot">
      <button
        type="button"
        className={coverClass}
        data-testid={`library-book:${id}`}
        disabled={locked}
        onClick={onOpen}
        aria-label={locked ? `${title}, ${LibraryWording.lockedLabel}` : title}
      >
        <span className="library-book-spine" aria-hidden="true" />
        <span className="library-book-badges">
          {isNew ? (
            <span className={`library-new-badge ${typeClass("labelStrong")}`}>
              {LibraryWording.newStoryTag}
            </span>
          ) : (
            <span />
          )}
          {read ? (
            <span
              className="library-read-badge"
              data-testid={`library-read-badge:${id}`}
              aria-label={LibraryWording.readBadge}
            >
              <NocheIcon icon="check" size={14} />
            </span>
          ) : null}
          {locked ? (
            <span aria-hidden="true">
              <NocheIcon icon="lock" size={16} />
            </span>
          ) : null}
        </span>

        <span className="library-book-meta">
          <CourseText course={course} type="coverSmall" as="span">
            {title}
          </CourseText>
          <span className={`library-muted-note ${typeClass("label")}`}>{subtitle}</span>
        </span>
      </button>

      {onRequestRemove ? (
        <div className="library-book-actions">
          <NocheTextButton
            label={LibraryWording.removeButton}
            ariaLabel={`${LibraryWording.removeButton} ${title}`}
            onPress={onRequestRemove}
          />
        </div>
      ) : null}
    </div>
  );
}

export interface LibraryRemoveSheetProps {
  readonly open: boolean;
  readonly isStory: boolean;
  readonly busy: boolean;
  readonly error: string | null;
  readonly onConfirm: () => void;
  readonly onClose: () => void;
}

export function LibraryRemoveSheetBody({
  open,
  isStory,
  busy,
  error,
  onConfirm,
  onClose,
}: LibraryRemoveSheetProps): ReactElement {
  return (
    <NocheSheet
      open={open}
      title={isStory ? LibraryWording.removeStoryTitle : LibraryWording.removeBookTitle}
      closeLabel={LibraryWording.cancel}
      onClose={onClose}
    >
      <div className="library-stack-gap">
        <p className={`library-muted-note ${typeClass("bodySmall")}`}>
          {LibraryWording.removeBody}
        </p>
        {error ? (
          <p className={typeClass("bodySmall")} role="alert">
            {error}
          </p>
        ) : null}
        <div className="library-row-gap">
          <NocheOutlineButton
            label={LibraryWording.cancel}
            onPress={() => {
              if (!busy) onClose();
            }}
          />
          <NocheOutlineButton
            label={busy ? LibraryWording.addingNowHeading : LibraryWording.removeButton}
            onPress={() => {
              if (!busy) onConfirm();
            }}
          />
        </div>
      </div>
    </NocheSheet>
  );
}

export interface WriteStorySheetProps {
  readonly open: boolean;
  readonly writing: boolean;
  readonly error: string | null;
  readonly onSubmit: (rawWords: string) => void;
  readonly onClose: () => void;
}

export function WriteStorySheet({
  open,
  writing,
  error,
  onSubmit,
  onClose,
}: WriteStorySheetProps): ReactElement {
  const [wordsInput, setWordsInput] = useState("");

  return (
    <NocheSheet
      open={open}
      title={LibraryWording.writeMyStory}
      closeLabel={LibraryWording.cancel}
      onClose={onClose}
    >
      <div className="library-stack-gap">
        <p className={`library-muted-note ${typeClass("bodySmall")}`}>
          {LibraryWording.writingStorySubtitle}
        </p>

        <label className="library-stack-gap">
          <span className={typeClass("labelStrong")}>{LibraryWording.practiceWordsLabel}</span>
          <input
            type="text"
            className={`library-input ${typeClass("body")}`}
            value={wordsInput}
            placeholder={LibraryWording.writeStoryWordsPlaceholder}
            onChange={(event) => {
              setWordsInput(event.target.value);
            }}
          />
        </label>

        <p className={`library-muted-note ${typeClass("label")}`}>
          {LibraryWording.practiceWordsHelper}
        </p>

        {error ? (
          <p className={typeClass("bodySmall")} role="alert">
            {error}
          </p>
        ) : null}

        <div className="library-row-between">
          <NocheOutlineButton label={LibraryWording.cancel} onPress={onClose} />
          <NocheNextButton
            label={writing ? LibraryWording.writingStoryTitle : LibraryWording.writeStoryAction}
            small
            onPress={() => {
              if (!writing) {
                onSubmit(wordsInput);
              }
            }}
          />
        </div>
      </div>
    </NocheSheet>
  );
}
