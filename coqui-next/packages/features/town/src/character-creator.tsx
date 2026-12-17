import type { CefrLevel, CharacterAppearance, CharacterSex } from '@coqui/contracts';
import {
  NocheIcon,
  NocheIconButton,
  NocheNextButton,
  NochePill,
  NocheScreen,
  typeClass,
  useReducedMotion,
} from '@coqui/ui';
import { useState } from 'react';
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
} from './creator-catalog.ts';
import { TOWN_WORDING } from './wording.ts';

export type CharacterCreatorMode = 'firstCreator' | 'editCreator' | 'growUpCreator';

export interface CharacterCreatorProps {
  readonly mode: CharacterCreatorMode;
  readonly learnerLevel: CefrLevel;
  readonly initialAppearance: CharacterAppearance;
  readonly errorText?: string | null;
  readonly saving?: boolean;
  readonly onBack?: () => void;
  readonly onConfirm: (appearance: CharacterAppearance) => void;
}

function CharacterMannequin({
  appearance,
  direction,
  pose,
  reducedMotion,
}: {
  readonly appearance: CharacterAppearance;
  readonly direction: CreatorDirection;
  readonly pose: CreatorPose;
  readonly reducedMotion: boolean;
}) {
  const isWalk = pose === 'walk' && !reducedMotion;
  const isSide = direction === 'left' || direction === 'right';
  const isBack = direction === 'back';
  const hasGlasses = appearance.gearIds.includes('acc_glasses_round');
  const hasCap = appearance.gearIds.includes('acc_cap');
  const hasBackpack = appearance.gearIds.includes('acc_backpack');

  return (
    <div
      className="town-mannequin"
      data-direction={direction}
      data-pose={isWalk ? 'walk' : 'idle'}
      data-body={appearance.bodyId}
      data-hair={appearance.hairId}
      data-skin={appearance.skinToneId}
      data-hair-color={appearance.hairColorId}
      data-primary={appearance.primaryColorId}
      data-accent={appearance.accentColorId}
      role="img"
      aria-label={TOWN_WORDING.previewDescription(direction, pose)}
    >
      <svg viewBox="0 0 120 160" className="town-mannequin__svg" aria-hidden="true">
        {hasBackpack && (isBack || isSide) ? (
          <rect
            x={direction === 'left' ? 68 : direction === 'right' ? 22 : 34}
            y={64}
            width={isSide ? 24 : 52}
            height={42}
            rx={8}
            className="town-mannequin__gear-pack"
          />
        ) : null}

        {/* Legs / Bottoms */}
        <rect
          x={isSide ? 48 : 38}
          y={104}
          width={isSide ? 24 : 18}
          height={40}
          rx={6}
          className="town-mannequin__accent"
        />
        {!isSide ? (
          <rect
            x={64}
            y={104}
            width={18}
            height={40}
            rx={6}
            className="town-mannequin__accent"
          />
        ) : null}

        {/* Torso / Outfit */}
        <rect
          x={isSide ? 40 : 32}
          y={60}
          width={isSide ? 40 : 56}
          height={48}
          rx={12}
          className="town-mannequin__primary"
        />
        {appearance.bodyId === 'body_kid_overalls' ? (
          <rect
            x={isSide ? 44 : 38}
            y={74}
            width={isSide ? 32 : 44}
            height={34}
            rx={6}
            className="town-mannequin__accent"
          />
        ) : null}
        {appearance.bodyId === 'body_kid_dress' || appearance.bodyId === 'body_casual_skirt' ? (
          <path
            d={isSide ? 'M40 94 L80 94 L86 122 L34 122 Z' : 'M32 94 L88 94 L94 124 L26 124 Z'}
            className="town-mannequin__accent"
          />
        ) : null}

        {/* Arms */}
        <rect
          x={isSide ? 48 : 18}
          y={64}
          width={12}
          height={34}
          rx={6}
          className="town-mannequin__skin"
        />
        {!isSide ? (
          <rect
            x={90}
            y={64}
            width={12}
            height={34}
            rx={6}
            className="town-mannequin__skin"
          />
        ) : null}

        {/* Head */}
        <circle cx={60} cy={38} r={22} className="town-mannequin__skin" />

        {/* Hair */}
        <path
          d={
            isBack
              ? 'M36 38 A24 24 0 1 1 84 38 L84 56 Q60 62 36 56 Z'
              : 'M37 34 A23 23 0 0 1 83 34 Q72 22 60 24 Q48 22 37 34 Z'
          }
          className="town-mannequin__hair"
        />
        {appearance.hairId === 'hair_bun' ? (
          <circle cx={60} cy={14} r={9} className="town-mannequin__hair" />
        ) : null}
        {appearance.hairId === 'hair_long_straight' || appearance.hairId === 'hair_braids' ? (
          <>
            <rect x={34} y={36} width={10} height={32} rx={5} className="town-mannequin__hair" />
            <rect x={76} y={36} width={10} height={32} rx={5} className="town-mannequin__hair" />
          </>
        ) : null}

        {/* Face features when visible */}
        {!isBack ? (
          <>
            <circle
              cx={direction === 'left' ? 48 : direction === 'right' ? 68 : 52}
              cy={38}
              r={2.5}
              className="town-mannequin__feature"
            />
            {!isSide ? (
              <circle cx={68} cy={38} r={2.5} className="town-mannequin__feature" />
            ) : null}
          </>
        ) : null}

        {/* Glasses */}
        {hasGlasses && !isBack ? (
          <>
            <circle
              cx={direction === 'left' ? 48 : direction === 'right' ? 68 : 52}
              cy={38}
              r={6}
              className="town-mannequin__glasses"
            />
            {!isSide ? (
              <circle cx={68} cy={38} r={6} className="town-mannequin__glasses" />
            ) : null}
          </>
        ) : null}

        {/* Cap */}
        {hasCap ? (
          <path
            d="M36 28 Q60 12 84 28 L92 31 L34 31 Z"
            className="town-mannequin__gear-cap"
          />
        ) : null}
      </svg>
    </div>
  );
}

export function CharacterCreatorScreen({
  mode,
  learnerLevel,
  initialAppearance,
  errorText = null,
  saving = false,
  onBack,
  onConfirm,
}: CharacterCreatorProps) {
  const reducedMotion = useReducedMotion();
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

      <section className="town-creator-preview" aria-label={TOWN_WORDING.previewLabel}>
        <CharacterMannequin
          appearance={appearance}
          direction={direction}
          pose={pose}
          reducedMotion={reducedMotion}
        />

        <div className="town-creator-preview__controls">
          <NocheIconButton
            icon="back"
            label={TOWN_WORDING.turnLeft}
            onPress={() => {
              setDirection((prev) => turnLeft(prev));
            }}
          />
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
          <NocheIconButton
            icon="back"
            label={TOWN_WORDING.turnRight}
            onPress={() => {
              setDirection((prev) => turnRight(prev));
            }}
          />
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
          <div
            className="town-swatch-row"
            role="radiogroup"
            aria-label={TOWN_WORDING.skinToneLabel}
          >
            {SKIN_TONE_SWATCHES.map((swatch) => {
              const selected = appearance.skinToneId === swatch.id;
              return (
                <button
                  key={swatch.id}
                  type="button"
                  role="radio"
                  aria-checked={selected}
                  aria-label={swatch.label}
                  className={`noche-pressable town-swatch ${swatch.tokenClass}`}
                  data-selected={selected ? 'true' : 'false'}
                  onClick={() => {
                    setAppearance((prev) => ({ ...prev, skinToneId: swatch.id }));
                  }}
                >
                  {selected ? <NocheIcon icon="check" size={16} /> : null}
                </button>
              );
            })}
          </div>
        </section>

        {/* Hair color */}
        <section className="town-creator-section">
          <h2 className={`${typeClass('labelStrong')} town-creator-section__label`}>
            {TOWN_WORDING.hairColorLabel}
          </h2>
          <div
            className="town-swatch-row"
            role="radiogroup"
            aria-label={TOWN_WORDING.hairColorLabel}
          >
            {HAIR_COLOR_SWATCHES.map((swatch) => {
              const selected = appearance.hairColorId === swatch.id;
              return (
                <button
                  key={swatch.id}
                  type="button"
                  role="radio"
                  aria-checked={selected}
                  aria-label={swatch.label}
                  className={`noche-pressable town-swatch ${swatch.tokenClass}`}
                  data-selected={selected ? 'true' : 'false'}
                  onClick={() => {
                    setAppearance((prev) => ({ ...prev, hairColorId: swatch.id }));
                  }}
                >
                  {selected ? <NocheIcon icon="check" size={16} /> : null}
                </button>
              );
            })}
          </div>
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
          <div
            className="town-swatch-row"
            role="radiogroup"
            aria-label={TOWN_WORDING.topColorLabel}
          >
            {PRIMARY_COLOR_SWATCHES.map((swatch) => {
              const selected = appearance.primaryColorId === swatch.id;
              return (
                <button
                  key={swatch.id}
                  type="button"
                  role="radio"
                  aria-checked={selected}
                  aria-label={swatch.label}
                  className={`noche-pressable town-swatch ${swatch.tokenClass}`}
                  data-selected={selected ? 'true' : 'false'}
                  onClick={() => {
                    setAppearance((prev) => ({ ...prev, primaryColorId: swatch.id }));
                  }}
                >
                  {selected ? <NocheIcon icon="check" size={16} /> : null}
                </button>
              );
            })}
          </div>
        </section>

        {/* Bottom color */}
        <section className="town-creator-section">
          <h2 className={`${typeClass('labelStrong')} town-creator-section__label`}>
            {TOWN_WORDING.bottomColorLabel}
          </h2>
          <div
            className="town-swatch-row"
            role="radiogroup"
            aria-label={TOWN_WORDING.bottomColorLabel}
          >
            {ACCENT_COLOR_SWATCHES.map((swatch) => {
              const selected = appearance.accentColorId === swatch.id;
              return (
                <button
                  key={swatch.id}
                  type="button"
                  role="radio"
                  aria-checked={selected}
                  aria-label={swatch.label}
                  className={`noche-pressable town-swatch ${swatch.tokenClass}`}
                  data-selected={selected ? 'true' : 'false'}
                  onClick={() => {
                    setAppearance((prev) => ({ ...prev, accentColorId: swatch.id }));
                  }}
                >
                  {selected ? <NocheIcon icon="check" size={16} /> : null}
                </button>
              );
            })}
          </div>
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
