import type { TownStageEvent, TownStageSnapshot } from '@coqui/contracts';
import type * as THREE from 'three';
import type { ThreeTownStageFactoryConfig, StageSceneDescriptor } from '../src/index.ts';
import { ThreeTownStage } from '../src/index.ts';
import {
  createMockRendererHandle,
  DEFAULT_VIEWPORT,
  flushMicrotasks,
  makeTestSceneDescriptor,
  makeTestSnapshot,
  type MockRendererHandle,
} from './helpers.ts';

export interface LivingHarness {
  readonly stage: ThreeTownStage;
  readonly mock: MockRendererHandle;
  readonly events: TownStageEvent[];
  /** Steps `count` frames of `dtMs` each. */
  readonly step: (dtMs: number, count?: number) => void;
  /** Events of a request, in order. */
  readonly repliesFor: (requestId: string) => TownStageEvent[];
  readonly internals: LivingInternals;
}

export interface TestActor {
  readonly id: string;
  yaw: number;
  readonly position: { x: number; y: number; z: number };
  readonly walkSpeed: number;
  readonly rig: {
    readonly root: { readonly rotation: { readonly y: number } };
    headLookYaw: number;
    readonly headBone: { readonly quaternion: { readonly x: number; readonly y: number; readonly z: number; readonly w: number } } | null;
    idleSwayWeight?: number;
  };
  readonly pendingTurn: unknown;
  readonly footstepTimer: number;
}

export interface LivingInternals {
  readonly actors: ReadonlyMap<string, TestActor>;
  readonly living: {
    propVisualsDebug(): {
      readonly activeIds: readonly string[];
      readonly visualKinds: Readonly<Record<string, string>>;
      readonly glowDiscs: number;
      readonly noteMeshes: number;
      readonly extraDrawCalls: number;
      readonly liveResources: number;
    } | null;
  };
  readonly builtScene: { readonly group: THREE.Group; readonly propsById: ReadonlyMap<string, { readonly group: THREE.Object3D }> } | null;
  readonly navController: unknown;
  readonly snapshot: TownStageSnapshot;
}

export async function makeLivingHarness(options: {
  readonly snapshot?: Partial<TownStageSnapshot>;
  readonly descriptor?: (id: string) => StageSceneDescriptor | null;
  readonly config?: ThreeTownStageFactoryConfig;
} = {}): Promise<LivingHarness> {
  const mock = createMockRendererHandle();
  const stage = new ThreeTownStage(
    document.createElement('div'),
    {
      initial: makeTestSnapshot(options.snapshot),
      viewport: DEFAULT_VIEWPORT,
      quality: { maxPixelRatio: 1.5, shadows: false, floatEnvironmentMaps: false },
      assets: (id) => `/${id}.glb`,
    },
    {
      texturesBaseUrl: null,
      sceneResolver: options.descriptor ?? ((id) => makeTestSceneDescriptor(id)),
      createRenderer: mock.createRenderer,
      ...options.config,
    },
  );
  const events: TownStageEvent[] = [];
  stage.subscribe((event) => { events.push(event); });
  await stage.initialize();
  await flushMicrotasks();
  let clock = 1000;
  const step = (dtMs: number, count = 1): void => {
    for (let i = 0; i < count; i += 1) {
      clock += dtMs;
      stage.stepFrameForTest(clock);
    }
  };
  return {
    stage,
    mock,
    events,
    step,
    repliesFor: (requestId) =>
      events.filter((e) => 'requestId' in e && e.requestId === requestId),
    internals: stage as unknown as LivingInternals,
  };
}
