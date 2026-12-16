import type { CharacterAppearance } from './entities';
import type { TownSpeechOutcomeKind, TownTimeBlock } from './enums';
import type { TownPlan } from './state';

// town_events.dart: TownEvent. `type` is the Dart class name.
export type TownEvent =
  | { readonly type: 'townNoOpEvent'; readonly reason: string | null }
  | {
      readonly type: 'townObjectReactedEvent';
      readonly touchAreaId: string;
      readonly itemId: string | null;
      readonly clipId: string | null;
      readonly label: string | null;
    }
  | {
      readonly type: 'townDialogueEvent';
      readonly speakerId: string;
      readonly text: string;
      readonly clipId: string | null;
      readonly ruleId: string | null;
      readonly dueWordId: string | null;
    }
  | {
      readonly type: 'townListeningOutcomeEvent';
      readonly targetWordId: string;
      readonly pickedItemId: string;
      readonly correct: boolean;
      readonly correctionClipId: string | null;
    }
  | {
      readonly type: 'townSpeechOutcomeEvent';
      readonly targetWordId: string;
      readonly kind: TownSpeechOutcomeKind;
      readonly matchedItemId: string | null;
      readonly spokenText: string | null;
      readonly responseText: string | null;
      readonly clipId: string | null;
    }
  | {
      readonly type: 'townQuietReplyEvent';
      readonly optionId: string;
      readonly text: string;
      readonly clipId: string | null;
    }
  | {
      readonly type: 'townTravelledEvent';
      readonly fromBuildingId: string;
      readonly toBuildingId: string;
      readonly roomId: string;
      /** Empty when no route is drawn. */
      readonly routeStreetIds: readonly string[];
    }
  | {
      readonly type: 'townDayAdvancedEvent';
      readonly townDay: number;
      readonly timeBlock: TownTimeBlock;
      readonly passedOut: boolean;
    }
  | {
      readonly type: 'townInventoryChangedEvent';
      readonly itemId: string;
      readonly money: number;
      readonly placed: boolean;
      readonly spotId: string | null;
    }
  | { readonly type: 'townAppearanceUpdatedEvent'; readonly appearance: CharacterAppearance }
  | { readonly type: 'townPlanScheduledEvent'; readonly plan: TownPlan }
  | {
      readonly type: 'townPlanResolvedEvent';
      readonly plan: TownPlan;
      readonly remembered: boolean;
      readonly gradedOnRealClock: boolean;
    };
