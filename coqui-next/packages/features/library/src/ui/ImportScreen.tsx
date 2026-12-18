import { type ReactElement, useCallback, useEffect, useMemo, useRef, useState } from "react";
import { courseLanguage } from "@coqui/contracts";
import {
  NocheIcon,
  NocheNextButton,
  NocheOutlineButton,
  NocheScreen,
  NocheSheet,
  typeClass,
} from "@coqui/ui";
import {
  BookImporter,
  type ImportBookResult,
  type ImportErrorItem,
  type ImportJobState,
  SUPPORTED_IMPORT_EXTENSIONS,
  SUPPORTED_IMPORT_FORMATS,
} from "../book-importer.ts";
import { ImportFailure } from "../parsers/document-ast.ts";
import { parseWebPageAddress, sharedWebAddress } from "../parsers/web-page-parser.ts";
import type { ReadingStore } from "../reading.ts";
import { useLibraryServices } from "../services.ts";
import { LibraryWording } from "../wording.ts";
import {
  AddingNowCard,
  ImportErrorCard,
  ReadyBookCard,
  SourceTile,
} from "./ImportCards.tsx";
import { SectionLabel } from "./LibraryPieces.tsx";
import "./library.css";
import "./import.css";

export interface ImportScreenProps {
  readonly store: ReadingStore;
  readonly isWeb?: boolean;
  readonly onOpenBook: (bookId: string) => void;
  readonly onClose: () => void;
}

function PasteTextSheet({
  open,
  busy,
  onSubmit,
  onClose,
}: {
  readonly open: boolean;
  readonly busy: boolean;
  readonly onSubmit: (title: string, rawText: string) => void;
  readonly onClose: () => void;
}): ReactElement {
  const [title, setTitle] = useState("");
  const [body, setBody] = useState("");

  const handleSubmit = (): void => {
    if (busy || body.trim().length === 0) return;
    onSubmit(title, body);
    setTitle("");
    setBody("");
  };

  return (
    <NocheSheet
      open={open}
      title={LibraryWording.pasteScreenTitle}
      closeLabel={LibraryWording.importClose}
      onClose={onClose}
    >
      <div className="library-stack-gap">
        <label className="library-stack-gap">
          <span className={typeClass("labelStrong")}>{LibraryWording.pasteTitleLabel}</span>
          <input
            type="text"
            className={`library-input ${typeClass("body")}`}
            value={title}
            onChange={(event) => {
              setTitle(event.target.value);
            }}
          />
        </label>

        <label className="library-stack-gap">
          <span className={typeClass("labelStrong")}>{LibraryWording.pasteBodyHint}</span>
          <textarea
            className={`library-textarea ${typeClass("body")}`}
            rows={6}
            value={body}
            placeholder={LibraryWording.pasteBodyHint}
            onChange={(event) => {
              setBody(event.target.value);
            }}
          />
        </label>

        <div className="library-row-between">
          <NocheOutlineButton label={LibraryWording.cancel} onPress={onClose} />
          <NocheNextButton
            label={LibraryWording.pasteAddButton}
            small
            onPress={handleSubmit}
          />
        </div>
      </div>
    </NocheSheet>
  );
}

function WebPageSheet({
  open,
  busy,
  error,
  onSubmit,
  onClose,
}: {
  readonly open: boolean;
  readonly busy: boolean;
  readonly error: string | null;
  readonly onSubmit: (rawAddress: string) => void;
  readonly onClose: () => void;
}): ReactElement {
  const [address, setAddress] = useState("");

  const handleSubmit = (): void => {
    if (busy) return;
    onSubmit(address);
  };

  return (
    <NocheSheet
      open={open}
      title={LibraryWording.webPageScreenTitle}
      closeLabel={LibraryWording.importClose}
      onClose={onClose}
    >
      <div className="library-stack-gap">
        <label className="library-stack-gap">
          <span className={typeClass("labelStrong")}>{LibraryWording.webPageAddressLabel}</span>
          <input
            type="url"
            className={`library-input ${typeClass("body")}`}
            value={address}
            placeholder={LibraryWording.webPageAddressHint}
            onChange={(event) => {
              setAddress(event.target.value);
            }}
          />
        </label>

        {error ? (
          <p className={typeClass("bodySmall")} role="alert">
            {error}
          </p>
        ) : null}

        <div className="library-row-between">
          <NocheOutlineButton label={LibraryWording.cancel} onPress={onClose} />
          <NocheNextButton
            label={LibraryWording.webPageAddButton}
            small
            onPress={handleSubmit}
          />
        </div>
      </div>
    </NocheSheet>
  );
}

export function ImportScreen({
  store,
  isWeb = false,
  onOpenBook,
  onClose,
}: ImportScreenProps): ReactElement {
  const {
    courseCatalog,
    language,
    progressStore,
    clock,
    appNavigator,
    filePicker,
    webPageFetcher,
    scannedPageReader,
    shareInbox,
    documentParser,
  } = useLibraryServices();
  const course = courseLanguage(courseCatalog);
  const uiCourse = useMemo(
    () => ({ lang: course.code, script: course.script }),
    [course.code, course.script],
  );

  const [jobs, setJobs] = useState<readonly ImportJobState[]>([]);
  const [ready, setReady] = useState<readonly ImportBookResult[]>([]);
  const [errors, setErrors] = useState<readonly ImportErrorItem[]>([]);

  const [pasteOpen, setPasteOpen] = useState(false);
  const [webOpen, setWebOpen] = useState(false);
  const [webAddressError, setWebAddressError] = useState<string | null>(null);

  const jobSeqRef = useRef(0);
  const nextJobId = useCallback((): string => {
    jobSeqRef.current += 1;
    return `job-${String(jobSeqRef.current)}`;
  }, []);

  const importer = useMemo(
    () =>
      new BookImporter({
        store,
        progress: progressStore,
        language,
        clock,
        scannedPageReader,
        isWeb,
        documentParser,
      }),
    [clock, documentParser, isWeb, language, progressStore, scannedPageReader, store],
  );

  const upsertJob = useCallback((state: ImportJobState): void => {
    setJobs((prev) => {
      const idx = prev.findIndex((item) => item.id === state.id);
      if (idx < 0) return [state, ...prev];
      const next = [...prev];
      next[idx] = state;
      return next;
    });
  }, []);

  const removeJob = useCallback((jobId: string): void => {
    setJobs((prev) => prev.filter((item) => item.id !== jobId));
  }, []);

  const pushFailure = useCallback((jobId: string, fileName: string, err: unknown): void => {
    if (err instanceof ImportFailure) {
      setErrors((prev) => [
        { id: jobId, fileName, reason: err.message, locked: err.locked },
        ...prev,
      ]);
    } else {
      setErrors((prev) => [
        { id: jobId, fileName, reason: LibraryWording.errorCouldNotAdd },
        ...prev,
      ]);
    }
  }, []);

  const runPickedFile = useCallback(
    async (file: { readonly name: string; readonly bytes: Uint8Array }): Promise<void> => {
      const jobId = nextJobId();
      try {
        const result = await importer.importFile(file, {
          jobId,
          onProgress: upsertJob,
        });
        setReady((prev) => [result, ...prev]);
      } catch (err: unknown) {
        pushFailure(jobId, file.name, err);
      } finally {
        removeJob(jobId);
      }
    },
    [importer, nextJobId, pushFailure, removeJob, upsertJob],
  );

  const runWebPage = useCallback(
    async (url: URL, closeModalOnStart: boolean): Promise<void> => {
      if (!webPageFetcher) {
        setWebAddressError(LibraryWording.errorWebPageUnavailable);
        return;
      }
      setWebAddressError(null);
      if (closeModalOnStart) {
        setWebOpen(false);
      }
      const jobId = nextJobId();
      try {
        const result = await importer.importWebPage(url, {
          fetcher: webPageFetcher,
          jobId,
          onProgress: upsertJob,
        });
        setReady((prev) => [result, ...prev]);
      } catch (err: unknown) {
        pushFailure(jobId, url.hostname, err);
      } finally {
        removeJob(jobId);
      }
    },
    [importer, nextJobId, pushFailure, removeJob, upsertJob, webPageFetcher],
  );

  const runPasted = useCallback(
    async (title: string, rawText: string): Promise<void> => {
      const jobId = nextJobId();
      const label =
        title.trim().length > 0 ? title.trim() : LibraryWording.pasteTextTile;
      try {
        const result = await importer.importPastedText({
          rawText,
          title,
          jobId,
          onProgress: upsertJob,
        });
        setReady((prev) => [result, ...prev]);
      } catch (err: unknown) {
        pushFailure(jobId, label, err);
      } finally {
        removeJob(jobId);
      }
    },
    [importer, nextJobId, pushFailure, removeJob, upsertJob],
  );

  const drainShareInbox = useCallback(async (): Promise<void> => {
    if (!shareInbox) return;
    const sharedItems = shareInbox.takePending();
    for (const item of sharedItems) {
      if (item.type === "file") {
        await runPickedFile(item.file);
      } else {
        const sharedUrlText = sharedWebAddress(item.text);
        const sharedUrl = sharedUrlText ? parseWebPageAddress(sharedUrlText) : null;
        if (sharedUrl !== null) {
          await runWebPage(sharedUrl, false);
        } else {
          await runPasted(item.subject ?? "", item.text);
        }
      }
    }
  }, [runPasted, runPickedFile, runWebPage, shareInbox]);

  useEffect(() => {
    if (shareInbox?.hasPending) {
      void drainShareInbox();
    }
    if (!shareInbox) return;
    return shareInbox.arrived.subscribe(() => {
      void drainShareInbox();
    });
  }, [drainShareInbox, shareInbox]);

  const handleChooseFiles = useCallback(async (): Promise<void> => {
    if (!filePicker) {
      setErrors((prev) => [
        {
          id: nextJobId(),
          fileName: LibraryWording.chooseFileButton,
          reason: LibraryWording.errorPickerUnavailable,
        },
        ...prev,
      ]);
      return;
    }
    const picked = await filePicker.pick({
      allowedExtensions: SUPPORTED_IMPORT_EXTENSIONS,
    });
    if (picked !== null) {
      await runPickedFile(picked);
    }
  }, [filePicker, nextJobId, runPickedFile]);

  return (
    <NocheScreen>
      <div
        className="library-import library-root"
        data-testid="import-screen"
        dir={language.direction === "rtl" ? "rtl" : "ltr"}
      >
        <header className="library-import-header">
          <button
            type="button"
            className="noche-pressable library-import-close"
            aria-label={LibraryWording.importClose}
            onClick={onClose}
          >
            <NocheIcon icon="close" size={24} strokeWidth={2.4} />
          </button>
          <h1 className={`library-import-title ${typeClass("pageTitle")}`}>
            {LibraryWording.importTitle}
          </h1>
        </header>

        <div className="library-import-scroll">
          <p className={`library-import-intro ${typeClass("body")}`}>
            {LibraryWording.importIntro(SUPPORTED_IMPORT_FORMATS)}
          </p>

          {jobs.length > 0 ? (
            <section className="library-import-section" aria-label={LibraryWording.addingNowHeading}>
              <SectionLabel text={LibraryWording.addingNowHeading} bottomGap={12} />
              {jobs.map((job) => (
                <AddingNowCard key={job.id} job={job} />
              ))}
            </section>
          ) : null}

          {ready.length > 0 ? (
            <section className="library-import-section" aria-label={LibraryWording.readyHeading}>
              <SectionLabel text={LibraryWording.readyHeading} bottomGap={12} />
              {ready.map((item) => (
                <ReadyBookCard
                  key={item.book.id}
                  item={item}
                  course={uiCourse}
                  isWeb={isWeb}
                  onOpen={() => {
                    onOpenBook(item.book.id);
                  }}
                />
              ))}
            </section>
          ) : null}

          {errors.length > 0 ? (
            <section
              className="library-import-section"
              data-gap={ready.length > 0 || jobs.length > 0 ? "small" : "large"}
              aria-live="polite"
            >
              {errors.map((err) => (
                <ImportErrorCard
                  key={err.id}
                  error={err}
                  onDismiss={() => {
                    setErrors((prev) => prev.filter((item) => item.id !== err.id));
                  }}
                />
              ))}
            </section>
          ) : null}
        </div>

        <footer className="library-import-foot">
          <div className="library-import-tiles">
            <SourceTile
              icon="clipboard"
              label={LibraryWording.pasteTextTile}
              onPress={() => {
                setPasteOpen(true);
              }}
            />
            <SourceTile
              icon="link"
              label={LibraryWording.webPageTile}
              onPress={() => {
                setWebAddressError(null);
                setWebOpen(true);
              }}
            />
            <SourceTile
              icon="video"
              label={LibraryWording.youTubeTile}
              onPress={() => {
                appNavigator.go({ type: "videosRoute" });
              }}
            />
          </div>
          <NocheNextButton
            label={LibraryWording.chooseFileButton}
            small
            onPress={() => {
              void handleChooseFiles();
            }}
          />
          {shareInbox ? (
            <p className={`library-import-share ${typeClass("bodySmall")}`}>
              {LibraryWording.shareLine}
            </p>
          ) : null}
        </footer>

        <PasteTextSheet
          open={pasteOpen}
          busy={jobs.length > 0}
          onSubmit={(title, body) => {
            setPasteOpen(false);
            void runPasted(title, body);
          }}
          onClose={() => {
            setPasteOpen(false);
          }}
        />

        <WebPageSheet
          open={webOpen}
          busy={jobs.length > 0}
          error={webAddressError}
          onSubmit={(rawAddress) => {
            const parsed = parseWebPageAddress(rawAddress);
            if (!parsed) {
              setWebAddressError(LibraryWording.errorWebPageAddress);
              return;
            }
            void runWebPage(parsed, true);
          }}
          onClose={() => {
            setWebOpen(false);
          }}
        />
      </div>
    </NocheScreen>
  );
}
