import { a11yLabel, CourseText, NocheIcon, NocheSheet, typeClass } from "@coqui/ui";
import type { CoquiServices } from "@coqui/wiring";
import { useEffect, useMemo, useRef, useState, type KeyboardEvent } from "react";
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
  const [focusedCode, setFocusedCode] = useState<string | null>(null);
  const radioRefs = useRef<(HTMLButtonElement | null)[]>([]);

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

  const partition = partitionLanguages(source);
  radioRefs.current.length = partition.yourLanguages.length;

  useEffect(() => {
    setFocusedCode(null);
  }, [open, partition.currentCode]);

  const focusedIndex =
    focusedCode !== null
      ? partition.yourLanguages.findIndex((entry) => entry.language.code === focusedCode)
      : -1;
  const currentIndex = partition.yourLanguages.findIndex(
    (entry) => entry.language.code === partition.currentCode,
  );
  const tabStopIndex = focusedIndex >= 0 ? focusedIndex : currentIndex >= 0 ? currentIndex : 0;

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

  // Arrow keys rove focus across language options without immediately triggering a language
  // switch/app restart; Enter or Space activates the focused radio button natively via onClick.
  const handleRadioKeyDown = (event: KeyboardEvent<HTMLDivElement>): void => {
    const count = partition.yourLanguages.length;
    if (count === 0) return;
    const at = radioRefs.current.findIndex((btn) => btn === event.target);
    if (at < 0) return;
    const rtl = getComputedStyle(event.currentTarget).direction === "rtl";
    const next = (at + 1) % count;
    const previous = (at + count - 1) % count;
    let to: number | undefined;
    switch (event.key) {
      case "Home":
        to = 0;
        break;
      case "End":
        to = count - 1;
        break;
      case "ArrowRight":
        to = rtl ? previous : next;
        break;
      case "ArrowLeft":
        to = rtl ? next : previous;
        break;
      case "ArrowDown":
        to = next;
        break;
      case "ArrowUp":
        to = previous;
        break;
    }
    if (to === undefined) return;
    const nextEntry = partition.yourLanguages[to];
    if (nextEntry === undefined) return;
    event.preventDefault();
    setFocusedCode(nextEntry.language.code);
    radioRefs.current[to]?.focus();
  };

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
            onKeyDown={handleRadioKeyDown}
          >
            {partition.yourLanguages.map((entry, index) => {
              const selected = entry.language.code === partition.currentCode;
              const ariaLabel = selected
                ? `${entry.language.englishName}, ${entry.summaryLine}, current language`
                : `${entry.language.englishName}, ${entry.summaryLine}, ${switchLanguageLabel}`;
              const trimmedPlace = entry.currentPlaceName?.trim() ?? "";
              const hasTrailingPlace =
                entry.placeTotal > 0 &&
                trimmedPlace !== "" &&
                entry.summaryLine.endsWith(trimmedPlace);
              const summaryPrefix = hasTrailingPlace
                ? entry.summaryLine.slice(0, entry.summaryLine.length - trimmedPlace.length)
                : "";
              return (
                <button
                  key={entry.language.code}
                  ref={(el) => {
                    radioRefs.current[index] = el;
                  }}
                  type="button"
                  role="radio"
                  aria-checked={selected}
                  aria-label={ariaLabel}
                  tabIndex={index === tabStopIndex ? 0 : -1}
                  className="profile-language-card"
                  data-testid={`language-card-${entry.language.code}`}
                  onFocus={() => {
                    setFocusedCode(entry.language.code);
                  }}
                  onClick={() => {
                    handleSelectStarted(entry.language.code, partition.currentCode);
                  }}
                >
                  <div className="profile-stack profile-stack--compact">
                    <span className={`${typeClass("row")} profile-text`}>
                      {entry.language.englishName}
                    </span>
                    <span className={`${typeClass("body")} profile-muted`} dir="ltr">
                      {hasTrailingPlace ? (
                        <>
                          {summaryPrefix}
                          <CourseText
                            course={toCourseLanguage(entry.language)}
                            type="body"
                            className="profile-muted"
                          >
                            {trimmedPlace}
                          </CourseText>
                        </>
                      ) : (
                        entry.summaryLine
                      )}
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
