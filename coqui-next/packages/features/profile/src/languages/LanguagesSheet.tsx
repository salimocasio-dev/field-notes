import { a11yLabel, CourseText, NocheIcon, NocheSheet, typeClass } from "@coqui/ui";
import type { CoquiServices } from "@coqui/wiring";
import { useEffect, useMemo, useState } from "react";
import { toCourseLanguage, useWiringServices } from "../services.tsx";
import type { ProfileServicesProps } from "../types.ts";
import {
  addLanguageHeading,
  languagesFootLine,
  languagesRadioGroupA11y,
  languagesSectionA11y,
  languagesSheetTitle,
  switchLanguageLabel,
} from "../wording.ts";
import {
  createServicesLanguagesSource,
  partitionLanguages,
  type LanguageEntry,
  type LanguagesSource,
} from "./languages-data.ts";

export interface LanguagesSheetProps extends ProfileServicesProps {
  readonly open?: boolean;
  readonly source?: LanguagesSource;
  readonly onClose?: () => void;
}

function LanguagesSheetContent({
  open = true,
  services,
  extras,
  source: providedSource,
  onClose,
}: {
  readonly open?: boolean;
  readonly services: CoquiServices;
  readonly extras?: ProfileServicesProps["extras"];
  readonly source?: LanguagesSource | undefined;
  readonly onClose?: (() => void) | undefined;
}) {
  const [, setVersion] = useState(0);

  const source = useMemo(
    () => providedSource ?? createServicesLanguagesSource(services, extras),
    [providedSource, services, extras],
  );

  useEffect(() => {
    if (!open) return undefined;
    return source.changes.subscribe(() => {
      setVersion((v) => v + 1);
    });
  }, [open, source]);

  const handleClose = (): void => {
    if (onClose !== undefined) {
      onClose();
    } else {
      services.appNavigator.back();
    }
  };

  const handleSelectStarted = (code: string, currentCode: string): void => {
    services.haptics.tick();
    if (code === currentCode) {
      handleClose();
      return;
    }
    source.selectLanguage(code);
    services.appNavigator.go({ type: "tabRoute", tab: "map" });
  };

  const handleAddLanguage = (entry: LanguageEntry): void => {
    services.haptics.tick();
    source.selectLanguage(entry.language.code);
    services.appNavigator.go({ type: "tabRoute", tab: "map" });
  };

  const partition = partitionLanguages(source);

  return (
    <NocheSheet
      open={open}
      title={languagesSheetTitle}
      closeLabel={a11yLabel("closeSheet")}
      onClose={handleClose}
    >
      <div
        className="profile-stack"
        data-testid="languages-sheet"
        aria-label={languagesSectionA11y}
      >
        {partition.yourLanguages.length > 0 && (
          <div
            className="profile-radio-list"
            role="radiogroup"
            aria-label={languagesRadioGroupA11y}
          >
            {partition.yourLanguages.map((entry) => {
              const selected = entry.language.code === partition.currentCode;
              const ariaLabel = selected
                ? `${entry.language.englishName}, ${entry.summaryLine}, current language`
                : `${entry.language.englishName}, ${entry.summaryLine}, ${switchLanguageLabel}`;
              return (
                <button
                  key={entry.language.code}
                  type="button"
                  role="radio"
                  aria-checked={selected}
                  aria-label={ariaLabel}
                  className="profile-language-card"
                  data-testid={`language-card-${entry.language.code}`}
                  onClick={() => {
                    handleSelectStarted(entry.language.code, partition.currentCode);
                  }}
                >
                  <div className="profile-stack profile-stack--compact">
                    <span className={`${typeClass("row")} profile-text`}>
                      {entry.language.englishName}
                    </span>
                    <span className={`${typeClass("body")} profile-muted`} dir="ltr">
                      {entry.summaryLine}
                    </span>
                  </div>
                  {selected ? (
                    <span
                      className="profile-language-check"
                      data-testid={`language-check-${entry.language.code}`}
                      aria-hidden="true"
                    >
                      <NocheIcon icon="check" size={18} />
                    </span>
                  ) : (
                    <span
                      className={`${typeClass("button")} profile-muted`}
                      data-testid={`language-switch-${entry.language.code}`}
                    >
                      {switchLanguageLabel}
                    </span>
                  )}
                </button>
              );
            })}
          </div>
        )}

        {partition.addableLanguages.length > 0 && (
          <div className="profile-stack profile-stack--compact">
            <h3 className={`${typeClass("label")} profile-section-label`}>
              {addLanguageHeading}
            </h3>
            <div>
              {partition.addableLanguages.map((entry, index) => {
                const isLast = index === partition.addableLanguages.length - 1;
                return (
                  <button
                    key={entry.language.code}
                    type="button"
                    aria-label={`Add ${entry.language.englishName}`}
                    className={
                      isLast
                        ? "profile-add-language-row profile-add-language-row--last"
                        : "profile-add-language-row"
                    }
                    data-testid={`add-language-${entry.language.code}`}
                    onClick={() => {
                      handleAddLanguage(entry);
                    }}
                  >
                    <span className="profile-add-language-row__names">
                      <span className={`${typeClass("rowTitle")} profile-text`}>
                        {entry.language.englishName}
                      </span>
                      <CourseText
                        course={toCourseLanguage(entry.language)}
                        type="bodyLarge"
                        className="profile-muted"
                      >
                        {entry.language.nativeName}
                      </CourseText>
                    </span>
                    <NocheIcon icon="plus" size={22} />
                  </button>
                );
              })}
            </div>
          </div>
        )}

        <p className={`${typeClass("body")} profile-muted`} dir="ltr">
          {languagesFootLine}
        </p>
      </div>
    </NocheSheet>
  );
}

function LanguagesSheetFromWiring(props: Omit<LanguagesSheetProps, "services">) {
  const services = useWiringServices();
  return <LanguagesSheetContent {...props} services={services} />;
}

/** "Your languages" modal sheet (`LanguagesRoute`). */
export function LanguagesSheet({ services, ...rest }: LanguagesSheetProps) {
  if (services !== undefined) {
    return <LanguagesSheetContent {...rest} services={services} />;
  }
  return <LanguagesSheetFromWiring {...rest} />;
}
