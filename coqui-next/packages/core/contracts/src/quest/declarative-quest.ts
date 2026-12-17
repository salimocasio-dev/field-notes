// Quest Factory: the declarative quest shape that a model drafts and the engine runs.
// Bounds and cross-field rules are enforced locally with safeParse; they are not on the wire.
import { z } from 'zod';
import { WorldIdFormatSchema } from './ids';
import type { WorldIdSchemas } from './world-manifest';

// What happens to the active step when the player leaves its room mid-step. This list is the
// planner's choice; the Reverse-BFS solver (QF06) decides whether a given quest is safe.
export const QUEST_EXIT_ROOM_BEHAVIORS = ['keepActive', 'resetStep', 'abandonQuest'] as const;
export type QuestExitRoomBehavior = (typeof QUEST_EXIT_ROOM_BEHAVIORS)[number];

export const QUEST_TRIGGER_KINDS = ['tap', 'talkTo', 'giveProp', 'useDoor', 'enterRoom'] as const;
export type QuestTriggerKind = (typeof QUEST_TRIGGER_KINDS)[number];

export const QUEST_CONDITION_KINDS = [
  'questCompleted',
  'flag',
  'holdingProp',
  'doorUnlocked',
] as const;
export type QuestConditionKind = (typeof QUEST_CONDITION_KINDS)[number];

export const QUEST_EFFECT_KINDS = [
  'setFlag',
  'giveProp',
  'takeProp',
  'unlockDoor',
  'lockDoor',
  'teachVocab',
] as const;
export type QuestEffectKind = (typeof QUEST_EFFECT_KINDS)[number];

export const HUD_PROMPT_MAX_LENGTH = 80;
// Short exchanges of 2 to 6 lines stay in the quest; longer ones go to Ink (doc 43 section 3).
export const QUEST_LINES_MAX_PER_STEP = 6;
export const QUEST_LINE_TEXT_MAX_LENGTH = 200;
export const QUEST_STEPS_MAX = 32;

export function createDeclarativeQuestSchema<I extends WorldIdSchemas>(worldIds: I) {
  // Property access on a type parameter resolves to its constraint; the annotations keep the
  // literal ids of an as-const manifest.
  const ids: Pick<I, keyof WorldIdSchemas> = worldIds;
  const TriggerSchema = z.discriminatedUnion('kind', [
    z.strictObject({ kind: z.literal('tap'), entityId: ids.EntityIdSchema }),
    z.strictObject({ kind: z.literal('talkTo'), npcId: ids.NpcIdSchema }),
    z.strictObject({
      kind: z.literal('giveProp'),
      propId: ids.PropIdSchema,
      npcId: ids.NpcIdSchema,
    }),
    z.strictObject({ kind: z.literal('useDoor'), doorId: ids.DoorIdSchema }),
    z.strictObject({ kind: z.literal('enterRoom'), roomId: ids.RoomIdSchema }),
  ]);
  const ConditionSchema = z.discriminatedUnion('kind', [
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
  ]);
  const EffectSchema = z.discriminatedUnion('kind', [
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
  ]);
  const LineSchema = z.strictObject({
    // null means the learner speaks.
    speakerId: ids.NpcIdSchema.nullable(),
    text: z.string().min(1).max(QUEST_LINE_TEXT_MAX_LENGTH),
    // null means not recorded yet (QF03 reports it).
    audioClipId: ids.AudioClipIdSchema.nullable(),
    vocabIds: z.array(ids.VocabIdSchema),
  });
  const StepSchema = z.strictObject({
    stepId: WorldIdFormatSchema,
    hudPrompt: z.string().min(1).max(HUD_PROMPT_MAX_LENGTH),
    targetRoomId: ids.RoomIdSchema,
    targetEntityId: ids.EntityIdSchema,
    preconditions: z.array(ConditionSchema),
    trigger: TriggerSchema,
    effects: z.array(EffectSchema),
    onExitRoomBehavior: z.enum(QUEST_EXIT_ROOM_BEHAVIORS),
    lines: z.array(LineSchema),
  });
  return z
    .strictObject({
      questId: WorldIdFormatSchema,
      startRoomId: ids.RoomIdSchema,
      // Other questIds that must be completed first.
      prerequisites: z.array(WorldIdFormatSchema),
      steps: z.array(StepSchema),
    })
    .superRefine((quest, ctx) => {
      checkQuestRules(quest as QuestRuleView, ctx);
    });
}

// The fields the local rules read. The schema is generic over the manifest, so its output type
// is deferred inside the factory; the rules take this plain view of it.
interface QuestRuleView {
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
      readonly npcId?: string;
      readonly doorId?: string;
      readonly roomId?: string;
    };
  }[];
}

function checkQuestRules(quest: QuestRuleView, ctx: z.RefinementCtx): void {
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
    }
  });
  const seenPrerequisites = new Set<string>();
  quest.prerequisites.forEach((id, index) => {
    if (id === quest.questId) fail(['prerequisites', index], 'a quest cannot require itself');
    if (seenPrerequisites.has(id)) fail(['prerequisites', index], `duplicate prerequisite "${id}"`);
    seenPrerequisites.add(id);
  });
}

export type DeclarativeQuestSchema<I extends WorldIdSchemas = WorldIdSchemas> = ReturnType<
  typeof createDeclarativeQuestSchema<I>
>;
export type DeclarativeQuest<I extends WorldIdSchemas = WorldIdSchemas> = z.infer<
  DeclarativeQuestSchema<I>
>;
export type QuestStep<I extends WorldIdSchemas = WorldIdSchemas> =
  DeclarativeQuest<I>['steps'][number];
export type QuestTrigger<I extends WorldIdSchemas = WorldIdSchemas> = QuestStep<I>['trigger'];
export type QuestCondition<I extends WorldIdSchemas = WorldIdSchemas> =
  QuestStep<I>['preconditions'][number];
export type QuestEffect<I extends WorldIdSchemas = WorldIdSchemas> =
  QuestStep<I>['effects'][number];
export type QuestLine<I extends WorldIdSchemas = WorldIdSchemas> = QuestStep<I>['lines'][number];
