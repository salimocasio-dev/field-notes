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

/// Core pure-Dart Town world state machine.
abstract interface class TownEngine {
  TownSnapshot get state;
  Stream<TownSnapshot> get changes;
  TownEvent dispatch(TownCommand cmd);
  TownSave exportSave();
  void loadSave(TownSave save);
}
