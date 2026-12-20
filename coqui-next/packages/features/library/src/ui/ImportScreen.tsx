import { type ReactElement, useCallback, useEffect, useMemo, useRef, useState } from "react";
import { courseLanguage } from "@coqui/contracts";
import {
  NocheIcon,
  NocheNextButton,
  NocheScreen,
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
import { PasteTextScreen, WebPageScreen } from "./ImportEntryScreens.tsx";
import { SectionLabel } from "./LibraryPieces.tsx";
import "./library.css";
import "./import.css";

export interface ImportScreenProps {
  readonly store: ReadingStore;
  readonly isWeb?: boolean | undefined;
  readonly onOpenBook: (bookId: string) => void;
  readonly onClose: () => void;
}

export function ImportScreen({
  store,
  isWeb,
  onOpenBook,
  onClose,
}: ImportScreenProps): ReactElement {
  const {
    courseCatalog,
    language,
    progressStore,
    clock,
    appInfo,
    appNavigator,
    filePicker,
    webPageFetcher,
    scannedPageReader,
    shareInbox,
    documentParser,
  } = useLibraryServices();
  const resolvedIsWeb = isWeb ?? appInfo.isWeb;
  const webPageUnavailable = webPageFetcher === null;
  const course = courseLanguage(courseCatalog);
  const uiCourse = useMemo(
    () => ({ lang: course.code, script: course.script }),
    [course.code, course.script],
  );

  const [jobs, setJobs] = useState<readonly ImportJobState[]>([]);
  const [ready, setReady] = useState<readonly ImportBookResult[]>([]);
  const [errors, setErrors] = useState<readonly ImportErrorItem[]>([]);

  const [subScreen, setSubScreen] = useState<"main" | "paste" | "web">("main");
  const [webAddressError, setWebAddressError] = useState<string | null>(null);
  const pasteTileRef = useRef<HTMLButtonElement | null>(null);
  const webTileRef = useRef<HTMLButtonElement | null>(null);
  const returnFocusTargetRef = useRef<"paste" | "web" | null>(null);
  const newestErrorRef = useRef<HTMLDivElement | null>(null);
  const pendingScrollErrorIdRef = useRef<string | null>(null);

  useEffect(() => {
    if (subScreen !== "main") return;
    const target = returnFocusTargetRef.current;
    if (target === null) return;
    returnFocusTargetRef.current = null;
    if (target === "paste") pasteTileRef.current?.focus();
    else webTileRef.current?.focus();
  }, [subScreen]);

  useEffect(() => {
    if (subScreen !== "main") return;
    const pendingId = pendingScrollErrorIdRef.current;
    if (pendingId === null || errors[0]?.id !== pendingId) return;
    pendingScrollErrorIdRef.current = null;
    const card = newestErrorRef.current;
    if (card !== null && typeof card.scrollIntoView === "function") {
      card.scrollIntoView({ block: "nearest", behavior: "auto" });
    }
  }, [errors, subScreen]);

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
        isWeb: resolvedIsWeb,
        documentParser,
      }),
    [clock, documentParser, language, progressStore, resolvedIsWeb, scannedPageReader, store],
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
    pendingScrollErrorIdRef.current = jobId;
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
        returnFocusTargetRef.current = "web";
        setSubScreen("main");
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
      const jobId = nextJobId();
      pendingScrollErrorIdRef.current = jobId;
      setErrors((prev) => [
        {
          id: jobId,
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

  const courseDir = language.direction === "rtl" ? "rtl" : "ltr";

  if (subScreen === "paste") {
    return (
      <PasteTextScreen
        course={uiCourse}
        courseDir={courseDir}
        busy={jobs.length > 0}
        onSubmit={(title, body) => {
          returnFocusTargetRef.current = "paste";
          setSubScreen("main");
          void runPasted(title, body);
        }}
        onClose={() => {
          returnFocusTargetRef.current = "paste";
          setSubScreen("main");
        }}
      />
    );
  }

  if (subScreen === "web" && webPageFetcher !== null) {
    return (
      <WebPageScreen
        courseDir={courseDir}
        busy={jobs.length > 0}
        error={webAddressError}
        onClearError={() => {
          setWebAddressError(null);
        }}
        onSubmit={(rawAddress) => {
          const parsed = parseWebPageAddress(rawAddress);
          if (!parsed) {
            setWebAddressError(LibraryWording.errorWebPageAddress);
            return;
          }
          void runWebPage(parsed, true);
        }}
        onClose={() => {
          setWebAddressError(null);
          returnFocusTargetRef.current = "web";
          setSubScreen("main");
        }}
      />
    );
  }

  return (
    <NocheScreen>
      <div
        className="library-import library-root"
        data-testid="import-screen"
        dir={courseDir}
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
                  isWeb={resolvedIsWeb}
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
              {errors.map((err, index) => (
                <ImportErrorCard
                  key={err.id}
                  error={err}
                  cardRef={index === 0 ? newestErrorRef : undefined}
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
              buttonRef={pasteTileRef}
              icon="clipboard"
              label={LibraryWording.pasteTextTile}
              onPress={() => {
                setSubScreen("paste");
              }}
            />
            <SourceTile
              buttonRef={webTileRef}
              icon="link"
              label={LibraryWording.webPageTile}
              disabled={webPageUnavailable}
              note={
                webPageUnavailable
                  ? resolvedIsWeb
                    ? LibraryWording.webPagePhoneOnlyNote
                    : LibraryWording.webPageUnavailableNote
                  : undefined
              }
              title={
                webPageUnavailable
                  ? resolvedIsWeb
                    ? LibraryWording.errorWebPageOnWeb
                    : LibraryWording.errorWebPageUnavailable
                  : undefined
              }
              onPress={() => {
                if (!webPageFetcher) return;
                setWebAddressError(null);
                setSubScreen("web");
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
      </div>
    </NocheScreen>
  );
}
