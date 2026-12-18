// @vitest-environment jsdom
import {
  createTownActionLedger,
  parseTownSave,
  slotForStep,
  TOWN_ACTION_CONTRACT_VERSION,
  townActionRejection,
  townItemProgressKey,
  townSaveToJson,
  type TownActionDegradation,
  type TownActionEvent,
  type TownActionRequest,
  type TownActionSupport,
  type TownPoint,
  type TownStage,
  type TownStageActions,
  type TownStageCommand,
  type TownStageEvent,
  type TownStageFactory,
  type TownStageOptions,
  type TownStageSnapshot,
  type TownStageTarget,
  type TownStageViewport,
} from '@coqui/contracts';
import { FakeTownStage } from '@coqui/testing';
import { getSceneInteractionAnchor, getTownScene, worldPointToLayout } from '@coqui/town-scenes';
import { CoquiProvider } from '@coqui/wiring';
import { FAMILY_HOUSE_ROOMS, type FamilyHouseStep } from '@coqui/world';
import { act, fireEvent, screen, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { resolveFamilyHouseTargetInput } from '../src/family-house-targets.ts';
import { resolveRoomLabel } from '../src/labels.ts';
import { buildTownStageSnapshot } from '../src/stage-snapshot.ts';
import { TOWN_WORDING, TownEntryScreen, TownRoomScreen } from '../src/index.ts';
import {
  createTownTestEnv,
  loadActiveSpanishTownPack,
  makeKidTownSave,
  openRoomTargets,
  renderWithCoqui,
  tapRoomTarget,
} from './fixtures.ts';
import { FAMILY_HOUSE_ACTION_NAMES } from '../src/house-actions.ts';

function must<T>(value: T | null | undefined, label = 'value'): T {
  if (value === null || value === undefined) throw new Error(`Expected ${label}`);
  return value;
}

class ActionFakeTownStage implements TownStage, TownStageActions {
  readonly inner: FakeTownStage;
  readonly ledger = createTownActionLedger();
  /** The actions the story asked for. */
  readonly requests: TownActionRequest[] = [];
  /**
   * The drink the save already holds, put back in the hand of a stage that does not show it: the
   * glass as the action's vessel, with no target to reach for and no contact. Never part of a quest.
   */
  readonly carryRestores: TownActionRequest[] = [];
  readonly emittedEvents: TownActionEvent[] = [];
  readonly cancelledActionIds: string[] = [];
  readonly releasedActionIds: string[] = [];
  readonly missingClips: Set<string>;
  readonly townActionSupport: TownActionSupport;
  autoComplete: boolean;
  private readonly actionListeners = new Set<(event: TownActionEvent) => void>();
  private readonly activeRequests = new Map<string, TownActionRequest>();
  private readonly pendingReleases = new Set<string>();
  private lastRoomId: string | null;
  private isDisposed = false;

  constructor(
    options: TownStageOptions,
    config: {
      readonly actions?: readonly string[];
      readonly autoComplete?: boolean;
      readonly missingClips?: readonly string[];
    } = {},
  ) {
    this.inner = new FakeTownStage(options);
    this.lastRoomId = options.initial.roomId;
    this.autoComplete = config.autoComplete ?? true;
    this.missingClips = new Set(config.missingClips ?? []);
    this.townActionSupport = {
      version: TOWN_ACTION_CONTRACT_VERSION,
      actions: config.actions ?? [...FAMILY_HOUSE_ACTION_NAMES],
      sustained: true,
      handOff: true,
    };
  }

  get snapshot(): TownStageSnapshot {
    return this.inner.snapshot;
  }

  get commands(): TownStageCommand[] {
    return this.inner.commands;
  }

  get disposed(): boolean {
    return this.isDisposed;
  }

  emitTap(target: TownStageTarget, point: TownPoint = { x: 0.5, y: 0.5 }): void {
    this.inner.emitTap(target, point);
  }

  apply(snapshot: TownStageSnapshot): void {
    if (this.isDisposed) return;
    const prevRoomId = this.lastRoomId;
    const prevReduced = this.inner.snapshot.reducedMotion;
    this.inner.apply(snapshot);
    this.lastRoomId = snapshot.roomId;

    if (prevRoomId !== snapshot.roomId) {
      for (const actionId of [...this.activeRequests.keys()]) {
        this.interrupt(actionId, 'sceneChanged');
      }
      return;
    }

    const actorIds = new Set(snapshot.actors.map((a) => a.id));
    const items = new Map(snapshot.items.map((item) => [item.id, item]));
    for (const [actionId, req] of [...this.activeRequests.entries()]) {
      const missingActor =
        (req.actor.kind === 'actor' && !actorIds.has(req.actor.id)) ||
        (req.partner?.kind === 'actor' && !actorIds.has(req.partner.id)) ||
        (req.target?.kind === 'actor' && !actorIds.has(req.target.id));
      const missingTargetItem = req.target?.kind === 'item' && !items.has(req.target.id);
      const usedProps = [req.vessel, ...req.contacts.map((c) => c.prop)].filter((p) => p !== null);
      const missingOrHiddenProp = usedProps.some((p) => {
        const item = items.get(p.id);
        return item === undefined || item.state === 'hidden';
      });
      if (missingActor || missingTargetItem || missingOrHiddenProp) {
        this.interrupt(actionId, 'participantRemoved');
      } else if (!prevReduced && snapshot.reducedMotion) {
        this.finishAction(actionId);
      }
    }
  }

  send(command: TownStageCommand): void {
    this.inner.send(command);
  }

  subscribe(listener: (event: TownStageEvent) => void): () => void {
    return this.inner.subscribe(listener);
  }

  resize(viewport: TownStageViewport): void {
    this.inner.resize(viewport);
  }

  setActive(active: boolean): void {
    this.inner.setActive(active);
  }

  dispose(): void {
    if (this.isDisposed) return;
    this.isDisposed = true;
    const ended = this.ledger.endAll('disposed', null);
    this.activeRequests.clear();
    for (const event of ended) {
      this.emittedEvents.push(event);
      for (const listener of [...this.actionListeners]) listener(event);
    }
    this.inner.dispose();
  }

  subscribeActions(listener: (event: TownActionEvent) => void): () => void {
    const fn = (event: TownActionEvent) => {
      listener(event);
    };
    this.actionListeners.add(fn);
    return () => {
      this.actionListeners.delete(fn);
    };
  }

  startAction(request: TownActionRequest): void {
    const isCarryRestore =
      request.action === 'pickUp' &&
      request.vessel !== null &&
      request.target === null &&
      request.contacts.length === 0;
    (isCarryRestore ? this.carryRestores : this.requests).push(request);
    if (this.isDisposed) {
      this.emitAction({ type: 'rejected', actionId: request.actionId, reason: 'disposed' });
      return;
    }
    const opened = this.ledger.open(request);
    if (opened === 'duplicate') {
      this.emitAction({ type: 'rejected', actionId: request.actionId, reason: 'duplicateAction' });
      return;
    }
    if (opened === 'invalid') {
      this.emitAction({ type: 'rejected', actionId: request.actionId, reason: 'invalidRequest' });
      return;
    }
    const rejection = townActionRejection(request, this.snapshot, this.townActionSupport);
    if (rejection !== null) {
      this.emitAction({ type: 'rejected', actionId: request.actionId, reason: rejection });
      return;
    }

    const degraded: TownActionDegradation[] = [];
    if (this.snapshot.reducedMotion) degraded.push('reducedMotion');
    if (this.missingClips.has(request.action)) degraded.push('clipMissing');
    const settled = degraded.length > 0;
    this.activeRequests.set(request.actionId, request);
    this.emitAction({
      type: 'accepted',
      actionId: request.actionId,
      presentation: settled ? 'settled' : 'animated',
      degraded,
    });

    if (settled || this.autoComplete) {
      this.finishAction(request.actionId);
    }
  }

  finishAction(actionId: string): void {
    const request = this.activeRequests.get(actionId);
    if (request === undefined) return;
    const status = this.ledger.status(actionId);
    if (status !== 'running') return;

    for (const contact of request.contacts) {
      this.emitAction({
        type: 'contact',
        actionId,
        contactId: contact.id,
        effect: contact.effect,
        prop: contact.prop,
        from: request.actor,
        to: contact.effect === 'handOff' ? request.partner : null,
      });
    }
    if (request.mode === 'oneShot') {
      this.activeRequests.delete(actionId);
      this.emitAction({ type: 'ended', actionId, outcome: 'finished', reason: null });
      return;
    }
    this.emitAction({ type: 'holding', actionId });
    if (this.pendingReleases.delete(actionId)) {
      this.activeRequests.delete(actionId);
      this.emitAction({ type: 'ended', actionId, outcome: 'finished', reason: null });
    }
  }

  releaseAction(actionId: string): void {
    const status = this.ledger.status(actionId);
    if (status !== 'running' && status !== 'holding') return;
    this.releasedActionIds.push(actionId);
    if (status === 'running') {
      this.pendingReleases.add(actionId);
      return;
    }
    this.activeRequests.delete(actionId);
    this.emitAction({ type: 'ended', actionId, outcome: 'finished', reason: null });
  }

  cancelAction(actionId: string): void {
    const status = this.ledger.status(actionId);
    if (status !== 'requested' && status !== 'running' && status !== 'holding') return;
    this.cancelledActionIds.push(actionId);
    this.activeRequests.delete(actionId);
    this.pendingReleases.delete(actionId);
    this.emitAction({ type: 'ended', actionId, outcome: 'cancelled', reason: null });
  }

  private interrupt(actionId: string, reason: 'sceneChanged' | 'participantRemoved'): void {
    this.activeRequests.delete(actionId);
    this.pendingReleases.delete(actionId);
    this.emitAction({ type: 'ended', actionId, outcome: 'interrupted', reason });
  }

  private emitAction(event: TownActionEvent): void {
    if (this.ledger.admit(event).admitted) {
      this.emittedEvents.push(event);
      for (const listener of [...this.actionListeners]) listener(event);
    }
  }
}

class ActionFakeTownStageFactory implements TownStageFactory<unknown> {
  readonly stages: ActionFakeTownStage[] = [];
  constructor(
    private readonly config: {
      readonly actions?: readonly string[];
      readonly autoComplete?: boolean;
      readonly missingClips?: readonly string[];
    } = {},
  ) {}

  create(_mount: unknown, options: TownStageOptions): Promise<TownStage> {
    const stage = new ActionFakeTownStage(options, this.config);
    this.stages.push(stage);
    return Promise.resolve(stage);
  }
}

async function flush(): Promise<void> {
  await act(async () => {
    for (let i = 0; i < 25; i += 1) await Promise.resolve();
  });
}

function makeHouseSave(opts: {
  readonly step: FamilyHouseStep;
  readonly roomId: string;
  readonly phase?: string;
  readonly beats?: readonly string[];
  readonly heldItemId?: string | null;
  readonly heldPropId?: string | null;
  readonly heldLiquidId?: string | null;
  readonly heldCanDrink?: boolean;
  readonly sex?: 'male' | 'female';
  readonly scriptState?: Readonly<Record<string, unknown>>;
}) {
  const base = makeKidTownSave({ currentBuildingId: 'family_house', currentRoomId: opts.roomId });
  const appearance =
    opts.sex === 'male' ? { ...base.appearance, sex: 'male' as const } : base.appearance;
  return {
    ...base,
    appearance,
    worldFlags: {
      ...base.worldFlags,
      a1Stage: 'a1_1',
      'quest.family_house': {
        v: 1,
        questNumber: Number(/^q(\d+)/.exec(opts.step)?.[1] ?? 0),
        heldItemId: opts.heldItemId ?? null,
        heldPropId: opts.heldPropId ?? null,
        heldLiquidId: opts.heldLiquidId ?? null,
        heldCanDrink: opts.heldCanDrink ?? false,
        taughtLedger: {},
        provenNeeds: [],
        scriptState: {
          scriptVersion: 4,
          step: opts.step,
          headlessPhase: opts.phase ?? 'task',
          headlessBeats: opts.beats ?? [],
          heldItemId: opts.heldItemId ?? null,
          heldPropId: opts.heldPropId ?? null,
          heldLiquidId: opts.heldLiquidId ?? null,
          heldCanDrink: opts.heldCanDrink ?? false,
          ...(opts.scriptState ?? {}),
        },
      },
    },
  };
}

function beatClipId(pack: Awaited<ReturnType<typeof loadActiveSpanishTownPack>>, beat: string): string {
  const rule = pack.dialogueRules.find(
    (r) =>
      r.criteria['quest'] === 'house_v4' &&
      r.criteria['room'] === 'family_house_v4' &&
      (r.criteria['beat'] === `${beat}_boy` || r.criteria['beat'] === beat),
  );
  if (rule?.clipId == null) throw new Error(`Missing clipId for beat ${beat}`);
  return rule.clipId;
}

function drainPendingAudio(env: ReturnType<typeof createTownTestEnv>, from = 0): number {
  const calls = env.host.clipPlayer.calls;
  for (let i = from; i < calls.length; i += 1) {
    const call = calls[i];
    if (call !== undefined && 'finish' in call) call.finish(true);
  }
  return calls.length;
}

afterEach(() => {
  vi.useRealTimers();
  vi.restoreAllMocks();
});

describe('Family House actions integration', () => {
  it('gates q6DrinkWater follow-up until sip ends, then handles accept (handOff + drink) and decline cleanly', async () => {
    const pack = await loadActiveSpanishTownPack();
    const factory = new ActionFakeTownStageFactory({ autoComplete: false });
    const save = makeHouseSave({
      step: 'q6DrinkWater',
      roomId: FAMILY_HOUSE_ROOMS.front,
      heldItemId: 'item_water',
      heldPropId: 'porch_water_glass_full',
      heldLiquidId: 'water',
      heldCanDrink: true,
      scriptState: { abuelaAt: 'porch' },
    });
    const env = createTownTestEnv({ pack, initialSave: save, withFamilyHouse: true });
    env.host.clipPlayer.outcomes.shift = () => 'pending';

    renderWithCoqui(
      { ...env.services, townStageFactory: factory },
      <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
    );
    await flush();

    const stage = must(factory.stages[0], 'stage');
    // Nothing of the quest plays on mount. The water the save holds is put back in the hand.
    expect(stage.requests).toEqual([]);
    expect(stage.carryRestores.map((r) => r.vessel?.id)).toEqual(['ta_fh_front_water']);

    fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.drinkActionSemantic }));
    await flush();

    expect(stage.requests).toHaveLength(1);
    const drinkReq = must(stage.requests[0], 'drinkReq');
    expect(drinkReq).toMatchObject({
      action: 'drink',
      mode: 'oneShot',
      actor: { kind: 'actor', id: 'player' },
      vessel: { kind: 'item', id: 'ta_fh_front_water' },
    });
    // While sip is running, q06_3_u1 plays during the sip, while q6JuiceOffer prompt (q06_4_u1) and choices wait.
    const sipClipId = beatClipId(pack, 'q06_3_u1');
    const offerClipId = beatClipId(pack, 'q06_4_u1');
    expect(screen.queryByTestId('town-house-choices')).toBeNull();
    expect(env.host.clipPlayer.calls.some((c) => 'clipId' in c && c.clipId === sipClipId)).toBe(true);
    let cursor = drainPendingAudio(env, 0);
    await flush();
    expect(screen.queryByTestId('town-house-choices')).toBeNull();
    expect(env.host.clipPlayer.calls.some((c) => 'clipId' in c && c.clipId === offerClipId)).toBe(false);

    // Finish the water sip -> q6JuiceOffer audio, caption, and choices appear.
    act(() => {
      stage.finishAction(drinkReq.actionId);
    });
    await flush();
    expect(env.host.clipPlayer.calls.some((c) => 'clipId' in c && c.clipId === offerClipId)).toBe(true);

    cursor = drainPendingAudio(env, cursor);
    await flush();
    cursor = drainPendingAudio(env, cursor);
    await flush();
    drainPendingAudio(env, cursor);
    await flush();

    const choices = screen.getByTestId('town-house-choices');
    expect(within(choices).getByRole('button', { name: TOWN_WORDING.choiceNodSemantic })).toBeInTheDocument();

    // Accept juice -> Abuela hands off juice to player.
    fireEvent.click(within(choices).getByRole('button', { name: TOWN_WORDING.choiceNodSemantic }));
    await flush();

    const handOffReq = must(stage.requests.find((r) => r.action === 'handOff'), 'handOffReq');
    expect(handOffReq).toMatchObject({
      action: 'handOff',
      actor: { kind: 'actor', id: 'abuela' },
      partner: { kind: 'actor', id: 'player' },
      target: { kind: 'actor', id: 'player' },
      vessel: { kind: 'item', id: 'ta_fh_front_juice' },
    });
    act(() => {
      stage.finishAction(handOffReq.actionId);
    });
    await flush();
    drainPendingAudio(env, 0);
    await flush();
    drainPendingAudio(env, 0);
    await flush();

    // Drink juice
    fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.drinkActionSemantic }));
    await flush();
    const juiceSip = stage.requests.find((r) => r.action === 'drink' && r.actionId !== drinkReq.actionId);
    expect(juiceSip?.vessel?.id).toBe('ta_fh_front_juice');
  }, 20_000);

  it('skips juice handoff and drink motion when learner declines at q6JuiceOffer', async () => {
    const pack = await loadActiveSpanishTownPack();
    const factory = new ActionFakeTownStageFactory({ autoComplete: true });
    const save = makeHouseSave({
      step: 'q6JuiceOffer',
      phase: 'turn',
      roomId: FAMILY_HOUSE_ROOMS.front,
      scriptState: { abuelaAt: 'porch', abuelaHeldItemId: 'item_juice' },
    });
    const env = createTownTestEnv({ pack, initialSave: save, withFamilyHouse: true });

    renderWithCoqui(
      { ...env.services, townStageFactory: factory },
      <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
    );
    await flush();

    const stage = must(factory.stages[0], 'stage');
    const choices = screen.getByTestId('town-house-choices');
    fireEvent.click(within(choices).getByRole('button', { name: TOWN_WORDING.choiceDeclineSemantic }));
    await flush();

    expect(stage.requests).toEqual([]);
  });

  it('never triggers actions on wrong taps, replay line, or offline save resume', async () => {
    const pack = await loadActiveSpanishTownPack();
    const factory = new ActionFakeTownStageFactory({ autoComplete: true });
    const save = makeHouseSave({
      step: 'q3PickWater1',
      roomId: FAMILY_HOUSE_ROOMS.front,
      scriptState: { abuelaAt: 'porch' },
    });
    const env = createTownTestEnv({ pack, initialSave: save, withFamilyHouse: true });

    const view = renderWithCoqui(
      { ...env.services, townStageFactory: factory },
      <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
    );
    await flush();

    const stage = must(factory.stages[0], 'stage');
    // Wrong tap (juice instead of water) -> plays hint beat, zero actions.
    act(() => {
      stage.emitTap({ kind: 'item', id: 'ta_fh_front_juice' });
    });
    await flush();
    expect(stage.requests).toEqual([]);

    // Replay line button -> zero actions.
    const replay = screen.queryByRole('button', { name: TOWN_WORDING.replayLineSemantic });
    if (replay !== null) {
      fireEvent.click(replay);
      await flush();
    }
    expect(stage.requests).toEqual([]);

    // Export save, unmount, load into fresh engine, remount -> zero replayed actions on render.
    const json = JSON.stringify(townSaveToJson(env.townEngine.exportSave()));
    view.unmount();

    const factory2 = new ActionFakeTownStageFactory({ autoComplete: true });
    const env2 = createTownTestEnv({
      pack,
      initialSave: parseTownSave(JSON.parse(json)),
      withFamilyHouse: true,
    });
    renderWithCoqui(
      { ...env2.services, townStageFactory: factory2 },
      <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
    );
    await flush();
    const stage2 = must(factory2.stages[0], 'stage2');
    expect(stage2.requests).toEqual([]);

    // Subsequent accepted pickup DOES trigger normally.
    act(() => {
      stage2.emitTap({ kind: 'item', id: 'ta_fh_front_water' });
    });
    await flush();
    expect(stage2.requests).toHaveLength(1);
    expect(stage2.requests[0]?.action).toBe('pickUp');
  });

  it('runs cross-room handoff (q10GivePapaJuice), seating handoffs (q11), washHands (q13), and bedtime (q15) across boy and girl profiles', async () => {
    const pack = await loadActiveSpanishTownPack();

    // 1. q10GivePapaJuice (boy profile, accessible RoomTargetsSheet)
    const factory1 = new ActionFakeTownStageFactory({ autoComplete: true });
    const env1 = createTownTestEnv({
      pack,
      initialSave: makeHouseSave({
        step: 'q10GivePapaJuice',
        roomId: FAMILY_HOUSE_ROOMS.living,
        heldItemId: 'item_juice',
        heldPropId: 'porch_juice_glass_full',
        heldLiquidId: 'juice',
        sex: 'male',
        scriptState: { papaAt: 'inside' },
      }),
      withFamilyHouse: true,
    });
    const view1 = renderWithCoqui(
      { ...env1.services, townStageFactory: factory1 },
      <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
    );
    await flush();
    tapRoomTarget(/Talk to Papi/i);
    await flush();
    expect(factory1.stages[0]?.requests[0]).toMatchObject({
      action: 'handOff',
      actor: { kind: 'actor', id: 'player' },
      partner: { kind: 'actor', id: 'papa' },
      vessel: { kind: 'item', id: 'porch_juice_glass_full' },
    });
    expect(factory1.stages[0]?.emittedEvents.some((e) => e.type === 'rejected')).toBe(false);
    view1.unmount();

    // 2. q11 seating handoff (girl profile: Sit -> MamaChair releases player -> KidSofa sits player + papa)
    const factory2 = new ActionFakeTownStageFactory({ autoComplete: true });
    const env2 = createTownTestEnv({
      pack,
      initialSave: makeHouseSave({
        step: 'q11SitKidChair',
        roomId: FAMILY_HOUSE_ROOMS.living,
        sex: 'female',
        scriptState: { papaAt: 'inside' },
      }),
      withFamilyHouse: true,
    });
    const view2 = renderWithCoqui(
      { ...env2.services, townStageFactory: factory2 },
      <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
    );
    await flush();
    const stage2 = must(factory2.stages[0], 'stage2');
    act(() => {
      stage2.emitTap({ kind: 'item', id: 'ta_fh_living_chair' });
    });
    await flush();
    expect(stage2.requests[0]).toMatchObject({
      action: 'sit',
      mode: 'sustained',
      target: { kind: 'spot', id: 'living_chair_seat' },
    });
    const kidChairId = must(stage2.requests[0], 'kidChairReq').actionId;

    act(() => {
      stage2.emitTap({ kind: 'item', id: 'ta_fh_living_chair' });
    });
    await flush();
    expect(stage2.releasedActionIds).toContain(kidChairId);
    expect(stage2.requests[1]).toMatchObject({
      action: 'sit',
      actor: { kind: 'actor', id: 'mama' },
      target: { kind: 'spot', id: 'living_chair_seat' },
    });

    act(() => {
      stage2.emitTap({ kind: 'item', id: 'ta_fh_living_sofa' });
    });
    await flush();
    expect(stage2.requests.slice(2).map((r) => [r.actor.id, r.target])).toEqual([
      ['player', { kind: 'spot', id: 'living_sofa' }],
      ['papa', { kind: 'spot', id: 'living_papa_sofa_seat' }],
    ]);
    view2.unmount();

    // 3. q15SleepBed tuck-in + sleep release
    const factory3 = new ActionFakeTownStageFactory({ autoComplete: true });
    const env3 = createTownTestEnv({
      pack,
      initialSave: makeHouseSave({
        step: 'q15SleepBed',
        roomId: FAMILY_HOUSE_ROOMS.bedroom,
      }),
      withFamilyHouse: true,
    });
    const view3 = renderWithCoqui(
      { ...env3.services, townStageFactory: factory3 },
      <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
    );
    await flush();
    const stage3 = must(factory3.stages[0], 'stage3');
    act(() => {
      stage3.emitTap({ kind: 'item', id: 'ta_fh_bedroom_bed' });
    });
    await flush();
    expect(stage3.requests[0]).toMatchObject({
      action: 'bedtime',
      mode: 'sustained',
      target: { kind: 'spot', id: 'bedroom_bed' },
    });
    const bedId = must(stage3.requests[0], 'bedReq').actionId;
    fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.sleepButton }));
    await flush();
    expect(stage3.releasedActionIds).toContain(bedId);
    expect(env3.townEngine.familyHouse?.step).toBe('q15Done');
    view3.unmount();

    // 4. Eating guineo (q9EatGuineo), watering (q5WaterBig, q12WaterFlowers), patio ball (q12Ball1), washing hands (q13WashHands)
    const runSingleBeat = async (
      save: ReturnType<typeof makeHouseSave>,
      trigger: (stage: ActionFakeTownStage) => void,
    ) => {
      const f = new ActionFakeTownStageFactory({ autoComplete: true });
      const e = createTownTestEnv({ pack, initialSave: save, withFamilyHouse: true });
      const v = renderWithCoqui(
        { ...e.services, townStageFactory: f },
        <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
      );
      await flush();
      const singleStage = must(f.stages[0], 'singleStage');
      trigger(singleStage);
      await flush();
      const req = singleStage.requests[0];
      expect(singleStage.emittedEvents.some((ev) => ev.type === 'rejected')).toBe(false);
      v.unmount();
      return req;
    };

    const eatReq = await runSingleBeat(
      makeHouseSave({
        step: 'q9EatGuineo',
        roomId: FAMILY_HOUSE_ROOMS.kitchen,
        heldItemId: 'item_banana',
        heldPropId: 'item_banana',
        heldCanDrink: true,
        scriptState: { abuelaAt: 'kitchen', kitchenGuineo: 'held' },
      }),
      () => {
        fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.eatActionSemantic }));
      },
    );
    expect(eatReq).toMatchObject({ action: 'eat', vessel: { kind: 'item', id: 'ta_fh_kitchen_banana' } });

    const waterPorchReq = await runSingleBeat(
      makeHouseSave({
        step: 'q5WaterBig',
        roomId: FAMILY_HOUSE_ROOMS.front,
        heldItemId: 'item_water',
        heldPropId: 'porch_water_glass_full',
      }),
      (st) => {
        act(() => {
          st.emitTap({ kind: 'item', id: 'ta_fh_front_plant_big' });
        });
      },
    );
    expect(waterPorchReq).toMatchObject({
      action: 'water',
      target: { kind: 'item', id: 'ta_fh_front_plant_big' },
    });

    const waterPatioReq = await runSingleBeat(
      makeHouseSave({
        step: 'q12WaterFlowers',
        roomId: FAMILY_HOUSE_ROOMS.patio,
        heldItemId: 'item_water',
        heldPropId: 'porch_water_glass_full',
      }),
      (st) => {
        act(() => {
          st.emitTap({ kind: 'item', id: 'ta_fh_patio_flower' });
        });
      },
    );
    expect(waterPatioReq).toMatchObject({
      action: 'water',
      target: { kind: 'item', id: 'ta_fh_patio_flower' },
      vessel: { kind: 'item', id: 'porch_water_glass_full' },
    });

    const ballReq = await runSingleBeat(
      makeHouseSave({
        step: 'q12Ball1',
        roomId: FAMILY_HOUSE_ROOMS.patio,
        scriptState: { q12Draw: 'PG' },
      }),
      (st) => {
        act(() => {
          st.emitTap({ kind: 'item', id: 'patio_ball_small' });
        });
      },
    );
    expect(ballReq).toMatchObject({
      action: 'playBall',
      target: { kind: 'item', id: 'patio_ball_small' },
    });

    const washReq = await runSingleBeat(
      makeHouseSave({
        step: 'q13WashHands',
        roomId: FAMILY_HOUSE_ROOMS.bathroom,
      }),
      (st) => {
        act(() => {
          st.emitTap({ kind: 'item', id: 'bathroom_sink' });
        });
      },
    );
    expect(washReq).toMatchObject({
      action: 'washHands',
      target: { kind: 'spot', id: 'bathroom_sink' },
    });
  }, 20_000);

  it('degrades cleanly on clipMissing, unsupportedAction, reducedMotion, and plain FakeTownStage', async () => {
    const pack = await loadActiveSpanishTownPack();

    // 1. clipMissing
    const missingFactory = new ActionFakeTownStageFactory({
      autoComplete: false,
      missingClips: ['drink'],
    });
    const envMissing = createTownTestEnv({
      pack,
      initialSave: makeHouseSave({
        step: 'q6DrinkWater',
        roomId: FAMILY_HOUSE_ROOMS.front,
        heldItemId: 'item_water',
        heldPropId: 'porch_water_glass_full',
        heldLiquidId: 'water',
        heldCanDrink: true,
        scriptState: { abuelaAt: 'porch' },
      }),
      withFamilyHouse: true,
    });
    const viewMissing = renderWithCoqui(
      { ...envMissing.services, townStageFactory: missingFactory },
      <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
    );
    await flush();
    fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.drinkActionSemantic }));
    await flush();
    expect(missingFactory.stages[0]?.emittedEvents).toContainEqual(
      expect.objectContaining({ type: 'accepted', presentation: 'settled', degraded: ['clipMissing'] }),
    );
    expect(screen.getByTestId('town-house-choices')).toBeInTheDocument();
    viewMissing.unmount();

    // 2. unsupportedAction rejection
    const unsupportedFactory = new ActionFakeTownStageFactory({
      actions: ['pickUp'], // omit 'drink'
      autoComplete: true,
    });
    const envUnsupported = createTownTestEnv({
      pack,
      initialSave: makeHouseSave({
        step: 'q6DrinkWater',
        roomId: FAMILY_HOUSE_ROOMS.front,
        heldItemId: 'item_water',
        heldPropId: 'porch_water_glass_full',
        heldLiquidId: 'water',
        heldCanDrink: true,
        scriptState: { abuelaAt: 'porch' },
      }),
      withFamilyHouse: true,
    });
    const viewUnsupported = renderWithCoqui(
      { ...envUnsupported.services, townStageFactory: unsupportedFactory },
      <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
    );
    await flush();
    fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.drinkActionSemantic }));
    await flush();
    expect(unsupportedFactory.stages[0]?.emittedEvents).toContainEqual(
      expect.objectContaining({ type: 'rejected', reason: 'unsupportedAction' }),
    );
    expect(screen.getByTestId('town-house-choices')).toBeInTheDocument();
    viewUnsupported.unmount();

    // 3. Plain FakeTownStage (no TownStageActions)
    const envPlain = createTownTestEnv({
      pack,
      initialSave: makeHouseSave({
        step: 'q6DrinkWater',
        roomId: FAMILY_HOUSE_ROOMS.front,
        heldItemId: 'item_water',
        heldPropId: 'porch_water_glass_full',
        heldLiquidId: 'water',
        heldCanDrink: true,
        scriptState: { abuelaAt: 'porch' },
      }),
      withFamilyHouse: true,
    });
    const viewPlain = renderWithCoqui(
      envPlain.services,
      <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
    );
    await flush();
    fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.drinkActionSemantic }));
    await flush();
    expect(screen.getByTestId('town-house-choices')).toBeInTheDocument();
    viewPlain.unmount();

    // 4. Reduced motion -> settled presentation
    vi.spyOn(window, 'matchMedia').mockImplementation(
      (query: string): MediaQueryList =>
        ({
          matches: query.includes('prefers-reduced-motion'),
          media: query,
          onchange: null,
          addEventListener: () => {},
          removeEventListener: () => {},
          dispatchEvent: () => false,
        }) as unknown as MediaQueryList,
    );
    const rmFactory = new ActionFakeTownStageFactory({ autoComplete: false });
    const envRm = createTownTestEnv({
      pack,
      initialSave: makeHouseSave({
        step: 'q6DrinkWater',
        roomId: FAMILY_HOUSE_ROOMS.front,
        heldItemId: 'item_water',
        heldPropId: 'porch_water_glass_full',
        heldLiquidId: 'water',
        heldCanDrink: true,
        scriptState: { abuelaAt: 'porch' },
      }),
      withFamilyHouse: true,
    });
    renderWithCoqui(
      { ...envRm.services, townStageFactory: rmFactory },
      <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
    );
    await flush();
    fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.drinkActionSemantic }));
    await flush();
    expect(rmFactory.stages[0]?.emittedEvents).toContainEqual(
      expect.objectContaining({ type: 'accepted', presentation: 'settled', degraded: ['reducedMotion'] }),
    );
    expect(screen.getByTestId('town-house-choices')).toBeInTheDocument();
  }, 20_000);

  it('cancels active sip cleanly when leaving via map, room switcher, active={false}, or unmount', async () => {
    const pack = await loadActiveSpanishTownPack();

    const makeDrinkEnv = () => {
      const factory = new ActionFakeTownStageFactory({ autoComplete: false });
      const env = createTownTestEnv({
        pack,
        initialSave: makeHouseSave({
          step: 'q6DrinkWater',
          roomId: FAMILY_HOUSE_ROOMS.front,
          heldItemId: 'item_water',
          heldPropId: 'porch_water_glass_full',
          heldLiquidId: 'water',
          heldCanDrink: true,
          scriptState: { abuelaAt: 'porch' },
        }),
        withFamilyHouse: true,
      });
      return { factory, env };
    };

    // A. Leaving via Map
    {
      const { factory, env } = makeDrinkEnv();
      const onOpenMap = vi.fn();
      const view = renderWithCoqui(
        { ...env.services, townStageFactory: factory },
        <TownRoomScreen
          pack={pack}
          packCode="es"
          assets={(id) => id}
          active={true}
          onOpenMap={onOpenMap}
          onOpenCloset={() => {}}
          onStartStageExam={() => {}}
          onStartGrowUp={() => {}}
        />,
      );
      await flush();
      fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.drinkActionSemantic }));
      await flush();
      const stageA = must(factory.stages[0], 'stageA');
      const actionId = must(stageA.requests[0], 'reqA').actionId;
      // While a story quest is on, the room has no map button: the way out is the porch's own
      // doorway to the town map.
      expect(screen.queryByRole('button', { name: TOWN_WORDING.townMapButton })).toBeNull();
      act(() => {
        stageA.emitTap({ kind: 'doorway', id: 'exit_to_town_map' }, { x: 108, y: 360 });
      });
      await flush();
      expect(onOpenMap).toHaveBeenCalledTimes(1);
      expect(stageA.cancelledActionIds).toContain(actionId);
      expect(env.townEngine.familyHouse?.step).toBe('q6JuiceOffer');
      view.unmount();
    }

    // B. Leaving via active={false}
    {
      const { factory, env } = makeDrinkEnv();
      const services = { ...env.services, townStageFactory: factory };
      const stableAssets = (id: string): string => id;
      const noop = (): void => {};
      const renderRoom = (active: boolean) => (
        <CoquiProvider services={services}>
          <TownRoomScreen
            pack={pack}
            packCode="es"
            assets={stableAssets}
            active={active}
            onOpenMap={noop}
            onOpenCloset={noop}
            onStartStageExam={noop}
            onStartGrowUp={noop}
          />
        </CoquiProvider>
      );
      const view = renderWithCoqui(
        services,
        <TownRoomScreen
          pack={pack}
          packCode="es"
          assets={stableAssets}
          active={true}
          onOpenMap={noop}
          onOpenCloset={noop}
          onStartStageExam={noop}
          onStartGrowUp={noop}
        />,
      );
      await flush();
      fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.drinkActionSemantic }));
      await flush();
      const stageB = must(factory.stages[0], 'stageB');
      const actionId = must(stageB.requests[0], 'reqB').actionId;

      view.rerender(renderRoom(false));
      await flush();
      expect(stageB.cancelledActionIds).toContain(actionId);
      expect(env.townEngine.familyHouse?.step).toBe('q6JuiceOffer');
      view.unmount();
    }

    // C. Leaving via RoomSwitcher
    {
      const { factory, env } = makeDrinkEnv();
      const view = renderWithCoqui(
        { ...env.services, townStageFactory: factory },
        <TownRoomScreen
          pack={pack}
          packCode="es"
          assets={(id) => id}
          active={true}
          onOpenMap={() => {}}
          onOpenCloset={() => {}}
          onStartStageExam={() => {}}
          onStartGrowUp={() => {}}
        />,
      );
      await flush();
      fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.drinkActionSemantic }));
      await flush();
      const stageC = must(factory.stages[0], 'stageC');
      const actionId = must(stageC.requests[0], 'reqC').actionId;

      const frontLabel = resolveRoomLabel(pack, FAMILY_HOUSE_ROOMS.front, 'family_house');
      const switcherLabel = TOWN_WORDING.housePlanToggleSemantic(frontLabel);
      fireEvent.click(screen.getByRole('button', { name: switcherLabel }));
      const switcher = screen.getByRole('dialog', { name: TOWN_WORDING.housePlanTitle });
      const livingLabel = resolveRoomLabel(pack, FAMILY_HOUSE_ROOMS.living, 'family_house');
      const roomBtn = within(switcher).getByRole('button', {
        // Mid-drink on the porch the living room is closed: the pick is turned down, and the sip
        // is still put away first.
        name: TOWN_WORDING.housePlanRoomSemantic(livingLabel, { isCurrent: false, isLocked: true }),
      });
      fireEvent.click(roomBtn);
      await flush();
      expect(stageC.cancelledActionIds).toContain(actionId);
      view.unmount();
    }

    // D. Unmount mid-sip & resume cleanly
    {
      const { factory, env } = makeDrinkEnv();
      const view = renderWithCoqui(
        { ...env.services, townStageFactory: factory },
        <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
      );
      await flush();
      fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.drinkActionSemantic }));
      await flush();
      view.unmount();
      const stageD = must(factory.stages[0], 'stageD');
      expect(stageD.emittedEvents).toContainEqual(
        expect.objectContaining({ type: 'ended', outcome: 'disposed' }),
      );

      const resumeFactory = new ActionFakeTownStageFactory({ autoComplete: true });
      const saved = parseTownSave(JSON.parse(JSON.stringify(townSaveToJson(env.townEngine.exportSave()))));
      const resumed = createTownTestEnv({ pack, initialSave: saved, withFamilyHouse: true });
      renderWithCoqui(
        { ...resumed.services, townStageFactory: resumeFactory },
        <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
      );
      await flush();
      expect(must(resumeFactory.stages[0], 'resumedStage').requests).toEqual([]);
      expect(screen.getByTestId('town-house-choices')).toBeInTheDocument();
    }
  }, 20_000);

  it('resolves living glass, sofa, patio balls, and porch chair glass independently from scene interaction anchors', async () => {
    const pack = await loadActiveSpanishTownPack();

    // 1. Living room: living_empty_glass vs ta_fh_living_sofa
    const livingScene = must(getTownScene(FAMILY_HOUSE_ROOMS.living), 'livingScene');
    const glassAnchor = must(getSceneInteractionAnchor(livingScene, 'living_empty_glass'), 'glassAnchor');
    const sofaProp = must(livingScene.props.find((p) => p.id === 'living_sofa_prop'), 'sofaProp');
    const expectedGlassPos = worldPointToLayout(livingScene.floorSpace, glassAnchor.contact);
    const sofaPos = worldPointToLayout(livingScene.floorSpace, sofaProp.position);
    expect(expectedGlassPos).not.toEqual(sofaPos);

    const factory1 = new ActionFakeTownStageFactory({ autoComplete: true });
    const env1 = createTownTestEnv({
      pack,
      initialSave: makeHouseSave({
        step: 'q11NeedMessy',
        roomId: FAMILY_HOUSE_ROOMS.living,
        scriptState: { livingEmptyGlass: 'on_sofa', papaAt: 'inside' },
      }),
      withFamilyHouse: true,
    });
    const view1 = renderWithCoqui(
      { ...env1.services, townStageFactory: factory1 },
      <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
    );
    await flush();

    const stage1 = must(factory1.stages[0], 'stage1');
    const glassItem = stage1.snapshot.items.find((i) => i.id === 'living_empty_glass');
    expect(glassItem?.position).toEqual(expectedGlassPos);

    // Sofa tap resolves to living_sofa (not living_empty_glass)
    expect(resolveFamilyHouseTargetInput(FAMILY_HOUSE_ROOMS.living, 'ta_fh_living_sofa')).toEqual({
      kind: 'prop',
      id: 'living_sofa',
    });
    expect(resolveFamilyHouseTargetInput(FAMILY_HOUSE_ROOMS.living, 'living_empty_glass')).toEqual({
      kind: 'prop',
      id: 'living_empty_glass',
    });

    // Tapping living_empty_glass via RoomTargetsSheet picks it up and removes it from BOTH snapshot & sheet!
    tapRoomTarget(TOWN_WORDING.tapObjectSemantic('vaso'));
    await flush();
    expect(stage1.requests[0]).toMatchObject({
      action: 'pickUp',
      target: { kind: 'item', id: 'living_empty_glass' },
    });
    expect(stage1.snapshot.items.some((i) => i.id === 'living_empty_glass')).toBe(false);
    const dialogAfterPick = openRoomTargets();
    expect(within(dialogAfterPick).queryByRole('button', { name: TOWN_WORDING.tapObjectSemantic('vaso') })).toBeNull();
    fireEvent.click(within(dialogAfterPick).getByRole('button', { name: TOWN_WORDING.closeLabel }));
    view1.unmount();

    // 2. Patio balls resolve independently from their own scene contacts (no offset from patio_ball_big)
    const patioScene = must(getTownScene(FAMILY_HOUSE_ROOMS.patio), 'patioScene');
    const smallBallAnchor = must(getSceneInteractionAnchor(patioScene, 'patio_ball_small'), 'smallBallAnchor');
    expect(smallBallAnchor).not.toBeNull();
    const patioEnv = createTownTestEnv({
      pack,
      initialSave: makeKidTownSave({ currentRoomId: FAMILY_HOUSE_ROOMS.patio }),
    });
    const patioSnap = buildTownStageSnapshot({
      pack,
      state: patioEnv.townEngine.state,
      worldFlags: {},
      playerAt: null,
      reducedMotion: false,
      familyHouse: { step: 'q12Ball1' } as never,
    });
    const smallBallView = patioSnap.items.find((i) => i.id === 'patio_ball_small');
    expect(smallBallView).toEqual({ id: 'patio_ball_small', position: null, state: 'normal' });
    expect(resolveFamilyHouseTargetInput(FAMILY_HOUSE_ROOMS.patio, 'ta_fh_patio_ball')).toEqual({
      kind: 'prop',
      id: 'patio_ball_big',
    });
    expect(resolveFamilyHouseTargetInput(FAMILY_HOUSE_ROOMS.patio, 'patio_ball_small')).toEqual({
      kind: 'prop',
      id: 'patio_ball_small',
    });

    // 3. Porch glass on chair vs on table
    const frontScene = must(getTownScene(FAMILY_HOUSE_ROOMS.front), 'frontScene');
    const onChairAnchor = must(
      getSceneInteractionAnchor(frontScene, 'porch_chair_empty_glass_on_chair'),
      'onChairAnchor',
    );
    const onChairPos = worldPointToLayout(frontScene.floorSpace, onChairAnchor.contact);
    const frontEnv = createTownTestEnv({
      pack,
      initialSave: makeKidTownSave({ currentRoomId: FAMILY_HOUSE_ROOMS.front }),
    });
    const onChairSnap = buildTownStageSnapshot({
      pack,
      state: frontEnv.townEngine.state,
      worldFlags: {
        'quest.family_house': { scriptState: { porchChairEmptyGlass: 'on_chair' } },
      },
      playerAt: null,
      reducedMotion: false,
    });
    expect(onChairSnap.items.find((i) => i.id === 'ta_fh_front_drinking_glass')?.position).toEqual(onChairPos);

    const onTableSnap = buildTownStageSnapshot({
      pack,
      state: frontEnv.townEngine.state,
      worldFlags: {
        'quest.family_house': { scriptState: { porchChairEmptyGlass: 'on_table' } },
      },
      playerAt: null,
      reducedMotion: false,
    });
    expect(onTableSnap.items.find((i) => i.id === 'ta_fh_front_drinking_glass')?.position).toBeNull();
    expect(resolveFamilyHouseTargetInput(FAMILY_HOUSE_ROOMS.front, 'ta_fh_front_drinking_glass')).toEqual({
      kind: 'prop',
      id: 'porch_chair_empty_glass',
    });
    expect(resolveFamilyHouseTargetInput(FAMILY_HOUSE_ROOMS.front, 'ta_fh_front_chair')).toEqual({
      kind: 'prop',
      id: 'porch_chair_kid',
    });
  }, 20_000);

  it('keeps audio playback stable without restarting mid-line when an action finishes (q3GiveAbuela1)', async () => {
    const pack = await loadActiveSpanishTownPack();
    const factory = new ActionFakeTownStageFactory({ autoComplete: false });
    const save = makeHouseSave({
      step: 'q3GiveAbuela1',
      roomId: FAMILY_HOUSE_ROOMS.front,
      heldItemId: 'item_water',
      heldPropId: 'porch_water_glass_full',
      heldLiquidId: 'water',
      scriptState: { abuelaAt: 'porch' },
    });
    const env = createTownTestEnv({ pack, initialSave: save, withFamilyHouse: true });
    env.host.clipPlayer.outcomes.shift = () => 'pending';

    renderWithCoqui(
      { ...env.services, townStageFactory: factory },
      <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
    );
    await flush();

    const stage = must(factory.stages[0], 'stage');
    const callsBeforeHandoff = env.host.clipPlayer.calls.length;

    act(() => {
      stage.emitTap({ kind: 'actor', id: 'abuela' });
    });
    await flush();

    const handOffReq = must(stage.requests.find((r) => r.action === 'handOff'), 'handOffReq');
    const postHandoffClips = env.host.clipPlayer.calls
      .slice(callsBeforeHandoff)
      .filter((c) => 'clipId' in c);
    expect(postHandoffClips).toHaveLength(1);
    const firstClipCall = must(postHandoffClips[0], 'firstClip');
    const firstClipId = 'clipId' in firstClipCall ? firstClipCall.clipId : '';

    // Finish the handOff action while the first line is still playing -> must NOT restart clipPlayer.play.
    act(() => {
      stage.finishAction(handOffReq.actionId);
    });
    await flush();

    const callsForFirstClip = env.host.clipPlayer.calls.filter(
      (c) => 'clipId' in c && c.clipId === firstClipId,
    );
    expect(callsForFirstClip).toHaveLength(1);
  }, 20_000);

  it('triggers handOff for spoken acceptance at q6JuiceOffer and no action on spoken decline or miss', async () => {
    const pack = await loadActiveSpanishTownPack();
    const slot = must(
      pack.houseTurns != null ? slotForStep(pack.houseTurns, 'q6JuiceOffer') : null,
      'q6JuiceOffer slot',
    );
    const coreItemIds = slot.options.map((option) => option.coreItemId);
    const seedOpenForSpeaking = (progress: ReturnType<typeof createTownTestEnv>['progressStore']) => {
      for (const itemId of coreItemIds) {
        const item = pack.items[itemId];
        if (item === undefined) continue;
        const key = townItemProgressKey(item);
        progress.markMet(key);
        progress.answer(key, 'ear', { ok: true });
        progress.answer(key, 'ear', { ok: true });
        progress.answer(key, 'mouth', { ok: true });
      }
    };

    // 1. Spoken miss & spoken decline -> zero actions
    {
      const factory = new ActionFakeTownStageFactory({ autoComplete: true });
      const save = makeHouseSave({
        step: 'q6JuiceOffer',
        phase: 'turn',
        roomId: FAMILY_HOUSE_ROOMS.front,
        scriptState: {
          abuelaAt: 'porch',
          abuelaHeldItemId: 'item_juice',
          firstHouseVisitDone: true,
          lapPlan: [slot.id],
        },
      });
      const env = createTownTestEnv({
        pack,
        initialSave: save,
        withFamilyHouse: true,
        seedProgress: seedOpenForSpeaking,
      });
      const view = renderWithCoqui(
        { ...env.services, townStageFactory: factory },
        <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
      );
      await flush();

      const stage = must(factory.stages[0], 'stage');
      const micBtn = within(screen.getByTestId('town-mic-wrap')).getByRole('button', {
        name: /Microphone/i,
      });

      env.host.speechListener.outcomes.push({
        alternatives: ['banana'],
        error: null,
        msToSound: 100,
        confidence: 0.9,
      });
      fireEvent.click(micBtn);
      await flush();
      expect(stage.requests).toEqual([]);

      env.host.speechListener.outcomes.push({
        alternatives: ['no'],
        error: null,
        msToSound: 100,
        confidence: 0.95,
      });
      fireEvent.click(micBtn);
      await flush();
      expect(stage.requests).toEqual([]);
      view.unmount();
    }

    // 2. Spoken acceptance -> Abuela hands off juice to player
    {
      const factory = new ActionFakeTownStageFactory({ autoComplete: true });
      const save = makeHouseSave({
        step: 'q6JuiceOffer',
        phase: 'turn',
        roomId: FAMILY_HOUSE_ROOMS.front,
        scriptState: {
          abuelaAt: 'porch',
          abuelaHeldItemId: 'item_juice',
          firstHouseVisitDone: true,
          lapPlan: [slot.id],
        },
      });
      const env = createTownTestEnv({
        pack,
        initialSave: save,
        withFamilyHouse: true,
        seedProgress: seedOpenForSpeaking,
      });
      const view = renderWithCoqui(
        { ...env.services, townStageFactory: factory },
        <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
      );
      await flush();

      const stage = must(factory.stages[0], 'stage');
      const micBtn = within(screen.getByTestId('town-mic-wrap')).getByRole('button', {
        name: /Microphone/i,
      });
      env.host.speechListener.outcomes.push({
        alternatives: ['sí'],
        error: null,
        msToSound: 100,
        confidence: 0.95,
      });
      fireEvent.click(micBtn);
      await flush();

      expect(stage.requests).toHaveLength(1);
      expect(stage.requests[0]).toMatchObject({
        action: 'handOff',
        actor: { kind: 'actor', id: 'abuela' },
        partner: { kind: 'actor', id: 'player' },
        target: { kind: 'actor', id: 'player' },
        vessel: { kind: 'item', id: 'ta_fh_front_juice' },
      });
      view.unmount();
    }
  }, 20_000);

  it('releases q6DrinkWater follow-up gate after 4.5s safety timeout if stage drops ended', async () => {
    vi.useFakeTimers();
    const pack = await loadActiveSpanishTownPack();
    const sipClipId = beatClipId(pack, 'q06_3_u1');
    const offerClipId = beatClipId(pack, 'q06_4_u1');
    const factory = new ActionFakeTownStageFactory({ autoComplete: false });
    const save = makeHouseSave({
      step: 'q6DrinkWater',
      roomId: FAMILY_HOUSE_ROOMS.front,
      heldItemId: 'item_water',
      heldPropId: 'porch_water_glass_full',
      heldLiquidId: 'water',
      heldCanDrink: true,
      scriptState: { abuelaAt: 'porch' },
    });
    const env = createTownTestEnv({ pack, initialSave: save, withFamilyHouse: true });
    env.host.clipPlayer.outcomes.shift = () => 'pending';

    renderWithCoqui(
      { ...env.services, townStageFactory: factory },
      <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
    );
    await flush();

    fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.drinkActionSemantic }));
    await flush();

    // q06_3_u1 plays immediately during sip, and finishes before stage emits ended.
    expect(env.host.clipPlayer.calls.some((c) => 'clipId' in c && c.clipId === sipClipId)).toBe(true);
    drainPendingAudio(env, 0);
    await flush();

    // q06_4_u1 and choices remain gated before 4.5s.
    expect(env.host.clipPlayer.calls.some((c) => 'clipId' in c && c.clipId === offerClipId)).toBe(false);
    expect(screen.queryByTestId('town-house-choices')).toBeNull();

    await act(async () => {
      await vi.advanceTimersByTimeAsync(4500);
    });
    await flush();

    // Safety timeout releases the gate even though stage never emitted ended.
    expect(env.host.clipPlayer.calls.some((c) => 'clipId' in c && c.clipId === offerClipId)).toBe(true);
    drainPendingAudio(env, 0);
    await flush();
    expect(screen.getByTestId('town-house-choices')).toBeInTheDocument();
  }, 20_000);
  describe('a drink carried from before this stage (pull request #1872)', () => {
    const tableState = (stage: ActionFakeTownStage, id: string) =>
      stage.snapshot.items.find((item) => item.id === id)?.state;
    const stepOf = (env: ReturnType<typeof createTownTestEnv>): unknown => {
      const quest = env.townEngine.exportSave().worldFlags['quest.family_house'];
      return (quest as { scriptState?: { step?: unknown } } | undefined)?.scriptState?.step;
    };

    it('back from the town map the water goes back in the hand once, and the hand-off plays as ever', async () => {
      const pack = await loadActiveSpanishTownPack();
      const factory = new ActionFakeTownStageFactory({ autoComplete: true });
      const env = createTownTestEnv({
        pack,
        initialSave: makeHouseSave({
          step: 'q4GiveMamaWater',
          roomId: FAMILY_HOUSE_ROOMS.front,
          heldItemId: 'item_water',
          heldPropId: 'porch_water_glass_full',
          heldLiquidId: 'water',
          scriptState: { abuelaAt: 'porch' },
        }),
        withFamilyHouse: true,
      });
      renderWithCoqui(
        { ...env.services, townStageFactory: factory },
        <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
      );
      await flush();
      const first = must(factory.stages[0], 'first stage');
      // The stage is made with the glass on the table, and only then asked to hold it.
      expect(first.inner.commands).toEqual([]);
      expect(first.carryRestores.map((r) => r.vessel?.id)).toEqual(['ta_fh_front_water']);
      expect(tableState(first, 'ta_fh_front_water')).toBe('hidden');

      act(() => {
        first.emitTap({ kind: 'doorway', id: 'exit_to_town_map' }, { x: 0.5, y: 0.95 });
      });
      await flush();
      fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.backToRoomButton }));
      await flush();

      const second = must(factory.stages[1], 'second stage');
      expect(second.carryRestores.map((r) => r.vessel?.id)).toEqual(['ta_fh_front_water']);
      expect(second.requests).toEqual([]);
      expect(second.emittedEvents.some((e) => e.type === 'rejected')).toBe(false);
      expect(tableState(second, 'ta_fh_front_water')).toBe('hidden');
      expect(tableState(second, 'ta_fh_front_juice')).not.toBe('hidden');
      expect(stepOf(env)).toBe('q4GiveMamaWater');
      // Putting it back says nothing and makes no sound.
      expect(env.host.clipPlayer.calls.filter((c) => c.kind !== 'preload' && c.kind !== 'unlock')).toEqual([]);

      // Carried on: the water goes to Mamá exactly as it does without the trip.
      act(() => {
        second.emitTap({ kind: 'actor', id: 'mama' });
      });
      await flush();
      expect(second.requests[0]).toMatchObject({
        action: 'handOff',
        actor: { kind: 'actor', id: 'player' },
        partner: { kind: 'actor', id: 'mama' },
        vessel: { kind: 'item', id: 'ta_fh_front_water' },
      });
      expect(second.emittedEvents.some((e) => e.type === 'rejected')).toBe(false);
      expect(second.carryRestores).toHaveLength(1);
      expect(stepOf(env)).toBe('q5PickWater1');
      // Nothing is held any more: the glass is on the table to be picked up again.
      expect(tableState(second, 'ta_fh_front_water')).not.toBe('hidden');
    });

    it('a stage that will not take it leaves the glass on the table, and is asked only once', async () => {
      const pack = await loadActiveSpanishTownPack();
      // This stage plays no pick-up at all.
      const factory = new ActionFakeTownStageFactory({
        actions: FAMILY_HOUSE_ACTION_NAMES.filter((name) => name !== 'pickUp'),
      });
      const env = createTownTestEnv({
        pack,
        initialSave: makeHouseSave({
          step: 'q4GiveMamaJuice',
          roomId: FAMILY_HOUSE_ROOMS.front,
          heldItemId: 'item_juice',
          heldPropId: 'porch_juice_glass_full',
          heldLiquidId: 'juice',
          scriptState: { abuelaAt: 'porch' },
        }),
        withFamilyHouse: true,
      });
      renderWithCoqui(
        { ...env.services, townStageFactory: factory },
        <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
      );
      await flush();
      await flush();
      const stage = must(factory.stages[0], 'stage');
      expect(stage.carryRestores.map((r) => r.vessel?.id)).toEqual(['ta_fh_front_juice']);
      expect(stage.emittedEvents.filter((e) => e.type === 'rejected')).toHaveLength(1);
      // Not in the hand, so still on the table: never gone from both.
      expect(tableState(stage, 'ta_fh_front_juice')).not.toBe('hidden');
      expect(stepOf(env)).toBe('q4GiveMamaJuice');
    });

    it('walking into the room with it waits for the stage to have drawn the room', async () => {
      const pack = await loadActiveSpanishTownPack();
      const factory = new ActionFakeTownStageFactory({ autoComplete: true });
      // Not a place the story leaves the learner in (a drink carried in from another room to the
      // porch it came from), set up to show the rule: one stage, hands emptied by the room change.
      const env = createTownTestEnv({
        pack,
        initialSave: makeHouseSave({
          step: 'q10GoFrontJuice',
          roomId: FAMILY_HOUSE_ROOMS.living,
          heldItemId: 'item_water',
          heldPropId: 'porch_water_glass_full',
          heldLiquidId: 'water',
          scriptState: { papaAt: 'inside', porchDoor: 'open' },
        }),
        withFamilyHouse: true,
      });
      renderWithCoqui(
        { ...env.services, townStageFactory: factory },
        <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
      );
      await flush();
      const stage = must(factory.stages[0], 'stage');
      // The living room has no table glass to take the water from: nothing is asked there.
      expect(stage.snapshot.roomId).toBe(FAMILY_HOUSE_ROOMS.living);
      expect(stage.carryRestores).toEqual([]);

      const toThePorch = must(
        pack.rooms[FAMILY_HOUSE_ROOMS.living]?.doorways.find(
          (door) => door.targetRoomId === FAMILY_HOUSE_ROOMS.front,
        ),
        'the door to the porch',
      );
      act(() => {
        stage.emitTap({ kind: 'doorway', id: toThePorch.id });
      });
      await flush();
      expect(stage.snapshot.roomId).toBe(FAMILY_HOUSE_ROOMS.front);
      // The porch is still being drawn: the glass is on the table, and nothing is asked yet.
      expect(stage.carryRestores).toEqual([]);
      expect(tableState(stage, 'ta_fh_front_water')).not.toBe('hidden');

      // Drawn: now it is put in the hand, and only then taken off the table.
      act(() => {
        stage.inner.emitReady();
      });
      await flush();
      expect(stage.carryRestores.map((r) => r.vessel?.id)).toEqual(['ta_fh_front_water']);
      expect(tableState(stage, 'ta_fh_front_water')).toBe('hidden');
      expect(stage.requests).toEqual([]);
      expect(stepOf(env)).toBe('q10GoFrontJuice');
    });
  });
});
