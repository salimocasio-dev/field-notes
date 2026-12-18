// Quest Factory: building blocks shared by the core and the extended declarative quest schemas.
// Internal: not exported from the package index. One source of truth for the core variants, the
// line shape, the bounds and the cross-field rules.
import { z } from 'zod';
import { WorldIdFormatSchema } from './ids';
import type { WorldIdSchemas } from './world-manifest';

export const HUD_PROMPT_MAX_LENGTH = 80;
// Short exchanges of 2 to 6 lines stay in the quest; longer ones go to Ink (doc 43 section 3).
export const QUEST_LINES_MAX_PER_STEP = 6;
export const QUEST_LINE_TEXT_MAX_LENGTH = 200;
export const QUEST_STEPS_MAX = 32;

// Property access on a type parameter resolves to its constraint; the annotations keep the
// literal ids of an as-const manifest.
export function createQuestLineSchema<I extends WorldIdSchemas>(worldIds: I) {
  const ids: Pick<I, keyof WorldIdSchemas> = worldIds;
  return z.strictObject({
    // null means the learner speaks.
    speakerId: ids.NpcIdSchema.nullable(),
    text: z.string().min(1).max(QUEST_LINE_TEXT_MAX_LENGTH),
    // null means not recorded yet (QF03 reports it).
    audioClipId: ids.AudioClipIdSchema.nullable(),
    vocabIds: z.array(ids.VocabIdSchema),
  });
}

export function createCoreTriggerOptions<I extends WorldIdSchemas>(worldIds: I) {
  const ids: Pick<I, keyof WorldIdSchemas> = worldIds;
  return [
    z.strictObject({ kind: z.literal('tap'), entityId: ids.EntityIdSchema }),
    z.strictObject({ kind: z.literal('talkTo'), npcId: ids.NpcIdSchema }),
    z.strictObject({
      kind: z.literal('giveProp'),
      propId: ids.PropIdSchema,
      npcId: ids.NpcIdSchema,
    }),
    z.strictObject({ kind: z.literal('useDoor'), doorId: ids.DoorIdSchema }),
    z.strictObject({ kind: z.literal('enterRoom'), roomId: ids.RoomIdSchema }),
  ] as const;
}

export function createCoreConditionOptions<I extends WorldIdSchemas>(worldIds: I) {
  const ids: Pick<I, keyof WorldIdSchemas> = worldIds;
  return [
    z.strictObject({
      kind: z.literal('questCompleted'),
      questId: WorldIdFormatSchema,
    }),
    z.strictObject({
      kind: z.literal('flag'),
      flag: WorldIdFormatSchema,
      value: z.boolean(),
    }),
    z.strictObject({
      kind: z.literal('holdingProp'),
      propId: ids.PropIdSchema,
    }),
    z.strictObject({
      kind: z.literal('doorUnlocked'),
      doorId: ids.DoorIdSchema,
    }),
  ] as const;
}

export function createCoreEffectOptions<I extends WorldIdSchemas>(worldIds: I) {
  const ids: Pick<I, keyof WorldIdSchemas> = worldIds;
  return [
    z.strictObject({
      kind: z.literal('setFlag'),
      flag: WorldIdFormatSchema,
      value: z.boolean(),
    }),
    // Into the learner's hands.
    z.strictObject({ kind: z.literal('giveProp'), propId: ids.PropIdSchema }),
    z.strictObject({ kind: z.literal('takeProp'), propId: ids.PropIdSchema }),
    z.strictObject({ kind: z.literal('unlockDoor'), doorId: ids.DoorIdSchema }),
    z.strictObject({ kind: z.literal('lockDoor'), doorId: ids.DoorIdSchema }),
    z.strictObject({
      kind: z.literal('teachVocab'),
      vocabId: ids.VocabIdSchema,
    }),
  ] as const;
}

// The fields the local rules read. The schema is generic over the manifest, so its output type
// is deferred inside the factory; the rules take this plain view of it.
export interface QuestRuleView {
  readonly questId: string;
  readonly prerequisites: readonly string[];
  readonly steps: readonly {
    readonly stepId: string;
    readonly targetRoomId: string;
    readonly targetEntityId: string;
    readonly lines: readonly unknown[];
    readonly trigger: {
      readonly kind: string;
      readonly entityId?: string;
      readonly entityIds?: readonly string[];
      readonly npcId?: string;
      readonly doorId?: string;
      readonly roomId?: string;
    };
  }[];
}

export function checkQuestRules(quest: QuestRuleView, ctx: z.RefinementCtx): void {
  const fail = (path: (string | number)[], message: string): void => {
    ctx.addIssue({ code: 'custom', path, message });
  };
  if (quest.steps.length < 1 || quest.steps.length > QUEST_STEPS_MAX) {
    fail(['steps'], `needs 1 to ${String(QUEST_STEPS_MAX)} steps`);
  }
  const seenSteps = new Set<string>();
  quest.steps.forEach((step, index) => {
    if (seenSteps.has(step.stepId)) {
      fail(['steps', index, 'stepId'], `duplicate stepId "${step.stepId}"`);
    }
    seenSteps.add(step.stepId);
    if (step.lines.length > QUEST_LINES_MAX_PER_STEP) {
      fail(
        ['steps', index, 'lines'],
        `at most ${String(QUEST_LINES_MAX_PER_STEP)} lines per step; longer exchanges go to Ink`,
      );
    }
    // The HUD points at the target, so the trigger must advance the step on that target.
    const trigger = step.trigger;
    const mismatch = (field: string): void => {
      fail(
        ['steps', index, 'trigger', field],
        `must equal the step's ${field === 'roomId' ? 'targetRoomId' : 'targetEntityId'}`,
      );
    };
    if (trigger.kind === 'tap' && trigger.entityId !== step.targetEntityId) {
      mismatch('entityId');
    } else if (trigger.kind === 'talkTo' && trigger.npcId !== step.targetEntityId) {
      mismatch('npcId');
    } else if (trigger.kind === 'giveProp' && trigger.npcId !== step.targetEntityId) {
      mismatch('npcId');
    } else if (trigger.kind === 'useDoor' && trigger.doorId !== step.targetEntityId) {
      mismatch('doorId');
    } else if (trigger.kind === 'enterRoom' && trigger.roomId !== step.targetRoomId) {
      mismatch('roomId');
    } else if (trigger.kind === 'tapAny' && !trigger.entityIds?.includes(step.targetEntityId)) {
      fail(['steps', index, 'trigger', 'entityIds'], "must include the step's targetEntityId");
    } else if (trigger.kind === 'sleep' && trigger.entityId !== step.targetEntityId) {
      mismatch('entityId');
    }
  });
  const seenPrerequisites = new Set<string>();
  quest.prerequisites.forEach((id, index) => {
    if (id === quest.questId) fail(['prerequisites', index], 'a quest cannot require itself');
    if (seenPrerequisites.has(id)) fail(['prerequisites', index], `duplicate prerequisite "${id}"`);
    seenPrerequisites.add(id);
  });
}
