// What to record and what it costs: pack loading, slice selection, prices.
//
// Pure Dart (dart: libraries only). Nothing here talks to the network.
// No Spanish text and no clip id lives in this file: they come from the pack
// (`content/town/es/`).

import 'dart:convert';
import 'dart:io';

/// The model page 31 section 2.1 names. The manifest must say the same.
const requiredModel = 'gemini-3.8-flash-tts';

/// Salim's Dec 5, 2026 approval for the whole of Wave 1, in US dollars.
/// There is no flag to raise it.
const approvedCapUsd = 1.00;

/// The hard limit of audio-plus-thinking tokens one call may bill, sent as
/// `generationConfig.maxOutputTokens`. It is our addition to page 31 section
/// 2.1's example: without it one long answer could pass the cap, because the
/// cap is checked before the call. 1024 tokens is about 41 seconds of audio;
/// the longest day1 clip is under 4 seconds, and the rest leaves room for
/// thinking tokens.
const maxOutputTokens = 1024;

/// Audio output is metered at 25 tokens per second (page 31 section 6.1).
const audioTokensPerSecond = 25;

/// USD per 1M tokens (page 31 section 6.1).
class Price {
  const Price(this.inputPerM, this.outputPerM);
  final double inputPerM;
  final double outputPerM;

  /// The price of one clip: [inputTokens] of text and [seconds] of audio.
  double clip(int inputTokens, double seconds) =>
      inputTokens * inputPerM / 1e6 +
      seconds * audioTokensPerSecond * outputPerM / 1e6;
}

/// Page 31 section 6.1. Through Dec 31, 2026.
const batch2026 = Price(0.25, 4.50);
const standard2026 = Price(0.50, 9.00);

/// From 2027-01-01 (UTC) everything doubles.
const batch2027 = Price(0.50, 9.00);
const standard2027 = Price(1.00, 18.00);

/// The first instant of 2027, UTC.
final _newPrices = DateTime.utc(2027);

/// The synchronous endpoint is billed at the Standard price on [date].
Price standardPriceOn(DateTime date) =>
    date.toUtc().isBefore(_newPrices) ? standard2026 : standard2027;

/// One slice of the town: which rooms, who speaks, which events are heard.
class TownSlice {
  const TownSlice({
    required this.id,
    required this.rooms,
    required this.buildingId,
    required this.timeBlock,
    required this.speakerId,
    required this.level,
    required this.events,
  });
  final String id;
  final List<String> rooms;
  final String buildingId;
  final String timeBlock;
  final String speakerId;
  final String level;
  final Set<String> events;
}

/// Page 34 section 1.1, beats 1 and 2: Mamá in the front yard, then the living
/// room, Day-1 morning. The events are the only ones the Town engine fires
/// today that a beat-1/2 learner can hear (greet, intro, poke, prompt and the
/// speech outcomes; `scene_beat`, `need_cue` and
/// `grow_up_sendoff` are fired by nothing on Day 1 in these rooms).
const day1 = TownSlice(
  id: 'day1',
  rooms: ['family_house_front', 'family_house_living'],
  buildingId: 'family_house',
  timeBlock: 'morning',
  speakerId: 'mama',
  level: 'a1',
  events: {
    'greet',
    'intro',
    'poke',
    'prompt',
    'unrecognized',
    'speech_accepted',
    'speech_missed',
    'wrong_item',
  },
);

const slices = {'day1': day1};

/// A fault in the pack or the slice. Printed, then exit 1.
class PlanError implements Exception {
  PlanError(this.message);
  final String message;
  @override
  String toString() => message;
}

enum ClipSource { wordTap, line }

/// One clip to record, as the manifest describes it.
class ClipSpec {
  const ClipSpec({
    required this.id,
    required this.source,
    required this.path,
    required this.voiceId,
    required this.text,
    required this.style,
    required this.seconds,
    required this.inputTokens,
    this.voice,
    this.castSpeed,
  });
  final String id;
  final ClipSource source;
  final String path;
  final String voiceId;
  final String? voice;
  final CastSpeed? castSpeed;
  final String text;

  /// The style sent to the model (the pacing label already replaced).
  final String style;
  final double seconds;
  final int inputTokens;

  /// Estimated cost at [price] (no retake buffer).
  double usd(Price price) => price.clip(inputTokens, seconds);
}

/// What `buildPlan` found.
class Plan {
  Plan({
    required this.slice,
    required this.model,
    required this.dialect,
    required this.retakeBuffer,
    required this.speakerName,
    required this.clips,
    required this.silentRuleIds,
    required this.manifestWave1,
    this.hasCastRegistry = false,
  });
  final TownSlice slice;
  final String model;
  final String dialect;
  final double retakeBuffer;

  /// The speaker's name from `npcs.json` (its id when the pack has no name).
  final String speakerName;
  final List<ClipSpec> clips;
  final bool hasCastRegistry;

  /// The speaker's matching rules that have no clip (templates with slots).
  final List<String> silentRuleIds;

  /// The manifest's own Wave 1 batch estimate, for comparison only.
  final Map<String, Object?> manifestWave1;

  double seconds() => clips.fold(0.0, (a, c) => a + c.seconds);
  double usd(Price price) => clips.fold(0.0, (a, c) => a + c.usd(price));

  Map<String, int> perVoice() {
    final out = <String, int>{};
    for (final c in clips) {
      out[c.voiceId] = (out[c.voiceId] ?? 0) + 1;
    }
    return Map.fromEntries(
      out.entries.toList()..sort((a, b) => a.key.compareTo(b.key)),
    );
  }
}

Object? _readJson(String path) {
  final file = File(path);
  if (!file.existsSync()) throw PlanError('missing pack file: $path');
  try {
    return jsonDecode(file.readAsStringSync());
  } on FormatException catch (e) {
    throw PlanError('not valid JSON: $path (${e.message})');
  } on FileSystemException catch (e) {
    throw PlanError('cannot read $path (${e.message})');
  }
}

Map<String, Object?> _map(Object? v, String what) =>
    v is Map<String, Object?> ? v : throw PlanError('$what is not an object');

List<Object?> _list(Object? v, String what) =>
    v is List<Object?> ? v : throw PlanError('$what is not a list');

typedef CastSpeed = ({String name, num multiplier, String guidance});
typedef _CastSlot = ({String speaker, String? voice, CastSpeed speed});

final _storedVoice = RegExp(r'^voice_[a-z0-9]+$');
final _prebuiltVoice = RegExp(r'^[A-Za-z][A-Za-z0-9_-]*$');

bool _isStoredVoice(Object? voice) =>
    voice is String && _storedVoice.stringMatch(voice) == voice;

bool _isPrebuiltVoice(Object? voice) =>
    voice is String &&
    !voice.startsWith('voice_') &&
    _prebuiltVoice.stringMatch(voice) == voice;

bool _positiveNumber(Object? value) =>
    value is num && value.isFinite && value > 0;

Map<String, _CastSlot>? _loadCast(String packDir, String dialect) {
  final path = '$packDir/cast_voices.json';
  final type = FileSystemEntity.typeSync(path, followLinks: false);
  if (type == FileSystemEntityType.notFound) return null;
  if (type != FileSystemEntityType.file) {
    throw PlanError('expected a regular cast_voices.json file: $path');
  }
  final data = _map(_readJson(path), 'cast_voices.json');
  if (data['schemaVersion'] is! int ||
      data['schemaVersion'] != 1 ||
      data['packCode'] != dialect.split('-').first ||
      data['provider'] != 'google_gemini_tts' ||
      data['model'] != requiredModel) {
    throw PlanError(
      'cast_voices.json has an invalid schemaVersion, packCode, provider or model',
    );
  }
  final presets = <String, CastSpeed>{};
  final rawPresets = _map(data['speedPresets'], 'cast speedPresets');
  for (final MapEntry(key: name, value: raw) in rawPresets.entries) {
    final preset = _map(raw, 'cast speed preset $name');
    final multiplier = preset['multiplier'];
    final guidance = preset['styleGuidance'];
    if (name.trim().isEmpty ||
        !_positiveNumber(multiplier) ||
        guidance is! String ||
        guidance.trim().isEmpty) {
      throw PlanError(
        'invalid multiplier or styleGuidance for cast preset "$name"',
      );
    }
    presets[name] = (
      name: name,
      multiplier: multiplier as num,
      guidance: guidance.trim(),
    );
  }
  if (presets.isEmpty) {
    throw PlanError('cast speedPresets must contain at least one preset');
  }

  final cast = <String, _CastSlot>{};
  final speakerPattern = RegExp(r'^[A-Za-z0-9_]+$');
  final dialectPattern = RegExp(r'^[A-Za-z0-9-]+$');
  for (final raw in _list(data['voices'], 'cast voices')) {
    final entry = _map(raw, 'cast voice');
    final slot = entry['slotId'];
    final speaker = entry['characterId'];
    final slotDialect = entry['dialect'];
    if (speaker is! String ||
        speakerPattern.stringMatch(speaker) != speaker ||
        slotDialect is! String ||
        dialectPattern.stringMatch(slotDialect) != slotDialect ||
        slot is! String ||
        slot != '${speaker}__$slotDialect') {
      throw PlanError('invalid cast slotId "$slot"');
    }
    if (cast.containsKey(slot)) {
      throw PlanError('duplicate cast slotId "$slot"');
    }
    final speed = presets[entry['speed']];
    if (speed == null) throw PlanError('unknown cast speed preset for $slot');
    if (entry['speedMultiplier'] != speed.multiplier) {
      throw PlanError(
        'cast speedMultiplier for $slot must match preset ${speed.name}',
      );
    }
    final voice = entry['voiceId'];
    final kind = entry['voiceKind'];
    final status = entry['status'];
    if (status == 'active') {
      if (!(kind == 'stored_custom' && _isStoredVoice(voice) ||
          kind == 'prebuilt' && _isPrebuiltVoice(voice))) {
        throw PlanError('invalid active cast voiceId or voiceKind for $slot');
      }
    } else if (status != 'pending' ||
        kind != 'unassigned' ||
        !entry.containsKey('voiceId') ||
        voice != null) {
      throw PlanError(
        'invalid pending cast voice for $slot: expected an unassigned null voiceId',
      );
    }
    cast[slot] = (speaker: speaker, voice: voice as String?, speed: speed);
  }
  return cast;
}

Map<String, String> _loadVoiceOverrides(
  String? path,
  Map<String, _CastSlot>? cast,
) {
  if (path == null) return {};
  final raw = _map(_readJson(path), 'voices file');
  final voices = <String, String>{};
  for (final MapEntry(key: slot, value: voice) in raw.entries) {
    if (cast != null && !cast.containsKey(slot)) {
      throw PlanError('unknown voice slot override "$slot"');
    }
    if (!_isStoredVoice(voice) && !(cast != null && _isPrebuiltVoice(voice))) {
      throw PlanError('invalid Gemini voice override for $slot');
    }
    voices[slot] = voice as String;
  }
  return voices;
}

String _castStyle(String style, List<String> pacing, String guidance) {
  // Strip the pack's old pacing directives, preserving clip-specific cues.
  for (final directive in [...pacing, guidance]) {
    final phrase = directive.trim().replaceFirst(RegExp(r'\.+$'), '');
    if (phrase.isNotEmpty) {
      style = style.replaceAll('$phrase.', '').replaceAll(phrase, '');
    }
  }
  final cues = style
      .replaceAll(
        'unhurried doting grandmother cadence',
        'doting grandmother cadence',
      )
      .trim()
      .replaceFirst(RegExp(r'^[.,;:\s]+'), '');
  if (cues.isEmpty) return guidance;
  final separator = RegExp(r'[.!?]$').hasMatch(guidance) ? ' ' : '. ';
  return '$guidance$separator$cues';
}

/// A manifest `path` must stay inside the output folder.
bool pathIsSafe(String path) {
  if (path.isEmpty || path.startsWith('/') || path.startsWith(r'\')) {
    return false;
  }
  if (RegExp(r'^[A-Za-z]:').hasMatch(path)) return false;
  return !path.split(RegExp(r'[/\\]')).contains('..');
}

/// Reads the pack at [packDir] and selects the clips of [slice], in order:
/// 1. word taps (rooms in order, touch areas in order, the item's clip),
/// 2. the speaker's lines (dialogue rules in file order that have a clip).
/// Deduplicated by clip id. Only Wave 1 clips are selected.
Plan buildPlan(String packDir, TownSlice slice, {String? voicesPath}) {
  final manifest = _map(_readJson('$packDir/audio_manifest.json'), 'manifest');
  final model = manifest['model'];
  if (model != requiredModel) {
    throw PlanError(
      'audio_manifest.json model is "$model", it must be $requiredModel',
    );
  }
  final dialect = manifest['dialect'];
  if (dialect is! String || !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(dialect)) {
    throw PlanError('audio_manifest.json has no usable "dialect"');
  }
  final estimate = _map(manifest['costEstimate'], 'costEstimate');
  final waves = _map(estimate['waves'], 'costEstimate.waves');
  final wave1 = _map(waves['wave1_a1'], 'costEstimate.waves.wave1_a1');
  final pacingLabel = wave1['pacingStandard'];
  final pacingStyle = wave1['pacingBaselineStyle'];
  if (pacingLabel is! String || pacingStyle is! String) {
    throw PlanError('wave1_a1 has no pacingStandard / pacingBaselineStyle');
  }
  final buffer = estimate['retakeBufferMultiplier'];
  if (buffer is! num) {
    throw PlanError('costEstimate.retakeBufferMultiplier is missing');
  }
  final clips = _map(manifest['clips'], 'manifest clips');
  final cast = _loadCast(packDir, dialect);
  final overrides = _loadVoiceOverrides(voicesPath, cast);
  final assigned = <String, String>{};
  if (cast != null) {
    for (final MapEntry(key: id, value: raw) in clips.entries) {
      final clip = _map(raw, 'clip $id');
      final slot = clip['voiceId'];
      final entry = cast[slot];
      if (entry == null || entry.speaker != clip['speakerId']) {
        throw PlanError('clip $id has no matching cast slot: $slot');
      }
      final voice = overrides[slot] ?? entry.voice;
      if (voice == null) continue;
      final previous = assigned.putIfAbsent(
        voice.toLowerCase(),
        () => entry.speaker,
      );
      if (previous != entry.speaker) {
        throw PlanError(
          'duplicate Gemini voice for $previous and ${entry.speaker}',
        );
      }
    }
  }
  final pacing = [
    for (final wave in waves.values)
      if (wave is Map<String, Object?>)
        for (final key in ['pacingStandard', 'pacingBaselineStyle'])
          if (wave[key] case final String directive) directive,
  ];

  final items = <String, Map<String, Object?>>{};
  for (final i in _list(
    _map(_readJson('$packDir/items.json'), 'items.json')['items'],
    'items',
  )) {
    final item = _map(i, 'an item');
    items['${item['id']}'] = item;
  }

  final picked = <String, ClipSource>{}; // insertion order is the plan order
  void pick(String id, ClipSource source) {
    final clip = clips[id];
    if (clip == null) {
      throw PlanError(
        'clip "$id" is selected but missing from audio_manifest.json',
      );
    }
    final meta = _map(_map(clip, 'clip $id')['metadata'], 'clip $id metadata');
    if (meta['wave'] != 1) return; // only Wave 1 is approved
    picked.putIfAbsent(id, () => source);
  }

  // 1. Word taps.
  for (final room in slice.rooms) {
    final data = _map(_readJson('$packDir/rooms/$room.json'), 'room $room');
    for (final t in _list(data['touchAreas'], 'touchAreas of $room')) {
      final item = items['${_map(t, 'a touch area')['itemId']}'];
      final forms = item?['forms'];
      final clipId = forms is Map ? forms['clipId'] : null;
      if (clipId is String) pick(clipId, ClipSource.wordTap);
    }
  }

  // 2. The speaker's lines.
  final silent = <String>[];
  final rules = _list(
    _map(_readJson('$packDir/dialogue_rules.json'), 'rules')['rules'],
    'rules',
  );
  for (final r in rules) {
    final rule = _map(r, 'a rule');
    final c = _map(rule['criteria'], 'criteria of ${rule['id']}');
    if (c['speaker'] != slice.speakerId || c['level'] != slice.level) continue;
    if (!slice.events.contains(c['event'])) continue;
    if (c.containsKey('building') && c['building'] != slice.buildingId) {
      continue;
    }
    if (c.containsKey('timeBlock') && c['timeBlock'] != slice.timeBlock) {
      continue;
    }
    if (c.containsKey('room') && !slice.rooms.contains(c['room'])) continue;
    final clipId = rule['clipId'];
    if (clipId is String) {
      pick(clipId, ClipSource.line);
    } else {
      silent.add('${rule['id']}');
    }
  }

  var speakerName = slice.speakerId;
  final npcs = _map(_readJson('$packDir/npcs.json'), 'npcs.json')['npcs'];
  for (final n in _list(npcs, 'npcs')) {
    final npc = _map(n, 'an npc');
    if (npc['id'] == slice.speakerId && npc['name'] is String) {
      speakerName = npc['name'] as String;
    }
  }

  final specs = <ClipSpec>[];
  final legacySpeakers = <String, String>{};
  for (final e in picked.entries) {
    final clip = _map(clips[e.key], 'clip ${e.key}');
    final meta = _map(clip['metadata'], 'metadata of ${e.key}');
    final path = clip['path'];
    if (path is! String || !pathIsSafe(path)) {
      throw PlanError('clip "${e.key}" has an unsafe path: $path');
    }
    final voice = clip['voiceId'];
    final text = clip['text'];
    final style = clip['style'];
    final dur = meta['dur'];
    final tok = meta['tok'];
    if (voice is! String || text is! String || style is! String) {
      throw PlanError('clip "${e.key}" lacks voiceId, text or style');
    }
    if (dur is! num || tok is! num) {
      throw PlanError('clip "${e.key}" lacks metadata dur / tok');
    }
    final castSlot = cast?[voice];
    final effectiveVoice = overrides[voice] ?? castSlot?.voice;
    if (cast == null && effectiveVoice != null) {
      final speaker = switch (clip['speakerId']) {
        final String speaker => speaker,
        _ => voice,
      };
      final previous = legacySpeakers.putIfAbsent(
        effectiveVoice,
        () => speaker,
      );
      if (previous != speaker) {
        throw PlanError('duplicate Gemini voice for $previous and $speaker');
      }
    }
    specs.add(
      ClipSpec(
        id: e.key,
        source: e.value,
        path: path,
        voiceId: voice,
        voice: effectiveVoice,
        castSpeed: castSlot?.speed,
        text: text,
        style: castSlot != null
            ? _castStyle(style, pacing, castSlot.speed.guidance)
            : (style == pacingLabel || style == '$pacingLabel.')
            ? pacingStyle
            : style,
        seconds: dur.toDouble(),
        inputTokens: tok.toInt(),
      ),
    );
  }

  return Plan(
    slice: slice,
    model: requiredModel,
    dialect: dialect,
    retakeBuffer: buffer.toDouble(),
    speakerName: speakerName,
    clips: specs,
    silentRuleIds: silent,
    manifestWave1: wave1,
    hasCastRegistry: cast != null,
  );
}
