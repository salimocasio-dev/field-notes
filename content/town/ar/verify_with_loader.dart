import 'dart:convert';
import 'dart:io';

import 'package:coqui_content/coqui_content.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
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
}

Directory _findRepoRoot() {
  var dir = Directory.current.absolute;
  while (true) {
    final marker = File('${dir.path}/content/town/ar/manifest.json');
    if (marker.existsSync()) {
      return dir;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError(
        'Could not locate content/town/ar/manifest.json from ${Directory.current.path}',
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
    pack = await loader.load('ar');
  } on TownPackValidationException catch (e) {
    stderr.writeln('TownPackLoader failed with ${e.issues.length} issue(s):');
    for (final issue in e.issues) {
      stderr.writeln('  - $issue');
    }
    exitCode = 1;
    return;
  }

  // Pack-level structural assertions.
  _assert(pack.packCode == 'ar', 'packCode == ar');
  _assert(pack.language.code == 'ar-XA', 'language.code == ar-XA');
  _assert(
    pack.language.recognitionLocale == 'ar-SA',
    'recognitionLocale == ar-SA',
  );
  _assert(
    pack.language.direction == LanguageDirection.rtl &&
        pack.language.script == 'Arab',
    'direction rtl & script Arab',
  );
  _assert(pack.language.partnerName == 'أبو كريم', 'partnerName == أبو كريم');
  _assert(
    pack.language.callAgentId == 'town_ar_proof_pack_unassigned' &&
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
  final a1Count = pack.items.values
      .where((i) => i.level == CefrLevel.a1)
      .length;
  final a2Count = pack.items.values
      .where((i) => i.level == CefrLevel.a2)
      .length;
  _assert(
    a1Count == 14 && a2Count == 4,
    'expected 14 a1 + 4 a2 items, got $a1Count + $a2Count',
  );
  _assert(pack.rooms.length == 2, 'expected 2 rooms, got ${pack.rooms.length}');
  _assert(
    pack.layout.buildings.length == 2 && pack.layout.streets.length == 1,
    'expected 2 buildings and 1 street',
  );
  _assert(
    pack.layout.streets.first.id == 'street_suq_al_hayy',
    'expected street_suq_al_hayy',
  );
  _assert(pack.npcs.length == 1, 'expected 1 NPC, got ${pack.npcs.length}');
  _assert(
    pack.npcs['baqqal']?.voiceId == 'baqqal__ar-XA',
    'baqqal voiceId == baqqal__ar-XA',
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
    final dualAcc = item.forms['dualAcc'];
    _assert(
      dualAcc != null && dualAcc.isNotEmpty,
      'missing non-empty dualAcc on ${item.id}',
    );
    if (item.tags.contains('measurable')) {
      final measureGender = item.forms['measureGender'];
      _assert(
        measureGender == 'm' || measureGender == 'f',
        'measurable item ${item.id} missing valid measureGender (m/f), got $measureGender',
      );
    }
  }
  _assert(
    pack.countWords[1]?['m'] == 'واحد' &&
        pack.countWords[1]?['f'] == 'واحدة' &&
        pack.countWords[2]?['m'] == 'اثنان' &&
        pack.countWords[2]?['f'] == 'اثنتان' &&
        pack.countWords[3]?['m'] == 'ثلاثة' &&
        pack.countWords[3]?['f'] == 'ثلاث' &&
        pack.countWords[4]?['m'] == 'أربعة' &&
        pack.countWords[4]?['f'] == 'أربع' &&
        pack.countWords[5]?['m'] == 'خمسة' &&
        pack.countWords[5]?['f'] == 'خمس',
    'countWords 1-5 Arabic agreement & reverse polarity check',
  );
  const expectedDigitWords = <String, String>{
    '0': 'صفر',
    '1': 'واحد',
    '2': 'اثنان',
    '3': 'ثلاثة',
    '4': 'أربعة',
    '5': 'خمسة',
    '6': 'ستة',
    '7': 'سبعة',
    '8': 'ثمانية',
    '9': 'تسعة',
    '10': 'عشرة',
    '11': 'أحد عشر',
    '12': 'اثنا عشر',
    '13': 'ثلاثة عشر',
    '14': 'أربعة عشر',
    '15': 'خمسة عشر',
    '16': 'ستة عشر',
    '17': 'سبعة عشر',
    '18': 'ثمانية عشر',
    '19': 'تسعة عشر',
    '20': 'عشرون',
    '30': 'ثلاثون',
    '40': 'أربعون',
    '50': 'خمسون',
    '60': 'ستون',
    '70': 'سبعون',
    '80': 'ثمانون',
    '90': 'تسعون',
    '100': 'مائة',
    '٠': 'صفر',
    '١': 'واحد',
    '٢': 'اثنان',
    '٣': 'ثلاثة',
    '٤': 'أربعة',
    '٥': 'خمسة',
    '٦': 'ستة',
    '٧': 'سبعة',
    '٨': 'ثمانية',
    '٩': 'تسعة',
    '١٠': 'عشرة',
    '١١': 'أحد عشر',
    '١٢': 'اثنا عشر',
    '١٣': 'ثلاثة عشر',
    '١٤': 'أربعة عشر',
    '١٥': 'خمسة عشر',
    '١٦': 'ستة عشر',
    '١٧': 'سبعة عشر',
    '١٨': 'ثمانية عشر',
    '١٩': 'تسعة عشر',
    '٢٠': 'عشرون',
    '٣٠': 'ثلاثون',
    '٤٠': 'أربعون',
    '٥٠': 'خمسون',
    '٦٠': 'ستون',
    '٧٠': 'سبعون',
    '٨٠': 'ثمانون',
    '٩٠': 'تسعون',
    '١٠٠': 'مائة',
  };
  _assert(
    pack.digitWords.length == 58 &&
        pack.digitWords.length == expectedDigitWords.length,
    'expected 58 digitWords, got ${pack.digitWords.length}',
  );
  for (final entry in expectedDigitWords.entries) {
    _assert(
      pack.digitWords[entry.key] == entry.value,
      'digitWords[${entry.key}] == ${entry.value}',
    );
  }

  // 2. Arabic speech normalization & top-1 matching checks.
  _assert(
    normalizeTownSpeech(pack, 'خُبْزٌ') == ' خبز ',
    'tashkeel stripping on خبز',
  );
  _assert(
    normalizeTownSpeech(pack, 'تُفَّاحَة') == ' تفاحة ',
    'tashkeel stripping on تفاحة',
  );
  _assert(
    normalizeTownSpeech(pack, 'شـــاي') == ' شاي ',
    'tatweel stripping on شاي',
  );
  _assert(
    normalizeTownSpeech(pack, 'ارز') == ' ارز ' &&
        normalizeTownSpeech(pack, 'أرز') == ' ارز ',
    'alef hamza folding on أرز',
  );
  _assert(
    normalizeTownSpeech(pack, 'اكواب') == ' اكواب ' &&
        normalizeTownSpeech(pack, 'أكواب') == ' اكواب ',
    'alef hamza folding on أكواب',
  );
  _assert(
    normalizeTownSpeech(pack, '3 تفاحات') == ' ثلاثة تفاحات ',
    'Western digit->word normalization on 3 تفاحات',
  );
  _assert(
    normalizeTownSpeech(pack, '٣ تفاحات') == ' ثلاثة تفاحات ',
    'Eastern Arabic-Indic digit->word normalization on ٣ تفاحات',
  );
  _assert(
    normalizeTownSpeech(pack, '5 أرغفة') == ' خمسة ارغفة ',
    'Western digit->word normalization on 5 أرغفة',
  );
  _assert(
    normalizeTownSpeech(pack, '٥ أرغفة') == ' خمسة ارغفة ',
    'Eastern Arabic-Indic digit->word normalization on ٥ أرغفة',
  );

  final shopRoom = pack.rooms['corner_shop_interior']!;
  final shopSceneIds = [
    for (final ta in shopRoom.touchAreas)
      if (ta.itemId != null) ta.itemId!,
  ];
  for (final pair in <(String, String)>[
    ('خُبْزٌ', 'item_bread'),
    ('تُفَّاحَة', 'item_apple'),
    ('شـــاي', 'item_tea'),
    ('ارز', 'item_rice'),
    ('اكواب', 'item_cup'),
    ('تفاحتان', 'item_apple'),
    ('تفاحتين', 'item_apple'),
    ('تفاحات', 'item_apple'),
    ('رغيفان', 'item_loaf'),
    ('رغيفين', 'item_loaf'),
    ('أرغفة', 'item_loaf'),
    ('3 تفاحات', 'item_apple'),
    ('٣ تفاحات', 'item_apple'),
    ('5 أرغفة', 'item_loaf'),
    ('٥ أرغفة', 'item_loaf'),
  ]) {
    final res = matchTopOneSpeech(
      pack: pack,
      result: SpeechResult(alternatives: [pair.$1], confidence: 0.94),
      targetWordId: pair.$2,
      sceneItemIds: shopSceneIds,
    );
    _assert(
      res.kind == TownSpeechOutcomeKind.accepted &&
          res.matchedItemId == pair.$2,
      'matchTopOneSpeech("${pair.$1}") should accept ${pair.$2}, got $res',
    );
  }

  // 3. Full simulated day on TownWorldEngine + PalabrasStore.
  final clock = _FakeClock(
    DateTime.utc(2026, 12, 2, 9, 0).millisecondsSinceEpoch,
  );
  final kv = _MemKv();
  final progress = PalabrasStore(kv, clock, language: pack.language);
  String progressKeyFor(String itemId) => pack.items[itemId]!.progressKey;
  final rng = Mulberry32(543);

  const quietOptions = <TownPromptOption>[
    TownPromptOption(
      id: 'rule_quiet_shop_staples',
      label: 'أريد خبزاً وحليباً من فضلك.',
      clipId: 'ar_quiet_staples',
    ),
    TownPromptOption(
      id: 'rule_quiet_shop_fruit',
      label: 'أريد تفاحتين وكوب شاي من فضلك.',
      clipId: 'ar_quiet_fruit',
    ),
  ];

  final engine = TownWorldEngine(
    pack: pack,
    progress: progress,
    clock: clock,
    rng: rng,
    interactionConfig: const TownInteractionConfig(
      quietReplyOptionsBySpeaker: {'baqqal': quietOptions},
    ),
  );

  // Free tap at Home: zero progress mutation.
  final windowTap = engine.dispatch(const TapObject('ta_home_window'));
  _assert(
    windowTap is TownObjectReactedEvent &&
        windowTap.itemId == 'item_window' &&
        windowTap.clipId == 'tap_window',
    'free tap window',
  );
  final keyTap = engine.dispatch(const TapObject('ta_home_key'));
  _assert(
    keyTap is TownObjectReactedEvent &&
        keyTap.itemId == 'item_key' &&
        keyTap.clipId == 'tap_key',
    'free tap key',
  );
  _assert(
    !progress.isMet(progressKeyFor('item_window')) &&
        !progress.isMet(progressKeyFor('item_key')),
    'free taps must not mark progress met',
  );

  // Travel to Corner Shop.
  final travelShop = engine.dispatch(const TravelTo('corner_shop'));
  _assert(
    travelShop is TownTravelledEvent &&
        engine.state.currentBuildingId == 'corner_shop' &&
        engine.state.currentRoomId == 'corner_shop_interior',
    'travel to corner_shop',
  );

  // NPC morning greeting.
  final greet = engine.dispatch(const TapPerson('baqqal'));
  _assert(
    greet is TownDialogueEvent &&
        greet.speakerId == 'baqqal' &&
        greet.ruleId == 'rule_greet_baqqal_morning' &&
        greet.clipId == 'ar_g_morning' &&
        greet.text == 'صباح الخير! ماذا تحتاج هذا الصباح؟',
    'baqqal morning greet: $greet',
  );

  // Listening challenge for item_water.
  final listenPrompt1 = engine.startListeningChallenge(
    targetWordId: 'item_water',
    speakerId: 'baqqal',
  );
  _assert(
    listenPrompt1.kind == TownPromptKind.listening &&
        listenPrompt1.options.length >= 3 &&
        listenPrompt1.options.length <= 4 &&
        listenPrompt1.text == 'هل تحتاج زجاجة ماء اليوم؟',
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
    !progress.isMet(progressKeyFor('item_water')) &&
        progress.word(progressKeyFor('item_water')) == null,
    'RepeatPrompt and WalkAway incur zero misses',
  );

  engine.startListeningChallenge(
    targetWordId: 'item_water',
    speakerId: 'baqqal',
  );
  final listenPass = engine.dispatch(const SubmitListeningPick('item_water'));
  _assert(
    listenPass is TownListeningOutcomeEvent &&
        listenPass.correct &&
        listenPass.targetWordId == 'item_water',
    'listening pick item_water passes',
  );
  _assert(
    progress.isMet(progressKeyFor('item_water')) &&
        progress.word(progressKeyFor('item_water'))!.ear.bien == 1 &&
        !progress.isMet('item_water'),
    'Skill.ear graded ok: true for item_water',
  );

  // Speaking challenge: item_apple (dual "تفاحتان" + Eastern Arabic-Indic "٣ تفاحات").
  final applePrompt = engine.startSpeakingChallenge(
    targetWordId: 'item_apple',
    speakerId: 'baqqal',
  );
  _assert(
    applePrompt.kind == TownPromptKind.speaking &&
        applePrompt.text == 'هل تريد التفاحة اليوم؟',
    'speaking prompt for item_apple: ${applePrompt.text}',
  );
  final appleDualPass = engine.dispatch(
    SubmitSpeech(SpeechResult(alternatives: ['تفاحتان'], confidence: 0.95)),
  );
  _assert(
    appleDualPass is TownSpeechOutcomeEvent &&
        appleDualPass.kind == TownSpeechOutcomeKind.accepted &&
        appleDualPass.responseText == 'ممتاز! تفضل التفاحة.',
    'dual speaking outcome for item_apple: $appleDualPass',
  );
  _assert(
    progress.isMet(progressKeyFor('item_apple')) &&
        progress.word(progressKeyFor('item_apple'))!.mouth.bien == 1 &&
        !progress.isMet('item_apple'),
    'Skill.mouth graded ok: true for item_apple',
  );

  engine.startSpeakingChallenge(
    targetWordId: 'item_apple',
    speakerId: 'baqqal',
  );
  final appleNumPass = engine.dispatch(
    SubmitSpeech(SpeechResult(alternatives: ['٣ تفاحات'], confidence: 0.95)),
  );
  _assert(
    appleNumPass is TownSpeechOutcomeEvent &&
        appleNumPass.kind == TownSpeechOutcomeKind.accepted,
    'Eastern Arabic-Indic plural speaking outcome for item_apple: $appleNumPass',
  );

  // Speaking challenge: tashkeel "خُبْزٌ" -> item_bread.
  engine.startSpeakingChallenge(
    targetWordId: 'item_bread',
    speakerId: 'baqqal',
  );
  final breadPass = engine.dispatch(
    SubmitSpeech(SpeechResult(alternatives: ['خُبْزٌ'], confidence: 0.94)),
  );
  _assert(
    breadPass is TownSpeechOutcomeEvent &&
        breadPass.kind == TownSpeechOutcomeKind.accepted &&
        breadPass.responseText == 'ممتاز! تفضل الخبز.',
    'tashkeel speaking outcome for item_bread: $breadPass',
  );

  // Wrong valid scene item for item_loaf -> zero penalty -> retry succeeds.
  engine.startSpeakingChallenge(targetWordId: 'item_loaf', speakerId: 'baqqal');
  final wrongItemEv = engine.dispatch(
    SubmitSpeech(SpeechResult(alternatives: ['كوب'], confidence: 0.92)),
  );
  _assert(
    wrongItemEv is TownSpeechOutcomeEvent &&
        wrongItemEv.kind == TownSpeechOutcomeKind.wrongValidItem &&
        wrongItemEv.matchedItemId == 'item_cup' &&
        wrongItemEv.responseText == 'عفواً، الكوب؟ هل تريد شيئاً آخر؟',
    'wrongValidItem for item_loaf/cup: $wrongItemEv',
  );
  _assert(
    !progress.isMet(progressKeyFor('item_loaf')) &&
        progress.word(progressKeyFor('item_loaf')) == null,
    'zero progress penalty before confirm on wrongValidItem',
  );
  engine.retrySpeakingPrompt();
  final loafPass = engine.dispatch(
    SubmitSpeech(SpeechResult(alternatives: ['رغيفان'], confidence: 0.96)),
  );
  _assert(
    loafPass is TownSpeechOutcomeEvent &&
        loafPass.kind == TownSpeechOutcomeKind.accepted,
    'retry with "رغيفان" succeeds',
  );

  // Unrecognized ASR ("عفواً؟" and low confidence) -> zero miss.
  engine.startSpeakingChallenge(targetWordId: 'item_milk', speakerId: 'baqqal');
  final pardonUnrec = engine.dispatch(
    SubmitSpeech(SpeechResult(alternatives: ['عفواً؟'], confidence: 0.9)),
  );
  _assert(
    pardonUnrec is TownSpeechOutcomeEvent &&
        pardonUnrec.kind == TownSpeechOutcomeKind.unrecognized &&
        pardonUnrec.responseText == 'عفواً؟ هل يمكنك الإعادة من فضلك؟' &&
        pardonUnrec.clipId == 'ar_asr_pardon',
    'unrecognized "عفواً؟": $pardonUnrec',
  );
  final lowConfEv = engine.dispatch(
    SubmitSpeech(SpeechResult(alternatives: ['حليب'], confidence: 0.2)),
  );
  _assert(
    lowConfEv is TownSpeechOutcomeEvent &&
        lowConfEv.kind == TownSpeechOutcomeKind.unrecognized &&
        lowConfEv.clipId == 'ar_asr_pardon',
    'low confidence unrecognized: $lowConfEv',
  );
  _assert(
    !progress.isMet(progressKeyFor('item_milk')) &&
        progress.word(progressKeyFor('item_milk')) == null,
    'unrecognized ASR incurs zero miss',
  );
  engine.dispatch(const WalkAway());

  // Template rendering checks via renderDialogueTemplate.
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
    renderRule('rule_tap_object', 'item_apple') == 'التفاحة',
    'rule_tap_object apple',
  );
  _assert(
    renderRule('rule_prompt_shop_countable', 'item_apple') ==
        'هل تريد التفاحة اليوم؟',
    'rule_prompt_shop_countable apple',
  );
  _assert(
    renderRule('rule_prompt_shop_measurable', 'item_water') ==
        'هل تحتاج زجاجة ماء اليوم؟',
    'rule_prompt_shop_measurable water',
  );
  _assert(
    renderRule('rule_prompt_home', 'item_window') ==
        'انظر إلى النافذة في البيت.',
    'rule_prompt_home window',
  );
  _assert(
    renderRule('rule_order_singular_1', 'item_loaf') == 'أريد رغيف من فضلك.',
    'rule_order_singular_1 loaf',
  );
  _assert(
    renderRule('rule_order_dual_2', 'item_apple') == 'أريد تفاحتين من فضلك.',
    'rule_order_dual_2 apple',
  );
  _assert(
    renderRule('rule_order_dual_2', 'item_loaf') == 'أريد رغيفين من فضلك.',
    'rule_order_dual_2 loaf',
  );
  final pluralRuleCount = rulesById['rule_order_plural_3_5']!.criteria['count'];
  _assert(
    pluralRuleCount is List &&
        pluralRuleCount.length == 3 &&
        pluralRuleCount[0] == 3 &&
        pluralRuleCount[1] == 4 &&
        pluralRuleCount[2] == 5,
    'rule_order_plural_3_5 criteria.count == [3, 4, 5], got $pluralRuleCount',
  );
  _assert(
    renderRule('rule_order_measure_1', 'item_coffee') ==
        'أريد فنجان قهوة من فضلك.',
    'rule_order_measure_1 coffee',
  );
  _assert(
    renderRule('rule_speech_accepted', 'item_bread') == 'ممتاز! تفضل الخبز.',
    'rule_speech_accepted bread',
  );
  _assert(
    renderRule('rule_speech_wrong_item', 'item_cup') ==
        'عفواً، الكوب؟ هل تريد شيئاً آخر؟',
    'rule_speech_wrong_item cup',
  );
  _assert(
    renderRule('rule_speech_missed', 'item_milk') == 'حسناً، سأعطيك الحليب.',
    'rule_speech_missed milk',
  );
  final pluralRendered = renderRule('rule_order_plural_3_5', 'item_apple');
  _assert(
    pluralRendered.startsWith('أريد ') &&
        pluralRendered.contains('تفاحات') &&
        pluralRendered.endsWith(' من فضلك.'),
    'rule_order_plural_3_5 renders {item:plural} as تفاحات: $pluralRendered',
  );

  // Quiet mode at A2: speaking -> listening (ear only, mouth.n == 0), quietChoice 2-tap zero credit.
  progress.presume(const [], const [], const [], cefr: 'a2');
  engine.setQuietMode(true);
  final quietListen = engine.startSpeakingChallenge(
    targetWordId: 'item_cheese',
    speakerId: 'baqqal',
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
    progress.word(progressKeyFor('item_cheese'))!.ear.bien == 1 &&
        progress.word(progressKeyFor('item_cheese'))!.mouth.n == 0 &&
        !progress.isMet('item_cheese'),
    'Quiet mode grades ear only, never Skill.mouth',
  );

  final quietGreet = engine.dispatch(const TapPerson('baqqal'));
  _assert(
    quietGreet is TownDialogueEvent &&
        engine.state.activePrompt?.kind == TownPromptKind.quietChoice,
    'Quiet mode A2 greeting opens quietChoice bubbles',
  );
  final wordsCountBeforeBubble = progress.words.length;
  final previewEv = engine.dispatch(
    const SubmitQuietBubble('rule_quiet_shop_staples'),
  );
  _assert(
    previewEv is TownQuietReplyEvent &&
        engine.armedQuietBubbleOptionId == 'rule_quiet_shop_staples',
    '1st tap arms quiet bubble',
  );
  final confirmEv = engine.dispatch(
    const SubmitQuietBubble('rule_quiet_shop_staples'),
  );
  _assert(
    confirmEv is TownQuietReplyEvent &&
        engine.state.activePrompt == null &&
        progress.words.length == wordsCountBeforeBubble &&
        !progress.isMet('rule_quiet_shop_staples'),
    '2nd tap confirms quiet bubble with zero progress credit',
  );

  // Travel Home & Sleep -> townDay 1 -> 2, morning, TownSave JSON round-trip.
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
    'VERIFIED TownPackLoader(ar) + TownWorldEngine full day: '
    '${pack.items.length} items, ${pack.rooms.length} rooms, '
    '${pack.layout.buildings.length} buildings, ${pack.layout.streets.length} street, '
    '${pack.npcs.length} NPC, ${pack.dialogueRules.length} rules, '
    '${pack.audioManifest.length} audio entries; '
    'day 1->2 + TownSave round-trip passed.',
  );
}
