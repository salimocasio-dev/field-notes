import { act, render } from "@testing-library/react";
import { memo } from "react";
import { expect, it, vi } from "vitest";
import { CoquiProvider, useProgressSelector, useWorldSelector } from "../src/index.ts";
import { fakeProgress, fakeServices, fakeWorld } from "./fakes.ts";

it("renders only the consumer whose selected value changed", () => {
  const progress = fakeProgress(2);
  const world = fakeWorld(5);
  const services = fakeServices({ progressStore: progress.store, townEngine: world.engine });
  const renderProgress = vi.fn();
  const renderWorld = vi.fn();

  function Progress() {
    const minutes = useProgressSelector((store) => store.minutes);
    renderProgress(minutes);
    return <output aria-label="Minutes">{minutes}</output>;
  }

  function World() {
    const money = useWorldSelector((state) => state.money);
    renderWorld(money);
    return <output aria-label="Money">{money}</output>;
  }

  const view = render(
    <CoquiProvider services={services}><Progress /><World /></CoquiProvider>,
  );
  // World changes can carry a new snapshot with unrelated values. Progress saves can repeat.
  for (let i = 0; i < 250; i++) {
    act(() => {
      progress.save(2);
      world.step({ townDay: i + 2 });
    });
  }
  expect(renderProgress).toHaveBeenCalledExactlyOnceWith(2);
  expect(renderWorld).toHaveBeenCalledExactlyOnceWith(5);

  act(() => { progress.save(3); });
  expect(view.getByLabelText("Minutes").textContent).toBe("3");
  expect(renderProgress).toHaveBeenCalledTimes(2);
  expect(renderWorld).toHaveBeenCalledTimes(1);

  act(() => { world.step({ money: 7 }); });
  expect(view.getByLabelText("Money").textContent).toBe("7");
  expect(renderProgress).toHaveBeenCalledTimes(2);
  expect(renderWorld).toHaveBeenCalledTimes(2);

  expect(progress.updates.changes.subscribe).toHaveBeenCalledTimes(1);
  expect(world.updates.changes.subscribe).toHaveBeenCalledTimes(1);
});

it("uses Object.is semantics for primitive selections", () => {
  const progress = fakeProgress(Number.NaN);
  const services = fakeServices({ progressStore: progress.store });
  const renders = vi.fn();

  function Progress() {
    renders(useProgressSelector((store) => store.minutes));
    return null;
  }

  render(<CoquiProvider services={services}><Progress /></CoquiProvider>);
  act(() => { progress.save(Number.NaN); });
  expect(renders).toHaveBeenCalledTimes(1);
  act(() => { progress.save(0); });
  act(() => { progress.save(-0); });
  expect(renders).toHaveBeenCalledTimes(3);
  expect(renders).toHaveBeenLastCalledWith(-0);
});

it("resubscribes only to the new sources and cleans them up on unmount", () => {
  const oldProgress = fakeProgress(2);
  const oldWorld = fakeWorld(5);
  const progress = fakeProgress(3);
  const world = fakeWorld(7);
  const services = fakeServices({ progressStore: oldProgress.store, townEngine: oldWorld.engine });
  const renderProgress = vi.fn();
  const renderWorld = vi.fn();

  const Progress = memo(function Progress({ scale }: { readonly scale: number }) {
    renderProgress(useProgressSelector((store) => scale * store.minutes));
    return null;
  });
  const World = memo(function World() {
    renderWorld(useWorldSelector((state) => state.money));
    return null;
  });

  const view = render(
    <CoquiProvider services={services}><Progress scale={1} /><World /></CoquiProvider>,
  );
  view.rerender(
    <CoquiProvider services={{ ...services }}>
      <Progress scale={2} /><World />
    </CoquiProvider>,
  );
  expect(renderProgress).toHaveBeenLastCalledWith(4);
  expect(renderWorld).toHaveBeenCalledExactlyOnceWith(5);
  expect(oldProgress.updates.changes.subscribe).toHaveBeenCalledTimes(1);
  expect(oldWorld.updates.changes.subscribe).toHaveBeenCalledTimes(1);

  view.rerender(
    <CoquiProvider services={{ ...services, progressStore: progress.store, townEngine: world.engine }}>
      <Progress scale={2} /><World />
    </CoquiProvider>,
  );
  expect(renderProgress).toHaveBeenLastCalledWith(6);
  expect(renderWorld).toHaveBeenLastCalledWith(7);
  expect(oldProgress.updates.unsubscribe).toHaveBeenCalledTimes(1);
  expect(oldWorld.updates.unsubscribe).toHaveBeenCalledTimes(1);

  act(() => {
    oldProgress.save(10);
    oldWorld.step({ money: 10 });
  });
  expect(renderProgress).toHaveBeenCalledTimes(3);
  expect(renderWorld).toHaveBeenCalledTimes(2);

  act(() => {
    progress.save(4);
    world.step({ money: 8 });
  });
  expect(renderProgress).toHaveBeenLastCalledWith(8);
  expect(renderWorld).toHaveBeenLastCalledWith(8);
  expect(progress.updates.changes.subscribe).toHaveBeenCalledTimes(1);
  expect(world.updates.changes.subscribe).toHaveBeenCalledTimes(1);

  view.unmount();
  expect(progress.updates.unsubscribe).toHaveBeenCalledTimes(1);
  expect(world.updates.unsubscribe).toHaveBeenCalledTimes(1);
});
