// Quest Factory: the declarative quest shape that a model drafts and the engine runs.
// Bounds and cross-field rules are enforced locally with safeParse; they are not on the wire.
import { z } from 'zod';
import { WorldIdFormatSchema } from './ids';
import {
  HUD_PROMPT_MAX_LENGTH,
  QUEST_LINES_MAX_PER_STEP,
  QUEST_LINE_TEXT_MAX_LENGTH,
  QUEST_STEPS_MAX,
  checkQuestRules,
  createCoreConditionOptions,
  createCoreEffectOptions,
  createCoreTriggerOptions,
  createQuestLineSchema,
  type QuestRuleView,
} from './quest-parts';
import type { WorldIdSchemas } from './world-manifest';

export {
  HUD_PROMPT_MAX_LENGTH,
  QUEST_LINES_MAX_PER_STEP,
  QUEST_LINE_TEXT_MAX_LENGTH,
  QUEST_STEPS_MAX,
};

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

export function createDeclarativeQuestSchema<I extends WorldIdSchemas>(worldIds: I) {
  // Property access on a type parameter resolves to its constraint; the annotations keep the
  // literal ids of an as-const manifest.
  const ids: Pick<I, keyof WorldIdSchemas> = worldIds;
  const TriggerSchema = z.discriminatedUnion('kind', createCoreTriggerOptions(ids));
  const ConditionSchema = z.discriminatedUnion('kind', createCoreConditionOptions(ids));
  const EffectSchema = z.discriminatedUnion('kind', createCoreEffectOptions(ids));
  const LineSchema = createQuestLineSchema(ids);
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
