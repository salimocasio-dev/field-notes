part of '../town_pack_loader.dart';

const _deepEq = DeepCollectionEquality();

Map<String, Object?> _freezeMap(Map<String, Object?> source) =>
    Map.unmodifiable({
      for (final e in source.entries) e.key: _freezeValue(e.value),
    });

Object? _freezeValue(Object? value) => switch (value) {
  Map<String, Object?> m => _freezeMap(m),
  Map m => Map.unmodifiable({
    for (final e in m.entries) e.key: _freezeValue(e.value),
  }),
  List l => List.unmodifiable([for (final v in l) _freezeValue(v)]),
  Set s => Set.unmodifiable({for (final v in s) _freezeValue(v)}),
  _ => value,
};

/// A single schema or semantic validation failure found while loading a Town pack.
final class TownPackValidationIssue {
  const TownPackValidationIssue({
    required this.code,
    required this.path,
    required this.message,
  });

  final String code;
  final String path;
  final String message;

  @override
  bool operator ==(Object other) =>
      other is TownPackValidationIssue &&
      other.code == code &&
      other.path == path &&
      other.message == message;

  @override
  int get hashCode => Object.hash(TownPackValidationIssue, code, path, message);

  @override
  String toString() => '[$code] $path: $message';
}

/// Exception thrown by [TownPackLoader.load] when a Town pack fails loading or validation.
final class TownPackValidationException implements FormatException {
  TownPackValidationException(
    this.packCode,
    List<TownPackValidationIssue> issues,
  ) : issues = List.unmodifiable(issues);

  final String packCode;
  final List<TownPackValidationIssue> issues;

  @override
  String get message => issues.map((issue) => issue.toString()).join('; ');

  @override
  Object? get source => packCode;

  @override
  int? get offset => null;

  @override
  String toString() => 'TownPackValidationException($packCode): $message';
}

/// An immutable audio clip entry loaded from `audio_manifest.json`.
final class TownAudioEntry {
  TownAudioEntry({
    required this.clipId,
    required this.path,
    this.speakerId,
    this.voiceId,
    this.text,
    this.style,
    Map<String, Object?> metadata = const {},
  }) : metadata = _freezeMap(metadata);

  final String clipId;
  final String path;
  final String? speakerId;
  final String? voiceId;
  final String? text;
  final String? style;
  final Map<String, Object?> metadata;

  @override
  bool operator ==(Object other) =>
      other is TownAudioEntry &&
      other.clipId == clipId &&
      other.path == path &&
      other.speakerId == speakerId &&
      other.voiceId == voiceId &&
      other.text == text &&
      other.style == style &&
      _deepEq.equals(other.metadata, metadata);

  @override
  int get hashCode => Object.hash(
    TownAudioEntry,
    clipId,
    path,
    speakerId,
    voiceId,
    text,
    style,
    _deepEq.hash(metadata),
  );

  @override
  String toString() => 'TownAudioEntry($clipId, $path)';
}

/// A validated, deeply immutable [TownPack] resolved through its `"extends"` chain.
final class LoadedTownPack implements TownPack {
  LoadedTownPack({
    required this.packCode,
    this.extendsPackCode,
    required List<String> inheritanceChain,
    required this.language,
    required this.layout,
    required Map<String, TownItem> items,
    required Map<String, TownRoomLayout> rooms,
    required Map<String, TownNpc> npcs,
    required List<TownDialogueRule> dialogueRules,
    required Map<int, Map<String, String>> countWords,
    required Map<String, String> digitWords,
    required Map<String, String> signs,
    Map<String, TownAudioEntry> audioManifest = const {},
  }) : inheritanceChain = List.unmodifiable(inheritanceChain),
       items = Map.unmodifiable(items),
       rooms = Map.unmodifiable(rooms),
       npcs = Map.unmodifiable(npcs),
       dialogueRules = List.unmodifiable(dialogueRules),
       countWords = Map.unmodifiable({
         for (final entry in countWords.entries)
           entry.key: Map<String, String>.unmodifiable(entry.value),
       }),
       digitWords = Map.unmodifiable(digitWords),
       signs = Map.unmodifiable(signs),
       audioManifest = Map.unmodifiable(audioManifest);

  final String packCode;
  final String? extendsPackCode;
  final List<String> inheritanceChain;
  final Map<String, TownAudioEntry> audioManifest;

  @override
  final Language language;

  @override
  final TownLayout layout;

  @override
  final Map<String, TownItem> items;

  @override
  final Map<String, TownRoomLayout> rooms;

  @override
  final Map<String, TownNpc> npcs;

  @override
  final List<TownDialogueRule> dialogueRules;

  @override
  final Map<int, Map<String, String>> countWords;

  @override
  final Map<String, String> digitWords;

  @override
  final Map<String, String> signs;

  @override
  bool operator ==(Object other) =>
      other is LoadedTownPack &&
      other.packCode == packCode &&
      other.extendsPackCode == extendsPackCode &&
      _deepEq.equals(other.inheritanceChain, inheritanceChain) &&
      other.language == language &&
      other.layout == layout &&
      _deepEq.equals(other.items, items) &&
      _deepEq.equals(other.rooms, rooms) &&
      _deepEq.equals(other.npcs, npcs) &&
      _deepEq.equals(other.dialogueRules, dialogueRules) &&
      _deepEq.equals(other.countWords, countWords) &&
      _deepEq.equals(other.digitWords, digitWords) &&
      _deepEq.equals(other.signs, signs) &&
      _deepEq.equals(other.audioManifest, audioManifest);

  @override
  int get hashCode => Object.hash(
    LoadedTownPack,
    packCode,
    extendsPackCode,
    _deepEq.hash(inheritanceChain),
    language,
    layout,
    _deepEq.hash(items),
    _deepEq.hash(rooms),
    _deepEq.hash(npcs),
    _deepEq.hash(dialogueRules),
    _deepEq.hash(countWords),
    _deepEq.hash(digitWords),
    _deepEq.hash(signs),
    _deepEq.hash(audioManifest),
  );

  @override
  String toString() =>
      'LoadedTownPack($packCode, items: ${items.length}, rooms: ${rooms.length}, '
      'npcs: ${npcs.length}, rules: ${dialogueRules.length})';
}

final class _ParsedManifest {
  _ParsedManifest({
    required this.packCode,
    required this.extendsPackCode,
    required this.fileOverrides,
    required this.roomPaths,
    required this.language,
    required this.signs,
  });

  final String packCode;
  final String? extendsPackCode;
  final Map<String, String> fileOverrides;
  final List<String> roomPaths;
  final Map<String, Object?>? language;
  final Map<String, Object?>? signs;
}

final class _PlacesLayer {
  _PlacesLayer({
    required this.nodes,
    required this.streets,
    required this.buildings,
    required this.signs,
  });

  final Map<String, Map<String, Object?>>? nodes;
  final Map<String, Map<String, Object?>>? streets;
  final Map<String, Map<String, Object?>>? buildings;
  final Map<String, Object?>? signs;
}

final class _LayerData {
  _LayerData({
    required this.packCode,
    required this.language,
    required this.manifestSigns,
    required this.items,
    required this.places,
    required this.npcs,
    required this.dialogueRules,
    required this.rooms,
    required this.numbers,
    required this.fileSigns,
    required this.audioManifest,
    required this.manifestPath,
    required this.placesPath,
    required this.signsPath,
    required this.numbersPath,
  });

  final String packCode;
  final Map<String, Object?>? language;
  final Map<String, Object?>? manifestSigns;
  final Map<String, Map<String, Object?>>? items;
  final _PlacesLayer? places;
  final Map<String, Map<String, Object?>>? npcs;
  final Map<String, Map<String, Object?>>? dialogueRules;
  final Map<String, Map<String, Object?>> rooms;
  final Map<String, Object?>? numbers;
  final Map<String, Object?>? fileSigns;
  final Map<String, Map<String, Object?>>? audioManifest;
  final String manifestPath;
  final String placesPath;
  final String signsPath;
  final String numbersPath;
}

final class _MergedPackData {
  _MergedPackData({
    required this.language,
    required this.items,
    required this.dialogueRules,
    required this.nodes,
    required this.streets,
    required this.buildings,
    required this.npcs,
    required this.countWords,
    required this.digitWords,
    required this.rooms,
    required this.signs,
    required this.audioManifest,
  });

  final Map<String, Object?> language;
  final Map<String, Map<String, Object?>> items;
  final Map<String, Map<String, Object?>> dialogueRules;
  final Map<String, Map<String, Object?>> nodes;
  final Map<String, Map<String, Object?>> streets;
  final Map<String, Map<String, Object?>> buildings;
  final Map<String, Map<String, Object?>> npcs;
  final Map<String, Object?> countWords;
  final Map<String, Object?> digitWords;
  final Map<String, Map<String, Object?>> rooms;
  final Map<String, Object?> signs;
  final Map<String, Map<String, Object?>> audioManifest;
}

final class _TemplatePlaceholder {
  const _TemplatePlaceholder({required this.root, this.modifier});

  final String root;
  final String? modifier;
}
