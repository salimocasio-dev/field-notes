import * as THREE from 'three';
import type { QuestQaCheckpoint, QuestSession } from '@coqui/testing';
import type { ThreeTownStage } from '@coqui/town-stage';
import { RESOURCE_SWAP_COUNT } from './cases.ts';
import { center, requireValue } from './fixture.ts';
import type { RenderObserver } from './observe.ts';
import {
  auditBeaconAlignment, auditRaycastHitbox, auditRenderHealth, auditSpatialLayout, beaconDiamond, readFrame,
  type FrameEvidence, type SwapSample,
} from './quest-audits.ts';
import { stepKey, type VisualQuest } from './quest-fixture.ts';
import { questOverlay } from './quest-view.ts';

type Step = NonNullable<QuestQaCheckpoint['step']>;
type Present = (id: string, position: QuestQaCheckpoint['pose']['position'], heading: number, highlight: string | null) => void;
type Fault = 'occlusion' | 'beacon' | 'blank' | 'budget' | 'leak';
export type QuestControl =
  | { kind: 'arrive' | 'focus' | 'overhead' | 'dialogue' | 'frame' | 'clear' | 'sample' }
  | { kind: 'fault'; fault: Fault };

function frozen<T>(value: T): T {
  if (value !== null && typeof value === 'object') {
    for (const child of Object.values(value)) frozen(child);
    Object.freeze(value);
  }
  return value;
}

function stepFromSession(session: QuestSession, quest: VisualQuest): Step {
  const { step } = session.checkpoint();
  if (!step) throw new Error('Checkpoint has no quest step');
  const objective = session.view().objectives.find(({ questId, stepId }) =>
    questId === step.questId && stepId === step.stepId);
  const rule = objective?.kind === 'step' ? objective : quest.steps.get(stepKey(step.questId, step.stepId));
  const activeHere = objective?.kind === 'step' ||
    (objective?.kind === 'dialogue' && objective.canAdvance && objective.roomId === step.targetRoomId);
  if (!activeHere || rule?.targetRoomId !== step.targetRoomId ||
      rule.targetEntityId !== step.targetEntityId || rule.hudPrompt !== step.hudPrompt ||
      step.targetRoomId !== session.pose.roomId) throw new Error('Checkpoint does not match an active quest step in this room');
  return step;
}

export function installQuestQa(stage: ThreeTownStage, render: RenderObserver, quest: VisualQuest, present: Present) {
  const overlay = questOverlay();
  let session: QuestSession | null = null;
  let current: Step | null = null;
  let debug: ReturnType<typeof overlay.overhead> | null = null;
  let frame: FrameEvidence | null = null;
  let swapSamples: SwapSample[] = [];
  let fault: Fault | null = null;
  let undoFault: (() => void) | null = null;
  let lastTap: string | null = null;
  const active = () => requireValue(session, 'quest session');
  const step = () => requireValue(current, 'quest step');
  const descriptor = () => requireValue(quest.scenes[active().pose.roomId], 'quest room');
  const mesh = () => requireValue(quest.meshes.get(active().pose.roomId), 'quest navmesh');
  const shownDialogue = () => active().view().objectives.find(({ kind }) => kind === 'dialogue');

  function showDialogue() {
    const dialogue = shownDialogue();
    if (dialogue?.kind === 'dialogue' && dialogue.canAdvance) overlay.dialogue(dialogue.line, quest.glossary);
  }

  function showArrival() {
    const spawn = active().view().spawn;
    overlay.clear();
    render.cameraOverride = null;
    debug = null;
    present(active().pose.roomId, spawn.position, spawn.facingYawRadians - Math.PI / 2, null);
  }

  function showObjective(focus: boolean) {
    const { roomId, position, facingYawRadians } = active().pose;
    const prop = requireValue(descriptor().props.find(({ id }) => id === step().targetEntityId), 'objective prop');
    const id = prop.touchAreaId ?? prop.id;
    overlay.hud(step().hudPrompt);
    render.cameraOverride = null;
    debug = null;
    present(roomId, position, facingYawRadians - Math.PI / 2, id);
    if (focus) stage.send({ type: 'focusCamera', target: { kind: 'item', id }, requestId: 'qa-focus-objective' });
  }

  stage.subscribe((event) => {
    if (!current || !session || event.type !== 'tap' || event.target.kind !== 'item') return;
    const { id } = event.target;
    const objective = session.view().objectives.find(({ questId, stepId }) =>
      questId === current?.questId && stepId === current.stepId);
    if (objective?.kind !== 'step' || objective.trigger.kind !== 'tap') return;
    const prop = descriptor().props.find((candidate) => candidate.id === objective.targetEntityId);
    if (!prop || id !== (prop.touchAreaId ?? prop.id)) return;
    lastTap = id;
    session.send({ type: 'tap', entityId: objective.trigger.entityId });
    showDialogue();
  });

  function teleport(serialized: string) {
    const restored = quest.harness.createSession(serialized);
    const restoredStep = stepFromSession(restored, quest);
    session = restored;
    current = restoredStep;
    lastTap = null;
    frame = null;
    showObjective(false);
    showDialogue();
    return inspect();
  }

  function inspect() {
    const restored = { ...active().checkpoint(), step: step() };
    const trial = quest.harness.createSession(JSON.stringify(restored));
    trial.send({ type: 'drawRandom' });
    return frozen(structuredClone({
      checkpoint: restored, objectives: active().view().objectives, nextRandom: trial.snapshot().context.random,
      player: { position: render.playerPosition(), yaw: render.playerRoot()?.rotation.y ?? null },
      debug, lastTap, browserTimeMs: Date.now(), frames: render.frames,
    }));
  }

  const api = Object.freeze({
    teleport,
    inspect,
    auditRaycastHitbox: (id: string) => {
      const prop = descriptor().props.find((candidate) => candidate.id === id && candidate.interactive);
      return frozen({ ...auditRaycastHitbox(stage, render, prop?.touchAreaId ?? id), entityId: id });
    },
    auditSpatialLayout: () => frozen(structuredClone(auditSpatialLayout(descriptor(), mesh(), active().pose.position))),
    auditBeaconAlignment: () => frozen(auditBeaconAlignment(render, descriptor(), step().targetEntityId)),
    auditRenderHealth: () => frozen(auditRenderHealth(frame, [...swapSamples])),
  });
  Object.defineProperty(window, '__GAME_QA__', { value: api });

  function plant(kind: Fault) {
    if (fault) throw new Error('Clear the existing quest fault first');
    fault = kind;
    if (kind === 'blank') return;
    if (kind === 'beacon') {
      const diamond = requireValue(beaconDiamond(render), 'beacon to drift');
      render.beforeFrame = () => { diamond.position.x += 0.5; };
      undoFault = () => { render.beforeFrame = null; };
      return;
    }
    const scene = requireValue(render.scene, 'drawn room');
    const camera = requireValue(render.camera, 'drawn camera');
    const group = new THREE.Group();
    const geometry = new THREE.PlaneGeometry(2, 2);
    const material = new THREE.MeshBasicMaterial({ color: 0x792b26, side: THREE.DoubleSide });
    const spec = requireValue(descriptor().props.find(({ id }) => id === step().targetEntityId), 'fault prop');
    const target = center(spec.hitBox);
    group.position.copy(camera.position).lerp(new THREE.Vector3(target.x, target.y, target.z), 0.6);
    group.quaternion.copy(camera.quaternion);
    const count = kind === 'budget' ? 61 : 1;
    for (let index = 0; index < count; index += 1) {
      const mesh = new THREE.Mesh(geometry, material);
      mesh.frustumCulled = false;
      group.add(mesh);
    }
    scene.add(group);
    undoFault = () => {
      scene.remove(group);
      geometry.dispose();
      material.dispose();
    };
  }

  function sampleSwap() {
    const stats = stage.getStats();
    const sample = {
      roomId: requireValue(stats.currentSceneId, 'room swap scene'), serial: stats.roomSwitches,
      geometries: stats.geometries, textures: stats.textures,
    };
    if (fault === 'leak') {
      const previous = requireValue(swapSamples.at(-1), 'clean final swap');
      if (previous.serial !== sample.serial || previous.roomId !== sample.roomId) throw new Error('Leak control changed rooms');
      swapSamples = [...swapSamples.slice(0, -1), sample];
    } else {
      if (swapSamples.length >= RESOURCE_SWAP_COUNT + 2) throw new Error('Too many samples for the room swap audit');
      swapSamples.push(sample);
    }
  }

  function control(command: QuestControl) {
    switch (command.kind) {
      case 'arrive': showArrival(); break;
      case 'focus': showObjective(true); break;
      case 'overhead': debug = overlay.overhead(descriptor(), mesh(), render); break;
      case 'dialogue': showDialogue(); break;
      case 'frame':
        frame = null;
        render.afterFrame = (renderer) => {
          // Read before the WebGL drawing buffer can be invalidated by compositing.
          if (fault === 'blank') {
            const previous = renderer.getClearColor(new THREE.Color());
            const alpha = renderer.getClearAlpha();
            renderer.setClearColor(0, 1);
            renderer.clear(true, false, false);
            renderer.setClearColor(previous, alpha);
          }
          frame = readFrame(renderer);
          render.afterFrame = null;
        };
        break;
      case 'fault': plant(command.fault); break;
      case 'clear':
        undoFault?.();
        undoFault = null;
        fault = null;
        break;
      case 'sample': sampleSwap(); break;
    }
  }
  return { api, control };
}

declare global {
  interface Window {
    readonly __GAME_QA__?: ReturnType<typeof installQuestQa>['api'];
  }
}
