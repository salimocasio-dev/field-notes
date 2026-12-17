import { EMPTY_VIDEO_SHELF_DATA, UNAVAILABLE_CALL_SESSION } from "@coqui/contracts";
import {
  CoquiProvider,
  type CaptionClient,
  type CoquiServices,
  type IsolatedYouTubeWebViewBridge,
  useCallSession,
  useCaptionClient,
  useFilePicker,
  useIsolatedYouTubeBridge,
  useVideoShelf,
} from "@coqui/wiring";
import { render, renderHook } from "@testing-library/react";
import { memo, type PropsWithChildren } from "react";
import { assert, expect, it, vi } from "vitest";
import { fakeServices, unexpected } from "./fakes.ts";

function fakeMediaServices() {
  return {
    videoShelf: { shelf: EMPTY_VIDEO_SHELF_DATA, changes: { subscribe: unexpected } },
    callSession: {
      available: true,
      start: unexpected,
      events: { subscribe: unexpected },
      send: unexpected,
      setVolume: unexpected,
      inputVolume: unexpected,
      outputVolume: unexpected,
      end: unexpected,
    },
    filePicker: { pick: unexpected },
    captionClient: { enabled: true, fetchCaptions: unexpected } satisfies CaptionClient,
    isolatedYouTubeBridge: {
      isAvailable: unexpected,
      mount: unexpected,
      updateBounds: unexpected,
      play: unexpected,
      pause: unexpected,
      seekTo: unexpected,
      setRate: unexpected,
      loadVideo: unexpected,
      getCurrentTime: unexpected,
      destroy: unexpected,
      addListener: unexpected,
    } satisfies IsolatedYouTubeWebViewBridge,
  } satisfies Partial<CoquiServices>;
}

function useMediaServices() {
  return {
    videoShelf: useVideoShelf(),
    callSession: useCallSession(),
    filePicker: useFilePicker(),
    captionClient: useCaptionClient(),
    isolatedYouTubeBridge: useIsolatedYouTubeBridge(),
  };
}

const omittedServices = {
  videoShelf: null,
  callSession: UNAVAILABLE_CALL_SESSION,
  filePicker: undefined,
  captionClient: undefined,
  isolatedYouTubeBridge: undefined,
};

function expectServiceIdentities(
  actual: ReturnType<typeof useMediaServices>,
  expected: ReturnType<typeof useMediaServices>,
) {
  expect(actual.videoShelf).toBe(expected.videoShelf);
  expect(actual.callSession).toBe(expected.callSession);
  expect(actual.filePicker).toBe(expected.filePicker);
  expect(actual.captionClient).toBe(expected.captionClient);
  expect(actual.isolatedYouTubeBridge).toBe(expected.isolatedYouTubeBridge);
}

it("passes each supplied media service through by identity", () => {
  const media = fakeMediaServices();
  const services = fakeServices(media);
  function Wrapper({ children }: PropsWithChildren) {
    return <CoquiProvider services={services}>{children}</CoquiProvider>;
  }

  const { result } = renderHook(useMediaServices, { wrapper: Wrapper });
  expectServiceIdentities(result.current, media);
});

it("returns the documented defaults when the provider omits the media services", () => {
  const services = fakeServices();
  function Wrapper({ children }: PropsWithChildren) {
    return <CoquiProvider services={services}>{children}</CoquiProvider>;
  }

  const { result } = renderHook(useMediaServices, { wrapper: Wrapper });
  expectServiceIdentities(result.current, omittedServices);
});

it("masks outer media services when the inner provider omits them", () => {
  const outer = fakeServices(fakeMediaServices());
  const { filePicker } = fakeMediaServices();
  const inner = fakeServices({ filePicker });
  function Wrapper({ children }: PropsWithChildren) {
    return (
      <CoquiProvider services={outer}>
        <CoquiProvider services={inner}>{children}</CoquiProvider>
      </CoquiProvider>
    );
  }

  const { result } = renderHook(useMediaServices, { wrapper: Wrapper });
  expectServiceIdentities(result.current, { ...omittedServices, filePicker });
});

it.each([
  ["VideoShelf", useVideoShelf],
  ["CallSession", useCallSession],
  ["FilePicker", useFilePicker],
  ["CaptionClient", useCaptionClient],
  ["IsolatedYouTubeBridge", useIsolatedYouTubeBridge],
] as const)("requires a provider for use%s", (name, hook) => {
  expect(() => renderHook(() => hook())).toThrow(`use${name} requires a CoquiProvider with ${name}.`);
});

it("updates media consumers when services are replaced or removed", () => {
  const required = fakeServices();
  const original = fakeMediaServices();
  const replacement = fakeMediaServices();
  const read = vi.fn<(services: ReturnType<typeof useMediaServices>) => void>();
  const Reader = memo(function Reader() {
    read(useMediaServices());
    return null;
  });
  const view = render(<CoquiProvider services={{ ...required, ...original }}><Reader /></CoquiProvider>);

  view.rerender(<CoquiProvider services={{ ...required, ...replacement }}><Reader /></CoquiProvider>);
  const replaced = read.mock.lastCall?.[0];
  assert(replaced);
  expectServiceIdentities(replaced, replacement);

  view.rerender(<CoquiProvider services={required}><Reader /></CoquiProvider>);
  const removed = read.mock.lastCall?.[0];
  assert(removed);
  expectServiceIdentities(removed, omittedServices);
});

it("keeps a consumer of an unchanged media service from rerendering", () => {
  const services = fakeServices(fakeMediaServices());
  const readCall = vi.fn();
  const readCaption = vi.fn();
  const CallReader = memo(function CallReader() {
    readCall(useCallSession());
    return null;
  });
  const CaptionReader = memo(function CaptionReader() {
    readCaption(useCaptionClient());
    return null;
  });
  const view = render(<CoquiProvider services={services}><CallReader /><CaptionReader /></CoquiProvider>);
  const { captionClient } = fakeMediaServices();

  view.rerender(
    <CoquiProvider services={{ ...services, captionClient }}>
      <CallReader /><CaptionReader />
    </CoquiProvider>,
  );
  expect(readCall).toHaveBeenCalledExactlyOnceWith(services.callSession);
  expect(readCaption).toHaveBeenCalledTimes(2);
  expect(readCaption).toHaveBeenLastCalledWith(captionClient);
});
