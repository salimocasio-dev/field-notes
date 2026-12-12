import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/play/family_house_beats.dart';
import 'package:feature_town/src/play/family_house_script.dart';
import 'package:feature_town/src/play/first_quest_tip.dart';
import 'package:feature_town/src/play/room_script_host.dart';
import 'package:feature_town/src/town_save_store.dart';

/// Pack-local UI history, deliberately independent of the quest save. Rolling
/// back a failed sleep or starting a new lap must never roll back these marks.
final class FirstQuestTips {
  FirstQuestTips(this._store, this._write);
  final void Function(KeyValueStore, String) _write;
  final KeyValueStore _store;
  final _used = <FirstQuestTip>{};
  bool _loaded = false;
  bool enabled = true;
  bool _openedTasks = false;
  bool _tappedWord = false;
  bool _firstShown = false;
  bool _retryPending = false;
  bool _retired = false;

  // Visit-only. A temporarily covered tip can return, a reloaded one cannot.
  FirstQuestTip? _moment;
  FirstQuestTip? _showing;
  bool _visible = false;
  bool _lineFinished = false;
  bool sheetOpen = false;
  void Function()? restartIdle;

  bool get awaitingGreeting => _moment == FirstQuestTip.greeting;

  void attach(RoomScriptHost room) {
    final script = room.script;
    if (script is! FamilyHouseScript) return;
    if (!_loaded) {
      _loaded = true;
      _load(room, script);
    }
    _start(script.tipMoment);
    room.addListener(() {
      final next = script.tipMoment;
      if (next == _moment) return;
      final old = _moment;
      if (old == FirstQuestTip.word && enabled && _visible && !_retired) {
        _retryPending = true;
        _save();
      } else if (old != null && !old.isWord && _used.add(old)) {
        // The action (or native help) can beat the end of the line.
        _save();
      }
      _start(next);
    });
  }

  void _start(FirstQuestTip? moment) {
    _moment = moment;
    _showing = null;
    _visible = false;
    _lineFinished = moment?.line == null;
  }

  void completed(String key) {
    if (key == _moment?.line) _lineFinished = true;
  }

  FirstQuestTip? get candidate {
    final tip = _moment;
    if (!enabled || !_lineFinished || tip == null || sheetOpen) return null;
    if (_showing == tip) return tip;
    if (tip.isWord) {
      if (_tappedWord || _retired) return null;
      return (tip == FirstQuestTip.word ? !_firstShown : _retryPending)
          ? tip
          : null;
    }
    if (tip == FirstQuestTip.ring && _openedTasks) return null;
    return _used.contains(tip) ? null : tip;
  }

  /// Called only after layout found space beside an on-screen target.
  void display(FirstQuestTip? tip) {
    _visible = tip != null;
    if (tip == null || tip == _showing) return;
    _showing = tip;
    if (tip == FirstQuestTip.word) {
      _firstShown = true;
    } else if (tip == FirstQuestTip.wordRetry) {
      _retireWord();
    } else {
      _used.add(tip);
    }
    _save();
  }

  void _retireWord() {
    _retryPending = false;
    _retired = true;
  }

  void dismiss() {
    if (_showing?.isWord == true) _retireWord();
    _showing = null;
    _visible = false;
    _save();
  }

  void tappedWord() {
    if (_tappedWord) return;
    _tappedWord = true;
    _retireWord();
    if (_showing?.isWord == true) _showing = null;
    _save();
  }

  void openedTasks() {
    sheetOpen = true;
    _visible = false;
    if (_moment == FirstQuestTip.ring) _showing = null;
    if (_openedTasks) return;
    _openedTasks = true;
    _used.add(FirstQuestTip.ring);
    _save();
  }

  void microphonePressed() {
    if (_moment != FirstQuestTip.microphone) return;
    _showing = null;
    _used.add(FirstQuestTip.microphone);
    _save();
  }

  void setEnabled(bool value) {
    enabled = value;
    _visible = false;
    _showing = null;
    _save();
  }

  void showAgain() {
    _used.clear();
    _firstShown = false;
    _retired = false;
    _retryPending = false;
    setEnabled(true);
  }

  void _load(RoomScriptHost room, FamilyHouseScript script) {
    try {
      final json = jsonDecode(_store.read(TownSaveStore.tipsKey) ?? 'null');
      if (json is Map && json['used'] is List) {
        enabled = json['enabled'] != false;
        _openedTasks = json['openedTasks'] == true;
        _tappedWord = json['tappedWord'] == true;
        _firstShown = json['firstShown'] == true;
        _retryPending = json['retryPending'] == true;
        _retired = json['retired'] == true;
        for (final tip in FirstQuestTip.values) {
          if ((json['used'] as List).contains(tip.name)) _used.add(tip);
        }
        return;
      }
    } on Object {
      // Unreadable settings: recover from the actual visit below.
    }
    final raw = room.houseSave.scriptState;
    final finished =
        script.laterVisit ||
        script.yieldsToFreeRoam ||
        (raw['completedQuests'] is List &&
            (raw['completedQuests'] as List).contains(
              FamilyHouseBeats.questDefs.last.id,
            ));
    for (final tip in FirstQuestTip.values) {
      final past =
          finished ||
          script.currentStep.index > tip.step.index ||
          room.houseSave.questNumber > tip.step.questNumber;
      if (tip.isWord) {
        if (past) _retireWord();
      } else if (past ||
          (tip == FirstQuestTip.greeting &&
              raw['introSpokenForStep'] == true) ||
          (tip == FirstQuestTip.microphone &&
              raw['q00MicTutorialStarted'] == true) ||
          (tip == FirstQuestTip.ownNeed &&
              script.currentStep == tip.step &&
              raw['helpShown'] == true) ||
          (tip == FirstQuestTip.bed && raw['bedroomBed'] == 'tucked_in')) {
        _used.add(tip);
      }
    }
    _save();
  }

  void _save() {
    final value = jsonEncode({
      'enabled': enabled,
      'used': _used.map((t) => t.name).toList(),
      'openedTasks': _openedTasks,
      'tappedWord': _tappedWord,
      'firstShown': _firstShown,
      'retryPending': _retryPending,
      'retired': _retired,
    });
    _write(_store, value);
  }
}
