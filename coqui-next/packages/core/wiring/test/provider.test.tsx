import { render, renderHook } from "@testing-library/react";
import { memo } from "react";
import type { PropsWithChildren } from "react";
import { expect, it, vi } from "vitest";
import {
  CoquiProvider,
  useAppInfo,
  useAppNavigator,
  useBookFileStore,
  useClipPlayer,
  useClock,
  useCourseCatalog,
  useEntitlements,
  useExternalUrlOpener,
  useHaptics,
  useKeyValueStore,
  useLanguage,
  usePhoneVoice,
  useProgressSelector,
  useProgressStore,
  useRng,
  useSpeechListener,
  useTownEngine,
  useTownStage,
  useTownStageFactory,
  useWordDictionary,
  useWorldSelector,
} from "../src/index.ts";
import { fakeServices, stageOptions } from "./fakes.ts";

it("returns each caller-owned service by identity and performs no initialization", () => {
  const load = vi.fn(() => Promise.resolve());
  const defaults = fakeServices();
  const services = { ...defaults, courseCatalog: { ...defaults.courseCatalog, load } };

  function Wrapper({ children }: PropsWithChildren) {
    return <CoquiProvider services={services}>{children}</CoquiProvider>;
  }

  const { result, unmount } = renderHook(() => ({
    appInfo: useAppInfo(),
    appNavigator: useAppNavigator(),
    bookFileStore: useBookFileStore(),
    clipPlayer: useClipPlayer(),
    clock: useClock(),
    courseCatalog: useCourseCatalog(),
    entitlements: useEntitlements(),
    externalUrlOpener: useExternalUrlOpener(),
    haptics: useHaptics(),
    keyValueStore: useKeyValueStore(),
    language: useLanguage(),
    phoneVoice: usePhoneVoice(),
    progressStore: useProgressStore(),
    rng: useRng(),
    speechListener: useSpeechListener(),
    townEngine: useTownEngine(),
    townStageFactory: useTownStageFactory(),
    wordDictionary: useWordDictionary(),
  }), { wrapper: Wrapper });

  for (const [name, service] of Object.entries(result.current)) {
    expect(service).toBe(services[name as keyof typeof services]);
  }
  unmount();
  expect(load).not.toHaveBeenCalled();
});

it("isolates consumers when a different service changes", () => {
  const services = fakeServices();
  const progressRender = vi.fn();
  const clockRender = vi.fn();
  const Progress = memo(function Progress() {
    progressRender(useProgressStore());
    return null;
  });
  const Clock = memo(function Clock() {
    clockRender(useClock());
    return null;
  });

  const view = render(
    <CoquiProvider services={services}><Progress /><Clock /></CoquiProvider>,
  );
  const clock = { nowMs: () => 100 };
  view.rerender(
    <CoquiProvider services={{ ...services, clock }}><Progress /><Clock /></CoquiProvider>,
  );
  expect(progressRender).toHaveBeenCalledExactlyOnceWith(services.progressStore);
  expect(clockRender).toHaveBeenCalledTimes(2);
  expect(clockRender).toHaveBeenLastCalledWith(clock);
});

it.each([
  ["AppInfo", useAppInfo],
  ["AppNavigator", useAppNavigator],
  ["BookFileStore", useBookFileStore],
  ["ClipPlayer", useClipPlayer],
  ["Clock", useClock],
  ["CourseCatalog", useCourseCatalog],
  ["Entitlements", useEntitlements],
  ["ExternalUrlOpener", useExternalUrlOpener],
  ["Haptics", useHaptics],
  ["KeyValueStore", useKeyValueStore],
  ["Language", useLanguage],
  ["PhoneVoice", usePhoneVoice],
  ["ProgressStore", useProgressStore],
  ["Rng", useRng],
  ["SpeechListener", useSpeechListener],
  ["TownEngine", useTownEngine],
  ["TownStageFactory", useTownStageFactory],
  ["WordDictionary", useWordDictionary],
  ["ProgressStore", () => useProgressSelector((store) => store.minutes)],
  ["TownEngine", () => useWorldSelector((state) => state.money)],
  ["TownStageFactory", () => useTownStage({
    mount: null, options: stageOptions(), active: false, onEvent: vi.fn(), onError: vi.fn(),
  })],
] as const)("requires a provider for %s", (name, useService) => {
  expect(() => renderHook(() => { useService(); }))
    .toThrow(`use${name} requires a CoquiProvider with ${name}.`);
});
