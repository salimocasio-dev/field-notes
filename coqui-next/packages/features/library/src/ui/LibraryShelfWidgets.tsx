import { type ReactElement, useState } from "react";
import {
  NocheNextButton,
  NocheOutlineButton,
  NocheSheet,
  typeClass,
} from "@coqui/ui";
import { LibraryWording } from "../wording.ts";
import "./library.css";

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
      closeLabel={LibraryWording.importClose}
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
        <div className="library-remove-actions">
          <NocheOutlineButton
            label={LibraryWording.cancel}
            onPress={
              busy
                ? undefined
                : () => {
                    onClose();
                  }
            }
          />
          <div className="library-remove-confirm">
            <NocheNextButton
              label={LibraryWording.removeButton}
              small
              onPress={
                busy
                  ? undefined
                  : () => {
                      onConfirm();
                    }
              }
            />
          </div>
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
      closeLabel={LibraryWording.importClose}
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

        <div className="library-remove-actions">
          <NocheOutlineButton label={LibraryWording.cancel} onPress={onClose} />
          <div className="library-remove-confirm">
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
      </div>
    </NocheSheet>
  );
}
