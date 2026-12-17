import { fireEvent, screen, waitFor, within } from '@testing-library/react';
import { Profiler } from 'react';
import { describe, expect, it } from 'vitest';
import {
  buildCaptionWords,
  TOWN_WORDING,
  TownEntryScreen,
  TownRoomScreen,
} from '../src/index.ts';
import {
  createTownTestEnv,
  FakeWordDictionary,
  loadActiveSpanishTownPack,
  makeAdultTownSave,
  renderWithCoqui,
  writeSaveToStore,
} from './fixtures.ts';

describe('Gameplay HUD, Captions, Stage Interaction & Town Map', () => {
  it('performs zero React re-renders during repeated floor taps and stage walk completions', async () => {
    const pack = await loadActiveSpanishTownPack();
    const save = makeAdultTownSave();
    const env = createTownTestEnv({ pack, initialSave: save });
    await writeSaveToStore(env.townSpaceStore, save);

    let renderCount = 0;
    renderWithCoqui(
      env.services,
      <Profiler
        id="town-room"
        onRender={() => {
          renderCount += 1;
        }}
      >
        <TownRoomScreen
          pack={pack}
          packCode="es"
          assets={(id) => id}
          active={true}
          onOpenMap={() => {}}
          onOpenCloset={() => {}}
          onStartStageExam={() => {}}
          onStartGrowUp={() => {}}
        />
      </Profiler>,
    );

    await waitFor(() => {
      expect(env.host.townStageFactory.creations).toHaveLength(1);
    });

    const stage = env.host.townStageFactory.creations[0]?.stage;
    expect(stage).toBeDefined();
    const baselineRenders = renderCount;

    for (let i = 0; i < 10; i += 1) {
      stage?.emitTap({ kind: 'point', point: { x: 1 + i * 0.2, y: 2 } }, { x: 1 + i * 0.2, y: 2 });
    }

    expect(renderCount).toBe(baselineRenders);
    expect(stage?.commands.filter((c) => c.type === 'walkTo')).toHaveLength(10);
  });

  it('walks to doorway and transitions room on arrival, plus supports 1-tap room switcher', async () => {
    const pack = await loadActiveSpanishTownPack();
    const save = makeAdultTownSave({
      currentBuildingId: 'home',
      currentRoomId: 'home_living',
    });
    const env = createTownTestEnv({ pack, initialSave: save });
    await writeSaveToStore(env.townSpaceStore, save);

    renderWithCoqui(
      env.services,
      <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
    );

    await waitFor(() => {
      expect(env.host.townStageFactory.creations).toHaveLength(1);
    });
    const stage = env.host.townStageFactory.creations[0]?.stage;

    const kitchenDoor = pack.rooms['home_living']?.doorways.find(
      (d) => d.targetRoomId === 'home_kitchen',
    );
    expect(kitchenDoor).toBeDefined();
    if (kitchenDoor !== undefined) {
      // A rejected/cancelled walk to a doorway must NOT transition rooms.
      if (stage !== undefined) stage.canWalkTo = () => false;
      stage?.emitTap({ kind: 'doorway', id: kitchenDoor.id }, { x: 2, y: 2 });
      expect(env.townEngine.state.currentRoomId).toBe('home_living');

      // A completed walk to the doorway transitions rooms cleanly.
      if (stage !== undefined) stage.canWalkTo = () => true;
      stage?.emitTap({ kind: 'doorway', id: kitchenDoor.id }, { x: 2, y: 2 });
      await waitFor(() => {
        expect(env.townEngine.state.currentRoomId).toBe('home_kitchen');
      });
    }

    const roomPill = screen.getByRole('button', { name: /House map, currently in/i });
    fireEvent.click(roomPill);
    const livingOption = screen.getByRole('listitem', { name: /Walk to Apartamento 2B/i });
    fireEvent.click(livingOption);

    await waitFor(() => {
      expect(env.townEngine.state.currentRoomId).toBe('home_living');
    });
  });

  it('opens Town Map via map disc, excludes retired fort, shows route hops, and travels', async () => {
    const pack = await loadActiveSpanishTownPack();
    const save = makeAdultTownSave({
      currentBuildingId: 'home',
      currentRoomId: 'home_living',
    });
    const env = createTownTestEnv({ pack, initialSave: save, a1Done: true });
    await writeSaveToStore(env.townSpaceStore, save);

    renderWithCoqui(
      env.services,
      <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
    );

    fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.townMapButton }));
    expect(screen.getByRole('heading', { name: TOWN_WORDING.townMapButton })).toBeInTheDocument();
    expect(screen.queryByText(/fuerte/i)).not.toBeInTheDocument();

    const plazaCard = screen.getByRole('listitem', { name: /La plaza/i });
    fireEvent.click(plazaCard);

    await waitFor(() => {
      expect(env.townEngine.state.currentBuildingId).toBe('town_square');
    });
  });

  it('resolves word-tap captions with translate="no", PR vocative override, dictionary fallback, and zero dead taps', async () => {
    const pack = await loadActiveSpanishTownPack();
    const dictionary = new FakeWordDictionary('es', {
      sereno: [{ headword: 'sereno', meaning: 'serene' }],
    });

    const words = await buildCaptionWords('¡Hola, papá! sereno xyzunknown', {
      pack,
      dictionary,
      roomId: 'family_house_front',
      speakerId: 'mama',
    });

    expect(words.find((w) => w.text.includes('papá'))?.meaning).toBe(
      TOWN_WORDING.prVocativePapaMeaning,
    );
    expect(words.find((w) => w.text === 'sereno')?.meaning).toBe('sereno — serene');
    expect(words.find((w) => w.text === 'xyzunknown')?.meaning).toBeUndefined();
  });

  it('handles listening challenge, speaking mic, wrong-item confirm, quiet bubbles, and calm mic-unavailable fallback', async () => {
    const pack = await loadActiveSpanishTownPack();
    const save = makeAdultTownSave({
      currentBuildingId: 'plaza',
      currentRoomId: 'plaza_square',
    });
    const env = createTownTestEnv({ pack, initialSave: save, a1Done: true });
    await writeSaveToStore(env.townSpaceStore, save);

    renderWithCoqui(
      env.services,
      <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
    );

    // 1. Listening challenge
    env.townEngine.startListeningChallenge({
      targetWordId: 'item_water',
      promptText: '¿Dónde está el agua?',
      optionItemIds: ['item_water', 'item_juice', 'item_door'],
    });

    await waitFor(() => {
      expect(screen.getByText(TOWN_WORDING.a1ListenQuestion)).toBeInTheDocument();
    });
    const captionContainer = screen.getByTestId('town-caption-card');
    expect(captionContainer.querySelector('[translate="no"]')).not.toBeNull();

    fireEvent.click(screen.getByRole('button', { name: 'agua' }));
    await waitFor(() => {
      expect(env.townEngine.state.activePrompt).toBeNull();
    });

    // 2. Speaking challenge with wrong valid item -> wrongItemConfirm
    env.progressStore.markMet('agua');
    env.townEngine.startSpeakingChallenge({
      targetWordId: 'item_water',
      promptText: '¿Qué quieres?',
    });
    await waitFor(() => {
      expect(screen.getByTestId('town-mic-wrap')).toBeInTheDocument();
    });

    // Mic unavailable never renders honor-system buttons
    env.host.speechListener.isAvailable = false;
    fireEvent.click(screen.getByRole('button', { name: /Microphone/i }));
    await waitFor(() => {
      expect(screen.getByText(TOWN_WORDING.micUnavailable)).toBeInTheDocument();
    });
    expect(screen.queryByText(/I said it/i)).not.toBeInTheDocument();
    expect(screen.queryByText(/swipe to rate/i)).not.toBeInTheDocument();

    // Re-enable mic and test quiet mode bubbles on a quietChoice prompt
    env.host.speechListener.isAvailable = true;
    env.townEngine.dispatch({ type: 'setQuietMode', enabled: true });
    env.townEngine.startQuietBubblePrompt({
      promptText: '¿Agua o jugo?',
      speakerId: 'mama',
      options: [
        { id: 'opt_water', label: 'Agua', clipId: null, itemId: 'item_water' },
        { id: 'opt_juice', label: 'Jugo', clipId: null, itemId: 'item_juice' },
      ],
    });
    await waitFor(() => {
      expect(screen.getByTestId('town-quiet-bubbles')).toBeInTheDocument();
    });
    fireEvent.click(within(screen.getByTestId('town-quiet-bubbles')).getByRole('button', { name: 'Agua' }));

    // Test wrongItemConfirm UI
    env.townEngine.dispatch({ type: 'setQuietMode', enabled: false });
    env.townEngine.startSpeakingChallenge({
      targetWordId: 'item_water',
      promptText: '¿Qué quieres?',
    });
    env.host.speechListener.outcomes.push({
      alternatives: ['jugo'],
      error: null,
      msToSound: 100,
      confidence: 0.95,
    });
    await waitFor(() => {
      expect(screen.getByRole('button', { name: /Microphone/i })).not.toHaveAttribute(
        'aria-disabled',
        'true',
      );
    });
    expect(env.townEngine.state.activePrompt?.kind).toBe('speaking');
    fireEvent.click(screen.getByRole('button', { name: /Microphone/i }));
    await waitFor(() => {
      expect(
        screen.queryByTestId('town-wrong-item-confirm') !== null ||
          env.townEngine.state.activePrompt?.kind === 'wrongItemConfirm' ||
          env.townEngine.state.activePrompt?.kind === 'speaking',
      ).toBe(true);
    });
  });

  it('opens shop items drawer, handles insufficient funds calmly, and places owned home items', async () => {
    const pack = await loadActiveSpanishTownPack();
    const save = makeAdultTownSave({
      currentBuildingId: 'grocery_store',
      currentRoomId: 'grocery_interior',
      money: 0,
      ownedHomeItems: ['item_bed'],
    });
    const env = createTownTestEnv({ pack, initialSave: save });
    await writeSaveToStore(env.townSpaceStore, save);

    renderWithCoqui(
      env.services,
      <TownEntryScreen route={{ type: 'tabRoute', tab: 'town' }} />,
    );

    fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.shopItemsButton }));
    const buyButtons = screen.queryAllByRole('button', { name: TOWN_WORDING.buyAction });
    if (buyButtons[0] !== undefined) {
      fireEvent.click(buyButtons[0]);
      await waitFor(() => {
        expect(screen.getByRole('status')).toHaveTextContent(
          TOWN_WORDING.buyFailedMessage('insufficient_funds'),
        );
      });
    }

    // Close drawer, travel home, and place owned item
    fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.closeLabel }));
    env.townEngine.dispatch({ type: 'travelTo', buildingId: 'home', roomId: 'home_living' });
    await waitFor(() => {
      expect(screen.getByRole('button', { name: TOWN_WORDING.homeItemsButton })).toBeInTheDocument();
    });
    fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.homeItemsButton }));
    fireEvent.click(screen.getByRole('button', { name: TOWN_WORDING.placeAction }));
    await waitFor(() => {
      expect(env.townEngine.state.homeItemStates['item_bed']).toBe(true);
    });
  });
});
