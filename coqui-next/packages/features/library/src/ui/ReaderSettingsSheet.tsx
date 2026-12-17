import type { ReactElement } from "react";
import {
  NocheOutlineButton,
  NochePill,
  NocheSheet,
  typeClass,
} from "@coqui/ui";
import {
  READER_SPEED_VALUES,
  type ReaderFont,
  type ReaderLineSpacing,
  type ReaderPageTheme,
  type ReaderSettings,
} from "../reader-model.ts";
import { ReaderTexts } from "../wording.ts";

const READER_FONT_OPTIONS: readonly { readonly value: ReaderFont; readonly label: string }[] = [
  { value: "literata", label: "Literata" },
  { value: "atkinson", label: "Atkinson" },
  { value: "lexend", label: "Lexend" },
];

const READER_SPACING_OPTIONS: readonly {
  readonly value: ReaderLineSpacing;
  readonly label: string;
}[] = [
  { value: "tight", label: "Tight" },
  { value: "normal", label: "Normal" },
  { value: "loose", label: "Loose" },
];

const READER_THEME_OPTIONS: readonly {
  readonly value: ReaderPageTheme;
  readonly label: string;
}[] = [
  { value: "night", label: "Night" },
  { value: "sepia", label: "Sepia" },
  { value: "day", label: "Day" },
];

const SIZE_STEP_COUNT = 7;

export interface ReaderSettingsSheetProps {
  readonly open: boolean;
  readonly settings: ReaderSettings;
  readonly canListen: boolean;
  readonly onChange: (next: ReaderSettings) => void;
  readonly onClose: () => void;
}

export function ReaderSettingsSheet({
  open,
  settings,
  canListen,
  onChange,
  onClose,
}: ReaderSettingsSheetProps): ReactElement {
  return (
    <NocheSheet
      open={open}
      title={ReaderTexts.textSize}
      closeLabel={ReaderTexts.close}
      onClose={onClose}
    >
      <div className="library-stack-gap">
        <div className="library-stack-gap">
          <span className={typeClass("labelStrong")}>{ReaderTexts.textSizeLabel}</span>
          <div className="library-row-between">
            <NocheOutlineButton
              label={ReaderTexts.smallerText}
              ariaLabel={ReaderTexts.smallerText}
              onPress={() => {
                onChange(settings.copyWith({ step: Math.max(1, settings.step - 1) }));
              }}
            />
            <div className="library-settings-dots" aria-hidden="true">
              {Array.from({ length: SIZE_STEP_COUNT }, (_, index) => {
                const active = index < settings.step;
                return (
                  <span
                    key={index}
                    className={`library-settings-dot ${
                      active ? "library-settings-dot--active" : ""
                    }`}
                  />
                );
              })}
            </div>
            <NocheOutlineButton
              label={ReaderTexts.largerText}
              ariaLabel={ReaderTexts.largerText}
              onPress={() => {
                onChange(
                  settings.copyWith({ step: Math.min(SIZE_STEP_COUNT, settings.step + 1) }),
                );
              }}
            />
          </div>
        </div>

        <div className="library-stack-gap">
          <span className={typeClass("labelStrong")}>{ReaderTexts.fontLabel}</span>
          <div className="library-row-gap">
            {READER_FONT_OPTIONS.map((option) => (
              <NochePill
                key={option.value}
                label={option.label}
                selected={settings.font === option.value}
                onPress={() => {
                  onChange(settings.withFont(option.value));
                }}
              />
            ))}
          </div>
        </div>

        <div className="library-stack-gap">
          <span className={typeClass("labelStrong")}>{ReaderTexts.lineSpacingLabel}</span>
          <div className="library-row-gap">
            {READER_SPACING_OPTIONS.map((option) => (
              <NochePill
                key={option.value}
                label={option.label}
                selected={settings.spacing === option.value}
                onPress={() => {
                  onChange(settings.copyWith({ spacing: option.value }));
                }}
              />
            ))}
          </div>
        </div>

        <div className="library-stack-gap">
          <span className={typeClass("labelStrong")}>{ReaderTexts.pageThemeLabel}</span>
          <div className="library-row-gap">
            {READER_THEME_OPTIONS.map((option) => {
              const selected = settings.page === option.value;
              return (
                <button
                  key={option.value}
                  type="button"
                  aria-pressed={selected}
                  className={`library-theme-tile library-theme-tile--${option.value} ${
                    selected ? "library-theme-tile--selected" : ""
                  } ${typeClass("button")}`}
                  onClick={() => {
                    onChange(settings.copyWith({ page: option.value }));
                  }}
                >
                  {option.label}
                </button>
              );
            })}
          </div>
        </div>

        <div className="library-stack-gap">
          <span className={typeClass("labelStrong")}>{ReaderTexts.readingHelpersLabel}</span>
          <div className="library-row-gap">
            <NochePill
              label={ReaderTexts.underlineLearningWords}
              selected={settings.underlineWords}
              onPress={() => {
                onChange(settings.copyWith({ underlineWords: !settings.underlineWords }));
              }}
            />
            {canListen ? (
              <NochePill
                label={ReaderTexts.lightUpSentence}
                selected={settings.lightUpSentence}
                onPress={() => {
                  onChange(
                    settings.copyWith({ lightUpSentence: !settings.lightUpSentence }),
                  );
                }}
              />
            ) : null}
          </div>
        </div>

        {canListen ? (
          <div className="library-stack-gap">
            <span className={typeClass("labelStrong")}>{ReaderTexts.playbackSpeedLabel}</span>
            <div className="library-row-gap">
              {READER_SPEED_VALUES.map((speed) => (
                <NochePill
                  key={speed}
                  label={`${String(speed)}×`}
                  selected={Math.abs(settings.speed - speed) < 0.01}
                  onPress={() => {
                    onChange(settings.copyWith({ speed }));
                  }}
                />
              ))}
            </div>
          </div>
        ) : null}
      </div>
    </NocheSheet>
  );
}
