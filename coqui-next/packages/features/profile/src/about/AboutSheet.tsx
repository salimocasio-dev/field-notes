import { NocheOutlineButton, NocheSheet, typeClass } from "@coqui/ui";
import type { CoquiServices } from "@coqui/wiring";
import { useState } from "react";
import type { ExportedTextFile, ProfileExtras } from "../types.ts";
import {
  aboutContactBody,
  aboutContactHeading,
  aboutDictionaryCredit,
  aboutDictionaryHeading,
  aboutExportDictionaryBusy,
  aboutExportDictionaryButton,
  aboutExportDictionaryFailed,
  aboutExportDictionaryPartialFailed,
  aboutExportDictionaryPartialSaved,
  aboutExportDictionarySavedSummary,
  aboutExportDictionarySuccess,
  aboutExportDictionaryUnavailable,
  aboutExportDictionaryWebNextNotice,
  aboutExportSaveMissingButton,
  aboutLicensesHeading,
  aboutLicensesRow,
  aboutPrivacyBody,
  aboutPrivacyHeading,
  aboutRow,
} from "../wording.ts";
import {
  DICTIONARY_NOTICE_FILE_NAME,
  DICTIONARY_TSV_FILE_NAME,
  exportDictionaryBundle,
  saveSingleDictionaryFile,
  WEB_DOWNLOADS_PLACE,
  type SavedDictionaryFile,
} from "./dictionary-export.ts";
import { LicensesView } from "./LicensesView.tsx";

export interface AboutSheetProps {
  readonly open: boolean;
  readonly services: CoquiServices;
  readonly extras?: ProfileExtras | undefined;
  readonly onClose: () => void;
}

function partialStatusMessage(
  saved: readonly SavedDictionaryFile[],
  missing: readonly ExportedTextFile[],
  usingWebDownload: boolean,
): string {
  const firstSaved = saved[0];
  const firstMissing = missing[0];
  const onlyTsvWeb =
    usingWebDownload &&
    saved.length === 1 &&
    missing.length === 1 &&
    firstSaved !== undefined &&
    firstMissing !== undefined &&
    firstSaved.fileName === DICTIONARY_TSV_FILE_NAME &&
    firstSaved.place === WEB_DOWNLOADS_PLACE &&
    firstMissing.fileName === DICTIONARY_NOTICE_FILE_NAME;
  if (onlyTsvWeb) {
    return aboutExportDictionaryWebNextNotice;
  }
  return aboutExportDictionaryPartialSaved(
    saved,
    missing.map((file) => file.fileName),
  );
}

/**
 * About sheet (`Yo -> About`): Contact, Privacy, Offline dictionary export
 * (verbatim `es-en.tsv` + `NOTICE.md`), and Licenses browser.
 */
export function AboutSheet({ open, services, extras, onClose }: AboutSheetProps) {
  const [view, setView] = useState<"about" | "licenses">("about");
  const [exportBusy, setExportBusy] = useState(false);
  const [savedFiles, setSavedFiles] = useState<readonly SavedDictionaryFile[]>([]);
  const [missingFiles, setMissingFiles] = useState<readonly ExportedTextFile[]>([]);
  const [exportMessage, setExportMessage] = useState<string | null>(null);
  const [exportError, setExportError] = useState<string | null>(null);

  const handleClose = (): void => {
    setView("about");
    setSavedFiles([]);
    setMissingFiles([]);
    setExportMessage(null);
    setExportError(null);
    onClose();
  };

  const handleExportDictionary = async (): Promise<void> => {
    if (exportBusy) return;
    services.haptics.tick();
    const source = extras?.dictionaryExport;
    if (source === undefined) {
      setSavedFiles([]);
      setMissingFiles([]);
      setExportMessage(null);
      setExportError(aboutExportDictionaryUnavailable);
      return;
    }

    const usingWebDownload = extras?.dictionaryFileSaver === undefined && services.appInfo.isWeb;
    setExportBusy(true);
    setExportMessage(null);
    setExportError(null);
    const result = await exportDictionaryBundle({
      source,
      dictionaryFileSaver: extras?.dictionaryFileSaver,
      isWeb: services.appInfo.isWeb,
    });
    setExportBusy(false);

    if (result.status === "complete") {
      setSavedFiles(result.saved);
      setMissingFiles([]);
      setExportMessage(aboutExportDictionarySuccess(result.saved.map((item) => item.place)));
      return;
    }
    if (result.status === "partial") {
      setSavedFiles(result.saved);
      setMissingFiles(result.missing);
      if (result.reason === "failed") {
        setExportMessage(aboutExportDictionarySavedSummary(result.saved));
        setExportError(
          aboutExportDictionaryPartialFailed(result.missing.map((file) => file.fileName)),
        );
      } else {
        setExportMessage(partialStatusMessage(result.saved, result.missing, usingWebDownload));
      }
      return;
    }
    if (result.status === "cancelled") {
      setSavedFiles([]);
      setMissingFiles([]);
      return;
    }
    if (result.status === "unavailable") {
      setSavedFiles([]);
      setMissingFiles([]);
      setExportError(aboutExportDictionaryUnavailable);
      return;
    }
    setSavedFiles([]);
    setMissingFiles([]);
    setExportError(aboutExportDictionaryFailed);
  };

  const handleSaveMissingFile = async (file: ExportedTextFile): Promise<void> => {
    if (exportBusy) return;
    services.haptics.tick();
    const usingWebDownload = extras?.dictionaryFileSaver === undefined && services.appInfo.isWeb;
    setExportBusy(true);
    setExportError(null);
    const outcome = await saveSingleDictionaryFile({
      file,
      dictionaryFileSaver: extras?.dictionaryFileSaver,
      isWeb: services.appInfo.isWeb,
    });
    setExportBusy(false);

    if (outcome.status === "saved") {
      const nextSaved = [...savedFiles, outcome.saved];
      const nextMissing = missingFiles.filter((item) => item.fileName !== file.fileName);
      setSavedFiles(nextSaved);
      setMissingFiles(nextMissing);
      if (nextMissing.length === 0) {
        setExportMessage(aboutExportDictionarySuccess(nextSaved.map((item) => item.place)));
      } else {
        setExportMessage(partialStatusMessage(nextSaved, nextMissing, usingWebDownload));
      }
      return;
    }

    if (outcome.status === "cancelled") {
      setExportMessage(partialStatusMessage(savedFiles, missingFiles, usingWebDownload));
      return;
    }

    if (outcome.status === "unavailable") {
      setExportError(aboutExportDictionaryUnavailable);
      return;
    }

    if (savedFiles.length > 0) {
      setExportMessage(aboutExportDictionarySavedSummary(savedFiles));
      setExportError(aboutExportDictionaryPartialFailed([file.fileName]));
    } else {
      setExportError(aboutExportDictionaryFailed);
    }
  };

  return (
    <NocheSheet
      open={open}
      title={view === "licenses" ? aboutLicensesHeading : aboutRow}
      onClose={handleClose}
    >
      {view === "licenses" ? (
        <LicensesView
          notices={extras?.licenseNotices}
          onBack={() => {
            services.haptics.tick();
            setView("about");
          }}
        />
      ) : (
        <div className="profile-stack" data-testid="about-sheet">
          <section className="profile-stack profile-stack--compact">
            <h3 className={`${typeClass("rowTitle")} profile-text`}>{aboutContactHeading}</h3>
            <p className={`${typeClass("bodySmall")} profile-muted`} data-testid="about-contact">
              {aboutContactBody}
            </p>
          </section>

          <section className="profile-stack profile-stack--compact">
            <h3 className={`${typeClass("rowTitle")} profile-text`}>{aboutPrivacyHeading}</h3>
            <p className={`${typeClass("bodySmall")} profile-muted`} data-testid="about-privacy">
              {aboutPrivacyBody}
            </p>
          </section>

          <section className="profile-stack profile-stack--compact">
            <h3 className={`${typeClass("rowTitle")} profile-text`}>{aboutDictionaryHeading}</h3>
            <p
              className={`${typeClass("bodySmall")} profile-muted`}
              data-testid="about-dictionary-credit"
            >
              {aboutDictionaryCredit}
            </p>
            <div className="profile-pack-actions">
              <NocheOutlineButton
                label={exportBusy ? aboutExportDictionaryBusy : aboutExportDictionaryButton}
                expand={false}
                onPress={
                  exportBusy
                    ? undefined
                    : () => {
                        void handleExportDictionary();
                      }
                }
              />
              {missingFiles.map((file) => (
                <NocheOutlineButton
                  key={file.fileName}
                  label={aboutExportSaveMissingButton(file.fileName)}
                  expand={false}
                  onPress={
                    exportBusy
                      ? undefined
                      : () => {
                          void handleSaveMissingFile(file);
                        }
                  }
                />
              ))}
            </div>
            {exportMessage !== null && (
              <p
                className={`${typeClass("bodySmall")} profile-text`}
                data-testid="dictionary-export-status"
              >
                {exportMessage}
              </p>
            )}
            {exportError !== null && (
              <p
                role="alert"
                className={`${typeClass("bodySmall")} profile-text`}
                data-testid="dictionary-export-error"
              >
                {exportError}
              </p>
            )}
          </section>

          <button
            type="button"
            className="profile-action-row"
            data-testid="about-licenses-row"
            onClick={() => {
              services.haptics.tick();
              setView("licenses");
            }}
          >
            <span className={typeClass("rowTitle")}>{aboutLicensesRow}</span>
            <span className={`${typeClass("rowTitle")} profile-chevron`} aria-hidden="true">
              ›
            </span>
          </button>
        </div>
      )}
    </NocheSheet>
  );
}
