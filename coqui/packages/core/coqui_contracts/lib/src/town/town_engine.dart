import 'package:coqui_contracts/src/language.dart';
import 'package:coqui_contracts/src/town/town_entities.dart';
import 'package:coqui_contracts/src/town/town_layout.dart';
import 'package:coqui_contracts/src/town/town_state.dart';
import 'package:coqui_contracts/src/town/town_commands.dart';
import 'package:coqui_contracts/src/town/town_events.dart';

/// Language-specific Town content pack consumed by [TownEngine] and renderers.
abstract interface class TownPack {
  Language get language;
  TownLayout get layout;
  Map<String, TownItem> get items;
  Map<String, TownRoomLayout> get rooms;
  Map<String, TownNpc> get npcs;
  List<TownDialogueRule> get dialogueRules;
  Map<int, Map<String, String>> get countWords;
  Map<String, String> get digitWords;
  Map<String, String> get signs;
}

/// Optional interface for a [TownPack] that knows which of its clips have a
/// recorded audio file.
///
/// Kept separate from [TownPack] (same pattern as `DeletableKeyValueStore` and
/// `CallProgressStore`): adding a member to [TownPack] would break every pack
/// implemented in other packages. Read it through
/// [TownPackRecordedClips.recordedClipIds].
abstract interface class RecordedClipsTownPack {
  /// The ids of the clips that have a recorded audio file in this pack.
  Set<String> get recordedClipIds;
}

/// Recorded-clip lookup on [TownPack], delegating to [RecordedClipsTownPack].
extension TownPackRecordedClips on TownPack {
  /// The ids of the clips with a recorded audio file when this pack implements
  /// [RecordedClipsTownPack], or null when the pack does not say (the caller
  /// keeps its own rule).
  Set<String>? get recordedClipIds {
    final pack = this;
    return pack is RecordedClipsTownPack
        ? (pack as RecordedClipsTownPack).recordedClipIds
        : null;
  }
}

/// Lookups by saved name on [TownPack].
extension TownPackProgressKeys on TownPack {
  /// Every item whose [TownItemProgressKey.progressKey] equals [key], sorted
  /// by id, as an unmodifiable list; empty when none does. `'banco'` in the es
  /// pack gives `item_bank` and `item_park_bench`.
  ///
  /// [key] is compared exactly as given: pass a saved name
  /// (`wordProgressKey(word)`). An item id is never a saved name, so it finds
  /// nothing.
  List<TownItem> itemsForProgressKey(String key) {
    final found = [
      for (final item in items.values)
        if (item.progressKey == key) item,
    ]..sort((a, b) => a.id.compareTo(b.id));
    return List.unmodifiable(found);
  }
}

/// Core pure-Dart Town world state machine.
abstract interface class TownEngine {
  TownSnapshot get state;
  Stream<TownSnapshot> get changes;
  TownEvent dispatch(TownCommand cmd);
  TownSave exportSave();
  void loadSave(TownSave save);
}
