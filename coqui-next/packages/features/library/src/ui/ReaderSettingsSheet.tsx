import type { CSSProperties, ReactElement } from "react";
import {
  NocheIcon,
  type NocheIconName,
  NocheSectionLabel,
  NocheSwitchRow,
  a11yLabel,
  typeClass,
} from "@coqui/ui";
import {
  type ReaderFont,
  type ReaderLineSpacing,
  type ReaderPageTheme,
  type ReaderSettings,
} from "../reader-model.ts";
import { ReaderTexts } from "../wording.ts";
import "./reader.css";

const READER_FONT_OPTIONS: readonly {
  readonly value: ReaderFont;
  readonly label: string;
  readonly sampleClass: string;
}[] = [
  { value: "literata", label: "Literata", sampleClass: typeClass("bookBody") },
  { value: "atkinson", label: "Atkinson", sampleClass: typeClass("bookBodyAtkinson") },
  { value: "lexend", label: "Lexend", sampleClass: typeClass("bookBodyLexend") },
];

const READER_SPACING_OPTIONS: readonly {
  readonly value: ReaderLineSpacing;
  readonly icon: NocheIconName;
  readonly label: string;
}[] = [
  { value: "tight", icon: "lineSpacingTight", label: a11yLabel("lineSpacingTight") },
  { value: "normal", icon: "lineSpacingNormal", label: a11yLabel("lineSpacingNormal") },
  { value: "loose", icon: "lineSpacingLoose", label: a11yLabel("lineSpacingLoose") },
];

const READER_THEME_OPTIONS: readonly {
  readonly value: ReaderPageTheme;
  readonly label: string;
}[] = [
  { value: "night", label: a11yLabel("pageNight") },
  { value: "sepia", label: a11yLabel("pageSepia") },
  { value: "day", label: a11yLabel("pageDay") },
];

const SIZE_STEP_COUNT = 7;

export interface ReaderSettingsSheetProps {
  readonly open: boolean;
  readonly settings: ReaderSettings;
  readonly canListen?: boolean;
  readonly onChange: (next: ReaderSettings) => void;
  readonly onClose: () => void;
}

/**
 * No-scrim Text and page settings sheet (`reader_settings_sheet.dart`): keeps the book page
 * visible live behind the sheet while changing size, font, line spacing, page colour, or helpers.
 */
export function ReaderSettingsSheet({
  open,
  settings,
  onChange,
  onClose,
}: ReaderSettingsSheetProps): ReactElement | null {
  if (!open) return null;

  const stepText = `Step ${String(settings.step)} of ${String(SIZE_STEP_COUNT)}`;
  const canDecrease = settings.step > 1;
  const canIncrease = settings.step < SIZE_STEP_COUNT;
  const fontIndex = Math.max(
    0,
    READER_FONT_OPTIONS.findIndex((option) => option.value === settings.font),
  );
  const spacingIndex = Math.max(
    0,
    READER_SPACING_OPTIONS.findIndex((option) => option.value === settings.spacing),
  );
  const pageIndex = Math.max(
    0,
    READER_THEME_OPTIONS.findIndex((option) => option.value === settings.page),
  );

  return (
    <div
      className="library-settings-overlay"
      data-testid="reader-settings-sheet"
      role="region"
      aria-label={ReaderTexts.textSize}
    >
      <button
        type="button"
        className="library-settings-closer"
        data-testid="reader-settings-closer"
        aria-label={a11yLabel("closeTextAndPage")}
        onClick={onClose}
      />
      <div className="library-settings-surface">
        <span className="library-settings-handle" aria-hidden="true" />
        <div className="library-settings-body">
          <NocheSectionLabel
            label={ReaderTexts.textSizeLabel}
            bottomGap={8}
            trailing={<span className={`library-settings-step ${typeClass("label")}`}>{stepText}</span>}
          />
          <div className="library-settings-size-row">
            <button
              type="button"
              className="noche-pressable library-settings-size-btn"
              aria-label={a11yLabel("smallerText")}
              disabled={!canDecrease}
              onClick={() => {
                onChange(settings.copyWith({ step: Math.max(1, settings.step - 1) }));
              }}
            >
              <span className={`library-settings-size-a library-settings-size-a--sm ${typeClass("bookTitle")}`}>
                A
              </span>
            </button>
            <div className="library-settings-dashes" role="img" aria-label={stepText}>
              {Array.from({ length: SIZE_STEP_COUNT }, (_, index) => (
                <span
                  key={index}
                  className="library-settings-dash"
                  data-active={index < settings.step ? "true" : "false"}
                />
              ))}
            </div>
            <button
              type="button"
              className="noche-pressable library-settings-size-btn"
              aria-label={a11yLabel("largerText")}
              disabled={!canIncrease}
              onClick={() => {
                onChange(settings.copyWith({ step: Math.min(SIZE_STEP_COUNT, settings.step + 1) }));
              }}
            >
              <span className={`library-settings-size-a library-settings-size-a--lg ${typeClass("bookTitle")}`}>
                A
              </span>
            </button>
          </div>

          <div className="library-settings-section">
            <NocheSectionLabel label={ReaderTexts.fontLabel} bottomGap={8} />
            <div
              className="library-settings-fonts"
              role="radiogroup"
              aria-label={a11yLabel("font")}
              data-testid="reader-font-group"
              style={{ "--library-font-index": fontIndex } as CSSProperties}
            >
              <span className="library-settings-font-indicator" aria-hidden="true" />
              {READER_FONT_OPTIONS.map((option) => {
                const selected = settings.font === option.value;
                return (
                  <button
                    key={option.value}
                    type="button"
                    role="radio"
                    aria-checked={selected}
                    aria-label={option.label}
                    className="noche-pressable library-settings-font-tile"
                    data-selected={selected ? "true" : "false"}
                    onClick={() => {
                      onChange(settings.withFont(option.value));
                    }}
                  >
                    <span className={`library-settings-font-preview ${option.sampleClass}`} aria-hidden="true">
                      Ag
                    </span>
                    <span className={`library-settings-font-name ${typeClass(selected ? "tabLabelOn" : "tabLabel")}`}>
                      {option.label}
                    </span>
                  </button>
                );
              })}
            </div>
            <p className={`library-settings-font-help ${typeClass("bodySmall")}`}>
              {ReaderTexts.fontHelpLine}
            </p>
          </div>

          <div className="library-settings-pair">
            <div className="library-settings-col">
              <NocheSectionLabel label={ReaderTexts.lineSpacingLabel} bottomGap={8} />
              <div
                className="library-settings-spacing"
                role="radiogroup"
                aria-label={a11yLabel("lineSpacing")}
                data-testid="reader-line-spacing-control"
                style={{ "--library-spacing-index": spacingIndex } as CSSProperties}
              >
                <span className="library-settings-spacing-thumb" aria-hidden="true" />
                {READER_SPACING_OPTIONS.map((option) => {
                  const selected = settings.spacing === option.value;
                  return (
                    <button
                      key={option.value}
                      type="button"
                      role="radio"
                      aria-checked={selected}
                      aria-label={option.label}
                      className="noche-pressable library-settings-spacing-btn"
                      data-selected={selected ? "true" : "false"}
                      onClick={() => {
                        onChange(settings.copyWith({ spacing: option.value }));
                      }}
                    >
                      <NocheIcon icon={option.icon} size={22} strokeWidth={2} />
                    </button>
                  );
                })}
              </div>
            </div>

            <div className="library-settings-col">
              <NocheSectionLabel label={ReaderTexts.pageThemeLabel} bottomGap={8} />
              <div
                className="library-settings-pages"
                role="radiogroup"
                aria-label={a11yLabel("pageColour")}
                data-testid="reader-page-color-control"
                style={{ "--library-page-index": pageIndex } as CSSProperties}
              >
                <span className="library-settings-page-ring" aria-hidden="true" />
                {READER_THEME_OPTIONS.map((option) => {
                  const selected = settings.page === option.value;
                  return (
                    <button
                      key={option.value}
                      type="button"
                      role="radio"
                      aria-checked={selected}
                      aria-label={option.label}
                      className={`noche-pressable library-settings-page-swatch library-settings-page-swatch--${option.value}`}
                      data-selected={selected ? "true" : "false"}
                      onClick={() => {
                        onChange(settings.copyWith({ page: option.value }));
                      }}
                    >
                      <span className={`library-settings-page-a ${typeClass("bookTitle")}`} aria-hidden="true">
                        A
                      </span>
                    </button>
                  );
                })}
              </div>
            </div>
          </div>

          <div className="library-settings-switches">
            <NocheSwitchRow
              label={ReaderTexts.underlineLearningWords}
              checked={settings.underlineWords}
              onChange={(checked) => {
                onChange(settings.copyWith({ underlineWords: checked }));
              }}
            />
            <NocheSwitchRow
              label={ReaderTexts.lightUpSentence}
              checked={settings.lightUpSentence}
              onChange={(checked) => {
                onChange(settings.copyWith({ lightUpSentence: checked }));
              }}
            />
          </div>
        </div>
      </div>
    </div>
  );
}
