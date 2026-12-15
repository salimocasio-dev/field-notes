import 'package:collection/collection.dart' show ListEquality, MapEquality;

/// An immutable cast voice table from the Town pack layer that declared it.
final class TownCastVoices {
  TownCastVoices({
    required this.schemaVersion,
    required this.packCode,
    required this.language,
    required this.defaultDialect,
    required this.provider,
    required this.model,
    required this.accountProfile,
    required Map<String, TownCastSpeedPreset> speedPresets,
    required List<TownCastVoice> voices,
  }) : speedPresets = Map.unmodifiable(speedPresets),
       voices = List.unmodifiable(voices);

  final int schemaVersion;
  final String packCode;
  final String language;
  final String defaultDialect;
  final String provider;
  final String model;
  final String accountProfile;
  final Map<String, TownCastSpeedPreset> speedPresets;
  final List<TownCastVoice> voices;

  static const _presetEquality = MapEquality<String, TownCastSpeedPreset>();
  static const _voiceEquality = ListEquality<TownCastVoice>();

  @override
  bool operator ==(Object other) =>
      other is TownCastVoices &&
      other.schemaVersion == schemaVersion &&
      other.packCode == packCode &&
      other.language == language &&
      other.defaultDialect == defaultDialect &&
      other.provider == provider &&
      other.model == model &&
      other.accountProfile == accountProfile &&
      _presetEquality.equals(other.speedPresets, speedPresets) &&
      _voiceEquality.equals(other.voices, voices);

  @override
  int get hashCode => Object.hash(
    schemaVersion,
    packCode,
    language,
    defaultDialect,
    provider,
    model,
    accountProfile,
    _presetEquality.hash(speedPresets),
    _voiceEquality.hash(voices),
  );
}

/// The synthesis assignment and dialect metadata for one cast voice slot.
final class TownCastVoice {
  TownCastVoice({
    required this.slotId,
    required this.characterId,
    required this.dialect,
    required this.earTrainingDialect,
    required this.languageCode,
    required this.fallbackLanguageCode,
    required this.voiceId,
    required this.voiceKind,
    required this.speed,
    required this.speedMultiplier,
    required this.status,
    required this.wave,
    required List<String> overrideDialects,
    required this.notes,
  }) : overrideDialects = List.unmodifiable(overrideDialects);

  final String slotId;
  final String characterId;
  final String dialect;
  final String? earTrainingDialect;
  final String languageCode;
  final String? fallbackLanguageCode;
  final String? voiceId;
  final String voiceKind;
  final String speed;
  final double speedMultiplier;
  final String status;
  final int wave;
  final List<String> overrideDialects;
  final String? notes;

  static const _dialectEquality = ListEquality<String>();

  @override
  bool operator ==(Object other) =>
      other is TownCastVoice &&
      other.slotId == slotId &&
      other.characterId == characterId &&
      other.dialect == dialect &&
      other.earTrainingDialect == earTrainingDialect &&
      other.languageCode == languageCode &&
      other.fallbackLanguageCode == fallbackLanguageCode &&
      other.voiceId == voiceId &&
      other.voiceKind == voiceKind &&
      other.speed == speed &&
      other.speedMultiplier == speedMultiplier &&
      other.status == status &&
      other.wave == wave &&
      _dialectEquality.equals(other.overrideDialects, overrideDialects) &&
      other.notes == notes;

  @override
  int get hashCode => Object.hash(
    slotId,
    characterId,
    dialect,
    earTrainingDialect,
    languageCode,
    fallbackLanguageCode,
    voiceId,
    voiceKind,
    speed,
    speedMultiplier,
    status,
    wave,
    _dialectEquality.hash(overrideDialects),
    notes,
  );
}

/// A named pacing option's multiplier and delivery guidance.
final class TownCastSpeedPreset {
  const TownCastSpeedPreset({
    required this.multiplier,
    required this.styleGuidance,
  });

  final double multiplier;
  final String styleGuidance;

  @override
  bool operator ==(Object other) =>
      other is TownCastSpeedPreset &&
      other.multiplier == multiplier &&
      other.styleGuidance == styleGuidance;

  @override
  int get hashCode => Object.hash(multiplier, styleGuidance);
}
