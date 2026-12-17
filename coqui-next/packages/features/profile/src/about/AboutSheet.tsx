import { NocheOutlineButton, NocheSheet, typeClass } from "@coqui/ui";
import type { CoquiServices } from "@coqui/wiring";
import { useState } from "react";
import type { ProfileExtras } from "../types.ts";
import {
  aboutContactBody,
  aboutContactHeading,
  aboutDictionaryCredit,
  aboutExportDictionaryBusy,
  aboutExportDictionaryButton,
  aboutExportDictionaryFailed,
  aboutExportDictionarySuccess,
  aboutExportDictionaryUnavailable,
  aboutDictionaryHeading,
  aboutLicensesHeading,
  aboutLicensesRow,
  aboutPrivacyBody,
  aboutPrivacyHeading,
  aboutRow,
} from "../wording.ts";
import { exportDictionaryBundle } from "./dictionary-export.ts";
import { LicensesView } from "./LicensesView.tsx";

export interface AboutSheetProps {
  readonly open: boolean;
  readonly services: CoquiServices;
  readonly extras?: ProfileExtras | undefined;
  readonly onClose: () => void;
}

/**
 * About sheet (`Yo -> About`): Contact, Privacy, Offline dictionary export
 * (verbatim `es-en.tsv` + `NOTICE.md`), and Licenses browser.
 */
export function AboutSheet({ open, services, extras, onClose }: AboutSheetProps) {
  const [view, setView] = useState<"about" | "licenses">("about");
  const [exportBusy, setExportBusy] = useState(false);
  const [exportMessage, setExportMessage] = useState<string | null>(null);
  const [exportError, setExportError] = useState<string | null>(null);

  const handleClose = (): void => {
    setView("about");
    setExportMessage(null);
    setExportError(null);
    onClose();
  };

  const handleExportDictionary = async (): Promise<void> => {
    if (exportBusy) return;
    services.haptics.tick();
    const source = extras?.dictionaryExport;
    if (source === undefined) {
      setExportMessage(null);
      setExportError(aboutExportDictionaryUnavailable);
      return;
    }

    setExportBusy(true);
    setExportMessage(null);
    setExportError(null);
    try {
      const result = await exportDictionaryBundle({
        source,
        dictionaryFileSaver: extras?.dictionaryFileSaver,
        backupFileSaver: extras?.backupFileSaver,
      });
      setExportBusy(false);
      if (result.cancelled) return;
      if (result.unavailable) {
        setExportError(aboutExportDictionaryUnavailable);
        return;
      }
      if (result.exported) {
        setExportMessage(aboutExportDictionarySuccess(result.places));
      }
    } catch {
      setExportBusy(false);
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
            <div className="profile-align-start">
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
