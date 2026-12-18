import type { NeedArea, SlumpTier, TownTimeBlock } from '@coqui/contracts';
import type { CreatorDirection, CreatorPose } from './creator-catalog.ts';

function humanizeId(id: string): string {
  const parts = id
    .split(/[-_]+/)
    .filter((part) => part.length > 0)
    .map((part) =>
      part.length === 1
        ? part.toUpperCase()
        : `${part.charAt(0).toUpperCase()}${part.slice(1)}`,
    );
  return parts.length === 0 ? id : parts.join(' ');
}

const MIC_TIP = 'Tap the mic to speak. Headphones: quiet mode.';
/** Points at the goal ring: done with once the ring has been tapped and the tasks are open. */
const RING_TIP = 'The ring shows progress. Tap it for tasks.';

export const TOWN_WORDING = {
  tabLabel: 'Town',
  creatorTitle: 'Your character',
  back: 'Back',
  previewLabel: 'Character preview',
  turnLeft: 'Turn left',
  turnRight: 'Turn right',
  poseGroup: 'Pose',
  poseIdle: 'Idle',
  poseWalk: 'Walk',
  sexLabel: 'Sex',
  sexBoy: 'Boy',
  sexGirl: 'Girl',
  sexMale: 'Male',
  sexFemale: 'Female',
  skinToneLabel: 'Skin tone',
  hairColorLabel: 'Hair color',
  topColorLabel: 'Top color',
  bottomColorLabel: 'Bottom color',
  outfitLabel: 'Outfit',
  hairStyleLabel: 'Hair style',
  gearLabel: 'Gear',
  gearHint: 'Pick any',
  startButton: 'Start',
  saveButton: 'Save',
  homeTitle: 'Home',
  closetButton: 'Mirror & closet',
  closetSubtitle: 'Change how your character looks anytime.',

  // Room chrome & interactive actions
  quietModeLabel: 'Quiet',
  quietModeOnSemantic: 'Quiet mode on',
  quietModeOffSemantic: 'Quiet mode off',
  repeatButton: 'Repeat',
  walkAwayButton: 'Walk away',
  closeLabel: 'Close',
  homeItemsButton: 'Home items',
  shopItemsButton: 'Shop items',
  shopEmpty: 'Nothing on the shelf right now.',
  homeItemsEmpty: 'No home items yet.',
  buyAction: 'Buy',
  placeAction: 'Place',
  placedLabel: 'Placed',
  useAction: 'Use',
  micUnavailable: 'Mic unavailable',
  noRoomAvailable: 'Room unavailable',
  stageRecovering: 'Stage recovering…',
  stageUnavailableFallback: 'Stage unavailable — play using the room controls below.',
  roomTargetsLabel: 'Room targets',
  dockRegionLabel: 'Town dialogue and turn controls',

  // Outfits
  bodyKidCasual: 'Casual',
  bodyKidOveralls: 'Overalls',
  bodyKidDress: 'Dress',
  bodyKidHoodie: 'Hoodie',
  bodyToddler: 'Shorts',
  bodyCasualTee: 'Tee',
  bodyHoodie: 'Hoodie',
  bodyCasualSkirt: 'Skirt',
  bodyWorkShirt: 'Work shirt',
  bodyCardigan: 'Cardigan',

  // Hair styles
  hairShortMessy: 'Short',
  hairSidePart: 'Side part',
  hairFade: 'Fade',
  hairCurlyAfro: 'Curls',
  hairBob: 'Bob',
  hairWavyMid: 'Wavy',
  hairLongStraight: 'Long',
  hairBun: 'Bun',
  hairBraids: 'Braids',

  // Starter gear
  gearGlasses: 'Glasses',
  gearCap: 'Cap',
  gearBackpack: 'Backpack',

  // Town map, travel, clocks & sleep
  townMapButton: 'Town map',
  backToRoomButton: 'Back to room',
  sleepButton: 'Sleep',
  sleepingMessage: 'Resting until morning…',
  wokeUpMessage: 'Good morning',
  passedOutMessage: 'You rested at home.',
  travellingMessage: 'On the way…',
  lockedBuildingLabel: 'Locked',
  travelUnavailableHint: 'This place is not open to visit right now.',
  /** A place on the town map that cannot be visited yet, by its name. */
  placeOpensLaterHint(place: string): string {
    return `${place} is not open to visit yet.`;
  },
  /** A room of the house the task does not lead to yet, by its name. */
  roomOpensLaterHint(room: string): string {
    return `${room} opens later. Finish this task first.`;
  },
  planEncounterLabel: 'Scheduled visit',

  // A1 Kid, DELE A1 Exam Graduation & Grow-Up
  a1DueReviewButton: 'Review',
  a1ListenQuestion: 'Which word did you hear?',
  a1ExtraIntroButton: 'Learn more',
  a1GrowUpButton: 'Ready to grow up',
  takeA1DeleExamButton: 'Take A1 DELE exam',
  lockedInteractionHint: 'Open later as you learn more words.',
  companionWarmFallback: 'I am right here with you.',
  companionFallbackName: 'Mom',
  growUpTitle: 'Time to grow up',
  growUpSubtitle: 'Choose your grown-up look before moving into your own place.',
  growUpChooseOutfitButton: 'Choose grown-up outfit',
  growUpMoveOutButton: 'Move into your own place',
  growUpSaveError: 'Could not save your move-out yet. Please try again.',

  // Quests & First-Quest Tips
  questSheetTitle: 'Tasks',
  questSheetEmpty: 'Nothing to do right now.',
  questCardDoneLabel: 'Done',
  questCardActiveLabel: 'Active',
  questCardCuesSemantic: 'In this task',
  questCardTapSemantic: 'Start quest',
  replayLineSemantic: 'Play the line again',
  wordBubbleReplaySemantic: 'Play the word again',
  surfaceTraySemantic: 'Things on the table',
  drinkActionButton: 'Drink',
  drinkActionSemantic: 'Drink',
  eatActionSemantic: 'Eat',
  putDownActionButton: 'Put down',
  putDownActionSemantic: 'Put down',
  choiceNodSemantic: 'Yes',
  choiceDeclineSemantic: 'No',
  bedtimeDoneTitle: 'Good night',
  bedtimeDoneSubtitle: 'See you tomorrow!',
  returnToMapButton: 'Back to map',
  skipTips: 'Skip tips',
  skipTipsShort: 'Skip',
  tipTalkTo(name: string): string {
    return `${name} wants to talk. Tap her.`;
  },
  closeTip: 'Close this tip',
  tipsOff: 'Tips off. Ring → How it works.',
  howItWorks: 'How it works',
  backToTasks: 'Back to tasks',
  tipsWhilePlaying: 'Tips while I play',
  showAgain: 'Show tips again',
  showingAgain: 'Tips will show again',
  quietTip: 'Headphones turn on quiet mode.',
  /** Shown only while the mic is on screen and waiting; also a line of "How it works". */
  micTip: MIC_TIP,
  /** The tip that points at the goal ring; also a line of "How it works". */
  ringTip: RING_TIP,
  instructions: [
    'Tap what glows.',
    MIC_TIP,
    'Tap a word for its meaning.',
    'A bubble shows a need. Over you? It’s your need.',
    'To clean up, tap the item, then its place.',
    'To eat or drink, tap what you’re holding.',
    RING_TIP,
    'Tap the bed to end the day.',
  ] as readonly string[],

  // Room switcher / House floor plan
  housePlanTitle: 'House map',
  housePlanCloseSemantic: 'Close house map',
  roomTargetsOpenButton: 'What is in this room',
  coinsLabel(amount: number): string {
    return `Coins: ${String(amount)}`;
  },

  // Word lookup & PR vocative glosses
  prVocativePapaMeaning: 'sweetie / kiddo (PR; lit. dad)',
  prVocativeMamaMeaning: 'sweetie / kiddo (PR; lit. mom)',
  wordNotInDictionary: 'Not in the dictionary yet.',

  // Accessible fallback helpers
  scrollOptionsBackSemantic(label: string): string {
    return `Show previous ${label} options`;
  },

  scrollOptionsForwardSemantic(label: string): string {
    return `Show more ${label} options`;
  },

  buyFailedMessage(reason: string | null): string {
    switch (reason) {
      case 'insufficient_funds':
        return 'Not enough coins right now.';
      case 'out_of_stock':
        return 'Not on the shelf today.';
      case 'item_locked':
        return TOWN_WORDING.lockedInteractionHint;
      case 'already_owned':
        return 'Already in your home.';
      default:
        return 'Not available right now.';
    }
  },

  previewDescription(dir: CreatorDirection, pose: CreatorPose): string {
    const facing: Record<CreatorDirection, string> = {
      front: 'facing you',
      right: 'facing right',
      back: 'facing away',
      left: 'facing left',
    };
    const action: Record<CreatorPose, string> = {
      idle: 'standing still',
      walk: 'walking',
    };
    return `Your character, ${facing[dir]}, ${action[pose]}.`;
  },

  buildingFallbackLabel(buildingId: string): string {
    if (buildingId === 'home') return TOWN_WORDING.homeTitle;
    return humanizeId(buildingId);
  },

  itemFallbackLabel(itemId: string): string {
    return humanizeId(itemId);
  },

  roomFallbackLabel(roomId: string): string {
    let stripped = roomId;
    if (stripped.startsWith('family_house_')) {
      stripped = stripped.slice('family_house_'.length);
    } else if (stripped.startsWith('home_')) {
      stripped = stripped.slice('home_'.length);
    }
    return humanizeId(stripped);
  },

  tapObjectSemantic(label: string): string {
    return `Tap ${label}`;
  },

  tapNpcSemantic(name: string): string {
    return `Talk to ${name}`;
  },

  roomSceneSemantic(roomName: string): string {
    return `${roomName} room scene`;
  },

  needVisualSemantic(area: NeedArea): string {
    switch (area) {
      case 'hungry':
        return 'Hungry need active';
      case 'tired':
        return 'Rest need active';
      case 'messyHome':
        return 'Tidy home need active';
      case 'bills':
        return 'Bills need active';
      case 'lonely':
        return 'Social need active';
    }
  },

  slumpSemantic(tier: SlumpTier): string {
    switch (tier) {
      case 'none':
        return 'Feeling rested';
      case 'mild':
        return 'Feeling a little tired';
      case 'heavy':
        return 'Feeling very tired';
      case 'passedOut':
        return 'Exhausted';
    }
  },

  itemInteractionSemantic(label: string): string {
    return `Use ${label}`;
  },

  timeBlockLabel(block: TownTimeBlock): string {
    switch (block) {
      case 'morning':
        return 'Morning';
      case 'midday':
        return 'Midday';
      case 'afternoon':
        return 'Afternoon';
      case 'evening':
        return 'Evening';
      case 'night':
        return 'Night';
    }
  },

  dayLabel(townDay: number): string {
    return `Day ${String(townDay)}`;
  },

  buildingLockedSemantic(label: string): string {
    return `${label}, locked`;
  },

  buildingOpenSemantic(
    label: string,
    options: {
      readonly isCurrent?: boolean;
      readonly topNeed?: NeedArea | null;
      readonly hasPlan?: boolean;
    } = {},
  ): string {
    const parts: string[] = [label];
    if (options.isCurrent === true) parts.push('current location');
    if (options.topNeed != null) parts.push(TOWN_WORDING.needVisualSemantic(options.topNeed));
    if (options.hasPlan === true) parts.push(TOWN_WORDING.planEncounterLabel);
    return parts.join(', ');
  },

  routeHopsLabel(hops: number): string {
    return hops === 0 ? 'Here' : hops === 1 ? '1 block away' : `${String(hops)} blocks away`;
  },

  a1DueReviewSemantic(): string {
    return 'Review one due word';
  },

  a1ExtraIntroSemantic(): string {
    return 'Learn new words';
  },

  a1GrowUpSemantic(): string {
    return 'Grow up and move into your own place';
  },

  returnDoorwaySemantic(destination: string): string {
    return `Go to ${destination}`;
  },

  questCardDoneSemantic(label: string): string {
    return `${label}, done`;
  },

  needsAllMet: 'All needs met',

  needsRingSemantic(areas: readonly NeedArea[]): string {
    if (areas.length === 0) return TOWN_WORDING.needsAllMet;
    return areas.map((area) => TOWN_WORDING.needVisualSemantic(area)).join(', ');
  },

  questStepBadge(step: number, total: number): string {
    return `${String(step)}/${String(total)}`;
  },

  /**
   * What the goal ring says aloud: the goal, then how far along it the learner is. The "2/8" drawn
   * in the ring is not read out, so the words say it, and the name changes with every step.
   */
  goalRingSemantic(sentence: string, stepNumber?: number, stepCount?: number): string {
    return stepNumber === undefined || stepCount === undefined
      ? `Goal: ${sentence}`
      : `Goal: ${sentence} (step ${String(stepNumber)} of ${String(stepCount)})`;
  },

  goalRingDoneSemantic(sentence: string): string {
    return `Goal done: ${sentence}`;
  },

  housePlanToggleSemantic(roomName: string): string {
    return `House map, currently in ${roomName}`;
  },

  roomPlateTargetsSemantic(roomName: string): string {
    return `${roomName}. What is in this room`;
  },

  housePlanRoomSemantic(
    roomName: string,
    options: { readonly isCurrent: boolean; readonly isLocked?: boolean },
  ): string {
    if (options.isCurrent) return `${roomName}, current room`;
    return options.isLocked === true ? `${roomName}, opens later` : `Walk to ${roomName}`;
  },

  lockedPlaceSemantic(name: string): string {
    return `${name}, locked`;
  },

  wordMeaningGloss(headword: string, meaning: string): string {
    return `${headword} — ${meaning}`;
  },

  joinWordMeaningGlosses(glosses: readonly string[]): string {
    return glosses.join(' · ');
  },

  wordNotInDictionaryGloss(word: string): string {
    return `${word} — ${TOWN_WORDING.wordNotInDictionary}`;
  },
} as const;
