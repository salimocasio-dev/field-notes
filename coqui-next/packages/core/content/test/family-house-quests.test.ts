import { stat } from 'node:fs/promises';
import type { ExtendedQuestCondition, ExtendedQuestEffect, ExtendedQuestStep } from '@coqui/contracts';
import { beforeAll, describe, expect, it } from 'vitest';
import {
  loadFamilyHouseQuests, TownPackLoader, type LoadedFamilyHouseQuests, type LoadedTownPack,
} from '../src/index';
import { generateFamilyHouseInk } from './generate-family-house-ink';
import { readRepo, root } from './repo';

let town: LoadedTownPack;
let house: LoadedFamilyHouseQuests;

beforeAll(async () => {
  town = await new TownPackLoader(readRepo).load('es');
  house = await loadFamilyHouseQuests(readRepo, town);
}, 20_000);

const getStep = (id: string) => {
  const step = house.quests.flatMap((quest) => quest.steps).find((candidate) => candidate.stepId === id);
  if (!step) throw new Error(`Missing step ${id}`);
  return step;
};
const audioIn = ({ lines, helpLine, wrongHints, trigger }: ExtendedQuestStep) => [
  ...lines, ...(helpLine ? [helpLine] : []), ...wrongHints.map((hint) => hint.line),
  ...(trigger.kind === 'choice' ? trigger.options.flatMap((option) => option.lines) : []),
].map((line) => line.audioClipId);

describe('recorded Family House pack', () => {
  it('matches the checked-in precompiled pack without reading Ink source', async () => {
    if (process.env['GENERATE_FAMILY_HOUSE_INK'] === '1') {
      await generateFamilyHouseInk(house);
      return;
    }

    const read: typeof readRepo = (path) => {
      if (path.endsWith('.ink')) throw new Error(`Unexpected Ink source read: ${path}`);
      return readRepo(path);
    };
    const precompiled = await loadFamilyHouseQuests(read, undefined, 'precompiled');
    expect(precompiled, 'Regenerate with pnpm --filter @coqui/content generate:family-house-ink').toEqual(house);
    expect(Object.isFrozen(precompiled)).toBe(true);
    expect(Object.isFrozen(precompiled.inkCoverage.visitedKnots)).toBe(true);
    const line = precompiled.cues.girl['q0SayMami_result']?.[0];
    expect(line).toBeDefined();
    expect(Object.isFrozen(line?.vocabIds)).toBe(true);
  });

  it('loads the 16 quests in order and validates the 14 original speech slots plus the tutorial', () => {
    expect(house.quests.map((quest) => quest.questId)).toEqual(
      Array.from({ length: 16 }, (_, index) => `quest_house_${String(index).padStart(2, '0')}`),
    );
    expect(house.quests.map((quest) => quest.prerequisites)).toEqual([
      [], ...house.quests.slice(0, -1).map((quest) => [quest.questId]),
    ]);
    expect(house.quests.slice(1).map((quest) => quest.startRoomId)).toEqual(
      house.quests.slice(0, -1).map((quest) => quest.steps.at(-1)?.targetRoomId),
    );
    const steps = house.quests.flatMap((quest) => quest.steps);
    expect(steps).toHaveLength(108);
    const turns = steps.flatMap(({ trigger }) => {
      if (trigger.kind === 'speech') return [trigger.turnSlotId];
      if (trigger.kind === 'choice' && trigger.speech) return [trigger.speech.turnSlotId];
      return [];
    });
    expect(turns).toEqual(['q0SayMami', ...house.houseTurns.slots.map((slot) => slot.id)]);
    expect(steps.every((step) => step.onExitRoomBehavior === 'keepActive')).toBe(true);
  });

  it('resolves every playback knot in both genders and verifies every real MP3', async () => {
    expect(house.inkCoverage).toMatchObject({ unvisitedKnots: [], truncated: false });
    expect(house.inkCoverage.visitedKnots).toHaveLength(102);
    expect(Object.keys(house.cues.boy)).toEqual(Object.keys(house.cues.girl));
    expect(house.cues.boy['q0SayMami_result']?.[0]).toMatchObject({ text: '¡Hola, papá! Soy Mami.' });
    expect(house.cues.girl['q0SayMami_result']?.[0]).toMatchObject({ text: '¡Hola, mamá! Soy Mami.' });
    expect(house.cues.boy['q15SleepBed_result']?.[0]?.text).toBe('Hasta mañana, papá.');
    expect(house.cues.girl['q15SleepBed_result']?.[0]?.text).toBe('Hasta mañana, mamá.');
    const fromQuests = house.quests.flatMap((quest) => quest.steps.flatMap(audioIn));
    const fromInk = Object.values(house.cues)
      .flatMap((knots) => Object.values(knots).flatMap((lines) => lines.map((line) => line.audioClipId)));
    const clips = new Set([...fromQuests, ...fromInk]);
    expect(clips).toEqual(new Set(house.world.audioClips));
    expect(clips.size).toBe(209);
    const graphRecordings = town.dialogueRules
      .filter((rule) => rule.criteria['quest'] === 'house_v4' && rule.criteria['beat'] !== 'q03_2_u1')
      .map((rule) => rule.clipId);
    expect(clips).toEqual(new Set(graphRecordings));
    await Promise.all(house.world.audioClips.map(async (id) => {
      const entry = town.audioManifest[id];
      if (!entry) throw new Error(`Missing audio manifest entry ${id}`);
      const info = await stat(new URL(entry.assetPath, root));
      expect(info.isFile() && info.size > 0, entry.assetPath).toBe(true);
    }));
  });

  it('keeps prompts, results, corrective audio and alternate interactions distinct', () => {
    expect(house.cues.boy['q1TapDoor_entry']?.map((line) => line.text)).toEqual([
      '¡Mira! La casa.', 'Ven. Mira, la puerta. Toca la puerta.',
    ]);
    expect(getStep('q1TapDoor').wrongHints[0]).toMatchObject({
      trigger: { kind: 'tap', entityId: 'ta_fh_front_house' },
      line: { text: 'Ven. Mira, la puerta. Toca la puerta.' },
    });
    expect(getStep('q1TapDoor').lines[0]?.text).toBe('¡Muy bien! Tocaste la puerta.');
    expect(getStep('q7PutGlass').trigger).toMatchObject({ kind: 'tapAny' });
    expect(getStep('q10GivePapaGuineo').trigger).toMatchObject({
      kind: 'giveProp', npcId: 'papa', propId: 'item_banana',
    });
    expect(getStep('q10GoFrontJuice').doorway).toBe('unhelped');
    expect(getStep('q10GivePapaJuice').doorway).toBe('guided');
    expect(getStep('q12GoPatio').effects).toContainEqual({
      kind: 'drawVariant', key: 'q12Draw', choices: ['GG', 'GP', 'PG', 'PP'],
    });
    expect(getStep('q6JuiceOffer').trigger).toMatchObject({
      kind: 'choice', buttons: true, speech: { turnSlotId: 'S05', turnKind: 'elige' },
      options: [{ optionId: 'yes', entityIds: ['abuela'] }, { optionId: 'no', entityIds: [] }],
    });
    expect(getStep('q9AnotherGuineo').trigger).toMatchObject({
      kind: 'choice', buttons: true, speech: null,
      options: [{ optionId: 'yes', entityIds: ['kitchen_guineo', 'abuela'] }, { optionId: 'no', entityIds: [] }],
    });
    expect(getStep('q5WaterSmall').trigger).toMatchObject({
      kind: 'choice', buttons: false, speech: null,
      options: [{ entityIds: ['plant_small_pot_1'] }, { entityIds: ['plant_small_pot_2'] }],
    });
    expect(house.cues.boy['q6JuiceOffer_yes_model']?.[0]?.text).toBe('¡Sí, por favor!');
    expect(house.cues.boy['q6AskWater_redirect1']).toEqual(house.cues.boy['q6AskWater_model']);
    expect(house.cues.boy['q13GoBath_viaLiving_entry']?.[0]?.text).toBe('¡Ay, no! Las manos. Vamos al baño.');
    expect(getStep('q13GoBath_viaLiving').lines[0]?.text).toBe('Mira. El baño.');
    expect(getStep('q15SleepBed').interruptibleAudio).toBe(false);
    expect(getStep('q15SleepBed_sleep').trigger).toMatchObject({ kind: 'sleep', entityId: 'bedroom_bed' });
  });

  it('keeps the juice decline silent until the reply and offers help on both kitchen routes', () => {
    const pause = getStep('q6JuiceOffer_settle');
    expect(pause.inkKnot).toBeUndefined();
    expect(pause.lines.map((line) => line.text)).toEqual(['¡Gracias, Abuela! ¡Qué rico!', 'De nada.']);
    const help = getStep('q13NeedHungry').helpLine;
    expect(help?.text).toBe('¿Tienes hambre? La comida está en la cocina.');
    expect(getStep('q13NeedHungry_alreadyEaten').helpLine).toEqual(help);
  });

  it.each(['source', 'precompiled'] as const)('%s mode rejects an unknown Ink reference', async (mode) => {
    const read: typeof readRepo = async (path) => {
      const source = await readRepo(path);
      return path.endsWith('/q00.json') ? source.replace('q0SayMami_speech_entry', 'unknown_cue') : source;
    };
    await expect(loadFamilyHouseQuests(read, town, mode)).rejects.toThrow('unknown Ink knot "unknown_cue"');
  });

  it('rejects a missing precompiled cue under a known knot', async () => {
    const read: typeof readRepo = async (path) => {
      const source = await readRepo(path);
      return path.endsWith('/q00.json')
        ? source.replace('"q0SayMami_speech_entry"', '"q0SayMami_speech_entry.missing"')
        : source;
    };
    await expect(loadFamilyHouseQuests(read, town, 'precompiled')).rejects.toThrow(
      'Missing precompiled Family House Ink cue "q0SayMami_speech_entry.missing" (boy)',
    );
  });

  it.each(['source', 'precompiled'] as const)('%s mode rejects a missing gendered recording', async (mode) => {
    const id = 'a1_house_v3_q00_hola_soy_mami_girl';
    const recordedClipIds = new Set(town.recordedClipIds);
    expect(recordedClipIds.delete(id)).toBe(true);
    await expect(loadFamilyHouseQuests(readRepo, { ...town, recordedClipIds }, mode)).rejects.toThrow(
      `q0SayMami_result (girl) references missing recorded audio "${id}"`,
    );
  });

  it.each(['source', 'precompiled'] as const)('%s mode rejects edited dialogue with a reader alone', async (mode) => {
    const read: typeof readRepo = async (path) => {
      const source = await readRepo(path);
      return path.endsWith('/q12.json') ? source.replace('¡Esa! La grande.', 'La grande.') : source;
    };
    const load = mode === 'source' ? loadFamilyHouseQuests(read) : loadFamilyHouseQuests(read, undefined, mode);
    await expect(load).rejects.toThrow(/q12Ball1_.* text or speaker differs/);
  });
});

type Route = Readonly<{
  juice: 'yes' | 'no';
  bananas: 'decline' | 'one' | 'two';
  pot: 'pot1' | 'pot2';
  draw: 'GG' | 'GP' | 'PG' | 'PP' | 'declined';
}>;

function traverse(route: Route) {
  const state = new Map<string, unknown>();
  const props = new Set<string>();
  const needs = new Set<string>();
  const checks: string[] = [];
  const completed = new Set<string>();
  const visited: string[] = [];
  const waits: number[] = [];
  const holds = (condition: ExtendedQuestCondition) => {
    switch (condition.kind) {
      case 'stateEquals': return state.get(condition.key) === condition.value;
      case 'drawIn': return condition.values.some((value) => value === state.get(condition.key));
      case 'holdingProp': return props.has(condition.propId);
      case 'questCompleted': return completed.has(condition.questId);
      default: throw new Error(`Unexpected condition ${condition.kind}`);
    }
  };
  const apply = (effect: ExtendedQuestEffect) => {
    switch (effect.kind) {
      case 'giveProp':
        expect(props.size).toBe(0);
        props.add(effect.propId);
        break;
      case 'takeProp':
        expect(props.delete(effect.propId)).toBe(true);
        break;
      case 'setState': state.set(effect.key, effect.value); break;
      case 'drawVariant': state.set(effect.key, route.draw === 'declined' ? 'GG' : route.draw); break;
      case 'proveNeed': needs.add(effect.need); break;
      case 'recordCheck': checks.push(effect.itemId); break;
      case 'teachVocab': break;
      default: throw new Error(`Unexpected effect ${effect.kind}`);
    }
  };
  const options: Readonly<Record<string, string>> = {
    q5WaterSmall: route.pot,
    q6JuiceOffer: route.juice,
    q9HungryChoice: route.bananas === 'decline' ? 'no' : 'yes',
    q9AnotherGuineo: route.bananas === 'two' ? 'yes' : 'no',
    q12WantPlay: route.draw === 'declined' ? 'no' : 'yes',
  };
  for (const quest of house.quests) {
    expect(quest.prerequisites.every((id) => completed.has(id))).toBe(true);
    for (const { stepId, skipIf, preconditions, trigger, effects } of quest.steps) {
      if (skipIf.length > 0 && skipIf.every(holds)) continue;
      expect(preconditions.every(holds), stepId).toBe(true);
      visited.push(stepId);
      if (trigger.kind === 'giveProp' || trigger.kind === 'useHeld') expect(props.has(trigger.propId)).toBe(true);
      if (trigger.kind === 'wait') waits.push(trigger.milliseconds);
      if (trigger.kind === 'choice') {
        const option = trigger.options.find(({ optionId }) => optionId === options[stepId]);
        if (!option) throw new Error(`Missing option for ${stepId}`);
        option.effects.forEach(apply);
      }
      effects.forEach(apply);
    }
    completed.add(quest.questId);
  }
  return { state, props, needs, checks, completed, visited, waits };
}

describe('quest routes', () => {
  it('reaches bedtime through 60 authored routes and visits all 108 quest steps', () => {
    const covered = new Set<string>();
    let routes = 0;
    for (const juice of ['yes', 'no'] as const) {
      for (const bananas of ['decline', 'one', 'two'] as const) {
        for (const pot of ['pot1', 'pot2'] as const) {
          for (const draw of ['GG', 'GP', 'PG', 'PP', 'declined'] as const) {
            const { state, props, needs, completed, visited, waits } = traverse({ juice, bananas, pot, draw });
            routes += 1;
            for (const id of visited) covered.add(id);
            expect(completed.size).toBe(16);
            expect([...props]).toEqual([]);
            expect(needs).toEqual(new Set(['talk', 'thirst_water', 'hungry', 'messy_thing', 'tired', 'messy_self', 'thirst_juice']));
            expect(state.get('plantSmall1')).toBe(pot === 'pot1' ? 'watered' : undefined);
            expect(state.get('plantSmall2')).toBe(pot === 'pot2' ? 'watered' : undefined);
            expect(state.get('q09ChoseAnother')).toBe(bananas === 'two');
            expect(visited.includes('q9AnotherGuineo')).toBe(bananas !== 'decline');
            expect(visited.includes('q9EatSecondGuineo')).toBe(bananas === 'two');
            expect(visited.includes('q6DrinkJuice')).toBe(juice === 'yes');
            const kitchenSteps = bananas === 'two'
              ? ['q13NeedHungry_alreadyEaten']
              : ['q13NeedHungry', 'q13TakeEat', 'q13TakeEat_use'];
            expect(visited.filter((id) => id.startsWith('q13'))).toEqual([
              'q13GoBath_viaLiving', 'q13GoBath', 'q13WashHands', ...kitchenSteps, 'q13TakeEat_speech',
            ]);
            expect(waits).toEqual(Array<number>(1 + Number(juice === 'no') + Number(draw === 'declined')).fill(1200));
            expect(visited.at(-1)).toBe('q15SleepBed_sleep');
            expect(state.get('firstHouseVisitDone')).toBe(true);
            expect(state.get('lapRunning')).toBe(false);
            expect(state.get('eveningLight')).toBe(false);
            expect(state.get('bedroomBed')).toBe('made');
            expect(state.get('q14DuskPausePending')).toBe(false);
          }
        }
      }
    }
    expect(routes).toBe(60);
    expect(covered.size).toBe(108);
    expect(covered).toEqual(new Set(house.quests.flatMap((quest) => quest.steps.map(({ stepId }) => stepId))));
  });

  it.each([
    ['GG', ['patio_ball_big', 'patio_ball_big', 'patio_ball_small'], ['adj_big']],
    ['GP', ['patio_ball_big', 'patio_ball_small'], ['adj_big', 'adj_small']],
    ['PG', ['patio_ball_small', 'patio_ball_big'], ['adj_small', 'adj_big']],
    ['PP', ['patio_ball_small', 'patio_ball_small', 'patio_ball_big'], ['adj_small']],
    ['declined', [], []],
  ] as const)('routes draw %s to the right balls, feedback and checks', (draw, targets, checks) => {
    const { visited, checks: recordedChecks } = traverse({ juice: 'yes', bananas: 'two', pot: 'pot1', draw });
    const rounds = visited.filter((id) => /^q12Ball[123]_/.test(id)).map(getStep);
    expect(rounds.map(({ targetEntityId }) => targetEntityId)).toEqual(targets);
    expect(recordedChecks.filter((itemId) => itemId === 'adj_big' || itemId === 'adj_small')).toEqual(checks);
    for (const step of rounds) {
      const big = step.targetEntityId === 'patio_ball_big';
      expect(step.wrongHints[0]).toMatchObject({
        trigger: { kind: 'tap', entityId: big ? 'patio_ball_small' : 'patio_ball_big' },
        line: { text: big ? 'No, no. Esa es la pequeña. Mira, la grande.' : 'No, no. Esa es la grande. Mira, la pequeña.' },
      });
      const entry = house.cues.boy[step.inkKnot ?? '']?.[0]?.text;
      expect(entry).toContain(big ? 'bola grande' : 'bola pequeña');
      expect(step.lines[0]?.text).toBe(big ? '¡Esa! La grande.' : '¡Sí! La pequeña.');
    }
    expect(visited.includes('q12SofiaPlays')).toBe(draw === 'declined');
  });
});
