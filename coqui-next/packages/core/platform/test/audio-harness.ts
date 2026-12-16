// A coordinator wired to the fakes, as the phone app would wire the real things.
import { createAudioCoordinator, type AudioCoordinatorOptions } from '../src/index';
import {
  BASE,
  clip,
  FakeGraph,
  FakeLifecycle,
  FakeMediaDevices,
  FakePermissions,
  FakeSessionPlugin,
  FakeSpeechPlugin,
  FakeVoicePlugin,
} from './audio-fakes';

export function harness(overrides: Partial<AudioCoordinatorOptions> = {}) {
  const permissions = new FakePermissions();
  const graph = new FakeGraph();
  const speech = new FakeSpeechPlugin(permissions);
  const voice = new FakeVoicePlugin();
  const session = new FakeSessionPlugin();
  const media = new FakeMediaDevices(permissions);
  const lifecycle = new FakeLifecycle();
  const fetched: string[] = [];
  const coordinator = createAudioCoordinator({
    base: BASE,
    native: true,
    clipInfo: (id) => (id.startsWith('c') ? clip(id) : null),
    makeGraph: () => graph,
    speechPlugin: speech,
    voicePlugin: voice,
    sessionPlugin: session,
    mediaDevices: media,
    lifecycle,
    nowMs: () => Date.now(),
    fetchBytes: (url) => {
      fetched.push(url);
      return Promise.resolve(new Uint8Array([1]));
    },
    ...overrides,
  });
  return { coordinator, permissions, graph, speech, voice, session, media, lifecycle, fetched };
}
