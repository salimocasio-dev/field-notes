import { type ReactElement, type ReactNode, useEffect, useState } from "react";
import {
  type CourseLanguage,
  NocheIcon,
  NocheNextButton,
  NocheScreen,
  courseAttributes,
  typeClass,
} from "@coqui/ui";
import { LibraryWording } from "../wording.ts";
import "./library.css";
import "./import.css";

/**
 * Full-screen frame for importer text and web-page entry (`entry_screen.dart`):
 * a 64 high header with a close button and title, expanding body, and a pinned orange button.
 */
export function EntryScreen({
  courseDir,
  testId,
  title,
  buttonLabel,
  onSubmit,
  onClose,
  children,
}: {
  readonly courseDir: "ltr" | "rtl";
  readonly testId?: string;
  readonly title: string;
  readonly buttonLabel: string;
  readonly onSubmit: (() => void) | undefined;
  readonly onClose: () => void;
  readonly children: ReactNode;
}): ReactElement {
  useEffect(() => {
    const handleKeyDown = (event: KeyboardEvent): void => {
      if (event.key !== "Escape") return;
      event.preventDefault();
      onClose();
    };
    window.addEventListener("keydown", handleKeyDown);
    return () => {
      window.removeEventListener("keydown", handleKeyDown);
    };
  }, [onClose]);

  return (
    <NocheScreen>
      <div className="library-entry library-root" data-testid={testId} dir={courseDir}>
        <header className="library-entry-header">
          <button
            type="button"
            className="noche-pressable library-import-close"
            aria-label={LibraryWording.importClose}
            onClick={onClose}
          >
            <NocheIcon icon="close" size={24} strokeWidth={2.4} />
          </button>
          <h1 className={`library-import-title ${typeClass("pageTitle")}`}>{title}</h1>
        </header>

        <div className="library-entry-body">{children}</div>

        <footer className="library-entry-foot">
          <NocheNextButton label={buttonLabel} small onPress={onSubmit} />
        </footer>
      </div>
    </NocheScreen>
  );
}

/** Full-screen input opened from the "Paste text" tile (`import_screen.dart:949-1045`). */
export function PasteTextScreen({
  course,
  courseDir,
  busy,
  onSubmit,
  onClose,
}: {
  readonly course: CourseLanguage;
  readonly courseDir: "ltr" | "rtl";
  readonly busy: boolean;
  readonly onSubmit: (title: string, rawText: string) => void;
  readonly onClose: () => void;
}): ReactElement {
  const [title, setTitle] = useState("");
  const [body, setBody] = useState("");
  const canSubmit = !busy && body.trim().length > 0;
  const inputCourseAttrs = courseAttributes(course);

  const handleSubmit = (): void => {
    if (!canSubmit) return;
    onSubmit(title, body);
  };

  return (
    <EntryScreen
      courseDir={courseDir}
      testId="paste-text-screen"
      title={LibraryWording.pasteScreenTitle}
      buttonLabel={LibraryWording.pasteAddButton}
      onSubmit={canSubmit ? handleSubmit : undefined}
      onClose={onClose}
    >
      <div className="library-entry-paste">
        <label className="library-entry-field">
          <span className={`library-entry-label ${typeClass("labelStrong")}`}>
            {LibraryWording.pasteTitleLabel}
          </span>
          <input
            type="text"
            {...inputCourseAttrs}
            dir={courseDir}
            translate="no"
            className={`library-entry-input ${typeClass("body")}`}
            value={title}
            onChange={(event) => {
              setTitle(event.target.value);
            }}
          />
        </label>

        <label className="library-entry-field library-entry-field--grow">
          <span className="noche-visually-hidden">{LibraryWording.pasteBodyHint}</span>
          <textarea
            {...inputCourseAttrs}
            dir={courseDir}
            translate="no"
            className={`library-entry-textarea ${typeClass("body")}`}
            value={body}
            placeholder={LibraryWording.pasteBodyHint}
            onChange={(event) => {
              setBody(event.target.value);
            }}
          />
        </label>
      </div>
    </EntryScreen>
  );
}

/** Full-screen input opened from the "Web page" tile (`web_page_screen.dart:12-81`). */
export function WebPageScreen({
  courseDir,
  busy,
  error,
  onClearError,
  onSubmit,
  onClose,
}: {
  readonly courseDir: "ltr" | "rtl";
  readonly busy: boolean;
  readonly error: string | null;
  readonly onClearError?: () => void;
  readonly onSubmit: (rawAddress: string) => void;
  readonly onClose: () => void;
}): ReactElement {
  const [address, setAddress] = useState("");
  const canSubmit = !busy && address.trim().length > 0;

  const handleSubmit = (): void => {
    if (!canSubmit) return;
    onSubmit(address);
  };

  return (
    <EntryScreen
      courseDir={courseDir}
      testId="web-page-screen"
      title={LibraryWording.webPageScreenTitle}
      buttonLabel={LibraryWording.webPageAddButton}
      onSubmit={canSubmit ? handleSubmit : undefined}
      onClose={onClose}
    >
      <div className="library-entry-web">
        <label className="library-entry-field">
          <span className={`library-entry-label ${typeClass("labelStrong")}`}>
            {LibraryWording.webPageAddressLabel}
          </span>
          <input
            type="url"
            dir="ltr"
            className={`library-entry-input ${typeClass("body")}`}
            value={address}
            placeholder={LibraryWording.webPageAddressHint}
            onChange={(event) => {
              setAddress(event.target.value);
              onClearError?.();
            }}
            onKeyDown={(event) => {
              if (event.key === "Enter" && canSubmit) {
                event.preventDefault();
                handleSubmit();
              }
            }}
          />
        </label>

        {error !== null ? (
          <p className={`library-entry-error ${typeClass("bodySmall")}`} role="alert">
            {error}
          </p>
        ) : null}
      </div>
    </EntryScreen>
  );
}
