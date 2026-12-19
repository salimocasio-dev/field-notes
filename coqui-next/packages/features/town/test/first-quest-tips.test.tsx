import { slotForStep, townItemProgressKey } from '@coqui/contracts';
import { FAMILY_HOUSE_GRAPH, type FamilyHouseStep } from '@coqui/world';
import { act, fireEvent, screen, waitFor, within } from '@testing-library/react';
import { describe, expect, it } from 'vitest';
import { TOWN_WORDING, TownEntryScreen } from '../src/index.ts';
import {
  firstQuestTip,
  micTipKey,
  micWaitsForPress,
  type MicTipState,
} from '../src/quest-sheet.tsx';
import {
  createTownTestEnv,
  loadActiveSpanishTownPack,
  makeKidTownSave,
  renderWithCoqui,
  WrappedAppTownEngine,
} from './fixtures.ts';

/**
 * "Tap the mic to speak" points at the mic, so it shows only while the mic is on screen, enabled
 * and waiting for a press: never when the device cannot listen, in quiet mode, while a line is
 * playing, or from the press until the mic is at rest again.
 */

const WAITING: MicTipState = { canSpeak: true, quietMode: false, playing: false, capturing: false };
const MIC_STEPS = ['q0SayMami', 'q2HowAreYou'] as const;

describe('Which first-quest tip shows', () => {
  for (const step of MIC_STEPS) {
    it(`${step}: the mic tip shows on an enabled, waiting speaking turn`, () => {
      expect(micWaitsForPress(WAITING)).toBe(true);
      expect(
        firstQuestTip({ step, companionName: 'Mami', personAnswered: true, mic: WAITING }),
      ).toEqual({ key: micTipKey(step), text: TOWN_WORDING.micTip });
    });

    for (const [why, mic] of [
      ['the device cannot listen', { ...WAITING, canSpeak: false }],
      ['quiet mode is on', { ...WAITING, quietMode: true }],
      ['a line is playing', { ...WAITING, playing: true }],
      ['the mic is capturing', { ...WAITING, capturing: true }],
      ['nothing can listen and quiet mode is on', { ...WAITING, canSpeak: false, quietMode: true }],
    ] as const) {
      it(`${step}: no mic tip when ${why}`, () => {
        expect(micWaitsForPress(mic)).toBe(false);
        const tip = firstQuestTip({ step, companionName: 'Mami', personAnswered: true, mic });
        expect(tip).toBeNull();
      });
    }
  }

  it('q0SayMami: "Tap her" shows until Mamá has been tapped, whatever the mic can do', () => {
    for (const mic of [
      { ...WAITING, canSpeak: false },
      { ...WAITING, canSpeak: false, quietMode: true },
      { ...WAITING, canSpeak: false, playing: true },
    ]) {
      expect(
        firstQuestTip({ step: 'q0SayMami', companionName: 'Mami', personAnswered: false, mic }),
      ).toEqual({ key: 'q0SayMami', text: TOWN_WORDING.tipTalkTo('Mami') });
      expect(
        firstQuestTip({ step: 'q0SayMami', companionName: 'Mami', personAnswered: true, mic }),
      ).toBeNull();
    }
  });

  it('q2HowAreYou never falls back to another tip when the mic is not there', () => {
    for (const personAnswered of [false, true]) {
      expect(
        firstQuestTip({
          step: 'q2HowAreYou',
          companionName: 'Mami',
          personAnswered,
          mic: { ...WAITING, canSpeak: false },
        }),
      ).toBeNull();
    }
  });

  it('the mic tip is remembered apart from "Tap her", so closing one leaves the other', () => {
    expect(micTipKey('q0SayMami')).not.toBe('q0SayMami');
    expect(micTipKey('q0SayMami')).not.toBe(micTipKey('q2HowAreYou'));
  });

  it('the other steps keep their one tip, whatever the mic is doing', () => {
    for (const mic of [WAITING, { ...WAITING, canSpeak: false }, { ...WAITING, quietMode: true }]) {
      expect(
        firstQuestTip({ step: 'q1TapDoor', companionName: 'Mami', personAnswered: false, mic }),
      ).toEqual({ key: 'q1TapDoor', text: TOWN_WORDING.instructions[0] });
      expect(
        firstQuestTip({ step: 'q5WaterBig', companionName: 'Mami', personAnswered: false, mic }),
      ).toBeNull();
    }
  });
});

function houseSave(step: FamilyHouseStep, questNumber: number) {
  return makeKidTownSave({
    currentBuildingId: 'family_house',
    currentRoomId: FAMILY_HOUSE_GRAPH[step].room,
    worldFlags: {
      characterCreated: true,
      lifeStage: 'a1_kid',
      movedOut: false,
      a1Stage: 'a1_1',
      'quest.family_house': {
        questNumber,
        scriptState: { scriptVersion: 4, step, headlessPhase: 'task', headlessBeats: [] },
      },
    },
  });
}

async function mountHouse(step: FamilyHouseStep, questNumber: number, canListen: boolean) {
  const pack = await loadActiveSpanishTownPack();
  const save = houseSave(step, questNumber);
  // As the app does: the house is built without knowing whether speech works; the room asks.
  const env = createTownTestEnv({
    pack,
    initialSave: save,
    withFamilyHouse: true,
    houseSpeechAvailable: false,
  });
  env.host.speechListener.isAvailable = canListen;
  const engine = new WrappedAppTownEngine(env.townEngine, save);
  renderWithCoqui(
    { ...env.services, townEngine: engine },
    <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
  );
  await act(async () => {
    await Promise.resolve();
  });
  const stage = env.host.townStageFactory.creations[0]?.stage;
  if (stage === undefined) throw new Error('the room mounted no stage');
  return { env, stage, engine };
}

/**
 * `q2HowAreYou` with its speaking turn open. On the first visit to the house only Quest 0 has a
 * speaking turn; this one opens on a later visit, once its words are open for speaking.
 */
async function mountHowAreYouTurn(canListen: boolean) {
  const pack = await loadActiveSpanishTownPack();
  const slot = pack.houseTurns != null ? slotForStep(pack.houseTurns, 'q2HowAreYou') : null;
  if (slot === null) throw new Error('q2HowAreYou has no speaking turn in the pack');
  const save = makeKidTownSave({
    currentBuildingId: 'family_house',
    currentRoomId: FAMILY_HOUSE_GRAPH.q2HowAreYou.room,
    worldFlags: {
      characterCreated: true,
      lifeStage: 'a1_kid',
      movedOut: false,
      a1Stage: 'a1_1',
      'quest.family_house': {
        questNumber: 2,
        scriptState: {
          scriptVersion: 4,
          step: 'q2HowAreYou',
          headlessPhase: 'turn',
          headlessBeats: [],
          firstHouseVisitDone: true,
          lapPlan: [slot.id],
          abuelaAt: 'at_window',
        },
      },
    },
  });
  const env = createTownTestEnv({
    pack,
    initialSave: save,
    withFamilyHouse: true,
    houseSpeechAvailable: false,
    seedProgress: (progress) => {
      for (const option of slot.options) {
        const item = pack.items[option.coreItemId];
        if (item === undefined) continue;
        const key = townItemProgressKey(item);
        progress.markMet(key);
        progress.answer(key, 'ear', { ok: true });
        progress.answer(key, 'ear', { ok: true });
        progress.answer(key, 'mouth', { ok: true });
      }
    },
  });
  env.host.speechListener.isAvailable = canListen;
  const engine = new WrappedAppTownEngine(env.townEngine, save);
  renderWithCoqui(
    { ...env.services, townEngine: engine },
    <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
  );
  await act(async () => {
    await Promise.resolve();
  });
  return { env, engine };
}

const tip = (): HTMLElement | null => screen.queryByTestId('town-first-quest-tip');
const micWrap = (): HTMLElement | null => screen.queryByTestId('town-mic-wrap');
function micButton(): HTMLElement {
  const wrap = micWrap();
  if (wrap === null) throw new Error('no mic');
  return within(wrap).getByRole('button', { name: /Microphone/i });
}
const settle = async (ms = 250): Promise<void> => {
  await act(async () => {
    await new Promise((resolve) => setTimeout(resolve, ms));
  });
};

/** Whenever the mic tip is on screen, the mic it points at is on screen too. */
function expectNoTipWithoutMic(): void {
  const shown = tip();
  if (shown?.textContent.includes(TOWN_WORDING.micTip) === true) {
    expect(micWrap(), 'the mic tip is up, so the mic must be').not.toBeNull();
  }
}

describe('The mic tip on the room screen', () => {
  it('q2HowAreYou on the first visit has no speaking turn: no mic, so no mic tip', async () => {
    // The device can listen, but the story offers no turn here yet. This is the case that used
    // to say "Tap the mic to speak" over a screen with no mic.
    await mountHouse('q2HowAreYou', 2, true);
    for (let tick = 0; tick < 8; tick += 1) {
      expect(micWrap()).toBeNull();
      expect(screen.queryByText(TOWN_WORDING.micTip)).toBeNull();
      expect(tip()).toBeNull();
      await settle(50);
    }
  });

  it('q2HowAreYou, speaking turn open but the device cannot listen: no mic, so no mic tip', async () => {
    await mountHowAreYouTurn(false);
    for (let tick = 0; tick < 8; tick += 1) {
      expect(micWrap()).toBeNull();
      expect(screen.queryByText(TOWN_WORDING.micTip)).toBeNull();
      await settle(50);
    }
  });

  it('q2HowAreYou, speaking turn open and the device can listen: the tip comes with the mic', async () => {
    await mountHowAreYouTurn(true);
    await waitFor(
      () => {
        expect(micWrap()).not.toBeNull();
        expect(tip()).toHaveTextContent(TOWN_WORDING.micTip);
      },
      { timeout: 4000 },
    );
    expect(tip()).toHaveAttribute('data-tip', micTipKey('q2HowAreYou'));
  });

  it('q2HowAreYou, quiet mode: the mic tip leaves with the mic', async () => {
    await mountHowAreYouTurn(true);
    await waitFor(
      () => {
        expect(tip()).toHaveTextContent(TOWN_WORDING.micTip);
      },
      { timeout: 4000 },
    );
    const wrap = micWrap();
    if (wrap === null) throw new Error('no mic');
    fireEvent.click(within(wrap).getByRole('button', { name: TOWN_WORDING.quietModeOffSemantic }));
    await waitFor(() => {
      expect(micWrap()).toBeNull();
    });
    for (let tick = 0; tick < 6; tick += 1) {
      expect(screen.queryByText(TOWN_WORDING.micTip)).toBeNull();
      await settle(50);
    }
  });

  it('q2HowAreYou: the mic tip steps aside while the mic listens', async () => {
    const m = await mountHowAreYouTurn(true);
    await waitFor(
      () => {
        expect(tip()).toHaveTextContent(TOWN_WORDING.micTip);
      },
      { timeout: 4000 },
    );
    m.env.host.speechListener.outcomes.push('pending');
    fireEvent.click(micButton());
    await waitFor(() => {
      expect(m.env.host.speechListener.calls).toHaveLength(1);
    });
    expect(tip()).toBeNull();
    await settle(100);
    expect(tip()).toBeNull();
  });

  it('q0SayMami, device cannot listen: "Tap her", then never the mic tip', async () => {
    const m = await mountHouse('q0SayMami', 0, false);
    await settle(50);
    expect(tip()).toHaveTextContent(TOWN_WORDING.tipTalkTo('Mami'));
    act(() => {
      m.stage.emitTap({ kind: 'actor', id: 'mama' }, { x: 0.5, y: 0.5 });
    });
    await waitFor(() => {
      expect(screen.getByTestId('town-caption-card')).toBeInTheDocument();
    });
    // "Tap her" is done with, and with no mic on screen nothing points at one. (The story goes
    // on to the door, which has a tip of its own.)
    for (let tick = 0; tick < 8; tick += 1) {
      expect(micWrap()).toBeNull();
      expect(screen.queryByText(TOWN_WORDING.micTip)).toBeNull();
      expect(screen.queryByText(TOWN_WORDING.tipTalkTo('Mami'))).toBeNull();
      await settle(50);
    }
  });

  it('q0SayMami, device can listen: hidden while Mamá talks and while the mic listens', async () => {
    const m = await mountHouse('q0SayMami', 0, true);
    await settle(50);
    expect(tip()).toHaveTextContent(TOWN_WORDING.tipTalkTo('Mami'));

    // Mamá's line is held open: she is talking, so neither tip is up.
    m.env.host.clipPlayer.outcomes.push('pending');
    act(() => {
      m.stage.emitTap({ kind: 'actor', id: 'mama' }, { x: 0.5, y: 0.5 });
    });
    await waitFor(() => {
      expect(screen.getByTestId('town-caption-card')).toBeInTheDocument();
    });
    await settle(100);
    expect(tip()).toBeNull();
    expectNoTipWithoutMic();

    // Her line ends: the mic waits, and the tip points at it.
    await act(async () => {
      for (const call of m.env.host.clipPlayer.calls) {
        if (call.kind === 'play' || call.kind === 'playAtRate') call.finish(true);
      }
      await Promise.resolve();
    });
    await waitFor(
      () => {
        expect(micWrap()).not.toBeNull();
        expect(tip()).toHaveTextContent(TOWN_WORDING.micTip);
      },
      { timeout: 4000 },
    );
    expect(tip()).toHaveAttribute('data-tip', micTipKey('q0SayMami'));

    // The mic is pressed and listening: the tip steps aside until the mic is at rest again.
    m.env.host.speechListener.outcomes.push('pending');
    fireEvent.click(micButton());
    await waitFor(() => {
      expect(m.env.host.speechListener.calls).toHaveLength(1);
    });
    expect(tip()).toBeNull();
    await settle(100);
    expect(tip()).toBeNull();
  });

  it('q0SayMami: closing "Tap her" does not close the mic tip', async () => {
    const m = await mountHouse('q0SayMami', 0, true);
    await settle(50);
    const banner = tip();
    if (banner === null) throw new Error('no tip');
    fireEvent.click(within(banner).getByRole('button', { name: TOWN_WORDING.closeTip }));
    expect(tip()).toBeNull();
    act(() => {
      m.stage.emitTap({ kind: 'actor', id: 'mama' }, { x: 0.5, y: 0.5 });
    });
    await waitFor(
      () => {
        expect(micWrap()).not.toBeNull();
        expect(tip()).toHaveTextContent(TOWN_WORDING.micTip);
      },
      { timeout: 4000 },
    );
    // Closing the mic tip closes it for good, and "Tap her" does not come back in its place.
    const micBanner = tip();
    if (micBanner === null) throw new Error('no mic tip');
    fireEvent.click(within(micBanner).getByRole('button', { name: TOWN_WORDING.closeTip }));
    expect(tip()).toBeNull();
    await settle(100);
    expect(tip()).toBeNull();
  });
});
