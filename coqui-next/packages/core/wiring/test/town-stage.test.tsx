import type { TownStage, TownStageCommand, TownStageFactory } from "@coqui/contracts";
import { act, render } from "@testing-library/react";
import { StrictMode, useLayoutEffect } from "react";
import { expect, it, vi } from "vitest";
import { CoquiProvider, useTownStage } from "../src/index.ts";
import type { TownStageHandle, UseTownStageProps } from "../src/index.ts";
import { deferred, fakeServices, fakeStage, stageOptions, unexpected } from "./fakes.ts";

const pulse: TownStageCommand = {
  type: "pulse",
  requestId: "feedback",
  target: { kind: "point", point: { x: 2, y: 3 } },
};

function stageProps(): UseTownStageProps {
  return {
    mount: document.createElement("div"),
    active: true,
    options: stageOptions(),
    onEvent: vi.fn(),
    onError: vi.fn(),
  };
}

async function settle(action: () => void): Promise<void> {
  await act(() => {
    action();
    return Promise.resolve();
  });
}

function renderStage(factory: TownStageFactory<HTMLElement>, props: UseTownStageProps,
  strict = false) {
  const services = fakeServices({ townStageFactory: factory });
  let handle: TownStageHandle | undefined;
  const renders = vi.fn();

  function Stage(props: UseTownStageProps) {
    const value = useTownStage(props);
    renders();
    useLayoutEffect(() => { handle = value; }, [value]);
    return null;
  }

  function tree(next: UseTownStageProps, nextFactory: TownStageFactory<HTMLElement>) {
    const view = (
      <CoquiProvider services={{ ...services, townStageFactory: nextFactory }}>
        <Stage {...next} />
      </CoquiProvider>
    );
    return strict ? <StrictMode>{view}</StrictMode> : view;
  }

  const view = render(tree(props, factory));
  return {
    ...view,
    get handle(): TownStageHandle { return handle ?? unexpected(); },
    renders,
    update(next: UseTownStageProps, nextFactory = factory) {
      view.rerender(tree(next, nextFactory));
    },
  };
}

it("waits for a host and forwards commands only while attached", async () => {
  const stage = fakeStage();
  const props = stageProps();
  const factory = { create: vi.fn(() => Promise.resolve(stage.stage)) };
  const view = renderStage(factory, { ...props, mount: null });
  const handle = view.handle;
  expect(factory.create).not.toHaveBeenCalled();
  expect(handle.send(pulse)).toBe(false);

  view.update(props);
  expect(factory.create).toHaveBeenCalledExactlyOnceWith(props.mount, props.options);
  expect(handle.send(pulse)).toBe(false);
  await act(() => Promise.resolve());

  expect(view.handle).toBe(handle);
  expect(handle.send(pulse)).toBe(true);
  expect(stage.stage.send).toHaveBeenCalledExactlyOnceWith(pulse);
  expect(stage.stage.setActive).toHaveBeenCalledExactlyOnceWith(true);
  expect(stage.stage.subscribe).toHaveBeenCalledTimes(1);

  view.update({ ...props, mount: null });
  expect(handle.send(pulse)).toBe(false);
  expect(stage.events.unsubscribe).toHaveBeenCalledTimes(1);
  expect(stage.stage.dispose).toHaveBeenCalledTimes(1);
  view.unmount();
  expect(stage.stage.dispose).toHaveBeenCalledTimes(1);
});

it("applies committed changes by value while keeping one instance and event subscription", async () => {
  const stage = fakeStage();
  const pending = deferred<TownStage>();
  const factory = { create: vi.fn(() => pending.promise) };
  const props = stageProps();
  const view = renderStage(factory, props);
  const handle = view.handle;
  const next = {
    ...props,
    active: false,
    options: {
      ...props.options,
      initial: { ...props.options.initial, sceneId: "shop" },
      viewport: { ...props.options.viewport, width: 900 },
      quality: { ...props.options.quality },
    },
    onEvent: vi.fn(),
  };
  view.update(next);
  await settle(() => { pending.resolve(stage.stage); });

  expect(factory.create).toHaveBeenCalledTimes(1);
  expect(stage.stage.apply).toHaveBeenCalledExactlyOnceWith(next.options.initial);
  expect(stage.stage.resize).toHaveBeenCalledExactlyOnceWith(next.options.viewport);
  expect(stage.stage.setActive).toHaveBeenCalledExactlyOnceWith(false);

  const onEvent = vi.fn();
  view.update({
    ...next,
    options: { ...next.options, viewport: { ...next.options.viewport } },
    onEvent,
  });
  const renders = view.renders.mock.calls.length;
  for (let i = 0; i < 250; i++) {
    act(() => { stage.events.emit({ type: "completed", requestId: String(i) }); });
  }
  expect(props.onEvent).not.toHaveBeenCalled();
  expect(next.onEvent).not.toHaveBeenCalled();
  expect(onEvent).toHaveBeenCalledTimes(250);
  expect(view.renders).toHaveBeenCalledTimes(renders);
  expect(stage.stage.resize).toHaveBeenCalledTimes(1);
  expect(stage.stage.setActive).toHaveBeenCalledTimes(1);
  expect(stage.stage.apply).toHaveBeenCalledTimes(1);

  const current = {
    ...next,
    active: true,
    options: {
      ...next.options,
      initial: { ...next.options.initial, reducedMotion: true },
      viewport: { ...next.options.viewport, devicePixelRatio: 3 },
    },
  };
  view.update(current);
  expect(stage.stage.apply).toHaveBeenLastCalledWith(current.options.initial);
  expect(stage.stage.resize).toHaveBeenLastCalledWith(current.options.viewport);
  expect(stage.stage.setActive).toHaveBeenLastCalledWith(true);
  expect(factory.create).toHaveBeenCalledTimes(1);
  expect(stage.stage.subscribe).toHaveBeenCalledTimes(1);
  expect(view.handle).toBe(handle);
});

type Replace = (props: UseTownStageProps) => UseTownStageProps;
const qualityOrHostChanges: readonly [string, Replace][] = [
  ["host", (props) => ({ ...props, mount: document.createElement("div") })],
  ["asset resolver", (props) => ({
    ...props, options: { ...props.options, assets: (id) => `assets/${id}` },
  })],
  ["max pixel ratio", (props) => ({
    ...props, options: { ...props.options, quality: { ...props.options.quality, maxPixelRatio: 1 } },
  })],
  ["shadows", (props) => ({
    ...props, options: { ...props.options, quality: { ...props.options.quality, shadows: true } },
  })],
  ["float maps", (props) => ({
    ...props, options: {
      ...props.options, quality: { ...props.options.quality, floatEnvironmentMaps: true },
    },
  })],
];

it.each(qualityOrHostChanges)("recreates only after the %s changes", async (_, replace) => {
  const first = fakeStage();
  const second = fakeStage();
  const props = stageProps();
  const factory = {
    create: vi.fn<TownStageFactory<HTMLElement>["create"]>()
      .mockResolvedValueOnce(first.stage)
      .mockResolvedValueOnce(second.stage),
  };
  const view = renderStage(factory, props);
  await act(() => Promise.resolve());

  const next = replace(props);
  view.update(next);
  expect(first.events.unsubscribe).toHaveBeenCalledTimes(1);
  expect(first.stage.dispose).toHaveBeenCalledTimes(1);
  expect(view.handle.send(pulse)).toBe(false);
  await act(() => Promise.resolve());
  expect(factory.create).toHaveBeenCalledTimes(2);
  expect(factory.create).toHaveBeenLastCalledWith(next.mount, next.options);
  expect(view.handle.send(pulse)).toBe(true);
  expect(second.stage.send).toHaveBeenCalledExactlyOnceWith(pulse);
});

it("disposes a stage that resolves after a factory swap without attaching it", async () => {
  const first = fakeStage();
  const second = fakeStage();
  const pending = deferred<TownStage>();
  const factory = { create: vi.fn(() => pending.promise) };
  const nextFactory = { create: vi.fn(() => Promise.resolve(second.stage)) };
  const props = stageProps();
  const view = renderStage(factory, props);
  view.update(props, nextFactory);
  await act(() => Promise.resolve());
  await settle(() => { pending.resolve(first.stage); });

  expect(first.stage.dispose).toHaveBeenCalledTimes(1);
  expect(first.stage.subscribe).not.toHaveBeenCalled();
  expect(nextFactory.create).toHaveBeenCalledExactlyOnceWith(props.mount, props.options);
  expect(view.handle.send(pulse)).toBe(true);
  expect(second.stage.send).toHaveBeenCalledExactlyOnceWith(pulse);
  expect(props.onError).not.toHaveBeenCalled();
});

it("disposes a late success after unmount without attaching it", async () => {
  const stage = fakeStage();
  const pending = deferred<TownStage>();
  const props = stageProps();
  const view = renderStage({ create: () => pending.promise }, props);
  view.unmount();
  await settle(() => { pending.resolve(stage.stage); });
  expect(stage.stage.dispose).toHaveBeenCalledTimes(1);
  expect(stage.stage.subscribe).not.toHaveBeenCalled();
  expect(view.handle.send(pulse)).toBe(false);
  expect(props.onEvent).not.toHaveBeenCalled();
  expect(props.onError).not.toHaveBeenCalled();
});

it("suppresses stale rejection and reports current rejection to the latest handler", async () => {
  const old = deferred<TownStage>();
  const current = deferred<TownStage>();
  const props = stageProps();
  const factory = { create: vi.fn(() => old.promise) };
  const laterFactory = { create: vi.fn(() => current.promise) };
  const view = renderStage(factory, props);
  const middle = { ...props, onError: vi.fn() };
  const final = { ...props, onError: vi.fn() };
  view.update(middle, laterFactory);
  view.update(final, laterFactory);

  await settle(() => { old.reject(new Error("stale")); });
  expect(props.onError).not.toHaveBeenCalled();
  expect(middle.onError).not.toHaveBeenCalled();
  expect(final.onError).not.toHaveBeenCalled();

  const error = new Error("current");
  await settle(() => { current.reject(error); });
  expect(final.onError).toHaveBeenCalledExactlyOnceWith(error);
  expect(view.handle.send(pulse)).toBe(false);
  expect(laterFactory.create).toHaveBeenCalledTimes(1);
});

it("suppresses a rejection after unmount", async () => {
  const pending = deferred<TownStage>();
  const props = stageProps();
  const view = renderStage({ create: () => pending.promise }, props);
  view.unmount();
  await settle(() => { pending.reject(new Error("stage already unmounted")); });
  expect(props.onError).not.toHaveBeenCalled();
});

it("reports a synchronous factory failure through onError", () => {
  const props = stageProps();
  const error = new Error("factory threw");
  const view = renderStage({ create: () => { throw error; } }, props);
  expect(props.onError).toHaveBeenCalledExactlyOnceWith(error);
  expect(view.handle.send(pulse)).toBe(false);
});

it("cleans up a stage if activation fails during setup", async () => {
  const stage = fakeStage();
  const error = new Error("setActive failed");
  stage.stage.setActive.mockImplementation(() => { throw error; });
  const props = stageProps();
  const view = renderStage({ create: () => Promise.resolve(stage.stage) }, props);
  await act(() => Promise.resolve());

  expect(props.onError).toHaveBeenCalledExactlyOnceWith(error);
  expect(stage.events.unsubscribe).toHaveBeenCalledTimes(1);
  expect(stage.stage.dispose).toHaveBeenCalledTimes(1);
  expect(view.handle.send(pulse)).toBe(false);
  view.unmount();
  expect(stage.stage.dispose).toHaveBeenCalledTimes(1);
});

it("cleans up if subscribing throws and ignores late callbacks from the closed stage", async () => {
  const stage = fakeStage();
  const error = new Error("subscribe failed");
  const props = stageProps();
  stage.stage.subscribe.mockImplementation((listener) => {
    stage.stage.dispose.mockImplementation(() => { listener({ type: "contextLost" }); });
    throw error;
  });
  const view = renderStage({ create: () => Promise.resolve(stage.stage) }, props);
  await act(() => Promise.resolve());

  expect(props.onError).toHaveBeenCalledExactlyOnceWith(error);
  expect(stage.stage.dispose).toHaveBeenCalledTimes(1);
  expect(props.onEvent).not.toHaveBeenCalled();
  expect(view.handle.send(pulse)).toBe(false);
});

it("detaches a live stage when a snapshot update fails", async () => {
  const stage = fakeStage();
  const props = stageProps();
  const view = renderStage({ create: () => Promise.resolve(stage.stage) }, props);
  await act(() => Promise.resolve());
  expect(view.handle.send(pulse)).toBe(true);

  const error = new Error("apply failed");
  const onError = vi.fn();
  stage.stage.apply.mockImplementation(() => { throw error; });
  view.update({
    ...props,
    options: { ...props.options, initial: { ...props.options.initial, sceneId: "shop" } },
    onError,
  });

  expect(onError).toHaveBeenCalledExactlyOnceWith(error);
  expect(props.onError).not.toHaveBeenCalled();
  expect(stage.events.unsubscribe).toHaveBeenCalledTimes(1);
  expect(stage.stage.dispose).toHaveBeenCalledTimes(1);
  expect(view.handle.send(pulse)).toBe(false);
});

it("cleans up the Strict Mode replay without disturbing the current instance", async () => {
  const replayed = deferred<TownStage>();
  const current = fakeStage();
  const stale = fakeStage();
  const factory = {
    create: vi.fn<TownStageFactory<HTMLElement>["create"]>()
      .mockReturnValueOnce(replayed.promise)
      .mockResolvedValueOnce(current.stage),
  };
  const props = stageProps();
  const view = renderStage(factory, props, true);
  await act(() => Promise.resolve());
  await settle(() => { replayed.resolve(stale.stage); });
  expect(factory.create).toHaveBeenCalledTimes(2);
  expect(stale.stage.dispose).toHaveBeenCalledTimes(1);
  expect(stale.stage.subscribe).not.toHaveBeenCalled();
  expect(current.stage.subscribe).toHaveBeenCalledTimes(1);
  expect(view.handle.send(pulse)).toBe(true);

  view.unmount();
  expect(current.events.unsubscribe).toHaveBeenCalledTimes(1);
  expect(current.stage.dispose).toHaveBeenCalledTimes(1);
  expect(view.handle.send(pulse)).toBe(false);
  expect(props.onError).not.toHaveBeenCalled();
});
