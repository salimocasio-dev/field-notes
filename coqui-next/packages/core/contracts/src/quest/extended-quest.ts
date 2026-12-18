// Quest Factory: the extended declarative quest, for authored packs (Family House Q0 to Q15).
// It is a strict superset of the core declarative quest: every core quest parses under it. It has
// optional authoring fields, so it is not a wire schema as-is (toStrictWireJsonSchema refuses
// optional properties). The core schema stays the model-drafting wire schema.
import { z } from 'zod';
import {
  QUEST_CONDITION_KINDS,
  QUEST_EFFECT_KINDS,
  QUEST_EXIT_ROOM_BEHAVIORS,
  QUEST_TRIGGER_KINDS,
} from './declarative-quest';
import { WorldIdFormatSchema } from './ids';
import {
  HUD_PROMPT_MAX_LENGTH,
  QUEST_LINES_MAX_PER_STEP,
  checkQuestRules,
  createCoreConditionOptions,
  createCoreEffectOptions,
  createCoreTriggerOptions,
  createQuestLineSchema,
  type QuestRuleView,
} from './quest-parts';
import type { WorldIdSchemas } from './world-manifest';

export const QUEST_EXTENDED_TRIGGER_KINDS = [
  ...QUEST_TRIGGER_KINDS,
  'tapAny',
  'useHeld',
  'choice',
  'speech',
  'sleep',
] as const;
export type QuestExtendedTriggerKind = (typeof QUEST_EXTENDED_TRIGGER_KINDS)[number];

export const QUEST_EXTENDED_CONDITION_KINDS = [
  ...QUEST_CONDITION_KINDS,
  'stateEquals',
  'drawIn',
] as const;
export type QuestExtendedConditionKind = (typeof QUEST_EXTENDED_CONDITION_KINDS)[number];

export const QUEST_EXTENDED_EFFECT_KINDS = [
  ...QUEST_EFFECT_KINDS,
  'setState',
  'proveNeed',
  'recordCheck',
  'drawVariant',
] as const;
export type QuestExtendedEffectKind = (typeof QUEST_EXTENDED_EFFECT_KINDS)[number];

export const QUEST_SPEECH_TURN_KINDS = ['tutorial', 'plain', 'elige'] as const;
export type QuestSpeechTurnKind = (typeof QUEST_SPEECH_TURN_KINDS)[number];

export const QUEST_TAP_ANY_MAX = 16;
export const QUEST_CHOICE_OPTIONS_MIN = 2;
export const QUEST_CHOICE_OPTIONS_MAX = 4;
export const QUEST_WRONG_HINTS_MAX = 8;
export const QUEST_DRAW_CHOICES_MAX = 16;
export const INK_KNOT_MAX_LENGTH = 128;
export const QUEST_INTERRUPTIBLE_AUDIO_DEFAULT = true;

export type QuestStateValue = string | number | boolean;

export function createExtendedDeclarativeQuestSchema<I extends WorldIdSchemas>(worldIds: I) {
  const ids: Pick<I, keyof WorldIdSchemas> = worldIds;
  const StateValue = z.union([WorldIdFormatSchema, z.number(), z.boolean()]);
  const Line = createQuestLineSchema(ids);

  const ExtendedCondition = z.discriminatedUnion('kind', [
    ...createCoreConditionOptions(ids),
    z.strictObject({
      kind: z.literal('stateEquals'),
      key: WorldIdFormatSchema,
      value: StateValue,
    }),
    z.strictObject({
      kind: z.literal('drawIn'),
      key: WorldIdFormatSchema,
      values: z.array(WorldIdFormatSchema),
    }),
  ]);
  const ExtendedEffect = z.discriminatedUnion('kind', [
    ...createCoreEffectOptions(ids),
    z.strictObject({
      kind: z.literal('setState'),
      key: WorldIdFormatSchema,
      value: StateValue.nullable(),
    }),
    z.strictObject({ kind: z.literal('proveNeed'), need: WorldIdFormatSchema }),
    // The checked word, a manifest vocab id.
    z.strictObject({ kind: z.literal('recordCheck'), itemId: ids.VocabIdSchema }),
    z.strictObject({
      kind: z.literal('drawVariant'),
      key: WorldIdFormatSchema,
      choices: z.array(WorldIdFormatSchema),
    }),
  ]);
  const ChoiceOption = z.strictObject({
    optionId: WorldIdFormatSchema,
    // Taps that also pick this option, e.g. tapping Abuela counts as yes.
    entityIds: z.array(ids.EntityIdSchema),
    // Effects and lines run only when this option is picked.
    effects: z.array(ExtendedEffect),
    lines: z.array(Line),
  });
  const [tapTrigger, talkToTrigger, givePropTrigger, useDoorTrigger, enterRoomTrigger] =
    createCoreTriggerOptions(ids);
  const tapAnyTrigger = z.strictObject({
    kind: z.literal('tapAny'),
    entityIds: z.array(ids.EntityIdSchema),
  });
  const ExtendedTrigger = z.discriminatedUnion('kind', [
    tapTrigger,
    talkToTrigger,
    givePropTrigger,
    useDoorTrigger,
    enterRoomTrigger,
    tapAnyTrigger,
    z.strictObject({ kind: z.literal('useHeld'), propId: ids.PropIdSchema }),
    z.strictObject({ kind: z.literal('choice'), options: z.array(ChoiceOption) }),
    z.strictObject({
      kind: z.literal('speech'),
      turnSlotId: WorldIdFormatSchema,
      turnKind: z.enum(QUEST_SPEECH_TURN_KINDS),
    }),
    z.strictObject({ kind: z.literal('sleep'), entityId: ids.EntityIdSchema }),
  ]);
  const WrongHint = z.strictObject({
    trigger: z.discriminatedUnion('kind', [
      tapTrigger,
      tapAnyTrigger,
      talkToTrigger,
      givePropTrigger,
      useDoorTrigger,
    ]),
    line: Line,
  });
  const Step = z.strictObject({
    stepId: WorldIdFormatSchema,
    hudPrompt: z.string().min(1).max(HUD_PROMPT_MAX_LENGTH),
    targetRoomId: ids.RoomIdSchema,
    targetEntityId: ids.EntityIdSchema,
    preconditions: z.array(ExtendedCondition),
    trigger: ExtendedTrigger,
    effects: z.array(ExtendedEffect),
    onExitRoomBehavior: z.enum(QUEST_EXIT_ROOM_BEHAVIORS),
    lines: z.array(Line),
    inkKnot: z
      .string()
      .min(1)
      .max(INK_KNOT_MAX_LENGTH)
      .regex(
        /^[A-Za-z_][A-Za-z0-9_]*(\.[A-Za-z_][A-Za-z0-9_]*)?$/,
        'must be an Ink knot or knot.stitch name',
      )
      .optional(),
    // The idle-timeout help beat.
    helpLine: Line.optional(),
    wrongHints: z.array(WrongHint).default(() => []),
    interruptibleAudio: z.boolean().default(QUEST_INTERRUPTIBLE_AUDIO_DEFAULT),
    // When every condition holds as the step becomes active, the step is skipped (no trigger,
    // lines or effects). This is how a choice branch or a seeded draw routes past steps in a
    // linear quest.
    skipIf: z.array(ExtendedCondition).default(() => []),
  });
  return z
    .strictObject({
      questId: WorldIdFormatSchema,
      startRoomId: ids.RoomIdSchema,
      // Other questIds that must be completed first.
      prerequisites: z.array(WorldIdFormatSchema),
      steps: z.array(Step),
    })
    .superRefine((quest, ctx) => {
      checkQuestRules(quest as QuestRuleView, ctx);
      checkExtendedQuestRules(quest, ctx);
    });
}

type Path = (string | number)[];
type RuleItem = {
  readonly kind: string;
  readonly values?: readonly string[];
  readonly choices?: readonly string[];
};
type RuleTrigger = {
  readonly kind: string;
  readonly entityId?: string;
  readonly entityIds?: readonly string[];
  readonly npcId?: string;
  readonly propId?: string;
  readonly doorId?: string;
  readonly options?: readonly {
    readonly optionId: string;
    readonly entityIds: readonly string[];
    readonly effects: readonly RuleItem[];
    readonly lines: readonly unknown[];
  }[];
};
interface ExtendedRuleView {
  readonly steps: readonly {
    readonly preconditions: readonly RuleItem[];
    readonly skipIf: readonly RuleItem[];
    readonly effects: readonly RuleItem[];
    readonly trigger: RuleTrigger;
    readonly wrongHints: readonly { readonly trigger: RuleTrigger }[];
  }[];
}

// What a trigger accepts, as comparable keys. enterRoom, useHeld and speech accept no entity.
function acceptedKeys(trigger: RuleTrigger): string[] {
  const entity = (id: string | undefined): string[] => (id === undefined ? [] : [`entity:${id}`]);
  switch (trigger.kind) {
    case 'tap':
    case 'sleep':
      return entity(trigger.entityId);
    case 'tapAny':
      return (trigger.entityIds ?? []).flatMap((id) => entity(id));
    case 'talkTo':
      return entity(trigger.npcId);
    case 'useDoor':
      return entity(trigger.doorId);
    case 'giveProp':
      return [`give:${trigger.propId ?? ''}:${trigger.npcId ?? ''}`];
    case 'choice':
      return (trigger.options ?? []).flatMap((option) =>
        option.entityIds.flatMap((id) => entity(id)),
      );
    default:
      return [];
  }
}

function checkExtendedQuestRules(quest: ExtendedRuleView, ctx: z.RefinementCtx): void {
  const fail = (path: Path, message: string): void => {
    ctx.addIssue({ code: 'custom', path, message });
  };
  // A list with a size range and no repeats; a repeat fails at the later one.
  const checkList = (list: readonly string[], path: Path, min: number, max: number): void => {
    if (list.length < min || list.length > max) {
      fail(path, `needs ${String(min)} to ${String(max)} entries`);
    }
    const seen = new Set<string>();
    list.forEach((item, index) => {
      if (seen.has(item)) fail([...path, index], `duplicate "${item}"`);
      seen.add(item);
    });
  };
  const checkDraws = (items: readonly RuleItem[], path: Path): void => {
    items.forEach((item, index) => {
      if (item.kind === 'drawIn') {
        checkList(item.values ?? [], [...path, index, 'values'], 1, QUEST_DRAW_CHOICES_MAX);
      } else if (item.kind === 'drawVariant') {
        checkList(item.choices ?? [], [...path, index, 'choices'], 2, QUEST_DRAW_CHOICES_MAX);
      }
    });
  };

  quest.steps.forEach((step, i) => {
    const at: Path = ['steps', i];
    const trigger = step.trigger;
    const triggerAt: Path = [...at, 'trigger'];
    checkDraws(step.preconditions, [...at, 'preconditions']);
    checkDraws(step.skipIf, [...at, 'skipIf']);
    checkDraws(step.effects, [...at, 'effects']);

    if (trigger.kind === 'tapAny') {
      checkList(trigger.entityIds ?? [], [...triggerAt, 'entityIds'], 1, QUEST_TAP_ANY_MAX);
    }
    if (trigger.kind === 'choice') {
      const options = trigger.options ?? [];
      if (options.length < QUEST_CHOICE_OPTIONS_MIN || options.length > QUEST_CHOICE_OPTIONS_MAX) {
        fail(
          [...triggerAt, 'options'],
          `needs ${String(QUEST_CHOICE_OPTIONS_MIN)} to ` +
            `${String(QUEST_CHOICE_OPTIONS_MAX)} options`,
        );
      }
      const seenOptions = new Set<string>();
      const seenEntities = new Set<string>();
      options.forEach((option, j) => {
        const optionAt: Path = [...triggerAt, 'options', j];
        if (seenOptions.has(option.optionId)) {
          fail([...optionAt, 'optionId'], `duplicate optionId "${option.optionId}"`);
        }
        seenOptions.add(option.optionId);
        option.entityIds.forEach((id, k) => {
          if (seenEntities.has(id)) {
            fail([...optionAt, 'entityIds', k], `"${id}" already picks another option`);
          }
          seenEntities.add(id);
        });
        if (option.lines.length > QUEST_LINES_MAX_PER_STEP) {
          fail(
            [...optionAt, 'lines'],
            `at most ${String(QUEST_LINES_MAX_PER_STEP)} lines per option`,
          );
        }
        checkDraws(option.effects, [...optionAt, 'effects']);
      });
    }

    if (step.wrongHints.length > QUEST_WRONG_HINTS_MAX) {
      fail([...at, 'wrongHints'], `at most ${String(QUEST_WRONG_HINTS_MAX)} wrong hints per step`);
    }
    const accepted = new Set(acceptedKeys(trigger));
    step.wrongHints.forEach((hint, j) => {
      if (acceptedKeys(hint.trigger).some((key) => accepted.has(key))) {
        fail([...at, 'wrongHints', j, 'trigger'], "names an entity the step's trigger accepts");
      }
    });
  });
}

export type ExtendedDeclarativeQuestSchema<I extends WorldIdSchemas = WorldIdSchemas> = ReturnType<
  typeof createExtendedDeclarativeQuestSchema<I>
>;
export type ExtendedDeclarativeQuest<I extends WorldIdSchemas = WorldIdSchemas> = z.infer<
  ExtendedDeclarativeQuestSchema<I>
>;
export type ExtendedDeclarativeQuestInput<I extends WorldIdSchemas = WorldIdSchemas> = z.input<
  ExtendedDeclarativeQuestSchema<I>
>;
export type ExtendedQuestStep<I extends WorldIdSchemas = WorldIdSchemas> =
  ExtendedDeclarativeQuest<I>['steps'][number];
export type ExtendedQuestTrigger<I extends WorldIdSchemas = WorldIdSchemas> =
  ExtendedQuestStep<I>['trigger'];
export type ExtendedQuestCondition<I extends WorldIdSchemas = WorldIdSchemas> =
  ExtendedQuestStep<I>['preconditions'][number];
export type ExtendedQuestEffect<I extends WorldIdSchemas = WorldIdSchemas> =
  ExtendedQuestStep<I>['effects'][number];
export type QuestChoiceOption<I extends WorldIdSchemas = WorldIdSchemas> =
  ExtendedQuestTrigger<I> extends infer T
    ? T extends { readonly kind: 'choice'; readonly options: readonly (infer O)[] }
      ? O
      : never
    : never;
export type QuestWrongHint<I extends WorldIdSchemas = WorldIdSchemas> =
  ExtendedQuestStep<I>['wrongHints'][number];
