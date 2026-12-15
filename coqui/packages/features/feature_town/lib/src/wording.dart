import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/creator_catalog.dart';

/// Single source of truth for all Town Character Creator, entry, and room
/// screen wording.
abstract final class TownWording {
  static const skipTips = 'Skip tips';
  static const closeTip = 'Close this tip';
  static const tipsOff = 'Tips off. Ring → How it works.';
  static const howItWorks = 'How it works';
  static const backToTasks = 'Back to tasks';
  static const tipsWhilePlaying = 'Tips while I play';
  static const showAgain = 'Show tips again';
  static const showingAgain = 'Tips will show again';
  static const quietTip = 'Headphones turn on quiet mode.';
  static const instructions = [
    'Tap what glows.',
    'Tap the mic to speak. Headphones: quiet mode.',
    'Tap a word for its meaning.',
    'A bubble shows a need. Over you? It’s your need.',
    'To clean up, tap the item, then its place.',
    'To eat or drink, tap what you’re holding.',
    'The ring shows progress. Tap it for tasks.',
    'Tap the bed to end the day.',
  ];

  // Plain text before and after the highlighted phrase.
  static (String, String, String) greetTip(String name) =>
      ('$name wants to talk. ', 'Tap her.', '');
  static (String, String, String) micTip(String name) =>
      ('', 'Tap the mic.', ' Say “$name”.');
  static const wordTip = ('', 'Tap a word', ' for its meaning.');
  static (String, String, String) needTip(String name) =>
      ('The bubble shows what ', '$name needs.', '');
  static const ringTip = ('', 'Tap the ring', ' to see your tasks.');
  static const ownNeedTip = ('Over you? ', 'It’s your need.', '');
  static const useHeldTip = ('You’re holding this. ', 'Tap it', ' to drink.');
  static const cleanupTip = (
    '',
    'Clean up.',
    ' Tap this, then listen for what’s next.',
  );
  static const bedTip = ('', 'Tap the bed', ' to end the day.');

  static const String tabLabel = 'Town';
  static const String creatorTitle = 'Your character';
  static const String back = 'Back';
  static const String previewLabel = 'Character preview';
  static const String turnLeft = 'Turn left';
  static const String turnRight = 'Turn right';
  static const String poseGroup = 'Pose';
  static const String poseIdle = 'Idle';
  static const String poseWalk = 'Walk';
  static const String sexLabel = 'Sex';
  static const String sexBoy = 'Boy';
  static const String sexGirl = 'Girl';
  static const String sexMale = 'Male';
  static const String sexFemale = 'Female';
  static const String skinToneLabel = 'Skin tone';
  static const String hairColorLabel = 'Hair color';
  static const String topColorLabel = 'Top color';
  static const String bottomColorLabel = 'Bottom color';
  static const String outfitLabel = 'Outfit';
  static const String hairStyleLabel = 'Hair style';
  static const String gearLabel = 'Gear';
  static const String gearHint = 'Pick any';
  static String scrollOptionsBackSemantic(String label) =>
      'Show previous $label options';
  static String scrollOptionsForwardSemantic(String label) =>
      'Show more $label options';
  static const String startButton = 'Start';
  static const String saveButton = 'Save';
  static const String homeTitle = 'Home';
  static const String closetButton = 'Mirror & closet';
  static const String closetSubtitle =
      'Change how your character looks anytime.';

  // Room chrome & interactive actions
  static const String quietModeLabel = 'Quiet';
  static const String quietModeOnSemantic = 'Quiet mode on';
  static const String quietModeOffSemantic = 'Quiet mode off';
  static const String repeatButton = 'Repeat';
  static const String walkAwayButton = 'Walk away';
  static const String closeLabel = 'Close';
  static const String homeItemsButton = 'Home items';
  static const String shopItemsButton = 'Shop items';
  static const String shopEmpty = 'Nothing on the shelf right now.';
  static const String homeItemsEmpty = 'No home items yet.';
  static const String buyAction = 'Buy';

  /// Calm English feedback shown in the shop drawer when a [BuyItem] fails.
  static String buyFailedMessage(String? reason) => switch (reason) {
    'insufficient_funds' => 'Not enough coins right now.',
    'out_of_stock' => 'Not on the shelf today.',
    'item_locked' => lockedInteractionHint,
    'already_owned' => 'Already in your home.',
    _ => 'Not available right now.',
  };
  static const String placeAction = 'Place';
  static const String placedLabel = 'Placed';
  static const String useAction = 'Use';
  static const String micUnavailable = 'Mic unavailable';
  static const String noRoomAvailable = 'Room unavailable';

  // Outfits
  static const String bodyKidCasual = 'Casual';
  static const String bodyKidOveralls = 'Overalls';
  static const String bodyKidDress = 'Dress';
  static const String bodyKidHoodie = 'Hoodie';
  static const String bodyToddler = 'Shorts';
  static const String bodyCasualTee = 'Tee';
  static const String bodyHoodie = 'Hoodie';
  static const String bodyCasualSkirt = 'Skirt';
  static const String bodyWorkShirt = 'Work shirt';
  static const String bodyCardigan = 'Cardigan';

  // Hair styles
  static const String hairShortMessy = 'Short';
  static const String hairSidePart = 'Side part';
  static const String hairFade = 'Fade';
  static const String hairCurlyAfro = 'Curls';
  static const String hairBob = 'Bob';
  static const String hairWavyMid = 'Wavy';
  static const String hairLongStraight = 'Long';
  static const String hairBun = 'Bun';
  static const String hairBraids = 'Braids';

  // Starter gear
  static const String gearGlasses = 'Glasses';
  static const String gearCap = 'Cap';
  static const String gearBackpack = 'Backpack';

  /// Semantic description for the live preview stage.
  static String previewDescription(CreatorDirection dir, CreatorPose pose) {
    final facing = switch (dir) {
      CreatorDirection.front => 'facing you',
      CreatorDirection.right => 'facing right',
      CreatorDirection.back => 'facing away',
      CreatorDirection.left => 'facing left',
    };
    final action = switch (pose) {
      CreatorPose.idle => 'standing still',
      CreatorPose.walk => 'walking',
    };
    return 'Your character, $facing, $action.';
  }

  static String _humanizeId(String id) {
    final parts = id
        .split(RegExp(r'[-_]+'))
        .where((part) => part.isNotEmpty)
        .map(
          (part) => part.length == 1
              ? part.toUpperCase()
              : '${part[0].toUpperCase()}${part.substring(1)}',
        )
        .toList();
    return parts.isEmpty ? id : parts.join(' ');
  }

  /// Neutral English fallback label for a building ID when no sign text exists.
  static String buildingFallbackLabel(String buildingId) {
    if (buildingId == 'home') return homeTitle;
    return _humanizeId(buildingId);
  }

  /// Neutral English fallback label for an item ID when missing from the pack.
  static String itemFallbackLabel(String itemId) => _humanizeId(itemId);

  /// Semantic label for tapping an object in a room.
  static String tapObjectSemantic(String label) => 'Tap $label';

  /// Semantic label for tapping an NPC in a room.
  static String tapNpcSemantic(String name) => 'Talk to $name';

  /// Semantic label for the room's pixel scene.
  static String roomSceneSemantic(String roomName) => '$roomName room scene';

  /// Calm English semantic label for an active need visual cue.
  static String needVisualSemantic(NeedArea area) => switch (area) {
    NeedArea.hungry => 'Hungry need active',
    NeedArea.tired => 'Rest need active',
    NeedArea.messyHome => 'Tidy home need active',
    NeedArea.bills => 'Bills need active',
    NeedArea.lonely => 'Social need active',
  };

  /// Calm English semantic label for the player's slump tier.
  static String slumpSemantic(SlumpTier tier) => switch (tier) {
    SlumpTier.none => 'Feeling rested',
    SlumpTier.mild => 'Feeling a little tired',
    SlumpTier.heavy => 'Feeling very tired',
    SlumpTier.passedOut => 'Exhausted',
  };

  /// Semantic label for using or toggling a placed home item.
  static String itemInteractionSemantic(String label) => 'Use $label';

  // Town map, travel, clocks & sleep
  static const String townMapButton = 'Town map';
  static const String backToRoomButton = 'Back to room';
  static const String sleepButton = 'Sleep';
  static const String sleepingMessage = 'Resting until morning…';
  static const String wokeUpMessage = 'Good morning';
  static const String passedOutMessage = 'You rested at home.';
  static const String travellingMessage = 'On the way…';
  static const String lockedBuildingLabel = 'Locked';
  static const String buildingLockedHint =
      'Locked for now. Explore open places to unlock it.';
  static const String travelUnavailableHint =
      'This place is not open to visit right now.';
  static const String planEncounterLabel = 'Scheduled visit';

  /// Calm English label for the current Town simulation time block.
  static String timeBlockLabel(TownTimeBlock block) => switch (block) {
    TownTimeBlock.morning => 'Morning',
    TownTimeBlock.midday => 'Midday',
    TownTimeBlock.afternoon => 'Afternoon',
    TownTimeBlock.evening => 'Evening',
    TownTimeBlock.night => 'Night',
  };

  /// Calm English label for the current Town day.
  static String dayLabel(int townDay) => 'Day $townDay';

  /// Semantic label for a locked building on the Town map.
  static String buildingLockedSemantic(String label) => '$label, locked';

  /// Semantic label for an open building on the Town map.
  static String buildingOpenSemantic(
    String label, {
    bool isCurrent = false,
    NeedArea? topNeed,
    bool hasPlan = false,
  }) {
    final parts = <String>[label];
    if (isCurrent) parts.add('current location');
    if (topNeed != null) parts.add(needVisualSemantic(topNeed));
    if (hasPlan) parts.add(planEncounterLabel);
    return parts.join(', ');
  }

  /// Semantic label for the sleep transition overlay.
  static String sleepTransitionSemantic(int townDay) => 'Day $townDay, morning';

  // A1 Kid + Companion & Grow-Up transition
  static const String a1DueReviewButton = 'Review';
  static const String a1ListenQuestion = 'Which word did you hear?';
  static const String a1ExtraIntroButton = 'Learn more';
  static const String a1GrowUpButton = 'Ready to grow up';
  static const String lockedInteractionHint =
      'Open later as you learn more words.';
  static const String companionWarmFallback = 'I am right here with you.';
  static const String growUpTitle = 'Time to grow up';
  static const String growUpSubtitle =
      'Choose your grown-up look before moving into your own place.';
  static const String growUpChooseOutfitButton = 'Choose grown-up outfit';
  static const String growUpMoveOutButton = 'Move into your own place';
  static const String growUpSaveError =
      'Could not save your move-out yet. Please try again.';

  /// Semantic label for the A1 minimum due-word review pill.
  static String a1DueReviewSemantic() => 'Review one due word';

  /// Semantic label for the A1 extra new-word introduction pill.
  static String a1ExtraIntroSemantic() => 'Learn new words';

  /// Semantic label for the A1 graduation / grow-up pill.
  static String a1GrowUpSemantic() => 'Grow up and move into your own place';

  /// Semantic label for a 1-tap return doorway pill.
  static String returnDoorwaySemantic(String destination) =>
      'Go to $destination';

  /// Humanized fallback label for a room ID when no sign text exists.
  static String roomFallbackLabel(String roomId) {
    var stripped = roomId;
    if (stripped.startsWith('family_house_')) {
      stripped = stripped.substring('family_house_'.length);
    } else if (stripped.startsWith('home_')) {
      stripped = stripped.substring('home_'.length);
    }
    return _humanizeId(stripped);
  }

  // Room-play quest sheet
  static const String questSheetEmpty = 'Nothing to do right now.';
  static const String questCardDoneLabel = 'Done';
  static const String questCardActiveLabel = 'Active';
  static const String questCardTapSemantic = 'Start quest';
  static String questCardDoneSemantic(String label) => '$label, done';

  /// The goal ring: the open quest's sentence (the steps met are its value).
  static String goalRingSemantic(String sentence) => 'Goal: $sentence';

  /// The goal ring while a quest has just been finished.
  static String goalRingDoneSemantic(String sentence) => 'Goal done: $sentence';

  /// The picture on a quest card that makes Mamá point at the thing.
  static String questPictureSemantic(String name) => 'Show $name';

  /// The caption card's replay button and the chip it folds into.
  static const String replayLineSemantic = 'Play the line again';

  /// The replay button on a word's meaning bubble.
  static const String wordBubbleReplaySemantic = 'Play the word again';

  /// What a screen reader calls the surface tray.
  static const String surfaceTraySemantic = 'Things on the table';

  // Room-play held action pill
  static const String drinkActionButton = 'Drink';
  static const String drinkActionSemantic = 'Drink';
  static const String eatActionSemantic = 'Eat';
  static const String putDownActionButton = 'Put down';
  static const String putDownActionSemantic = 'Put down';

  // Wordless choice dock
  static const String choiceNodSemantic = 'Yes';
  static const String choiceDeclineSemantic = 'No';

  // End-of-day bedtime closing cue
  static const String bedtimeDoneTitle = 'Good night';
  static const String bedtimeDoneSubtitle = 'See you tomorrow!';
  static const String returnToMapButton = 'Back to map';

  // 1-tap family house floor plan
  static String housePlanToggleSemantic(String roomName) =>
      'House map, currently in $roomName';
  static const String housePlanCloseSemantic = 'Close house map';
  static String housePlanRoomLockedHint(String roomName) =>
      '$roomName is locked right now.';
  static String housePlanRoomSemantic(
    String roomName, {
    required bool isCurrent,
  }) => isCurrent ? '$roomName, current room' : 'Walk to $roomName';

  // Subtitle word glosses & offline dictionary fallback
  static const String prVocativePapaMeaning = 'sweetie / kiddo (PR; lit. dad)';
  static const String prVocativeMamaMeaning = 'sweetie / kiddo (PR; lit. mom)';
  static const String wordNotInDictionary = 'Not in the dictionary yet.';
  static String wordMeaningGloss(String headword, String meaning) =>
      '$headword — $meaning';
  static String joinWordMeaningGlosses(Iterable<String> glosses) =>
      glosses.join(' · ');
  static String wordNotInDictionaryGloss(String word) =>
      '$word — $wordNotInDictionary';
}
