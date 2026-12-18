import type { LoadedFamilyHouseQuests } from "@coqui/content";
import type { KeyValueStore } from "@coqui/contracts";
import type { AppIntent } from "@coqui/platform";
import { render, renderHook } from "@testing-library/react";
import { memo, type PropsWithChildren } from "react";
import { expect, it, vi } from "vitest";
import {
  CoquiProvider,
  type CoquiServices,
  type IntentInbox,
  useBackupFileSaver,
  useCredentials,
  useFamilyHouseQuests,
  useIntents,
  useMicrophone,
  useNativeHttpGet,
  useProgressBackup,
  useProgressStores,
  useStorageSpace,
  useTownPack,
  useWebPageFetcher,
} from "../src/index.ts";
import { fakeServices, unexpected } from "./fakes.ts";

function useOptionalServices() {
  return {
    progressBackup: useProgressBackup(),
    backupFileSaver: useBackupFileSaver(),
    webPageFetcher: useWebPageFetcher(),
    progressStores: useProgressStores(),
    storageSpace: useStorageSpace("library"),
    nativeHttpGet: useNativeHttpGet(),
    credentials: useCredentials(),
    microphone: useMicrophone(),
    townPack: useTownPack(),
    familyHouseQuests: useFamilyHouseQuests(),
    intents: useIntents(),
  };
}

function fakeAppServices() {
  const required = fakeServices();
  const familyHouseQuests: LoadedFamilyHouseQuests = {
    get world(): never { return unexpected(); },
    quests: [],
    get ink(): never { return unexpected(); },
    get inkCoverage(): never { return unexpected(); },
    cues: { boy: {}, girl: {} },
    get houseTurns(): never { return unexpected(); },
  };
  const services = {
    ...required,
    progressBackup: {
      makeFile: unexpected, inspect: unexpected, restore: unexpected, eraseAll: unexpected,
    },
    backupFileSaver: { save: unexpected },
    webPageFetcher: { fetch: unexpected },
    progressStores: {
      forLanguage: unexpected,
      languagesWithProgress: [],
      hasProgress: unexpected,
      currentLanguageCode: required.language.code,
      streak: 0,
      minutes: 0,
      minutesOn: unexpected,
      changes: { subscribe: unexpected },
    },
    storageSpace: vi.fn(() => ({ read: unexpected, write: unexpected })),
    nativeHttpGet: unexpected,
    credentials: { get: unexpected, set: unexpected, delete: unexpected },
    microphone: { start: unexpected },
    townPack: {
      language: required.language,
      layout: { nodes: [], streets: [], buildings: [] },
      items: {},
      rooms: {},
      npcs: {},
      dialogueRules: [],
      countWords: {},
      digitWords: {},
      signs: {},
      recordedClipIds: new Set<string>(),
      houseTurns: null,
      packCode: required.language.code,
      extendsPackCode: null,
      inheritanceChain: [required.language.code],
      audioManifest: {},
      audioReport: { total: 0, recorded: 0, skippedIds: [] },
      castVoices: null,
    },
    familyHouseQuests,
    intents: { take: unexpected },
  } satisfies CoquiServices;
  return services;
}

it("exposes injected optional services by identity without initializing or disposing them", () => {
  const defaults = fakeAppServices();
  const stop = vi.fn();
  const intent: AppIntent = { action: "send", data: null, type: "text/plain", text: "example" };
  const take = vi.fn<IntentInbox["take"]>((listener) => {
    listener(intent);
    return stop;
  });
  const close = vi.fn();
  const dispose = vi.fn();
  const intents = { take, close };
  const progressStores = { ...defaults.progressStores, dispose };
  const services = { ...defaults, intents, progressStores };

  function Wrapper({ children }: PropsWithChildren) {
    return <CoquiProvider services={services}>{children}</CoquiProvider>;
  }

  const provider = render(<Wrapper />);
  expect(services.storageSpace).not.toHaveBeenCalled();
  provider.unmount();

  const { result, unmount } = renderHook(useOptionalServices, { wrapper: Wrapper });
  expect(result.current.progressBackup).toBe(services.progressBackup);
  expect(result.current.backupFileSaver).toBe(services.backupFileSaver);
  expect(result.current.webPageFetcher).toBe(services.webPageFetcher);
  expect(result.current.progressStores).toBe(services.progressStores);
  expect(result.current.nativeHttpGet).toBe(services.nativeHttpGet);
  expect(result.current.credentials).toBe(services.credentials);
  expect(result.current.microphone).toBe(services.microphone);
  expect(result.current.townPack).toBe(services.townPack);
  expect(result.current.familyHouseQuests).toBe(services.familyHouseQuests);
  expect(result.current.intents).toBe(services.intents);
  expect(services.storageSpace).toHaveBeenCalledExactlyOnceWith("library");
  expect(result.current.storageSpace).toBe(services.storageSpace.mock.results[0]?.value);
  expect(take).not.toHaveBeenCalled();

  const receive = vi.fn();
  expect(result.current.intents?.take(receive)).toBe(stop);
  expect(receive).toHaveBeenCalledExactlyOnceWith(intent);
  unmount();
  expect(stop).not.toHaveBeenCalled();
  expect(close).not.toHaveBeenCalled();
  expect(dispose).not.toHaveBeenCalled();
});

it.each([
  ["ProgressBackup", useProgressBackup],
  ["BackupFileSaver", useBackupFileSaver],
  ["WebPageFetcher", useWebPageFetcher],
  ["ProgressStores", useProgressStores],
  ["StorageSpace", () => useStorageSpace("library")],
  ["NativeHttpGet", useNativeHttpGet],
  ["Credentials", useCredentials],
  ["Microphone", useMicrophone],
  ["TownPack", useTownPack],
  ["FamilyHouseQuests", useFamilyHouseQuests],
  ["Intents", useIntents],
] as const)("requires a provider for %s", (name, useService) => {
  expect(() => renderHook(() => { useService(); }))
    .toThrow(`use${name} requires a CoquiProvider with ${name}.`);
});

it("returns undefined for omissions in a provider, including inside an outer provider", () => {
  const outer = fakeAppServices();
  const inner = fakeServices();

  function Wrapper({ children }: PropsWithChildren) {
    return (
      <CoquiProvider services={outer}>
        <CoquiProvider services={inner}>{children}</CoquiProvider>
      </CoquiProvider>
    );
  }

  const { result } = renderHook(useOptionalServices, { wrapper: Wrapper });
  expect(result.current).toEqual({
    progressBackup: undefined,
    backupFileSaver: undefined,
    webPageFetcher: undefined,
    progressStores: undefined,
    storageSpace: undefined,
    nativeHttpGet: undefined,
    credentials: undefined,
    microphone: undefined,
    townPack: undefined,
    familyHouseQuests: undefined,
    intents: undefined,
  });
  expect(outer.storageSpace).not.toHaveBeenCalled();
});

it("memoizes scoped storage by resolver and name and keeps feature spaces isolated", async () => {
  const readStore = vi.fn<(store: KeyValueStore | undefined) => void>();
  const values = new Map<string, string>();
  const storageSpace = vi.fn((name: string): KeyValueStore => ({
    read: (key) => values.get(`${name}:${key}`) ?? null,
    write: (key, value) => {
      values.set(`${name}:${key}`, value);
      return Promise.resolve();
    },
  }));
  const services = fakeServices({ storageSpace });
  const newStore = { read: unexpected, write: unexpected };
  const newResolver = vi.fn(() => newStore);

  function Reader({ name }: { name: string }) {
    readStore(useStorageSpace(name));
    return null;
  }

  const view = render(
    <CoquiProvider services={services}><Reader name="library" /></CoquiProvider>,
  );
  const library = readStore.mock.lastCall?.[0];
  expect(storageSpace).toHaveBeenCalledExactlyOnceWith("library");
  expect(library).toBe(storageSpace.mock.results[0]?.value);
  await library?.write("setting", "library");

  view.rerender(
    <CoquiProvider services={{ ...services }}><Reader name="library" /></CoquiProvider>,
  );
  expect(storageSpace).toHaveBeenCalledTimes(1);
  expect(readStore).toHaveBeenLastCalledWith(library);

  view.rerender(
    <CoquiProvider services={services}><Reader name="speaking" /></CoquiProvider>,
  );
  const speaking = readStore.mock.lastCall?.[0];
  expect(storageSpace).toHaveBeenCalledTimes(2);
  expect(storageSpace).toHaveBeenLastCalledWith("speaking");
  expect(speaking).toBe(storageSpace.mock.results[1]?.value);
  expect(speaking?.read("setting")).toBeNull();
  await speaking?.write("setting", "speaking");
  expect(library?.read("setting")).toBe("library");
  expect(speaking?.read("setting")).toBe("speaking");

  view.rerender(
    <CoquiProvider services={{ ...services, storageSpace: newResolver }}>
      <Reader name="speaking" />
    </CoquiProvider>,
  );
  expect(newResolver).toHaveBeenCalledExactlyOnceWith("speaking");
  expect(readStore).toHaveBeenLastCalledWith(newStore);
});

it("updates only consumers of the changed optional service", () => {
  const services = fakeAppServices();
  const backupRender = vi.fn();
  const micRender = vi.fn();
  const Backup = memo(function Backup() {
    backupRender(useProgressBackup());
    return null;
  });
  const Mic = memo(function Mic() {
    micRender(useMicrophone());
    return null;
  });
  const view = render(
    <CoquiProvider services={services}><Backup /><Mic /></CoquiProvider>,
  );

  const progressBackup = { ...services.progressBackup };
  view.rerender(
    <CoquiProvider services={{ ...services, progressBackup }}><Backup /><Mic /></CoquiProvider>,
  );
  expect(backupRender).toHaveBeenCalledTimes(2);
  expect(backupRender).toHaveBeenLastCalledWith(progressBackup);
  expect(micRender).toHaveBeenCalledExactlyOnceWith(services.microphone);
});
