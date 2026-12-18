import { makeCharacterAppearance, townSaveToJson, type CharacterAppearance } from '@coqui/contracts';
import { FakeKeyValueStore } from '@coqui/testing';
import { fireEvent, screen, waitFor } from '@testing-library/react';
import { describe, expect, it, vi } from 'vitest';
import {
  ACCENT_COLOR_SWATCHES,
  ADULT_BODIES,
  CharacterCreatorScreen,
  createTownModule,
  DEFAULT_KID_APPEARANCE,
  HAIR_STYLES,
  KID_BODIES,
  normalizePlayerAppearance,
  persistAppearance,
  PRIMARY_COLOR_SWATCHES,
  readTownSave,
  resolveTownStore,
  toStageAppearance,
  TOWN_WORDING,
  TownEntryScreen,
} from '../src/index.ts';
import {
  createTownTestEnv,
  loadActiveSpanishTownPack,
  makeAdultTownSave,
  renderWithCoqui,
} from './fixtures.ts';

describe('Character Creator & Town Save Store', () => {
  it('renders firstCreator mode with kid outfits, turns, poses, and saves appearance', async () => {
    const pack = await loadActiveSpanishTownPack();
    const { services, townEngine, townSpaceStore } = createTownTestEnv({ pack });

    renderWithCoqui(
      services,
      <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
    );

    expect(screen.getByRole('heading', { name: TOWN_WORDING.creatorTitle })).toBeInTheDocument();
    expect(screen.getByRole('button', { name: TOWN_WORDING.sexBoy })).toHaveAttribute(
      'aria-pressed',
      'true',
    );
    expect(screen.getByRole('button', { name: TOWN_WORDING.sexGirl })).toHaveAttribute(
      'aria-pressed',
      'false',
    );
    expect(KID_BODIES).toHaveLength(5);
    expect(ADULT_BODIES).toHaveLength(5);
    expect(HAIR_STYLES).toHaveLength(9);

    const preview = screen.getByRole('img', {
      name: TOWN_WORDING.previewDescription('front', 'idle'),
    });
    expect(preview).toBeInTheDocument();

    fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.turnLeft }));
    expect(
      screen.getByRole('img', { name: TOWN_WORDING.previewDescription('right', 'idle') }),
    ).toBeInTheDocument();

    fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.poseWalk }));
    expect(
      screen.getByRole('img', { name: TOWN_WORDING.previewDescription('right', 'walk') }),
    ).toBeInTheDocument();

    fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.turnRight }));
    expect(
      screen.getByRole('img', { name: TOWN_WORDING.previewDescription('front', 'walk') }),
    ).toBeInTheDocument();

    fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.sexGirl }));
    fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.bodyKidOveralls }));
    fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.gearGlasses }));
    fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.startButton }));

    await waitFor(() => {
      const saved = readTownSave(townSpaceStore);
      expect(saved).not.toBeNull();
      expect(saved?.appearance.sex).toBe('female');
      expect(saved?.appearance.bodyId).toBe('body_kid_overalls');
      expect(saved?.appearance.gearIds).toContain('acc_glasses_round');
      expect(saved?.worldFlags['characterCreated']).toBe(true);
    });
    expect(townEngine.state.appearance.bodyId).toBe('body_kid_overalls');
  });

  it('supports editCreator and growUpCreator modes with Back button', async () => {
    const pack = await loadActiveSpanishTownPack();
    const onBack = vi.fn<() => void>();
    const onConfirm = vi.fn<(appearance: CharacterAppearance) => void>();

    const { rerender } = renderWithCoqui(
      createTownTestEnv({ pack }).services,
      <CharacterCreatorScreen
        mode="editCreator"
        learnerLevel="a2"
        initialAppearance={DEFAULT_KID_APPEARANCE}
        onBack={onBack}
        onConfirm={onConfirm}
      />,
    );

    expect(screen.getByRole('button', { name: TOWN_WORDING.back })).toBeInTheDocument();
    expect(screen.getByRole('button', { name: TOWN_WORDING.sexMale })).toBeInTheDocument();
    expect(screen.getByRole('button', { name: TOWN_WORDING.sexFemale })).toBeInTheDocument();
    expect(screen.getByRole('button', { name: TOWN_WORDING.saveButton })).toBeInTheDocument();

    fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.back }));
    expect(onBack).toHaveBeenCalledTimes(1);

    rerender(
      <CharacterCreatorScreen
        mode="growUpCreator"
        learnerLevel="a2"
        initialAppearance={DEFAULT_KID_APPEARANCE}
        onBack={onBack}
        onConfirm={onConfirm}
      />,
    );

    fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.growUpMoveOutButton }));
    expect(onConfirm).toHaveBeenCalledTimes(1);
    expect(onConfirm.mock.calls[0]?.[0].bodyId).toBe('body_casual_tee');
  });

  it('normalizes NPC-only pieces out of player appearance and maps stage palette IDs', () => {
    const npcLike = makeCharacterAppearance({
      sex: 'female',
      bodyId: 'body_apron',
      skinToneId: 'skin_brown',
      hairId: 'hair_ponytail',
      hairColorId: 'hair_espresso',
      primaryColorId: 'shirt_indigo',
      accentColorId: 'accent_navy',
      gearIds: ['acc_beard_short', 'acc_glasses_round', 'acc_briefcase'],
    });

    const normalized = normalizePlayerAppearance(npcLike);
    expect(normalized.bodyId).toBe('body_casual_tee');
    expect(normalized.hairId).toBe('hair_short_messy');
    expect(normalized.gearIds).toEqual(['acc_glasses_round']);
    expect(normalized.skinToneId).toBe('skin_brown');

    const staged = toStageAppearance(normalized);
    expect(staged.skinToneId).toBe('skin_caramel');
    expect(staged.hairColorId).toBe('hair_dark_brown');
    expect(staged.primaryColorId).toBe('shirt_indigo');
    expect(staged.accentColorId).toBe('accent_navy');
  });

  it('preserves every creator garment colour ID verbatim in toStageAppearance without collapsing', () => {
    const primaryIds = PRIMARY_COLOR_SWATCHES.map((swatch) => {
      const staged = toStageAppearance({
        ...DEFAULT_KID_APPEARANCE,
        primaryColorId: swatch.id,
      });
      expect(staged.primaryColorId).toBe(swatch.id);
      return staged.primaryColorId;
    });
    expect(new Set(primaryIds).size).toBe(PRIMARY_COLOR_SWATCHES.length);
    expect(primaryIds).toEqual([
      'shirt_teal',
      'shirt_coral',
      'shirt_gold',
      'shirt_indigo',
      'shirt_sage',
    ]);

    const accentIds = ACCENT_COLOR_SWATCHES.map((swatch) => {
      const staged = toStageAppearance({
        ...DEFAULT_KID_APPEARANCE,
        accentColorId: swatch.id,
      });
      expect(staged.accentColorId).toBe(swatch.id);
      return staged.accentColorId;
    });
    expect(new Set(accentIds).size).toBe(ACCENT_COLOR_SWATCHES.length);
    expect(accentIds).toEqual([
      'accent_navy',
      'accent_charcoal',
      'accent_khaki',
      'accent_plum',
      'accent_olive',
    ]);

    const navy = toStageAppearance({
      ...DEFAULT_KID_APPEARANCE,
      accentColorId: 'accent_navy',
    });
    const olive = toStageAppearance({
      ...DEFAULT_KID_APPEARANCE,
      accentColorId: 'accent_olive',
    });
    expect(navy.accentColorId).toBe('accent_navy');
    expect(olive.accentColorId).toBe('accent_olive');
    expect(navy.accentColorId).not.toBe(olive.accentColorId);

    const charcoal = toStageAppearance({
      ...DEFAULT_KID_APPEARANCE,
      accentColorId: 'accent_charcoal',
    });
    const plum = toStageAppearance({
      ...DEFAULT_KID_APPEARANCE,
      accentColorId: 'accent_plum',
    });
    expect(charcoal.accentColorId).toBe('accent_charcoal');
    expect(plum.accentColorId).toBe('accent_plum');
    expect(charcoal.accentColorId).not.toBe(plum.accentColorId);

    const indigo = toStageAppearance({
      ...DEFAULT_KID_APPEARANCE,
      primaryColorId: 'shirt_indigo',
    });
    expect(indigo.primaryColorId).toBe('shirt_indigo');
  });

  it('persists saves via prefixed fallback adapter and migrates legacy retired room IDs', async () => {
    const fallback = new FakeKeyValueStore();
    const store = resolveTownStore(undefined, fallback, 'es');
    const clock = { nowMs: () => 1795176000000 };

    const legacySave = makeAdultTownSave({
      currentBuildingId: 'town_fort',
      currentRoomId: 'fort_wall',
    });
    await fallback.write(
      'coqui.town_es.town_save',
      JSON.stringify(townSaveToJson(legacySave)),
    );

    const read = readTownSave(store);
    expect(read).not.toBeNull();
    expect(read?.currentBuildingId).not.toBe('town_fort');
    expect(read?.currentRoomId).not.toBe('fort_wall');

    const saved = await persistAppearance({
      store,
      appearance: DEFAULT_KID_APPEARANCE,
      clock,
    });
    expect(saved.worldFlags['characterCreated']).toBe(true);
    expect(fallback.read('coqui.town_es.town_save')).not.toBeNull();
  });

  it('creates TownAppModule owning town, map, and place routes', () => {
    const mod = createTownModule();
    expect(mod.id).toBe('town');
    expect(mod.chrome).toBe('tabBar');
    expect(mod.owns({ type: 'tabRoute', tab: 'town' })).toBe(true);
    expect(mod.owns({ type: 'tabRoute', tab: 'map' })).toBe(true);
    expect(mod.owns({ type: 'placeRoute', placeId: 'plaza' })).toBe(true);
    expect(mod.owns({ type: 'tabRoute', tab: 'words' })).toBe(false);
  });
});
