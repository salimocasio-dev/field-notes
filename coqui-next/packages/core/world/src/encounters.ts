import {
  needsSessionRecheck, normalizeForLanguage, townItemProgressKey, itemsForProgressKey,
  type Skill, type TownActivePrompt, type TownDialogueRule, type TownEvent, type TownItem,
  type TownNpc, type TownPromptKind,
} from '@coqui/contracts';
import { isRecord } from './data';
import { matchesCriterion } from './dialogue';
import {
  clipIdForItem, collectDueKeys, displayLabelForItem, MAX_QUIET_BUBBLE_CHOICES,
  MIN_QUIET_BUBBLE_CHOICES, playableClip,
} from './interaction';
import type { TownChallenges } from './challenges';
import type { TownNavigation } from './navigation';
import { renderDialogueTemplate } from './slots';
import { byId, isA1ItemMet, itemA1StageKeys } from './unlocks';
import { noOp, type Command, type WorldState } from './world-state';

export class WorldDialogue {
  readonly #hasWordLists: boolean;
  readonly #hasWeather: boolean;

  constructor(private readonly world: WorldState) {
    const { dialogueRules } = world.pack;
    this.#hasWordLists = dialogueRules.some(({ criteria }) =>
      Object.hasOwn(criteria, 'wordIds') || Object.hasOwn(criteria, 'lineWordIds'));
    this.#hasWeather = dialogueRules.some(({ criteria }) =>
      Object.hasOwn(criteria, 'weather') || Object.hasOwn(criteria, 'worldFlags'));
  }

  select(event: string, fields: {
    readonly speaker?: string | null;
    readonly item?: TownItem | undefined;
    readonly promptKind?: TownPromptKind | null;
  } = {}): TownDialogueRule | null {
    const world = this.world;
    return world.dialogue.select({
      ...fields, event, place: world.currentBuildingId, room: world.currentRoomId,
      timeBlock: world.timeBlock, level: world.learnerLevel,
      worldFlags: world.effectiveWorldFlags(this.#hasWeather),
      dueProgressKeys: this.#hasWordLists ? collectDueKeys(world.progress, world.clock.nowMs()) : new Set(),
    }, { rng: world.rng, applyCooldown: false });
  }

  apply(rule: TownDialogueRule | null): void {
    if (rule !== null) this.world.dialogue.recordSelected(rule);
  }

  render(rule: TownDialogueRule, speaker?: string | null, item?: TownItem): string {
    const world = this.world;
    return renderDialogueTemplate(world.pack, rule.template, {
      item, dueWordSlot: rule.dueWordSlot, speakerId: speaker, buildingId: world.currentBuildingId,
      roomId: world.currentRoomId, timeBlock: world.timeBlock, townDay: world.townDay, money: world.money,
    });
  }
}

const IGNORED_SPOILER_FORMS = new Set([
  'gender', 'article', 'articlePlural', 'articleDual', 'measureArticle', 'clipId', 'audio',
  'measureGender', 'measureClassifier', 'classifier', 'countForm',
]);

function isWarmPoke(rule: TownDialogueRule, npc: TownNpc): boolean {
  const { criteria } = rule;
  if (criteria['event'] !== 'warm_poke' && criteria['event'] !== 'poke' && criteria['kind'] !== 'warm_poke') return false;
  return criteria['speaker'] != null ? matchesCriterion(criteria['speaker'], npc.id)
    : matchesCriterion(criteria['role'], npc.role);
}

// town_encounter_handler.dart
export class TownEncounters {
  constructor(
    private readonly world: WorldState, private readonly navigation: TownNavigation,
    private readonly challenges: TownChallenges, private readonly dialogue: WorldDialogue,
  ) {}

  tapObject(cmd: Command<'tapObject'>): TownEvent {
    const world = this.world;
    const area = world.room?.touchAreas.find(({ id }) => id === cmd.touchAreaId);
    const actualItemId = area?.itemId ?? null;
    const actualItem = actualItemId === null ? undefined : world.pack.items[actualItemId];
    const isBed = world.currentBuildingId === world.activeHomeBuildingId && actualItem !== undefined &&
      (actualItem.id === 'item_bed' || area?.propId === 'prop_bed') &&
      (cmd.itemId === null || cmd.itemId === actualItemId);
    const sleep = isBed && world.armedBedTouchAreaId === cmd.touchAreaId;
    world.armedBedTouchAreaId = isBed ? cmd.touchAreaId : null;
    if (world.room !== undefined && area === undefined) return noOp('unknown_touch_area');
    if (sleep) return this.navigation.sleep();

    const itemId = cmd.itemId ?? actualItemId;
    const { activePrompt, pack } = world;
    if (!isBed && activePrompt?.kind === 'listening' && itemId !== null &&
        activePrompt.options.some((option) => option.itemId === itemId || option.id === itemId)) {
      return this.challenges.submitListeningPick(itemId);
    }
    const item = itemId === null ? undefined : pack.items[itemId];
    const rule = this.dialogue.select('tap_object', { item });
    this.dialogue.apply(rule);
    const itemClip = itemId === null ? null : clipIdForItem(pack, itemId);
    return {
      type: 'townObjectReactedEvent', touchAreaId: cmd.touchAreaId, itemId,
      clipId: isBed ? itemClip ?? playableClip(pack, rule?.clipId) : playableClip(pack, rule?.clipId) ?? itemClip,
      label: item === undefined ? pack.signs[cmd.touchAreaId] ?? itemId : displayLabelForItem(pack, item.id),
    };
  }

  tapPerson(id: string): TownEvent {
    const world = this.world;
    const npc = world.pack.npcs[id];
    if (npc === undefined || !Object.hasOwn(world.pack.npcs, id)) return noOp('unknown_npc');
    const actor = world.currentRoomCast.find(({ npc }) => npc.id === id);
    if (actor === undefined) return noOp('npc_not_present');
    if (actor.kind === 'animal') {
      const call = this.dialogue.select('greet', { speaker: id });
      this.dialogue.apply(call);
      return {
        type: 'townDialogueEvent', speakerId: id, text: call === null ? npc.name : this.dialogue.render(call, id),
        clipId: playableClip(world.pack, call?.clipId), ruleId: call?.id ?? null, dueWordId: null,
      };
    }
    if (world.isA1KidMode && world.companionNpc?.id === id &&
        (world.activePrompt !== null || world.pack.dialogueRules.some((rule) => isWarmPoke(rule, npc)))) {
      return this.warmPoke(npc);
    }

    const target = this.dueRoomItem();
    if (target !== null) {
      const fields = { targetWordId: target.id, speakerId: id };
      const useSpeech = !world.quietMode && world.isItemEligibleForSpeaking(target.id) &&
        world.progress.due('mouth', world.clock.nowMs()).includes(townItemProgressKey(target));
      const prompt = useSpeech ? this.challenges.startSpeakingChallenge(fields) : this.challenges.startListeningChallenge(fields);
      return {
        type: 'townDialogueEvent', speakerId: id, text: prompt.text, clipId: prompt.clipId,
        ruleId: world.activeChallenge?.ruleId ?? null, dueWordId: target.id,
      };
    }

    const rule = this.dialogue.select('greet', { speaker: id });
    this.dialogue.apply(rule);
    const text = rule === null ? npc.name : this.dialogue.render(rule, id);
    const clipId = playableClip(world.pack, rule?.clipId);
    const options = world.interactions.values.quietReplyOptionsBySpeaker[id];
    if (world.quietMode && world.learnerLevel !== 'a1' && options !== undefined &&
        options.length >= MIN_QUIET_BUBBLE_CHOICES && options.length <= MAX_QUIET_BUBBLE_CHOICES) {
      this.challenges.startQuietBubblePrompt({ speakerId: id, options, promptText: text, clipId });
    }
    return { type: 'townDialogueEvent', speakerId: id, text, clipId, ruleId: rule?.id ?? null, dueWordId: null };
  }

  private warmPoke(companion: TownNpc): TownEvent {
    const world = this.world;
    const target = world.activePrompt?.dueWordId;
    const forbidden = target == null ? undefined : world.itemByWordOrLemma(target);
    const scope = {
      level: world.learnerLevel, building: world.currentBuildingId, place: world.currentBuildingId,
      room: world.currentRoomId, timeBlock: world.timeBlock, a1Stage: world.a1Stage,
    };
    const candidates = world.pack.dialogueRules.filter((rule) => {
      const { criteria, dueWordSlot, clipId } = rule;
      if (dueWordSlot !== null || !isWarmPoke(rule, companion) ||
          criteria['petName'] === true || criteria['dating'] === true) return false;
      if (clipId !== null && playableClip(world.pack, clipId) === null) return false;
      for (const [key, actual] of Object.entries(scope)) {
        if (Object.hasOwn(criteria, key) && !matchesCriterion(criteria[key], actual)) return false;
      }
      const flags = criteria['worldFlags'];
      if (isRecord(flags) && Object.hasOwn(flags, 'a1Stage') &&
          !matchesCriterion(flags['a1Stage'], scope.a1Stage)) return false;
      if (forbidden !== undefined && (this.spoilsTarget(rule.template, forbidden) ||
          this.spoilsTarget(this.dialogue.render(rule, companion.id), forbidden))) return false;
      return true;
    }).sort(byId);
    const recorded = candidates.filter((rule) => playableClip(world.pack, rule.clipId) !== null);
    const contenders = recorded.length > 0 ? recorded : candidates;
    const ready = contenders.filter((rule) => !world.dialogue.isOnCooldown(rule.id));
    const pool = ready.length > 0 ? ready : contenders;
    const rule = pool[world.companionPokeCycle % pool.length];
    if (rule === undefined) return noOp('no_safe_warm_poke');
    world.companionPokeCycle += 1;
    this.dialogue.apply(rule);
    return {
      type: 'townDialogueEvent', speakerId: companion.id, text: this.dialogue.render(rule, companion.id),
      clipId: playableClip(world.pack, rule.clipId), ruleId: rule.id, dueWordId: null,
    };
  }

  private spoilsTarget(text: string, item: TownItem): boolean {
    const normalize = (raw: string): string => {
      try { return normalizeForLanguage(this.world.pack.language, raw).trim(); }
      catch { return ''; }
    };
    const unicode = (raw: string): string => raw.normalize('NFD').toLowerCase()
      .replace(/[\p{M}\u0640]/gu, '').replace(/[^\p{L}\p{N}]+/gu, ' ').trim();
    const forms = [item.lemma, ...item.synonyms, ...Object.entries(item.forms).flatMap(
      ([key, form]) => IGNORED_SPOILER_FORMS.has(key) ? [] : [form],
    )];
    return [normalize, unicode].some((clean) => {
      const normalizedText = ` ${clean(text)} `;
      return forms.some((form) => {
        const surface = clean(form);
        return surface !== '' && normalizedText.includes(` ${surface} `);
      });
    });
  }

  private get roomItemIds(): ReadonlySet<string> {
    return new Set(this.world.room?.touchAreas.flatMap(({ itemId }) => itemId ? [itemId] : []));
  }

  private candidateUnlocked(item: TownItem): boolean {
    if (this.world.learnerLevel !== 'a1') return this.world.isItemUnlocked(item.id);
    const stages = this.world.unlockedA1Stages;
    const keys = itemA1StageKeys(item);
    return item.level === 'a1' && (keys.length === 0 || stages.size === 0 || keys.some((id) => stages.has(id)));
  }

  private dueRoomItem(): TownItem | null {
    const { pack, progress, clock, quietMode } = this.world;
    const at = clock.nowMs();
    const ear = new Set(progress.due('ear', at));
    const mouth = new Set(quietMode ? [] : progress.due('mouth', at));
    const candidates = [...this.roomItemIds].flatMap((id) => {
      const item = pack.items[id];
      if (item === undefined || !this.world.isItemUnlocked(id)) return [];
      const key = townItemProgressKey(item);
      return ear.has(key) || (mouth.has(key) && this.world.isItemEligibleForSpeaking(id)) ? [item] : [];
    });
    return candidates.sort((left, right) => Number(right.isCore) - Number(left.isCore) || byId(left, right))[0] ?? null;
  }

  startA1SessionRecheckPrompt(speakerId?: string): TownActivePrompt | null {
    this.navigation.syncClock({ deferSameTimestampRefresh: true });
    const { pack, progress } = this.world;
    const room = this.roomItemIds;
    const candidates = Object.values(pack.items).sort(byId).filter((item) => item.level === 'a1' &&
      this.candidateUnlocked(item) && needsSessionRecheck(progress, townItemProgressKey(item)));
    const item = candidates.find(({ id }) => room.has(id)) ?? candidates[0];
    return item === undefined ? null : this.challenges.startListeningChallenge({
      targetWordId: item.id, speakerId: speakerId ?? this.world.companionNpc?.id ?? null, isSessionRecheck: true,
    });
  }

  startA1DuePrompt(speakerId?: string, includeSessionRecheck = true): TownActivePrompt | null {
    this.navigation.syncClock({ deferSameTimestampRefresh: true });
    if (includeSessionRecheck) {
      const pending = this.startA1SessionRecheckPrompt(speakerId);
      if (pending !== null) return pending;
    }
    const { pack, progress, clock, quietMode } = this.world;
    const room = this.roomItemIds;
    for (const skill of quietMode ? ['ear'] as const : ['ear', 'mouth'] as const) {
      const item = this.nextDueItem(skill, pack, progress.due(skill, clock.nowMs()), room);
      if (item === undefined) continue;
      const input = { targetWordId: item.id, speakerId: speakerId ?? this.world.companionNpc?.id ?? null };
      return skill === 'mouth' ? this.challenges.startSpeakingChallenge(input) : this.challenges.startListeningChallenge(input);
    }
    return null;
  }

  private nextDueItem(
    skill: Skill, pack: WorldState['pack'], keys: readonly string[], room: ReadonlySet<string>,
  ): TownItem | undefined {
    let fallback: TownItem | undefined;
    for (const key of keys) {
      for (const item of itemsForProgressKey(pack, key)) {
        if (!this.candidateUnlocked(item) ||
            (skill === 'mouth' && !this.world.isItemEligibleForSpeaking(item.id))) continue;
        if (room.has(item.id)) return item;
        fallback ??= item;
      }
    }
    return fallback;
  }

  nextA1ExtraIntroBatch(maxBatchSize = 3): readonly TownItem[] {
    this.navigation.syncClock({ deferSameTimestampRefresh: true });
    if (maxBatchSize <= 0) return [];
    const { pack, progress, a1Stages, unlockedA1Stages } = this.world;
    const ordered = a1Stages.length === 0 ? Object.values(pack.items).filter((item) => item.level === 'a1').sort(byId)
      : a1Stages.filter(({ id }) => unlockedA1Stages.has(id)).flatMap(({ items }) => items);
    const items = [...new Set(ordered)].filter((item) => !isA1ItemMet(progress, item));
    const room = this.roomItemIds;
    return Object.freeze(items.sort((a, b) => Number(room.has(b.id)) - Number(room.has(a.id))).slice(0, maxBatchSize));
  }

  startA1ExtraIntroPrompt(speakerId?: string, maxBatchSize = 3): TownActivePrompt | null {
    this.navigation.syncClock({ deferSameTimestampRefresh: true });
    const world = this.world;
    world.a1ExtraIntroQueue = world.a1ExtraIntroQueue.filter((id) => {
      const item = world.pack.items[id];
      return item !== undefined && !isA1ItemMet(world.progress, item) && world.isItemUnlocked(id);
    });
    if (world.a1ExtraIntroQueue.length === 0) {
      world.a1ExtraIntroQueue = this.nextA1ExtraIntroBatch(maxBatchSize).map(({ id }) => id);
    }
    const targetWordId = world.a1ExtraIntroQueue.shift();
    if (targetWordId === undefined) return null;
    const speaker = speakerId ?? world.companionNpc?.id ?? null;
    const fields = { speaker, item: world.pack.items[targetWordId], promptKind: 'listening' } as const;
    const rule = this.dialogue.select('intro', fields) ?? this.dialogue.select('prompt', fields) ??
      this.dialogue.select('listen_prompt', fields);
    return this.challenges.startListeningChallenge({ targetWordId, speakerId: speaker, rule, isIntroOnly: true });
  }
}
