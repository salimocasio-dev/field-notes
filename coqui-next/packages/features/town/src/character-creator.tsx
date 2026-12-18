import type {
  CefrLevel,
  CharacterAppearance,
  CharacterSex,
  TownStageAssetResolver,
} from '@coqui/contracts';
import {
  NocheIcon,
  NocheIconButton,
  NocheNextButton,
  NochePill,
  NocheScreen,
  typeClass,
} from '@coqui/ui';
import { useRef, useState } from 'react';
import { AvatarPreview3D } from './avatar-preview-3d.tsx';
import {
  ACCENT_COLOR_SWATCHES,
  bodiesForLevel,
  HAIR_COLOR_SWATCHES,
  HAIR_STYLES,
  isKidLevel,
  normalizeAppearance,
  PRIMARY_COLOR_SWATCHES,
  SKIN_TONE_SWATCHES,
  STARTER_GEAR,
  turnLeft,
  turnRight,
  type CreatorDirection,
  type CreatorPose,
  type CreatorSwatchOption,
} from './creator-catalog.ts';
import { creatorSwatchPaint, type CreatorSwatchKind } from './creator-swatch-colors.ts';
import { TOWN_WORDING } from './wording.ts';

interface SwatchRowProps {
  readonly label: string;
  readonly kind: CreatorSwatchKind;
  readonly options: readonly CreatorSwatchOption[];
  readonly selectedId: string;
  readonly onSelect: (id: string) => void;
}

/**
 * One row of colour swatches, as a radio group: one stop for the Tab key (the ticked swatch), the
 * arrow keys move the pick along the row, and each swatch is filled with the colour the character
 * gets for it.
 */
function SwatchRow({ label, kind, options, selectedId, onSelect }: SwatchRowProps) {
  const rowRef = useRef<HTMLDivElement>(null);
  const selectedIndex = options.findIndex((option) => option.id === selectedId);
  const tabStopIndex = selectedIndex >= 0 ? selectedIndex : 0;

  const moveBy = (from: number, step: number): void => {
    const next = options[(from + step + options.length) % options.length];
    if (next === undefined) return;
    onSelect(next.id);
    rowRef.current?.querySelector<HTMLElement>(`[data-swatch="${next.id}"]`)?.focus();
  };

  return (
    <div className="town-swatch-row" role="radiogroup" aria-label={label} ref={rowRef}>
      {options.map((swatch, index) => {
        const selected = swatch.id === selectedId;
        const paint = creatorSwatchPaint(kind, swatch.id);
        return (
          <button
            key={swatch.id}
            type="button"
            role="radio"
            aria-checked={selected}
            aria-label={swatch.label}
            tabIndex={index === tabStopIndex ? 0 : -1}
            className="noche-pressable town-swatch"
            data-swatch={swatch.id}
            data-tone={paint.tone}
            data-selected={selected ? 'true' : 'false'}
            style={{ backgroundColor: paint.color }}
            onClick={() => {
              onSelect(swatch.id);
            }}
            onKeyDown={(event) => {
              if (event.key === 'ArrowRight' || event.key === 'ArrowDown') {
                event.preventDefault();
                moveBy(index, 1);
              } else if (event.key === 'ArrowLeft' || event.key === 'ArrowUp') {
                event.preventDefault();
                moveBy(index, -1);
              }
            }}
          >
            {selected ? <NocheIcon icon="check" size={16} /> : null}
          </button>
        );
      })}
    </div>
  );
}

export type CharacterCreatorMode = 'firstCreator' | 'editCreator' | 'growUpCreator';

export interface CharacterCreatorProps {
  readonly mode: CharacterCreatorMode;
  readonly learnerLevel: CefrLevel;
  readonly initialAppearance: CharacterAppearance;
  readonly errorText?: string | null;
  readonly saving?: boolean;
  readonly assets?: TownStageAssetResolver | undefined;
  readonly active?: boolean | undefined;
  readonly onBack?: () => void;
  readonly onConfirm: (appearance: CharacterAppearance) => void;
}

export function CharacterCreatorScreen({
  mode,
  learnerLevel,
  initialAppearance,
  errorText = null,
  saving = false,
  assets,
  active = true,
  onBack,
  onConfirm,
}: CharacterCreatorProps) {
  const [appearance, setAppearance] = useState<CharacterAppearance>(() =>
    normalizeAppearance(initialAppearance, { learnerLevel }),
  );
  const [direction, setDirection] = useState<CreatorDirection>('front');
  const [pose, setPose] = useState<CreatorPose>('idle');

  const kidMode = isKidLevel(learnerLevel);
  const bodies = bodiesForLevel(learnerLevel);

  const primaryLabel =
    mode === 'firstCreator'
      ? TOWN_WORDING.startButton
      : mode === 'growUpCreator'
        ? TOWN_WORDING.growUpMoveOutButton
        : TOWN_WORDING.saveButton;

  const updateSex = (sex: CharacterSex): void => {
    setAppearance((prev) => ({ ...prev, sex }));
  };

  const toggleGear = (gearId: string): void => {
    setAppearance((prev) => {
      const next = prev.gearIds.includes(gearId)
        ? prev.gearIds.filter((id) => id !== gearId)
        : [...prev.gearIds, gearId];
      return normalizeAppearance({ ...prev, gearIds: next }, { learnerLevel });
    });
  };

  return (
    <NocheScreen className="town-creator-screen" as="main">
      <header className="town-creator-header">
        {mode !== 'firstCreator' && onBack !== undefined ? (
          <NocheIconButton icon="back" label={TOWN_WORDING.back} onPress={onBack} />
        ) : null}
        <h1 className={`${typeClass('pageTitle')} town-creator-header__title`}>
          {TOWN_WORDING.creatorTitle}
        </h1>
      </header>

      <div className="town-creator-body">
      <section className="town-creator-preview" aria-label={TOWN_WORDING.previewLabel}>
        <AvatarPreview3D
          appearance={appearance}
          direction={direction}
          pose={pose}
          assets={assets}
          active={active}
          onDirectionChange={setDirection}
        />

        <div className="town-creator-preview__controls">
          <span className="town-creator-turn town-creator-turn--left">
            <NocheIconButton
              icon="back"
              label={TOWN_WORDING.turnLeft}
              onPress={() => {
                setDirection((prev) => turnLeft(prev));
              }}
            />
          </span>
          <div
            className="town-creator-pose-group"
            role="group"
            aria-label={TOWN_WORDING.poseGroup}
          >
            <NochePill
              label={TOWN_WORDING.poseIdle}
              selected={pose === 'idle'}
              onPress={() => {
                setPose('idle');
              }}
            />
            <NochePill
              label={TOWN_WORDING.poseWalk}
              selected={pose === 'walk'}
              onPress={() => {
                setPose('walk');
              }}
            />
          </div>
          <span className="town-creator-turn town-creator-turn--right">
            <NocheIconButton
              icon="back"
              label={TOWN_WORDING.turnRight}
              onPress={() => {
                setDirection((prev) => turnRight(prev));
              }}
            />
          </span>
        </div>
      </section>

      <div className="town-creator-options">
        {/* Sex */}
        <section className="town-creator-section">
          <h2 className={`${typeClass('labelStrong')} town-creator-section__label`}>
            {TOWN_WORDING.sexLabel}
          </h2>
          <div
            className="town-creator-chip-row"
            role="group"
            aria-label={TOWN_WORDING.sexLabel}
          >
            <NochePill
              label={kidMode ? TOWN_WORDING.sexBoy : TOWN_WORDING.sexMale}
              selected={appearance.sex === 'male'}
              onPress={() => {
                updateSex('male');
              }}
            />
            <NochePill
              label={kidMode ? TOWN_WORDING.sexGirl : TOWN_WORDING.sexFemale}
              selected={appearance.sex === 'female'}
              onPress={() => {
                updateSex('female');
              }}
            />
          </div>
        </section>

        {/* Skin tone */}
        <section className="town-creator-section">
          <h2 className={`${typeClass('labelStrong')} town-creator-section__label`}>
            {TOWN_WORDING.skinToneLabel}
          </h2>
          <SwatchRow
            label={TOWN_WORDING.skinToneLabel}
            kind="skin"
            options={SKIN_TONE_SWATCHES}
            selectedId={appearance.skinToneId}
            onSelect={(id) => {
              setAppearance((prev) => ({ ...prev, skinToneId: id }));
            }}
          />
        </section>

        {/* Hair color */}
        <section className="town-creator-section">
          <h2 className={`${typeClass('labelStrong')} town-creator-section__label`}>
            {TOWN_WORDING.hairColorLabel}
          </h2>
          <SwatchRow
            label={TOWN_WORDING.hairColorLabel}
            kind="hair"
            options={HAIR_COLOR_SWATCHES}
            selectedId={appearance.hairColorId}
            onSelect={(id) => {
              setAppearance((prev) => ({ ...prev, hairColorId: id }));
            }}
          />
        </section>

        {/* Hair style */}
        <section className="town-creator-section">
          <h2 className={`${typeClass('labelStrong')} town-creator-section__label`}>
            {TOWN_WORDING.hairStyleLabel}
          </h2>
          <div
            className="town-creator-chip-row"
            role="group"
            aria-label={TOWN_WORDING.hairStyleLabel}
          >
            {HAIR_STYLES.map((style) => (
              <NochePill
                key={style.id}
                label={style.label}
                selected={appearance.hairId === style.id}
                onPress={() => {
                  setAppearance((prev) => ({ ...prev, hairId: style.id }));
                }}
              />
            ))}
          </div>
        </section>

        {/* Outfit */}
        <section className="town-creator-section">
          <h2 className={`${typeClass('labelStrong')} town-creator-section__label`}>
            {TOWN_WORDING.outfitLabel}
          </h2>
          <div
            className="town-creator-chip-row"
            role="group"
            aria-label={TOWN_WORDING.outfitLabel}
          >
            {bodies.map((body) => (
              <NochePill
                key={body.id}
                label={body.label}
                selected={appearance.bodyId === body.id}
                onPress={() => {
                  setAppearance((prev) => ({ ...prev, bodyId: body.id }));
                }}
              />
            ))}
          </div>
        </section>

        {/* Top color */}
        <section className="town-creator-section">
          <h2 className={`${typeClass('labelStrong')} town-creator-section__label`}>
            {TOWN_WORDING.topColorLabel}
          </h2>
          <SwatchRow
            label={TOWN_WORDING.topColorLabel}
            kind="top"
            options={PRIMARY_COLOR_SWATCHES}
            selectedId={appearance.primaryColorId}
            onSelect={(id) => {
              setAppearance((prev) => ({ ...prev, primaryColorId: id }));
            }}
          />
        </section>

        {/* Bottom color */}
        <section className="town-creator-section">
          <h2 className={`${typeClass('labelStrong')} town-creator-section__label`}>
            {TOWN_WORDING.bottomColorLabel}
          </h2>
          <SwatchRow
            label={TOWN_WORDING.bottomColorLabel}
            kind="bottom"
            options={ACCENT_COLOR_SWATCHES}
            selectedId={appearance.accentColorId}
            onSelect={(id) => {
              setAppearance((prev) => ({ ...prev, accentColorId: id }));
            }}
          />
        </section>

        {/* Gear */}
        <section className="town-creator-section">
          <div className="town-creator-section__head">
            <h2 className={`${typeClass('labelStrong')} town-creator-section__label`}>
              {TOWN_WORDING.gearLabel}
            </h2>
            <span className={`${typeClass('bodySmall')} town-creator-section__hint`}>
              {TOWN_WORDING.gearHint}
            </span>
          </div>
          <div
            className="town-creator-chip-row"
            role="group"
            aria-label={TOWN_WORDING.gearLabel}
          >
            {STARTER_GEAR.map((item) => {
              const checked = appearance.gearIds.includes(item.id);
              return (
                <NochePill
                  key={item.id}
                  label={item.label}
                  selected={checked}
                  onPress={() => {
                    toggleGear(item.id);
                  }}
                />
              );
            })}
          </div>
        </section>
      </div>
      </div>

      {errorText !== null ? (
        <p className={`${typeClass('bodySmall')} town-creator-error`} role="alert">
          {errorText}
        </p>
      ) : null}

      <footer className="town-creator-footer">
        <NocheNextButton
          label={primaryLabel}
          onPress={
            saving
              ? undefined
              : () => {
                  onConfirm(normalizeAppearance(appearance, { learnerLevel }));
                }
          }
        />
      </footer>
    </NocheScreen>
  );
}
