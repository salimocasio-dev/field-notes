// @vitest-environment node
import { FEATURES, SPANISH, validateTownStageSnapshot } from '@coqui/contracts';
import { describe, expect, it } from 'vitest';

import { preBillingEntitlements } from '../src/start/entitlements.ts';
import { fetchingReadText } from '../src/start/read-text.ts';
import { NO_SHELL_NAMES, parseShellNames, SHELL_NAMES_PATH } from '../src/start/shell-names.ts';
import { homeRoomId, homeSnapshot, PLAYER_ID } from '../src/shell/town-snapshot.ts';
import { TOWN_SAVE_KEY } from '../src/start/town-engine.ts';
import { encodeSave, loadPack, makeEngine, makeSave, readRepo, ToggleStore } from './helpers.ts';

describe('entitlements before billing', () => {
  it('opens everything but calls', () => {
    const entitlements = preBillingEntitlements(false);
    expect(entitlements.has('calls')).toBe(false);
    for (const feature of FEATURES.filter((one) => one !== 'calls')) {
      expect(entitlements.has(feature)).toBe(true);
    }
    expect(entitlements.plan).toBe('course');
    expect(entitlements.priceOf('course')).toBeNull();
    expect(entitlements.callMinutes('course')).toBeNull();
  });

  it('opens calls only for a build that allows them', () => {
    expect(preBillingEntitlements(true).has('calls')).toBe(true);
  });
});

describe('reading a file', () => {
  const reader = (body: string, status: number, type: string) =>
    fetchingReadText('http://localhost/app/', (url) => {
      expect(url).toBe('http://localhost/app/content/a.json');
      return Promise.resolve(
        new Response(body, { status, headers: { 'content-type': type } }),
      );
    });

  it('gives the text', async () => {
    await expect(reader('{}', 200, 'application/json')('content/a.json')).resolves.toBe('{}');
  });

  it.each([
    ['', 404, 'text/plain'],
    ['<!doctype html><html></html>', 200, 'text/html; charset=utf-8'],
    ['\n<!DOCTYPE HTML>\n', 200, 'application/octet-stream'],
  ])('refuses %j with status %d', async (body, status, type) => {
    await expect(reader(body, status, type)('content/a.json')).rejects.toThrow('content/a.json');
  });
});

describe('shell names', () => {
  it('reads every course language of the repository', async () => {
    const names = parseShellNames(await readRepo(SHELL_NAMES_PATH));
    for (const code of ['es', 'fr', 'ar']) {
      const language = names.language(code);
      expect(language.code).toBe(code);
      expect(names.town(language)).not.toBe('');
    }
    expect(names.language('ar').direction).toBe('rtl');
    expect(names.language('de')).toEqual(SPANISH);
  });

  it('goes by the map tab without the file', () => {
    expect(NO_SHELL_NAMES.town(SPANISH)).toBe(SPANISH.tabNames.map);
  });
});

describe('the home room', () => {
  const snapshotOf = async (save = makeSave()) => {
    const pack = await loadPack('es');
    const store = new ToggleStore({ [TOWN_SAVE_KEY]: encodeSave(save) });
    const { engine } = makeEngine(pack, store);
    const snapshot = homeSnapshot({
      pack,
      state: engine.state,
      worldFlags: engine.exportSave().worldFlags,
      playerAt: null,
      reducedMotion: false,
    });
    return { pack, engine, snapshot, store };
  };

  it('is the saved room, with the player and nothing to do in it', async () => {
    const { snapshot, store, engine } = await snapshotOf();
    expect(validateTownStageSnapshot(snapshot)).toEqual([]);
    expect(snapshot.roomId).toBe(engine.state.currentRoomId);
    expect(snapshot.actors[0]).toMatchObject({ id: PLAYER_ID, kind: 'player' });
    expect(snapshot.camera).toEqual({ mode: 'follow', actorId: PLAYER_ID });
    expect(snapshot.items).toEqual([]);
    expect(snapshot.doorways).toEqual([]);
    expect(store.calls).toBe(0);
  });

  it('is a room of the building when the saved one has no scene', async () => {
    const { pack, engine, snapshot } = await snapshotOf(makeSave({ room: 'nowhere' }));
    const room = homeRoomId(pack, { ...engine.state, currentRoomId: 'nowhere' });
    expect(room).not.toBeNull();
    expect(validateTownStageSnapshot(snapshot)).toEqual([]);
  });
});
