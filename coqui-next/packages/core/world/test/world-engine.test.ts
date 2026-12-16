import { beforeAll, expect, test } from 'vitest';
import {
  buyItem, completeStop, makeCharacterAppearance, makeTownNpc, makeTownItem, parseTownSave,
  placeHomeItem, payExpense, schedulePlan, tapObject, townItemProgressKey, townSaveToJson, travelTo,
  TOWN_TIME_BLOCKS, type LearningOutcome, type TownEvent, type TownSnapshot,
} from '@coqui/contracts';
import {
  DialogueSelector, renderDialogueTemplate, roomCast, TownDueWordGuardError,
  type TownWorldEngine,
} from '../src/index';
import { FakeClock, loadSpanish, testProgress, testWorld } from './support';

let pack: Awaited<ReturnType<typeof loadSpanish>>;
beforeAll(async () => { pack = await loadSpanish(); });

const nops = (reason: string) => ({ type: 'townNoOpEvent', reason });
const noSleep = { type: 'sleepAtHome' } as const;
const person = (npcId: string) => ({ type: 'tapPerson', npcId }) as const;
const pick = (itemId: string) => ({ type: 'submitListeningPick', itemId }) as const;
const say = (text: string, ...alternatives: string[]) => ({
  type: 'submitSpeech', result: { alternatives: [text, ...alternatives], error: null, msToSound: null, confidence: 0.9 },
}) as const;
const bed = tapObject('ta_fh_bedroom_bed');

function castIds(engine: TownWorldEngine): readonly string[] {
  return engine.roomCast.map(({ npc }) => npc.id);
}

function item(id: string) {
  const found = pack.items[id];
  if (found === undefined) throw new Error(`Missing item "${id}".`);
  return found;
}

test('real house cast shares presence with taps, preserves two scheduled actors and identifies the animal', () => {
  const engine = testWorld(pack);
  expect(engine.state.currentRoomId).toBe('family_house_front');
  expect(castIds(engine)).toStrictEqual(['mama']);
  expect(engine.dispatch(person('papa'))).toStrictEqual(nops('npc_not_present'));
  expect(engine.dispatch(person('unknown'))).toStrictEqual(nops('unknown_npc'));
  expect(engine.dispatch(person('mama'))).toMatchObject({ type: 'townDialogueEvent', speakerId: 'mama' });

  engine.dispatch(travelTo('family_house', 'family_house_patio'));
  expect(castIds(engine)).toStrictEqual(['coqui_mascota', 'hermana']);
  expect(engine.roomCast[0]).toMatchObject({ kind: 'animal', npc: { spriteId: 'ani_coqui' } });
  expect(engine.dispatch(person('coqui_mascota'))).toMatchObject({ type: 'townDialogueEvent', dueWordId: null });
  expect(engine.dispatch(person('mama'))).toStrictEqual(nops('npc_not_present'));

  engine.dispatch(completeStop({ countsAsNeed: false }));
  expect(engine.state.timeBlock).toBe('midday');
  expect(castIds(engine)).toStrictEqual(['mama']);
  expect(engine.dispatch(person('hermana'))).toStrictEqual(nops('npc_not_present'));

  engine.dispatch(completeStop({ countsAsNeed: false }));
  engine.dispatch(completeStop({ countsAsNeed: false }));
  expect(engine.state.timeBlock).toBe('evening');
  expect(castIds(engine)).toStrictEqual(['coqui_mascota', 'mama']);
  engine.dispatch(travelTo('family_house', 'family_house_front'));
  expect(castIds(engine)).toStrictEqual(['mama']);
});

test('every room respects the cast cap across blocks and levels, including four quiet rooms', () => {
  const levels = ['a1', 'a2', 'b2'] as const;
  const quietIds = ['family_house_bedroom', 'family_house_bathroom', 'home_living', 'home_kitchen'];
  for (const learnerLevel of levels) {
    for (const timeBlock of TOWN_TIME_BLOCKS) {
      for (const room of Object.values(pack.rooms)) {
        const cast = roomCast(pack, {
          currentBuildingId: room.buildingId, currentRoomId: room.id, timeBlock, townDay: 2, learnerLevel,
        }, learnerLevel === 'a1' ? 'a1_kid' : 'a2_adult', { chosenSpouseId: 'spouse_m' });
        expect(cast.length).toBeLessThanOrEqual(2);
        expect(cast.map(({ npc }) => npc.id)).toStrictEqual(cast.map(({ npc }) => npc.id).sort());
        if (quietIds.includes(room.id)) expect(cast).toStrictEqual([]);
      }
    }
  }

  const engine = testWorld(pack, { initialLearnerLevel: 'b2' });
  const save = engine.exportSave();
  engine.loadSave({ ...save, timeBlock: 'evening', worldFlags: { ...save.worldFlags, chosenSpouseId: 'spouse_f' } });
  engine.dispatch(travelTo('family_house', 'family_house_patio'));
  expect(castIds(engine)).toStrictEqual(['coqui_mascota', 'spouse_f']);
  expect(engine.dispatch(person('spouse_m'))).toStrictEqual(nops('npc_not_present'));

  const a2 = testWorld(pack, { initialLearnerLevel: 'a2' });
  a2.loadSave({ ...save, timeBlock: 'evening', worldFlags: { ...save.worldFlags, chosenSpouseId: 'spouse_f' } });
  a2.dispatch(travelTo('family_house', 'family_house_patio'));
  expect(castIds(a2)).toStrictEqual(['coqui_mascota']);
  a2.dispatch(travelTo('home', 'home_doorstep'));
  expect(castIds(a2)).toContain('vecina');
});

test('fallback packs cap casts and enforce quiet rooms even for actors scheduled there', () => {
  const appearance = pack.npcs['mama']?.appearance;
  if (appearance === undefined) throw new Error('Missing companion appearance.');
  const npcs = Object.fromEntries([
    makeTownNpc({ id: 'x', name: 'X', role: 'resident', appearance, homeBuildingId: 'family_house' }),
    makeTownNpc({ id: 'b', name: 'B', role: 'resident', appearance, homeBuildingId: 'family_house', spriteId: 'ani_coqui' }),
    makeTownNpc({ id: 'a', name: 'A', role: 'resident', appearance, homeBuildingId: 'family_house' }),
    makeTownNpc({ id: 'mama', name: 'M', role: 'mother', appearance, homeBuildingId: 'grocery_store' }),
  ].map((npc) => [npc.id, npc]));
  const engine = testWorld({ ...pack, npcs });
  expect(castIds(engine)).toStrictEqual(['mama']);
  engine.dispatch(travelTo('family_house', 'family_house_living'));
  expect(castIds(engine)).toStrictEqual(['a', 'b']);
  expect(engine.dispatch(person('x'))).toStrictEqual(nops('npc_not_present'));
  engine.dispatch(travelTo('family_house', 'family_house_bathroom'));
  expect(castIds(engine)).toStrictEqual([]);
  expect(engine.dispatch(person('mama'))).toStrictEqual(nops('npc_not_present'));

  const named = makeTownNpc({ id: 'resident', name: 'A', role: 'resident', appearance, homeRoomId: 'family_house_bedroom' });
  const scheduled = testWorld({ ...pack, npcs: { resident: named } });
  scheduled.dispatch(travelTo('family_house', 'family_house_bedroom'));
  expect(castIds(scheduled)).toStrictEqual([]);
  expect(scheduled.dispatch(person('resident'))).toStrictEqual(nops('npc_not_present'));
});

test('legacy buildings accept saved visitors alongside residents only without authored room placement', () => {
  const appearance = pack.npcs['mama']?.appearance;
  if (appearance === undefined) throw new Error('Missing companion appearance.');
  const local = makeTownNpc({ id: 'local', name: 'L', role: 'resident', appearance, homeBuildingId: 'family_house' });
  const visitor = makeTownNpc({ id: 'visitor', name: 'V', role: 'resident', appearance, homeBuildingId: 'colmado' });
  const absent = { ...visitor, id: 'absent' };
  const engine = testWorld({ ...pack, npcs: { local, visitor, absent } });
  const save = engine.exportSave();
  const initialSave = {
    ...save, currentRoomId: 'family_house_living',
    worldFlags: {
      ...save.worldFlags,
      'world.dailyState': { ...engine.dailyState, npcPresence: { family_house: ['visitor'] } },
    },
  };
  engine.loadSave(initialSave);
  expect(castIds(engine)).toStrictEqual(['local', 'visitor']);
  expect(engine.dispatch(person('visitor')).type).toBe('townDialogueEvent');
  expect(engine.dispatch(person('absent'))).toStrictEqual(nops('npc_not_present'));

  const placed = { ...local, homeRoomId: 'family_house_living' };
  const scheduled = testWorld({ ...pack, npcs: { local: placed, visitor, absent } }, { initialSave });
  expect(castIds(scheduled)).toStrictEqual(['local']);
  expect(scheduled.dispatch(person('visitor'))).toStrictEqual(nops('npc_not_present'));
});

test('actual bed names itself first and sleeps on a second consecutive tap any time', () => {
  const clock = new FakeClock();
  const engine = testWorld(pack, { clock });
  engine.dispatch(travelTo('family_house', 'family_house_bedroom'));
  const itemBed = item('item_bed');
  expect(engine.dispatch(bed)).toMatchObject({
    type: 'townObjectReactedEvent', itemId: itemBed.id, label: itemBed.forms['singular'],
  });
  expect(engine.dispatch(bed)).toStrictEqual({
    type: 'townDayAdvancedEvent', townDay: 2, timeBlock: 'morning', passedOut: false,
  });
  expect(engine.state.currentRoomId).toBe('family_house_bedroom');
  expect(engine.lastRealDayUtc).toBe('2026-11-20');
  expect(engine.dispatch(bed).type).toBe('townObjectReactedEvent');
  engine.dispatch(person('mama'));
  expect(engine.dispatch(bed).type).toBe('townObjectReactedEvent');

  const save = engine.exportSave();
  engine.loadSave(save);
  expect(engine.dispatch(bed).type).toBe('townObjectReactedEvent');
  engine.dispatch(travelTo('family_house', 'family_house_bedroom'));
  expect(engine.dispatch(bed).type).toBe('townObjectReactedEvent');
  engine.dispatch(tapObject('ta_fh_bedroom_pillow', 'item_bed'));
  expect(engine.dispatch(bed).type).toBe('townObjectReactedEvent');
  expect(engine.dispatch(noSleep)).toMatchObject({ townDay: 3 });
  expect(engine.dispatch(bed).type).toBe('townObjectReactedEvent');
});

test('travel, unlocks, economy, home placement and invalid inputs use typed events', () => {
  const engine = testWorld(pack, {
    initialMoney: 13,
    economyConfig: {
      shopCatalogByBuilding: { family_house: ['item_juice', 'item_water', 'item_bed'] },
      itemPrices: { item_juice: 7, item_water: 3 },
      homeItemCapabilities: { item_juice: new Set(['serve_drink']) },
    },
  });
  expect(engine.dispatch(travelTo('unknown'))).toStrictEqual(nops('unknown_building'));
  expect(engine.dispatch(travelTo('home'))).toStrictEqual(nops('building_locked'));
  expect(engine.dispatch(travelTo('family_house', 'home_living'))).toStrictEqual(nops('unknown_room'));
  expect(engine.dispatch(tapObject('unknown'))).toStrictEqual(nops('unknown_touch_area'));
  expect(engine.dispatch(buyItem('item_bed'))).toStrictEqual(nops('item_locked'));
  expect(engine.dispatch(buyItem('unknown'))).toStrictEqual(nops('unknown_item'));
  expect(engine.dispatch(buyItem('item_juice', 2))).toStrictEqual(nops('invalid_count'));
  expect(engine.dispatch(buyItem('item_water', 1.5))).toStrictEqual(nops('invalid_count'));
  expect(engine.dispatch(buyItem('item_juice'))).toStrictEqual({
    type: 'townInventoryChangedEvent', itemId: 'item_juice', money: 6, placed: false, spotId: null,
  });
  expect(engine.dispatch(buyItem('item_juice'))).toStrictEqual(nops('already_owned'));
  expect(engine.dispatch(placeHomeItem('item_water'))).toStrictEqual(nops('item_not_owned'));
  expect(engine.dispatch(placeHomeItem('item_juice', 'unknown'))).toStrictEqual(nops('unknown_spot'));
  expect(engine.dispatch(placeHomeItem('item_juice', 'spawn'))).toStrictEqual({
    type: 'townInventoryChangedEvent', itemId: 'item_juice', money: 6, placed: true, spotId: 'spawn',
  });
  expect(engine.hasHomeCapability('serve_drink')).toBe(true);
  expect(engine.dispatch(payExpense(' ', 1))).toStrictEqual(nops('blank_expense_id'));
  expect(engine.dispatch(payExpense('rent', 0))).toStrictEqual(nops('invalid_amount'));
  expect(engine.dispatch(payExpense('rent', 7))).toStrictEqual(nops('insufficient_funds'));
  expect(engine.dispatch(payExpense('rent', 4, { advanceTownClock: false }))).toMatchObject({ money: 2 });
  expect(engine.dispatch(payExpense('rent', 4))).toStrictEqual(nops('already_paid'));
  expect(engine.dispatch(buyItem('item_water'))).toStrictEqual(nops('insufficient_funds'));
  expect(engine.state.timeBlock).toBe('morning');

  expect(engine.dispatch(travelTo('grocery_store'))).toMatchObject({
    type: 'townTravelledEvent', roomId: 'colmado_interior',
    routeStreetIds: ['street_family_park', 'street_park_plaza', 'street_plaza_walk'],
  });
  expect(engine.dispatch(placeHomeItem('item_juice'))).toStrictEqual(nops('not_at_home'));
  expect(engine.dispatch(noSleep)).toStrictEqual(nops('not_at_home'));
  const restored = testWorld(pack, { initialSave: parseTownSave(townSaveToJson(engine.exportSave())) });
  expect(restored.state).toStrictEqual(engine.state);
  expect(restored.dailyState).toStrictEqual(engine.dailyState);
  expect(restored.exportSave()).toStrictEqual(engine.exportSave());
});

test('stop time clamps at night, recurring plans return in order and real-day grading is once', () => {
  const clock = new FakeClock();
  const progress = testProgress(clock);
  const engine = testWorld(pack, { clock, progress });
  const id = 'item_juice';
  const key = townItemProgressKey(item(id));
  progress.markMet(key);
  progress.answer(key, 'ear', { ok: false, intro: true });
  clock.now = progress.word(key)?.ear.due ?? clock.now;
  clock.now += 86_400_000;

  expect(engine.dispatch(schedulePlan({ wordId: ' ', buildingId: 'family_house' }))).toStrictEqual(nops('blank_word_id'));
  const plan = engine.dispatch(schedulePlan({
    id: 'breakfast', wordId: id, buildingId: 'family_house', townDay: 1, timeBlock: 'midday', kind: 'recurring',
  }));
  expect(plan).toMatchObject({ type: 'townPlanScheduledEvent', plan: { id: 'breakfast' } });
  expect(engine.dispatch(schedulePlan({ id: 'breakfast', wordId: id, buildingId: 'family_house' })))
    .toStrictEqual(nops('duplicate_plan_id'));
  engine.dispatch(schedulePlan({ wordId: key, buildingId: 'family_house', timeBlock: 'midday' }));
  engine.dispatch(completeStop({ countsAsNeed: false }));
  expect(engine.lastResolvedPlans.map(({ remembered, gradedOnRealClock }) => [remembered, gradedOnRealClock]))
    .toStrictEqual([[true, true], [true, false]]);
  expect(engine.state.activePlans).toMatchObject([{ townDay: 2, timeBlock: 'midday' }]);
  for (let index = 0; index < 7; index += 1) engine.dispatch(completeStop({ countsAsNeed: false }));
  expect(engine.state).toMatchObject({ townDay: 1, timeBlock: 'night' });
  expect(engine.lastRealDayUtc).toBe('2026-11-21');
  expect(engine.stopsCompletedInTownDay).toBe(8);
  engine.dispatch(noSleep);
  expect(engine.state).toMatchObject({ townDay: 2, timeBlock: 'morning' });
  expect(engine.stopsCompletedInTownDay).toBe(0);
});

test('six elapsed days with unmet needs pass out once and preserve an incoming Quiet setting', () => {
  const clock = new FakeClock();
  const progress = testProgress(clock);
  const engine = testWorld(pack, { clock, progress });
  const key = townItemProgressKey(item('item_juice'));
  progress.markMet(key);
  progress.answer(key, 'ear', { ok: false, intro: true });
  engine.dispatch(travelTo('grocery_store'));
  engine.startListeningChallenge({ targetWordId: 'item_juice' });

  clock.now += 6 * 86_400_000;
  expect(engine.dispatch({ type: 'setQuietMode', enabled: true })).toStrictEqual({
    type: 'townDayAdvancedEvent', townDay: 2, timeBlock: 'morning', passedOut: true,
  });
  expect(engine.state).toMatchObject({
    activePrompt: null, currentBuildingId: 'family_house', currentRoomId: 'family_house_front',
    quietMode: true, slumpTier: 'passedOut',
  });
  expect(engine.syncClock()).toBeNull();
  expect(engine.state.townDay).toBe(2);
});

test('listening grades only the first valid pick and never grades an unknown pick', () => {
  const progress = testProgress();
  const engine = testWorld(pack, { progress });
  const target = item('item_juice');
  const key = townItemProgressKey(target);
  const options = ['item_juice', 'item_water', 'item_apple'];
  engine.startListeningChallenge({ targetWordId: target.id, optionItemIds: options });
  expect(engine.dispatch(pick('unknown'))).toStrictEqual(nops('invalid_option'));
  expect(progress.word(key)).toBeNull();
  expect(engine.dispatch(pick('item_water'))).toMatchObject({ type: 'townListeningOutcomeEvent', correct: false });
  const afterMiss = progress.word(key)?.ear;
  expect(afterMiss?.n).toBe(1);
  expect(progress.word(townItemProgressKey(item('item_water')))).toBeNull();
  expect(engine.dispatch(pick(target.id))).toMatchObject({ type: 'townListeningOutcomeEvent', correct: true });
  expect(progress.word(key)?.ear).toStrictEqual(afterMiss);
  expect(engine.state.activePrompt).toBeNull();
  expect(engine.dispatch(pick(target.id))).toStrictEqual(nops('no_listening_prompt'));
});

test('speech uses top one, retry is neutral, and confirming the wrong object grades the target', () => {
  const progress = testProgress();
  const engine = testWorld(pack, { progress });
  const target = item('item_juice');
  const wrong = item('item_water');
  const key = townItemProgressKey(target);
  engine.startSpeakingChallenge({ targetWordId: target.id, sceneItemIds: [target.id, wrong.id] });
  expect(engine.dispatch(say('unrelated', target.lemma))).toMatchObject({ kind: 'unrecognized' });
  expect(engine.dispatch(say(wrong.lemma, target.lemma))).toMatchObject({ kind: 'wrongValidItem', matchedItemId: wrong.id });
  expect(progress.word(key)).toBeNull();
  expect(engine.retrySpeakingPrompt()).toMatchObject({ type: 'townDialogueEvent', dueWordId: target.id });
  expect(engine.state.activePrompt?.kind).toBe('speaking');
  engine.dispatch(say(wrong.lemma));
  expect(engine.confirmWrongSpokenItem()).toMatchObject({ kind: 'missed', targetWordId: target.id });
  expect(progress.word(key)?.mouth).toMatchObject({ n: 1, bien: 0 });
  expect(progress.word(townItemProgressKey(wrong))).toBeNull();
});

test('Quiet routes speech to listening and requires two taps on the same A2 reply', () => {
  const progress = testProgress();
  const a1 = testWorld(pack, { progress, quietMode: true });
  expect(a1.startSpeakingChallenge({ targetWordId: 'item_juice' }).kind).toBe('listening');
  expect(a1.dispatch(say(item('item_juice').lemma))).toStrictEqual(nops('quiet_mode_no_speaking'));
  expect(a1.dispatch({ type: 'submitQuietBubble', optionId: 'one' }))
    .toStrictEqual(nops('bubbles_forbidden_at_a1'));
  const adult = testWorld(pack, { progress, quietMode: true, initialLearnerLevel: 'a2' });
  const opts = ['item_water', 'item_juice'].map((id) => ({
    id, label: item(id).lemma, clipId: null, itemId: null,
  }));
  adult.startQuietBubblePrompt({ speakerId: 'duena', promptText: 'Prompt', options: opts });
  const quiet = (optionId: string) => adult.dispatch({ type: 'submitQuietBubble', optionId });
  expect(quiet('unknown')).toStrictEqual(nops('invalid_option'));
  expect(quiet('item_water').type).toBe('townQuietReplyEvent');
  expect(adult.isQuietBubbleArmed('item_water')).toBe(true);
  quiet('item_juice');
  expect(adult.isQuietBubbleArmed('item_juice')).toBe(true);
  quiet('item_juice');
  expect(adult.state.activePrompt).toBeNull();
  expect(progress.word(townItemProgressKey(item('item_juice')))).toBeNull();
});

test('learning outcomes reject replays, unknown targets, future timestamps and quiet speech', () => {
  const clock = new FakeClock();
  const progress = testProgress(clock);
  const engine = testWorld(pack, { clock, progress });
  const outcome: LearningOutcome = {
    outcomeId: 'activity-a/ear', occurredAtMs: clock.now, wordId: 'item_juice', skill: 'ear', ok: true,
  };
  expect(engine.recordLearningOutcome({ ...outcome, outcomeId: ' ' })).toBe(false);
  expect(engine.recordLearningOutcome({ ...outcome, wordId: 'unknown' })).toBe(false);
  expect(engine.recordLearningOutcome({ ...outcome, occurredAtMs: clock.now + 1 })).toBe(false);
  expect(engine.recordLearningOutcome(outcome)).toBe(true);
  expect(engine.recordLearningOutcome(outcome)).toBe(false);
  expect(progress.word(townItemProgressKey(item('item_juice')))?.ear.bien).toBe(1);

  engine.setQuietMode(true);
  expect(engine.recordLearningOutcome({ ...outcome, outcomeId: 'activity-a/mouth', skill: 'mouth' })).toBe(false);
  const restored = testWorld(pack, { clock, progress, initialSave: parseTownSave(townSaveToJson(engine.exportSave())) });
  expect(restored.recordLearningOutcome(outcome)).toBe(false);
  clock.now += 86_400_000;
  expect(restored.recordLearningOutcome(outcome)).toBe(false);
  expect(restored.recordLearningOutcome({ ...outcome, occurredAtMs: clock.now })).toBe(true);
});

test('recorded prompts use content, persist cooldowns and render measured forms from the real pack', () => {
  const bed = item('item_bed');
  const water = item('item_water');
  const selector = new DialogueSelector(pack);
  expect(selector.select({
    event: 'prompt', speaker: 'duena', place: 'home', promptKind: 'listening', item: bed,
  })?.id).toBe('rule_need_tired_prompt');
  expect(selector.isOnCooldown('rule_need_tired_prompt')).toBe(true);
  selector.tickCooldowns();
  expect(selector.remainingCooldown('rule_need_tired_prompt')).toBe(0);
  expect(renderDialogueTemplate(pack, '{count} {item}', { item: water, count: 1 })).toBe('un vaso de agua');

  const engine = testWorld(pack, { initialLearnerLevel: 'a2' });
  const prompt = engine.startListeningChallenge({ targetWordId: bed.id, speakerId: 'duena' });
  const repeat = engine.dispatch({ type: 'repeatPrompt' });
  expect(repeat).toMatchObject({ type: 'townDialogueEvent', ruleId: 'rule_need_tired_prompt', clipId: prompt.clipId });
  if (prompt.clipId !== null) expect(pack.recordedClipIds.has(prompt.clipId)).toBe(true);
  expect(engine.exportSave().dialogueCooldowns['rule_need_tired_prompt']).toBe(1);
  engine.loadSave(engine.exportSave());
  expect(engine.state.activePrompt).toBeNull();
  expect(engine.exportSave().dialogueCooldowns['rule_need_tired_prompt']).toBe(1);
  engine.dispatch(noSleep);
  const next = engine.startListeningChallenge({ targetWordId: bed.id, speakerId: 'duena' });
  expect(next.text).toBe(prompt.text);
  expect(next.clipId).toBe(prompt.clipId);
});

test('selector and explicit challenge guards reject multiple due keys and skip an unrecorded clip', () => {
  const clock = new FakeClock();
  const progress = testProgress(clock);
  for (const id of ['item_juice', 'item_water']) {
    const key = townItemProgressKey(item(id));
    progress.markMet(key);
    progress.answer(key, 'ear', { ok: false, intro: true });
  }
  clock.now += 15 * 60_000;
  const authoredRule = {
    id: 'most_specific', criteria: { event: 'prompt', promptKind: 'listening', itemId: 'item_juice', wordIds: ['item_water', 'item_juice'] },
    template: '{item}', cooldownTicks: 4, dueWordSlot: 'item', clipId: 'unrecorded',
  };
  const fallback = {
    id: 'one_item', criteria: { event: 'prompt', promptKind: 'listening' },
    template: '{item}', cooldownTicks: 2, dueWordSlot: 'item', clipId: 'unrecorded',
  };
  const engine = testWorld({ ...pack, dialogueRules: [authoredRule, fallback] }, { clock, progress });
  expect(() => engine.startListeningChallenge({ targetWordId: 'item_juice', lineWordIds: ['item_water'] }))
    .toThrow(TownDueWordGuardError);
  const prompt = engine.startListeningChallenge({ targetWordId: 'item_juice' });
  expect(engine.dispatch({ type: 'repeatPrompt' })).toMatchObject({ ruleId: 'one_item' });
  expect(prompt.clipId).not.toBe('unrecorded');
  expect(engine.exportSave().dialogueCooldowns).toStrictEqual({ one_item: 2 });
});

test('appearance, snapshots and event subscriptions preserve prior values and detach on disposal', async () => {
  const progress = testProgress();
  const engine = testWorld(pack, { progress });
  const before = engine.state;
  const states: TownSnapshot[] = [];
  const events: TownEvent[] = [];
  const unsubscribe = engine.changes.subscribe((state) => states.push(state));
  engine.events.subscribe((event) => events.push(event));
  const appearance = makeCharacterAppearance({
    bodyId: 'body_child', skinToneId: 'skin_tan', hairId: 'hair_short_messy',
    hairColorId: 'hair_espresso', accentColorId: 'accent_navy',
  });
  const event = engine.dispatch({ type: 'updateAppearance', appearance });
  expect(event.type).toBe('townAppearanceUpdatedEvent');
  expect(engine.state.appearance).toStrictEqual(appearance);
  expect(before.appearance.bodyId).toBe('default');
  await Promise.resolve();
  expect(events).toStrictEqual([event]);
  expect(states).toHaveLength(1);

  unsubscribe();
  engine.dispose();
  const savedState = engine.state;
  progress.markA1Done();
  await Promise.resolve();
  expect(engine.state).toBe(savedState);
  engine.dispatch(completeStop());
  await Promise.resolve();
  expect(states).toHaveLength(1);
  expect(events).toHaveLength(1);
});

test('fallback items with different bed words use the authored bed prop', () => {
  const roomId = 'family_house_bedroom';
  const room = pack.rooms[roomId];
  if (room === undefined) throw new Error('Missing bedroom.');
  const item = makeTownItem({ id: 'rest_bed', lemma: 'Bed', kind: 'word', level: 'a1' });
  const engine = testWorld({
    ...pack, items: { ...pack.items, [item.id]: item },
    rooms: { ...pack.rooms, [roomId]: {
      ...room, touchAreas: room.touchAreas.map((area) => area.id === bed.touchAreaId ? { ...area, itemId: item.id } : area),
    } },
  });
  engine.dispatch(travelTo('family_house', roomId));
  expect(engine.dispatch(bed)).toMatchObject({ label: item.lemma });
  expect(engine.dispatch(bed)).toMatchObject({ type: 'townDayAdvancedEvent', townDay: 2 });
});
