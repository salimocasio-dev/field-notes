import 'dart:convert';
import 'dart:io';

import 'package:coqui_content/coqui_content.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_progress/coqui_progress.dart';
import 'package:coqui_world/coqui_world.dart';

void _assert(bool condition, String message) {
  if (!condition) {
    throw StateError('Assertion failed: $message');
  }
}

final class _MemKv implements KeyValueStore {
  final Map<String, String> _values = {};

  @override
  String? read(String key) => _values[key];

  @override
  Future<void> write(String key, String value) async {
    _values[key] = value;
  }
}

final class _FakeClock implements Clock {
  _FakeClock(this._nowMs);

  int _nowMs;

  @override
  int nowMs() => _nowMs;

  void advanceMs(int ms) {
    _nowMs += ms;
  }
}

Directory _findRepoRoot() {
  var dir = Directory.current.absolute;
  while (true) {
    final marker = File('${dir.path}/content/town/fr/manifest.json');
    if (marker.existsSync()) {
      return dir;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError(
        'Could not locate content/town/fr/manifest.json from ${Directory.current.path}',
      );
    }
    dir = parent;
  }
}

Future<void> main() async {
  final repoRoot = _findRepoRoot();

  Future<String> diskFetch(String path) async {
    final file = File('${repoRoot.path}/$path');
    if (!file.existsSync()) {
      throw FileSystemException('File not found', file.path);
    }
    return file.readAsString();
  }

  final loader = TownPackLoader(diskFetch, basePath: 'content/town');
  final LoadedTownPack pack;
  try {
    pack = await loader.load('fr');
  } on TownPackValidationException catch (e) {
    stderr.writeln('TownPackLoader failed with ${e.issues.length} issue(s):');
    for (final issue in e.issues) {
      stderr.writeln('  - $issue');
    }
    exitCode = 1;
    return;
  }

  // Pack-level structural assertions.
  _assert(pack.packCode == 'fr', 'packCode == fr');
  _assert(pack.language.code == 'fr-FR', 'language.code == fr-FR');
  _assert(
    pack.language.recognitionLocale == 'fr-FR',
    'recognitionLocale == fr-FR',
  );
  _assert(
    pack.language.direction == LanguageDirection.ltr &&
        pack.language.script == 'Latn',
    'direction ltr & script Latn',
  );
  _assert(pack.language.partnerName == 'Henri', 'partnerName == Henri');
  _assert(
    pack.language.callAgentId == 'town_fr_proof_pack_unassigned' &&
        pack.language.callAgentId != spanishCallAgentId,
    'callAgentId unassigned for proof pack and distinct from spanishCallAgentId',
  );
  _assert(
    pack.items.length == 18,
    'expected 18 items, got ${pack.items.length}',
  );
  for (final item in pack.items.values) {
    _assert(
      item.meaning != null &&
          item.meaning!.trim().isNotEmpty &&
          item.meaning == item.meaning!.trim(),
      '${item.id} missing non-empty trimmed meaning',
    );
  }
  _assert(pack.rooms.length == 2, 'expected 2 rooms, got ${pack.rooms.length}');
  _assert(
    pack.layout.buildings.length == 2 && pack.layout.streets.length == 1,
    'expected 2 buildings and 1 street',
  );
  _assert(pack.npcs.length == 1, 'expected 1 NPC, got ${pack.npcs.length}');
  _assert(
    pack.npcs['epicier']?.voiceId == 'epicier__fr-FR',
    'epicier voiceId == epicier__fr-FR',
  );
  _assert(
    pack.dialogueRules.length == 19,
    'expected 19 rules, got ${pack.dialogueRules.length}',
  );
  _assert(
    pack.audioManifest.length == 56,
    'expected 56 audio clips, got ${pack.audioManifest.length}',
  );
  for (final r in pack.dialogueRules) {
    if (r.clipId != null) {
      _assert(
        pack.audioManifest.containsKey(r.clipId),
        'missing rule clipId ${r.clipId}',
      );
    }
  }
  for (final item in pack.items.values) {
    final clipId = item.forms['clipId'];
    _assert(
      clipId != null && pack.audioManifest.containsKey(clipId),
      'missing item clipId $clipId on ${item.id}',
    );
  }
  _assert(
    pack.countWords[1]?['m'] == 'un' &&
        pack.countWords[1]?['f'] == 'une' &&
        pack.countWords[5]?['default'] == 'cinq',
    'countWords 1-5 check',
  );
  const expectedDigitWords = <String, String>{
    '0': 'zéro',
    '1': 'un',
    '2': 'deux',
    '3': 'trois',
    '4': 'quatre',
    '5': 'cinq',
    '6': 'six',
    '7': 'sept',
    '8': 'huit',
    '9': 'neuf',
    '10': 'dix',
    '11': 'onze',
    '12': 'douze',
    '13': 'treize',
    '14': 'quatorze',
    '15': 'quinze',
    '16': 'seize',
    '17': 'dix-sept',
    '18': 'dix-huit',
    '19': 'dix-neuf',
    '20': 'vingt',
    '30': 'trente',
    '40': 'quarante',
    '50': 'cinquante',
    '60': 'soixante',
    '70': 'soixante-dix',
    '80': 'quatre-vingts',
    '90': 'quatre-vingt-dix',
    '100': 'cent',
  };
  _assert(
    pack.digitWords.length == expectedDigitWords.length,
    'expected ${expectedDigitWords.length} digitWords, got ${pack.digitWords.length}',
  );
  for (final entry in expectedDigitWords.entries) {
    _assert(
      pack.digitWords[entry.key] == entry.value,
      'digitWords[${entry.key}] == ${entry.value}',
    );
  }

  // 1. TownRoomRuntime geometry, hit-testing, walkable floor, and sign display rects.
  final homeRoom = pack.rooms['home_living']!;
  final shopRoom = pack.rooms['corner_shop_interior']!;
  final homeRuntime = TownRoomRuntime(layout: homeRoom);
  final shopRuntime = TownRoomRuntime(layout: shopRoom);

  final homeCam = homeRuntime.cameraAt(
    108,
    192,
    frame: const StoryFrame(216, 384, 1),
  );
  _assert(
    homeRuntime.hitTestPicture(160, 90)?.id == 'ta_home_clock',
    'home_living hitTestPicture ta_home_clock',
  );
  _assert(
    homeRuntime.hitTestPicture(30, 228)?.id == 'ta_home_key',
    'home_living hitTestPicture ta_home_key',
  );
  final homeClamped = homeRuntime.clampToWalkable(10, 10);
  _assert(
    homeClamped.x == 20.0 && homeClamped.y == 180.0,
    'home_living clampToWalkable',
  );
  final homeSigns = homeRuntime.signRects(
    homeCam,
    frameW: 216,
    frameH: 384,
    onlyVisible: true,
  );
  _assert(
    homeSigns.length == 1 && homeSigns.first.textKey == 'sign_home',
    'home_living signRects',
  );

  final shopCam = shopRuntime.cameraAt(
    108,
    192,
    frame: const StoryFrame(216, 384, 1),
  );
  _assert(
    shopRuntime.hitTestPicture(100, 165)?.id == 'ta_shop_egg',
    'corner_shop_interior hitTestPicture ta_shop_egg',
  );
  final shopClamped = shopRuntime.clampToWalkable(10, 10);
  _assert(
    shopClamped.x == 24.0 && shopClamped.y == 214.0,
    'corner_shop_interior clampToWalkable',
  );
  final shopSigns = shopRuntime.signRects(
    shopCam,
    frameW: 216,
    frameH: 384,
    onlyVisible: true,
  );
  _assert(
    shopSigns.length == 2 &&
        shopSigns[0].textKey == 'sign_corner_shop' &&
        shopSigns[1].textKey == 'sign_shop_special',
    'corner_shop_interior signRects',
  );

  // Full simulated day on TownWorldEngine + PalabrasStore.
  final clock = _FakeClock(
    DateTime.utc(2026, 12, 2, 9, 0).millisecondsSinceEpoch,
  );
  final kv = _MemKv();
  final progress = PalabrasStore(kv, clock, language: pack.language);
  final rng = Mulberry32(542);

  const quietOptions = <TownPromptOption>[
    TownPromptOption(
      id: 'rule_quiet_shop_partitive',
      label: 'Je voudrais du pain et de la confiture, s\'il vous plaît.',
      clipId: 'fr_quiet_partitive',
    ),
    TownPromptOption(
      id: 'rule_quiet_shop_elision',
      label: 'Je prends de l\'eau et une orange, s\'il vous plaît.',
      clipId: 'fr_quiet_elision',
    ),
  ];

  final engine = TownWorldEngine(
    pack: pack,
    progress: progress,
    clock: clock,
    rng: rng,
    interactionConfig: const TownInteractionConfig(
      quietReplyOptionsBySpeaker: {'epicier': quietOptions},
    ),
  );

  // 2. Free tap at Home: zero progress mutation.
  final clockTap = engine.dispatch(const TapObject('ta_home_clock'));
  _assert(
    clockTap is TownObjectReactedEvent &&
        clockTap.itemId == 'item_clock' &&
        clockTap.clipId == 'tap_clock',
    'free tap clock',
  );
  // Free tap on non-elided/non-partitive countable item falls back to forms['clipId'].
  final keyTap = engine.dispatch(const TapObject('ta_home_key'));
  _assert(
    keyTap is TownObjectReactedEvent &&
        keyTap.itemId == 'item_key' &&
        keyTap.clipId == 'tap_key',
    'free tap non-elided/non-partitive countable item_key falls back to forms.clipId',
  );
  _assert(
    !progress.isMet('item_clock') && !progress.isMet('item_key'),
    'free taps must not mark progress met',
  );

  // 3. Travel to Corner Shop & free-tap non-elided/non-partitive countable croissant.
  final travelShop = engine.dispatch(const TravelTo('corner_shop'));
  _assert(
    travelShop is TownTravelledEvent &&
        engine.state.currentBuildingId == 'corner_shop' &&
        engine.state.currentRoomId == 'corner_shop_interior',
    'travel to corner_shop',
  );
  final croissantTap = engine.dispatch(const TapObject('ta_shop_croissant'));
  _assert(
    croissantTap is TownObjectReactedEvent &&
        croissantTap.itemId == 'item_croissant' &&
        croissantTap.clipId == 'tap_croissant' &&
        !progress.isMet('item_croissant'),
    'free tap non-elided/non-partitive countable item_croissant falls back to forms.clipId',
  );

  // 4. NPC morning greeting.
  final greet = engine.dispatch(const TapPerson('epicier'));
  _assert(
    greet is TownDialogueEvent &&
        greet.speakerId == 'epicier' &&
        greet.ruleId == 'rule_greet_epicier_morning' &&
        greet.clipId == 'fr_g_morning' &&
        greet.text == "Bonjour ! Qu'est-ce qu'il vous faut ce matin ?",
    'epicier morning greet: $greet',
  );

  // 5. Listening challenge for item_water.
  final listenPrompt1 = engine.startListeningChallenge(
    targetWordId: 'item_water',
    speakerId: 'epicier',
  );
  _assert(
    listenPrompt1.kind == TownPromptKind.listening &&
        listenPrompt1.options.length >= 3 &&
        listenPrompt1.options.length <= 4 &&
        const {
          "Prenez l'eau, s'il vous plaît.",
          "Vous voulez de l'eau aujourd'hui ?",
        }.contains(listenPrompt1.text),
    'listening prompt for item_water: ${listenPrompt1.text}',
  );
  final repeatEv = engine.dispatch(const RepeatPrompt());
  _assert(
    repeatEv is TownDialogueEvent && repeatEv.text == listenPrompt1.text,
    'RepeatPrompt replays listening text',
  );
  final walkAwayEv = engine.dispatch(const WalkAway());
  _assert(
    walkAwayEv is TownNoOpEvent &&
        walkAwayEv.reason == 'walked_away' &&
        engine.state.activePrompt == null,
    'WalkAway clears prompt',
  );
  _assert(
    !progress.isMet('item_water') && progress.word('item_water') == null,
    'RepeatPrompt and WalkAway incur zero misses',
  );

  engine.startListeningChallenge(
    targetWordId: 'item_water',
    speakerId: 'epicier',
  );
  final listenPass = engine.dispatch(const SubmitListeningPick('item_water'));
  _assert(
    listenPass is TownListeningOutcomeEvent &&
        listenPass.correct &&
        listenPass.targetWordId == 'item_water',
    'listening pick item_water passes',
  );
  _assert(
    progress.isMet('item_water') && progress.word('item_water')!.ear.bien == 1,
    'Skill.ear graded ok: true for item_water',
  );

  // 6a. Speaking challenge: partitive item_jam.
  final jamPrompt = engine.startSpeakingChallenge(
    targetWordId: 'item_jam',
    speakerId: 'epicier',
  );
  _assert(
    jamPrompt.kind == TownPromptKind.speaking &&
        jamPrompt.text == "Vous voulez de la confiture aujourd'hui ?",
    'partitive prompt for item_jam: ${jamPrompt.text}',
  );
  final jamPass = engine.dispatch(
    SubmitSpeech(
      SpeechResult(alternatives: ['de la confiture'], confidence: 0.95),
    ),
  );
  _assert(
    jamPass is TownSpeechOutcomeEvent &&
        jamPass.kind == TownSpeechOutcomeKind.accepted &&
        jamPass.responseText == 'Parfait ! Voici la confiture.',
    'partitive speaking outcome for item_jam: $jamPass',
  );
  _assert(
    progress.isMet('item_jam') && progress.word('item_jam')!.mouth.bien == 1,
    'Skill.mouth graded ok: true for item_jam',
  );

  // 6b. Speaking challenge: elision & ligature for item_egg + digit normalization.
  _assert(
    normalizeTownSpeech(pack, '3 œufs') == ' trois oeufs ',
    'normalizeTownSpeech("3 œufs") == " trois oeufs "',
  );
  _assert(
    normalizeTownSpeech(pack, "l'ŒUF") == ' l oeuf ',
    'normalizeTownSpeech("l\'ŒUF") == " l oeuf "',
  );
  _assert(
    pack.items['item_egg']!.synonyms.isEmpty,
    'item_egg has no oeuf/oeufs synonyms workaround',
  );
  _assert(
    normalizeTownSpeech(pack, '2 baguettes') == ' deux baguettes ',
    'normalizeTownSpeech("2 baguettes") == " deux baguettes "',
  );
  _assert(
    normalizeTownSpeech(pack, '1 croissant') == ' un croissant ',
    'normalizeTownSpeech("1 croissant") == " un croissant "',
  );
  _assert(
    normalizeTownSpeech(pack, '5') == ' cinq ',
    'normalizeTownSpeech("5") == " cinq "',
  );

  for (final spoken in ["l'œuf", 'un oeuf', '3 œufs', '3 oeufs']) {
    engine.startSpeakingChallenge(
      targetWordId: 'item_egg',
      speakerId: 'epicier',
    );
    final eggRes = engine.dispatch(
      SubmitSpeech(SpeechResult(alternatives: [spoken], confidence: 0.94)),
    );
    _assert(
      eggRes is TownSpeechOutcomeEvent &&
          eggRes.kind == TownSpeechOutcomeKind.accepted,
      'item_egg accepted via "$spoken": $eggRes',
    );
  }

  // 6c. Wrong valid scene item for item_apple -> zero penalty before confirm -> retry succeeds.
  engine.startSpeakingChallenge(
    targetWordId: 'item_apple',
    speakerId: 'epicier',
  );
  final wrongItemEv = engine.dispatch(
    SubmitSpeech(
      SpeechResult(alternatives: ['un croissant'], confidence: 0.92),
    ),
  );
  _assert(
    wrongItemEv is TownSpeechOutcomeEvent &&
        wrongItemEv.kind == TownSpeechOutcomeKind.wrongValidItem &&
        wrongItemEv.matchedItemId == 'item_croissant' &&
        wrongItemEv.responseText ==
            'Pardon, le croissant ? Vous vouliez autre chose ?',
    'wrongValidItem for item_apple/croissant: $wrongItemEv',
  );
  _assert(
    !progress.isMet('item_apple') && progress.word('item_apple') == null,
    'zero progress penalty before confirm on wrongValidItem',
  );
  engine.retrySpeakingPrompt();
  final applePass = engine.dispatch(
    SubmitSpeech(SpeechResult(alternatives: ['une pomme'], confidence: 0.96)),
  );
  _assert(
    applePass is TownSpeechOutcomeEvent &&
        applePass.kind == TownSpeechOutcomeKind.accepted,
    'retry with "une pomme" succeeds',
  );

  // 6d. Garbled / low-confidence ASR -> unrecognized with zero miss.
  engine.startSpeakingChallenge(
    targetWordId: 'item_bread',
    speakerId: 'epicier',
  );
  final lowConfEv = engine.dispatch(
    SubmitSpeech(SpeechResult(alternatives: ['du pain'], confidence: 0.2)),
  );
  _assert(
    lowConfEv is TownSpeechOutcomeEvent &&
        lowConfEv.kind == TownSpeechOutcomeKind.unrecognized &&
        lowConfEv.responseText ==
            "Pardon ? Vous pouvez répéter, s'il vous plaît ?" &&
        lowConfEv.clipId == 'fr_asr_pardon',
    'low confidence unrecognized: $lowConfEv',
  );
  final emptyEv = engine.dispatch(
    SubmitSpeech(SpeechResult(alternatives: [''], confidence: 0.9)),
  );
  _assert(
    emptyEv is TownSpeechOutcomeEvent &&
        emptyEv.kind == TownSpeechOutcomeKind.unrecognized,
    'empty ASR unrecognized: $emptyEv',
  );
  _assert(
    !progress.isMet('item_bread') && progress.word('item_bread') == null,
    'unrecognized ASR incurs zero miss',
  );
  engine.dispatch(const WalkAway());

  // 6e. Production renderDialogueTemplate checks for T1.2-supported rules, plus direct
  // pack validation for rule_order_count_1_5 (pending T6.1 #539 SlotRenderer).
  final rulesById = {for (final r in pack.dialogueRules) r.id: r};

  String renderRule(String ruleId, String itemId) {
    final rule = rulesById[ruleId]!;
    return renderDialogueTemplate(
      pack,
      rule.template,
      item: pack.items[itemId]!,
      dueWordSlot: rule.dueWordSlot,
    );
  }

  _assert(
    renderRule('rule_prompt_partitive', 'item_bread') ==
        "Vous voulez du pain aujourd'hui ?",
    'rule_prompt_partitive bread render',
  );
  _assert(
    renderRule('rule_prompt_partitive', 'item_water') ==
        "Vous voulez de l'eau aujourd'hui ?",
    'rule_prompt_partitive water render',
  );
  _assert(
    renderRule('rule_prompt_elided', 'item_orange') ==
        "Prenez l'orange, s'il vous plaît.",
    'rule_prompt_elided orange render',
  );
  _assert(
    renderRule('rule_prompt_countable', 'item_baguette') ==
        'Voici une baguette. Vous en voulez ?',
    'rule_prompt_countable baguette render',
  );
  _assert(
    renderRule('rule_prompt_home', 'item_clock') ==
        "Regarde l'horloge chez toi.",
    'rule_prompt_home horloge render',
  );

  final measureRule = rulesById['rule_order_measure_1']!;
  final measureItemTags =
      (measureRule.criteria['itemTags'] as List<Object?>?) ?? const [];
  _assert(
    measureItemTags.contains('measure_f') &&
        !pack.items['item_cheese']!.tags.contains('measure_f') &&
        !pack.items['item_jam']!.tags.contains('measure_f') &&
        pack.items['item_cheese']!.tags.contains('measure_m') &&
        pack.items['item_jam']!.tags.contains('measure_m'),
    'rule_order_measure_1 guarded by measure_f tag',
  );
  _assert(
    renderRule('rule_order_measure_1', 'item_water') ==
        "Je prends une bouteille d'eau, s'il vous plaît.",
    'rule_order_measure_1 water render',
  );
  _assert(
    renderRule('rule_order_measure_1', 'item_oil') ==
        "Je prends une bouteille d'huile, s'il vous plaît.",
    'rule_order_measure_1 oil render',
  );
  _assert(
    renderRule('rule_speech_accepted', 'item_jam') ==
        'Parfait ! Voici la confiture.',
    'rule_speech_accepted jam render',
  );
  _assert(
    renderRule('rule_speech_wrong_item', 'item_croissant') ==
        'Pardon, le croissant ? Vous vouliez autre chose ?',
    'rule_speech_wrong_item croissant render',
  );
  _assert(
    renderRule('rule_speech_missed', 'item_milk') ==
        "D'accord, je vous mets le lait.",
    'rule_speech_missed milk render',
  );

  // Direct pack verification for rule_order_count_1_5 countWords and inflection tables.
  _assert(
    pack.countWords[1]?['m'] == 'un' && pack.countWords[1]?['f'] == 'une',
    'countWords[1] has masculine un and feminine une',
  );
  const expectedCountDefaults = <int, String>{
    2: 'deux',
    3: 'trois',
    4: 'quatre',
    5: 'cinq',
  };
  for (final entry in expectedCountDefaults.entries) {
    _assert(
      pack.countWords[entry.key]?['default'] == entry.value,
      'countWords[${entry.key}].default == ${entry.value}',
    );
  }
  const countableShopIds = <String>{
    'item_baguette',
    'item_croissant',
    'item_apple',
    'item_orange',
    'item_egg',
    'item_cake',
  };
  final actualCountableShopIds = {
    for (final item in pack.items.values)
      if (item.tags.contains('shop') && item.tags.contains('countable'))
        item.id,
  };
  _assert(
    actualCountableShopIds.length == countableShopIds.length &&
        actualCountableShopIds.containsAll(countableShopIds),
    'eligible countable shop items match expected set: $actualCountableShopIds',
  );
  for (final itemId in countableShopIds) {
    final forms = pack.items[itemId]!.forms;
    final gender = forms['gender'];
    final singular = forms['singular'];
    final plural = forms['plural'];
    _assert(
      (gender == 'm' || gender == 'f') &&
          singular != null &&
          singular.isNotEmpty &&
          plural != null &&
          plural.isNotEmpty,
      '$itemId has valid gender/singular/plural forms',
    );
  }
  _assert(
    pack.items['item_cake']!.forms['plural'] == 'gâteaux' &&
        pack.items['item_egg']!.forms['plural'] == 'œufs',
    'irregular French plurals gâteaux and œufs present',
  );
  // Pre-T6.1 (#539), production renderDialogueTemplate leaves {count} unexpanded
  // (see coqui/requests/542-content-needs-coqui-world-fr-count-slot-renderer.md).
  final countRule = rulesById['rule_order_count_1_5']!;
  _assert(
    renderDialogueTemplate(
          pack,
          countRule.template,
          item: pack.items['item_croissant']!,
          dueWordSlot: countRule.dueWordSlot,
        ) ==
        "Je voudrais {count} croissant, s'il vous plaît.",
    'pre-T6.1 renderDialogueTemplate leaves {count} unexpanded on rule_order_count_1_5',
  );

  // 7. Quiet mode at A2: listening works without grading Skill.mouth; A2 reply bubbles have zero credit.
  progress.presume(const [], const [], const [], cefr: 'a2');
  engine.setQuietMode(true);
  final quietListen = engine.startSpeakingChallenge(
    targetWordId: 'item_cheese',
    speakerId: 'epicier',
  );
  _assert(
    quietListen.kind == TownPromptKind.listening,
    'Quiet mode converts speaking challenge to listening',
  );
  final quietPick = engine.dispatch(const SubmitListeningPick('item_cheese'));
  _assert(
    quietPick is TownListeningOutcomeEvent && quietPick.correct,
    'Quiet mode listening pick succeeds',
  );
  _assert(
    progress.word('item_cheese')!.ear.bien == 1 &&
        progress.word('item_cheese')!.mouth.n == 0,
    'Quiet mode grades ear only, never Skill.mouth',
  );

  final quietGreet = engine.dispatch(const TapPerson('epicier'));
  _assert(
    quietGreet is TownDialogueEvent &&
        engine.state.activePrompt?.kind == TownPromptKind.quietChoice,
    'Quiet mode A2 greeting opens quietChoice bubbles',
  );
  final wordsCountBeforeBubble = progress.words.length;
  final previewEv = engine.dispatch(
    const SubmitQuietBubble('rule_quiet_shop_partitive'),
  );
  _assert(
    previewEv is TownQuietReplyEvent &&
        engine.armedQuietBubbleOptionId == 'rule_quiet_shop_partitive',
    '1st tap arms quiet bubble',
  );
  final confirmEv = engine.dispatch(
    const SubmitQuietBubble('rule_quiet_shop_partitive'),
  );
  _assert(
    confirmEv is TownQuietReplyEvent &&
        engine.state.activePrompt == null &&
        progress.words.length == wordsCountBeforeBubble &&
        !progress.isMet('rule_quiet_shop_partitive'),
    '2nd tap confirms quiet bubble with zero progress credit',
  );

  // 8. Travel Home & Sleep -> townDay 1 -> 2, morning, TownSave JSON round-trip.
  engine.dispatch(const TravelTo('home'));
  _assert(engine.state.currentBuildingId == 'home', 'back at home');
  final sleepEv = engine.dispatch(const SleepAtHome());
  _assert(
    sleepEv is TownDayAdvancedEvent &&
        sleepEv.townDay == 2 &&
        sleepEv.timeBlock == TownTimeBlock.morning &&
        engine.state.townDay == 2 &&
        engine.state.timeBlock == TownTimeBlock.morning,
    'SleepAtHome advances to day 2 morning',
  );

  final exported = engine.exportSave();
  final roundTripped = TownSave.fromJson(
    jsonDecode(jsonEncode(exported.toJson())) as Map<String, dynamic>,
  );
  _assert(roundTripped == exported, 'TownSave JSON round-trip equality');
  engine.loadSave(roundTripped);
  final reExported = engine.exportSave();
  if (!exported.worldFlags.containsKey(kTownLifeStageFlag) &&
      reExported.worldFlags.containsKey(kTownLifeStageFlag)) {
    _assert(
      reExported.worldFlags[kTownLifeStageFlag] == kTownLifeStageAdult,
      'backfilled lifeStage is a2_adult',
    );
  }
  if (!exported.worldFlags.containsKey(kTownMovedOutFlag) &&
      reExported.worldFlags.containsKey(kTownMovedOutFlag)) {
    _assert(
      reExported.worldFlags[kTownMovedOutFlag] == true,
      'backfilled movedOut is true',
    );
  }
  final reExportedNormalized = TownSave(
    schemaVersion: reExported.schemaVersion,
    townDay: reExported.townDay,
    timeBlock: reExported.timeBlock,
    currentBuildingId: reExported.currentBuildingId,
    currentRoomId: reExported.currentRoomId,
    money: reExported.money,
    slumpLevel: reExported.slumpLevel,
    ownedHomeItems: reExported.ownedHomeItems,
    activePlans: reExported.activePlans,
    appearance: reExported.appearance,
    dialogueCooldowns: reExported.dialogueCooldowns,
    worldFlags: {
      for (final e in reExported.worldFlags.entries)
        if (exported.worldFlags.containsKey(e.key) ||
            (e.key != kTownLifeStageFlag && e.key != kTownMovedOutFlag))
          e.key: e.value,
    },
    normalDailyNeedTarget: reExported.normalDailyNeedTarget,
    lastRealDayUtc: reExported.lastRealDayUtc,
  );
  _assert(
    reExportedNormalized == exported,
    'TownSave loadSave/exportSave equality modulo #736 lifeStage/movedOut backfill',
  );
  final reRoundTripped = TownSave.fromJson(
    jsonDecode(jsonEncode(reExported.toJson())) as Map<String, dynamic>,
  );
  engine.loadSave(reRoundTripped);
  _assert(
    engine.exportSave() == reExported,
    'TownSave second loadSave/exportSave round-trip equality',
  );
  _assert(engine.state.townDay == 2, 'townDay preserved after loadSave');

  stdout.writeln(
    'VERIFIED TownPackLoader(fr) + TownWorldEngine full day: '
    '${pack.items.length} items, ${pack.rooms.length} rooms, '
    '${pack.layout.buildings.length} buildings, ${pack.layout.streets.length} street, '
    '${pack.npcs.length} NPC, ${pack.dialogueRules.length} rules, '
    '${pack.audioManifest.length} audio entries; '
    'day 1->2 + TownSave round-trip passed.',
  );
}
