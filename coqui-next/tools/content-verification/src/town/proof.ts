import { strict as assert } from 'node:assert';
import {
  Mulberry32, parseTownSave, SPANISH_CALL_AGENT_ID, tapObject, townItemProgressKey, townSaveToJson, travelTo,
} from '@coqui/contracts';
import type { KeyValueStore, SpeechResult } from '@coqui/contracts';
import type { LoadedTownPack } from '@coqui/content';
import { PalabrasStore } from '@coqui/progress';
import { matchTopOneSpeech, normalizeTownSpeech, renderDialogueTemplate, TownWorldEngine } from '@coqui/world';
import { proofDays, proofDigitWords } from './proof-data.ts';

type ProofCode = keyof typeof proofDays;

function speech(text: string, confidence = 0.95): SpeechResult {
  return { alternatives: [text], confidence, error: null, msToSound: null };
}

function verifyStructure(code: ProofCode, pack: LoadedTownPack): void {
  const spec = proofDays[code];
  const { language, layout, countWords } = pack;
  assert.deepEqual(
    [language.code, language.recognitionLocale, language.direction, language.script, language.partnerName],
    [spec.locale, spec.recognitionLocale, spec.direction, spec.script, spec.partner],
    `${code} language identity`,
  );
  assert.equal(language.callAgentId, `town_${code}_proof_pack_unassigned`);
  assert.notEqual(language.callAgentId, SPANISH_CALL_AGENT_ID);
  assert.deepEqual(
    [Object.keys(pack.items).length, Object.keys(pack.rooms).length, layout.buildings.length, layout.streets.length,
      Object.keys(pack.npcs).length, pack.dialogueRules.length, Object.keys(pack.audioManifest).length],
    [18, 2, 2, 1, 1, 19, 56],
    `${code} proof pack inventory`,
  );
  assert.equal(pack.npcs[spec.speaker]?.voiceId, `${spec.speaker}__${spec.locale}`);
  assert.deepEqual(pack.digitWords, proofDigitWords[code], `${code} digit normalization table`);
  for (const item of Object.values(pack.items)) {
    const clipId = item.forms['clipId'];
    assert(clipId !== undefined && Object.hasOwn(pack.audioManifest, clipId), `${item.id} missing authored clip`);
    if (code === 'ar') {
      assert(item.forms['dualAcc'], `${item.id} missing dualAcc`);
      if (item.tags.has('measurable')) {
        assert(['m', 'f'].some((gender) => gender === item.forms['measureGender']), `${item.id} missing measure gender`);
      }
    }
  }

  if (code === 'fr') {
    assert.deepEqual(countWords[1], { m: 'un', f: 'une' });
    for (const [index, expected] of ['deux', 'trois', 'quatre', 'cinq'].entries()) {
      assert.equal(countWords[index + 2]?.['default'], expected);
    }
    assert.equal(pack.items['item_cake']?.forms['plural'], 'gâteaux');
    assert.equal(pack.items['item_egg']?.forms['plural'], 'œufs');
    assert.equal(pack.items['item_egg'].synonyms.length, 0);
    const countable = Object.values(pack.items).filter((item) => item.tags.has('shop') && item.tags.has('countable'));
    assert.deepEqual(countable.map(({ id }) => id).sort(), [
      'item_apple', 'item_baguette', 'item_cake', 'item_croissant', 'item_egg', 'item_orange',
    ]);
    for (const item of countable) {
      const { gender, singular, plural } = item.forms;
      assert((gender === 'm' || gender === 'f') && singular && plural, `${item.id} missing gender or inflection`);
    }
  } else {
    assert.equal(layout.streets[0]?.id, 'street_suq_al_hayy');
    assert.equal(Object.values(pack.items).filter((item) => item.level === 'a1').length, 14);
    assert.equal(Object.values(pack.items).filter((item) => item.level === 'a2').length, 4);
    const counts = [['واحد', 'واحدة'], ['اثنان', 'اثنتان'], ['ثلاثة', 'ثلاث'], ['أربعة', 'أربع'], ['خمسة', 'خمس']];
    for (const [i, [m, f]] of counts.entries()) {
      assert.deepEqual([countWords[i + 1]?.['m'], countWords[i + 1]?.['f']], [m, f], 'Arabic count agreement');
    }
    const room = pack.rooms['corner_shop_interior'];
    assert(room);
    const sceneItemIds = room.touchAreas.flatMap(({ itemId }) => itemId === null ? [] : [itemId]);
    for (const [text, targetWordId] of [
      ['خُبْزٌ', 'item_bread'], ['تُفَّاحَة', 'item_apple'], ['شـــاي', 'item_tea'], ['ارز', 'item_rice'],
      ['اكواب', 'item_cup'], ['تفاحتان', 'item_apple'], ['تفاحتين', 'item_apple'], ['تفاحات', 'item_apple'],
      ['رغيفان', 'item_loaf'], ['رغيفين', 'item_loaf'], ['أرغفة', 'item_loaf'], ['3 تفاحات', 'item_apple'],
      ['٣ تفاحات', 'item_apple'], ['5 أرغفة', 'item_loaf'], ['٥ أرغفة', 'item_loaf'],
    ] as const) {
      const result = matchTopOneSpeech(pack, { result: speech(text), targetWordId, sceneItemIds });
      assert.equal(result.kind, 'accepted', `${text} should accept ${targetWordId}`);
      assert.equal(result.matchedItemId, targetWordId);
    }
  }

  for (const [input, expected] of spec.normalization) {
    assert.equal(normalizeTownSpeech(pack, input), ` ${expected} `, `normalization of "${input}"`);
  }
  const rules = new Map(pack.dialogueRules.map((rule) => [rule.id, rule]));
  const renderRule = (ruleId: string, itemId: string): string => {
    const rule = rules.get(ruleId);
    const item = pack.items[itemId];
    assert(rule && item, `missing rule or item: ${ruleId}/${itemId}`);
    return renderDialogueTemplate(pack, rule.template, { item, dueWordSlot: rule.dueWordSlot });
  };
  for (const [ruleId, itemId, expected] of spec.renders) {
    assert.equal(renderRule(ruleId, itemId), expected, `${ruleId}/${itemId} rendering`);
  }
  if (code === 'fr') {
    const tags = rules.get('rule_order_measure_1')?.criteria['itemTags'];
    assert(Array.isArray(tags) && tags.includes('measure_f'), 'French measure rule must target measure_f');
    for (const id of ['item_cheese', 'item_jam']) {
      assert(pack.items[id]?.tags.has('measure_m') && !pack.items[id].tags.has('measure_f'), `${id} measure tags`);
    }
    assert.equal(renderRule('rule_order_count_1_5', 'item_croissant'), "Je voudrais {count} croissant, s'il vous plaît.");
  } else {
    assert.deepEqual(rules.get('rule_order_plural_3_5')?.criteria['count'], [3, 4, 5]);
    assert.match(renderRule('rule_order_plural_3_5', 'item_apple'), /^أريد .*تفاحات من فضلك\.$/);
  }
}

function runDay(code: ProofCode, pack: LoadedTownPack, engine: TownWorldEngine, progress: PalabrasStore): void {
  const spec = proofDays[code];
  const speakerId = spec.speaker;
  const key = (id: string): string => {
    const item = pack.items[id];
    assert(item, `missing simulated item ${id}`);
    return townItemProgressKey(item);
  };
  const playable = (clipId: string): string | null => pack.recordedClipIds.has(clipId) ? clipId : null;
  const checkTap = ([area, id, clip]: readonly [string, string, string]): void => {
    assert.equal(pack.items[id]?.forms['clipId'], clip, `${id} authored tap clip`);
    const event = engine.dispatch(tapObject(area));
    assert(event.type === 'townObjectReactedEvent', `${area} reaction`);
    assert.equal(event.itemId, id);
    assert.equal(event.clipId, playable(clip));
    assert.equal(progress.word(key(id)), null, `${area} free tap must not grade`);
  };
  spec.homeTaps.forEach(checkTap);
  const travel = engine.dispatch(travelTo('corner_shop'));
  assert(travel.type === 'townTravelledEvent' && engine.state.currentRoomId === 'corner_shop_interior', 'travel to shop');
  spec.shopTaps.forEach(checkTap);

  const greet = (): ReturnType<TownWorldEngine['dispatch']> => engine.dispatch({ type: 'tapPerson', npcId: speakerId });
  const greeting = greet();
  const ruleId = `rule_greet_${speakerId}_morning`;
  const [greetingClip, greetingText] = spec.greeting;
  assert.equal(pack.dialogueRules.find((rule) => rule.id === ruleId)?.clipId, greetingClip);
  assert(greeting.type === 'townDialogueEvent', 'morning greeting event');
  assert.deepEqual([greeting.speakerId, greeting.ruleId, greeting.clipId, greeting.text],
    [speakerId, ruleId, playable(greetingClip), greetingText], 'morning greeting');

  const water = { targetWordId: 'item_water', speakerId };
  const prompt = engine.startListeningChallenge(water);
  assert(prompt.kind === 'listening' && prompt.options.length >= 3 && prompt.options.length <= 4, 'listening options');
  assert(spec.waterPrompts.includes(prompt.text), `unexpected water prompt: ${prompt.text}`);
  const repeat = engine.dispatch({ type: 'repeatPrompt' });
  assert(repeat.type === 'townDialogueEvent' && repeat.text === prompt.text, 'repeat listening prompt');
  const walkAway = engine.dispatch({ type: 'walkAway' });
  assert(walkAway.type === 'townNoOpEvent' && walkAway.reason === 'walked_away', 'walk-away outcome');
  const abandoned = engine.state.activePrompt;
  assert.equal(abandoned, null, 'walk-away clears prompt');
  assert.equal(progress.word(key('item_water')), null, 'repeat/walk-away must not grade');

  engine.startListeningChallenge(water);
  const listening = engine.dispatch({ type: 'submitListeningPick', itemId: 'item_water' });
  assert(listening.type === 'townListeningOutcomeEvent' && listening.correct && listening.targetWordId === 'item_water', 'water listening outcome');
  assert.equal(progress.word(key('item_water'))?.ear.bien, 1, 'water listening credit');
  assert(!progress.isMet('item_water'), 'dedicated progress key for water');

  const speak = (text: string, confidence?: number) => engine.dispatch({ type: 'submitSpeech', result: speech(text, confidence) });
  for (const test of spec.accepted) {
    const request = engine.startSpeakingChallenge({ targetWordId: test.item, speakerId });
    assert.equal(request.kind, 'speaking');
    if (test.prompt !== undefined) assert.equal(request.text, test.prompt);
    const result = speak(test.spoken);
    assert(result.type === 'townSpeechOutcomeEvent' && result.kind === 'accepted', `${test.spoken} should accept ${test.item}`);
    if (test.response !== undefined) assert.equal(result.responseText, test.response);
    assert((progress.word(key(test.item))?.mouth.bien ?? 0) > 0, `${test.item} gets speaking credit`);
    assert(!progress.isMet(test.item), `${test.item} uses a dedicated progress key`);
  }

  const [target, wrongText, match, response, retry] = spec.wrong;
  engine.startSpeakingChallenge({ targetWordId: target, speakerId });
  const wrong = speak(wrongText, 0.92);
  assert(wrong.type === 'townSpeechOutcomeEvent' && wrong.kind === 'wrongValidItem', 'wrong valid item outcome');
  assert.deepEqual([wrong.matchedItemId, wrong.responseText], [match, response]);
  assert.equal(progress.word(key(target)), null, 'wrong item does not grade before confirmation');
  engine.retrySpeakingPrompt();
  const retried = speak(retry, 0.96);
  assert(retried.type === 'townSpeechOutcomeEvent' && retried.kind === 'accepted', 'retry should succeed');

  const [unrecognizedItem, text, confidence, unrecognizedText] = spec.unrecognized;
  const asrClip = `${code}_asr_pardon`;
  assert.equal(pack.dialogueRules.find((rule) => rule.criteria['event'] === 'unrecognized')?.clipId, asrClip);
  engine.startSpeakingChallenge({ targetWordId: unrecognizedItem, speakerId });
  const unrecognized = speak(text, confidence);
  assert(unrecognized.type === 'townSpeechOutcomeEvent' && unrecognized.kind === 'unrecognized', 'unrecognized speech outcome');
  assert.deepEqual([unrecognized.responseText, unrecognized.clipId], [unrecognizedText, playable(asrClip)]);
  const second = code === 'fr' ? speak('', 0.9) : speak('حليب', 0.2);
  assert(second.type === 'townSpeechOutcomeEvent' && second.kind === 'unrecognized', 'second unrecognized speech outcome');
  assert.equal(progress.word(key(unrecognizedItem)), null, 'unrecognized speech must not grade');
  engine.dispatch({ type: 'walkAway' });

  progress.presume([], [], [], 'a2');
  engine.setQuietMode(true);
  const cheese = engine.startSpeakingChallenge({ targetWordId: 'item_cheese', speakerId });
  assert.equal(cheese.kind, 'listening', 'quiet mode converts a speaking challenge to listening');
  const quietListen = engine.dispatch({ type: 'submitListeningPick', itemId: 'item_cheese' });
  assert(quietListen.type === 'townListeningOutcomeEvent' && quietListen.correct, 'quiet mode listening');
  const cheeseProgress = progress.word(key('item_cheese'));
  assert(cheeseProgress?.ear.bien === 1 && cheeseProgress.mouth.n === 0, 'quiet mode grades listening only');
  const quietGreet = greet();
  assert.equal(quietGreet.type, 'townDialogueEvent');
  assert.equal(engine.state.activePrompt?.kind, 'quietChoice');
  const option = spec.quiet[0];
  assert(option);
  const wordsBefore = progress.words;
  const preview = engine.dispatch({ type: 'submitQuietBubble', optionId: option.id });
  assert.equal(preview.type, 'townQuietReplyEvent');
  assert.equal(engine.armedQuietBubbleOptionId, option.id);
  const confirm = engine.dispatch({ type: 'submitQuietBubble', optionId: option.id });
  assert.equal(confirm.type, 'townQuietReplyEvent');
  assert.equal(engine.state.activePrompt, null);
  assert.deepEqual(progress.words, wordsBefore, 'quiet bubble has no progress credit');
  assert(!progress.isMet(option.id));

  engine.dispatch(travelTo('home'));
  assert.equal(engine.state.currentBuildingId, 'home');
  const sleep = engine.dispatch({ type: 'sleepAtHome' });
  assert(sleep.type === 'townDayAdvancedEvent' && sleep.townDay === 2 && sleep.timeBlock === 'morning');
  assert.equal(engine.state.townDay, 2);
  assert.equal(engine.state.timeBlock, 'morning');
}

function verifySave(engine: TownWorldEngine): void {
  const roundTrip = (save: ReturnType<TownWorldEngine['exportSave']>) =>
    parseTownSave(JSON.parse(JSON.stringify(townSaveToJson(save))) as unknown);
  const original = engine.exportSave();
  const parsed = roundTrip(original);
  assert.deepEqual(parsed, original, 'TownSave JSON round trip');
  engine.loadSave(parsed);
  const loaded = engine.exportSave();
  const flags = new Map(Object.entries(loaded.worldFlags));
  for (const [key, value] of [['lifeStage', 'a2_adult'], ['movedOut', true]] as const) {
    if (!Object.hasOwn(original.worldFlags, key) && flags.has(key)) {
      assert.equal(flags.get(key), value, `backfilled ${key}`);
      flags.delete(key);
    }
  }
  assert.deepEqual({ ...loaded, worldFlags: Object.fromEntries(flags) }, original, 'TownSave load/export round trip');
  engine.loadSave(roundTrip(loaded));
  assert.deepEqual(engine.exportSave(), loaded, 'TownSave second load/export round trip');
  assert.equal(engine.state.townDay, 2);
}

export function verifyProofDay(code: ProofCode, pack: LoadedTownPack): string {
  verifyStructure(code, pack);
  const values = new Map<string, string>();
  const storage: KeyValueStore = {
    read: (key) => values.get(key) ?? null,
    write: (key, value) => {
      values.set(key, value);
      return Promise.resolve();
    },
  };
  const clock = { nowMs: () => Date.UTC(2026, 11, 2, 9) };
  const progress = new PalabrasStore(storage, clock, { language: pack.language });
  const spec = proofDays[code];
  const engine = new TownWorldEngine({
    pack, progress, clock, rng: new Mulberry32(spec.seed), utcOffsetMinutes: 0,
    interactionConfig: { quietReplyOptionsBySpeaker: { [spec.speaker]: spec.quiet } },
  });
  try {
    runDay(code, pack, engine, progress);
    verifySave(engine);
  } finally {
    engine.dispose();
  }
  return `VERIFIED TownPackLoader(${code}) + TownWorldEngine full day: ` +
    `${String(Object.keys(pack.items).length)} items, ${String(Object.keys(pack.rooms).length)} rooms, ` +
    `${String(pack.layout.buildings.length)} buildings, ${String(pack.layout.streets.length)} street, ` +
    `${String(Object.keys(pack.npcs).length)} NPC, ${String(pack.dialogueRules.length)} rules, ` +
    `${String(Object.keys(pack.audioManifest).length)} audio entries; day 1->2 + TownSave round-trip passed.`;
}
