import 'package:coqui_content/src/town_pack/town_cast_voices.dart';
import 'package:coqui_content/src/town_pack/town_pack_json.dart'
    show readFiniteDouble;
import 'package:coqui_content/src/town_pack/town_pack_models.dart'
    show TownPackValidationIssue;

TownCastVoices? parseTownCastVoices(
  Object decoded, {
  required String packCode,
  required String path,
  required List<TownPackValidationIssue> issues,
}) {
  try {
    final json = _CastVoiceObject(decoded, path);
    final version = json.integer('schemaVersion');
    if (version != 1) {
      json.invalid('schemaVersion', 'Unsupported version; expected integer 1.');
    }
    if (json.string('packCode') != packCode) {
      json.invalid('packCode', 'Must match the declaring pack "$packCode".');
    }

    final rawPresets = json.object('speedPresets');
    if (rawPresets.fields.isEmpty) {
      json.invalid('speedPresets', 'Must contain at least one speed preset.');
    }
    final presets = <String, TownCastSpeedPreset>{};
    for (final name in rawPresets.fields.keys) {
      if (name.trim().isEmpty) {
        json.invalid('speedPresets', 'Preset names must be non-blank.');
      }
      final preset = rawPresets.object(name);
      presets[name] = TownCastSpeedPreset(
        multiplier: preset.multiplier('multiplier'),
        styleGuidance: preset.string('styleGuidance'),
      );
    }

    final slotIds = <String>{};
    final voices = <TownCastVoice>[
      for (final (index, rawVoice) in json.array('voices').indexed)
        _parseVoice(
          _CastVoiceObject(rawVoice, '$path.voices[$index]'),
          presets,
          slotIds,
        ),
    ];
    return TownCastVoices(
      schemaVersion: version,
      packCode: packCode,
      language: json.string('language'),
      defaultDialect: json.string('defaultDialect'),
      provider: json.string('provider'),
      model: json.string('model'),
      accountProfile: json.string('accountProfile'),
      speedPresets: presets,
      voices: voices,
    );
  } on FormatException catch (error) {
    issues.add(
      TownPackValidationIssue(
        code: 'invalid_cast_voices',
        path: error.source?.toString() ?? path,
        message: error.message,
      ),
    );
    return null;
  }
}

TownCastVoice _parseVoice(
  _CastVoiceObject json,
  Map<String, TownCastSpeedPreset> presets,
  Set<String> slotIds,
) {
  final slotId = json.string('slotId');
  final characterId = json.string('characterId');
  final dialect = json.string('dialect');
  if (slotId != '${characterId}__$dialect') {
    json.invalid('slotId', 'Must have the form characterId__dialect.');
  }
  if (!slotIds.add(slotId)) {
    json.invalid('slotId', 'Duplicate voice slot "$slotId".');
  }

  final speed = json.string('speed');
  final preset = presets[speed];
  if (preset == null) json.invalid('speed', 'Unknown speed preset "$speed".');
  final speedMultiplier = json.multiplier('speedMultiplier');
  if (speedMultiplier != preset.multiplier) {
    json.invalid('speedMultiplier', 'Must match the multiplier for "$speed".');
  }

  final status = json.string('status');
  final voiceKind = json.string('voiceKind');
  final voiceId = json.nullableString('voiceId');
  switch (status) {
    case 'active':
      if (voiceKind != 'stored_custom' && voiceKind != 'prebuilt') {
        json.invalid(
          'voiceKind',
          'An active voice must be stored_custom or prebuilt.',
        );
      }
      if (voiceId == null || voiceId.trim().isEmpty) {
        json.invalid(
          'voiceId',
          'An active voice must have a non-blank voiceId.',
        );
      }
    case 'pending':
      if (voiceKind != 'unassigned') {
        json.invalid('voiceKind', 'A pending voice must be unassigned.');
      }
      if (voiceId != null) {
        json.invalid('voiceId', 'A pending voice must have a null voiceId.');
      }
    default:
      json.invalid('status', 'Must be active or pending.');
  }

  return TownCastVoice(
    slotId: slotId,
    characterId: characterId,
    dialect: dialect,
    earTrainingDialect: json.nullableString('earTrainingDialect'),
    languageCode: json.string('languageCode'),
    fallbackLanguageCode: json.nullableString('fallbackLanguageCode'),
    voiceId: voiceId,
    voiceKind: voiceKind,
    speed: speed,
    speedMultiplier: speedMultiplier,
    status: status,
    wave: json.integer('wave'),
    overrideDialects: [
      for (final (index, value) in json.array('overrideDialects').indexed)
        _nonBlankString(value, '${json.path}.overrideDialects[$index]'),
    ],
    notes: json.nullableString('notes'),
  );
}

final class _CastVoiceObject {
  _CastVoiceObject(Object? raw, this.path)
    : fields = raw is Map<String, Object?>
          ? raw
          : _invalid(path, 'Must be a JSON object.');

  final Map<String, Object?> fields;
  final String path;

  _CastVoiceObject object(String key) =>
      _CastVoiceObject(fields[key], '$path.$key');

  String string(String key) => _nonBlankString(fields[key], '$path.$key');

  String? nullableString(String key) {
    final value = fields[key];
    if (value is String) return value;
    if (value == null && fields.containsKey(key)) return null;
    invalid(key, 'Must be a string or null.');
  }

  int integer(String key) {
    final value = fields[key];
    if (value is int) return value;
    invalid(key, 'Must be an integer.');
  }

  double multiplier(String key) {
    final value = readFiniteDouble(fields[key]);
    if (value != null && value > 0) return value;
    invalid(key, 'Must be a positive finite number.');
  }

  List<Object?> array(String key) {
    final value = fields[key];
    if (value is List<Object?>) return value;
    invalid(key, 'Must be a JSON array.');
  }

  Never invalid(String key, String message) => _invalid('$path.$key', message);
}

String _nonBlankString(Object? value, String path) =>
    value is String && value.trim().isNotEmpty
    ? value
    : _invalid(path, 'Must be a non-blank string.');

Never _invalid(String path, String message) =>
    throw FormatException(message, path);
