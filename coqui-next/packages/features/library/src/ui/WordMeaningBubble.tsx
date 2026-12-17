import { type ReactElement, useEffect, useState } from "react";
import {
  CourseText,
  type CourseLanguage,
  NocheIconButton,
  NocheNextButton,
  NocheOutlineButton,
  typeClass,
} from "@coqui/ui";
import type { ReaderKeepState } from "../reader-word-keeper.ts";
import { LibraryWording, ReaderTexts } from "../wording.ts";

export interface WordMeaningBubbleProps {
  readonly word: string;
  readonly meaning: string | null;
  readonly course: CourseLanguage;
  readonly hasAudio: boolean;
  readonly canKeep: boolean;
  readonly needsMeaning: boolean;
  readonly keepState: ReaderKeepState | null;
  readonly onPlayWord: () => void;
  readonly onKeepWord: (meaning: string) => void;
  readonly onDismiss: () => void;
}

export function WordMeaningBubble({
  word,
  meaning,
  course,
  hasAudio,
  canKeep,
  needsMeaning,
  keepState,
  onPlayWord,
  onKeepWord,
  onDismiss,
}: WordMeaningBubbleProps): ReactElement {
  const [askingMeaning, setAskingMeaning] = useState(false);
  const [customMeaning, setCustomMeaning] = useState("");
  const [meaningError, setMeaningError] = useState<string | null>(null);

  useEffect(() => {
    setAskingMeaning(false);
    setCustomMeaning("");
    setMeaningError(null);
  }, [word]);

  return (
    <aside
      className="library-word-bubble"
      aria-label={word}
      data-testid="reader-word-bubble"
    >
      <div className="library-row-between">
        <div className="library-row-gap">
          <CourseText course={course} type="cardTitle" as="span">
            {word}
          </CourseText>
          {hasAudio ? (
            <NocheIconButton
              icon="speaker"
              label={ReaderTexts.playWordAudio(word)}
              onPress={onPlayWord}
            />
          ) : (
            <span className={`library-muted-note ${typeClass("label")}`}>
              {LibraryWording.wordNoRecording}
            </span>
          )}
        </div>
        <NocheIconButton
          icon="close"
          label={ReaderTexts.close}
          onPress={onDismiss}
        />
      </div>

      {meaning ? (
        <p className={typeClass("body")}>{meaning}</p>
      ) : (
        <p className={`library-muted-note ${typeClass("bodySmall")}`}>
          {LibraryWording.wordNoMeaning}
        </p>
      )}

      {keepState === "inRepasoToday" ? (
        <span className={`library-muted-note ${typeClass("label")}`}>
          {LibraryWording.inRepasoToday}
        </span>
      ) : null}

      {keepState === "inRepaso" ? (
        <span className={`library-muted-note ${typeClass("label")}`}>
          {LibraryWording.inRepaso}
        </span>
      ) : null}

      {canKeep && keepState === "notKept" && !askingMeaning ? (
        <div>
          <NocheNextButton
            label={LibraryWording.learnThisWord}
            small
            onPress={() => {
              if (needsMeaning) {
                setAskingMeaning(true);
              } else {
                onKeepWord(meaning ?? "");
              }
            }}
          />
        </div>
      ) : null}

      {askingMeaning ? (
        <div className="library-stack-gap">
          <label className="library-stack-gap">
            <span className={typeClass("labelStrong")}>{LibraryWording.meaningLabel}</span>
            <input
              type="text"
              className={`library-input ${typeClass("body")}`}
              value={customMeaning}
              placeholder={LibraryWording.meaningHint}
              onChange={(event) => {
                setCustomMeaning(event.target.value);
                setMeaningError(null);
              }}
            />
          </label>
          {meaningError ? (
            <p className={typeClass("label")} role="alert">
              {meaningError}
            </p>
          ) : null}
          <div className="library-row-gap">
            <NocheOutlineButton
              label={LibraryWording.cancel}
              onPress={() => {
                setAskingMeaning(false);
              }}
            />
            <NocheOutlineButton
              label={LibraryWording.learnThisWord}
              onPress={() => {
                const trimmed = customMeaning.trim();
                if (trimmed.length === 0) {
                  setMeaningError(LibraryWording.needMeaning);
                  return;
                }
                onKeepWord(trimmed);
                setAskingMeaning(false);
              }}
            />
          </div>
        </div>
      ) : null}
    </aside>
  );
}
