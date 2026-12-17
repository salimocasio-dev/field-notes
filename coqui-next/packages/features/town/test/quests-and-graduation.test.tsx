import { townItemProgressKey } from '@coqui/contracts';
import { act, fireEvent, screen, waitFor, within } from '@testing-library/react';
import { describe, expect, it, vi } from 'vitest';
import { TOWN_WORDING, TownEntryScreen } from '../src/index.ts';
import {
  createTownTestEnv,
  loadActiveSpanishTownPack,
  makeKidTownSave,
  renderWithCoqui,
  writeSaveToStore,
} from './fixtures.ts';

describe('Family House Quests, A1 Graduation Exam & Grow-Up', () => {
  it('plays Family House beat, advances speech turn, opens quest sheet & manages first-quest tips', async () => {
    const pack = await loadActiveSpanishTownPack();
    const save = makeKidTownSave();
    const env = createTownTestEnv({
      pack,
      initialSave: save,
      withFamilyHouse: true,
    });
    await writeSaveToStore(env.townSpaceStore, save);

    renderWithCoqui(
      env.services,
      <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
    );

    await waitFor(() => {
      expect(screen.getByTestId('town-first-quest-tip')).toBeInTheDocument();
    });

    // Tap Mami via accessible room target
    fireEvent.click(screen.getByRole('button', { name: /Talk to Mami/i }));

    await waitFor(() => {
      expect(env.townEngine.familyHouse?.canSpeak).toBe(true);
    });

    // Speak "mami" to complete Q0 and advance to Q1
    env.host.speechListener.outcomes.push({
      alternatives: ['mami'],
      error: null,
      msToSound: 150,
      confidence: 0.95,
    });
    fireEvent.click(screen.getByRole('button', { name: /Microphone/i }));

    await waitFor(() => {
      expect(env.townEngine.familyHouse?.step).toBe('q1TapDoor');
    });

    // Open Quest Sheet via Goal Ring
    fireEvent.click(screen.getByRole('button', { name: /^Goal:/i }));
    expect(screen.getByRole('dialog')).toBeInTheDocument();
    expect(screen.getByText(TOWN_WORDING.questCardDoneLabel)).toBeInTheDocument();

    // Toggle "How it works"
    const dialog = screen.getByRole('dialog');
    fireEvent.click(within(dialog).getByRole('button', { name: TOWN_WORDING.howItWorks }));
    expect(within(dialog).getByText(TOWN_WORDING.instructions[0] ?? '')).toBeInTheDocument();
    fireEvent.click(within(dialog).getByRole('button', { name: TOWN_WORDING.closeLabel }));

    // Skip tips
    const skipBtn = screen.queryByRole('button', { name: TOWN_WORDING.skipTips });
    if (skipBtn !== null) {
      fireEvent.click(skipBtn);
      await waitFor(() => {
        expect(screen.queryByTestId('town-first-quest-tip')).not.toBeInTheDocument();
      });
    }
  });

  it('triggers DELE A1 stage exam handoff when A1 graduation is ready', async () => {
    const pack = await loadActiveSpanishTownPack();
    const save = makeKidTownSave();
    const env = createTownTestEnv({
      pack,
      initialSave: save,
      withFamilyHouse: true,
      seedProgress: (progress) => {
        for (const item of Object.values(pack.items)) {
          if (item.level === 'a1' && item.isCore && !item.tags.has('quest_lookup')) {
            progress.markMet(townItemProgressKey(item));
          }
        }
      },
    });
    await writeSaveToStore(env.townSpaceStore, save);

    const onStartStageExam = vi.fn();
    renderWithCoqui(
      env.services,
      <TownEntryScreen
        route={{ type: 'tabRoute', tab: 'town' }}
        onStartStageExam={onStartStageExam}
      />,
    );

    const examBtn = await screen.findByRole('button', {
      name: TOWN_WORDING.takeA1DeleExamButton,
    });
    fireEvent.click(examBtn);

    expect(onStartStageExam).toHaveBeenCalledWith({
      kind: 'stageExam',
      stage: 'a1',
      format: 'dele',
    });
  });

  it('runs Grow-Up Send-Off, adult outfit creator, and completeMoveOut into adult home', async () => {
    const pack = await loadActiveSpanishTownPack();
    const save = makeKidTownSave();
    const env = createTownTestEnv({
      pack,
      initialSave: save,
      withFamilyHouse: true,
      a1Done: true,
    });
    await writeSaveToStore(env.townSpaceStore, save);

    renderWithCoqui(
      env.services,
      <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
    );

    expect(screen.getByRole('heading', { name: TOWN_WORDING.growUpTitle })).toBeInTheDocument();
    fireEvent.click(
      screen.getByRole('button', { name: TOWN_WORDING.growUpChooseOutfitButton }),
    );

    expect(screen.getByRole('button', { name: TOWN_WORDING.bodyCasualTee })).toBeInTheDocument();
    fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.bodyWorkShirt }));
    fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.growUpMoveOutButton }));

    await waitFor(() => {
      expect(env.townEngine.movedOut).toBe(true);
      expect(env.townEngine.state.currentBuildingId).toBe('home');
      expect(env.townEngine.state.appearance.bodyId).toBe('body_work_shirt');
    });
  });

  it('handles A1 due review cue and bedtime sleep card cleanly', async () => {
    const pack = await loadActiveSpanishTownPack();
    const save = makeKidTownSave({
      worldFlags: {
        characterCreated: true,
        lifeStage: 'a1_kid',
        movedOut: false,
        'quest.family_house': {
          v: 1,
          questNumber: 15,
          scriptState: {
            step: 'q15SleepBed',
            headlessPhase: 'sleep',
            headlessBeats: [],
            pendingSleepFromDay: 1,
            completedQuests: [],
          },
          taughtLedger: {},
        },
      },
      currentBuildingId: 'family_house',
      currentRoomId: 'family_house_bedroom',
    });
    const env = createTownTestEnv({
      pack,
      initialSave: save,
      withFamilyHouse: true,
    });
    await writeSaveToStore(env.townSpaceStore, save);

    // Record an ear answer in the past so a due review word exists
    env.progressStore.answer('agua', 'ear', { ok: true, ms: 500 });
    env.host.clock.advance(10 * 24 * 60 * 60 * 1000);

    renderWithCoqui(
      env.services,
      <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
    );

    await waitFor(() => {
      expect(screen.getByTestId('town-sleep-card')).toBeInTheDocument();
    });

    const sleepBtn = screen.getByRole('button', { name: TOWN_WORDING.sleepButton });
    act(() => {
      fireEvent.click(sleepBtn);
    });

    await waitFor(() => {
      expect(env.townEngine.state.townDay).toBe(2);
      expect(env.townEngine.familyHouse?.step).toBe('q15Done');
    });
  });
});
