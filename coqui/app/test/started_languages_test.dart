// A language counts as started with saved progress or a Town save that records a made character
// (`StartedLanguageStores`, the `progressStores` the languages sheet reads).
import 'dart:convert';

import 'package:app/src/started_languages.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/coqui_progress.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:flutter_test/flutter_test.dart';

String _save({bool created = true}) => jsonEncode(
  TownSave(
    townDay: 1,
    timeBlock: TownTimeBlock.morning,
    currentBuildingId: 'family_house',
    currentRoomId: 'family_living',
    money: 0,
    slumpLevel: 0,
    appearance: CharacterAppearance(
      bodyId: 'kid_default',
      skinToneId: 'tone_2',
      hairId: 'hair_1',
      hairColorId: 'black',
      accentColorId: 'coral',
    ),
    worldFlags: {'characterCreated': created},
    normalDailyNeedTarget: 3,
    lastRealDayUtc: '2026-12-08',
  ).toJson(),
);

class _Rig {
  _Rig({Map<String, String> towns = const {}}) {
    for (final e in towns.entries) {
      spaces['town_${e.key}'] = FakeKeyValueStore({'town_save': e.value});
    }
    inner = ProgressStores(
      FakeKeyValueStore(),
      FakeClock(DateTime.utc(2026, 12, 8).millisecondsSinceEpoch),
    );
    started = StartedLanguageStores(
      inner,
      (space) => spaces.putIfAbsent(space, FakeKeyValueStore.new),
      () => const ['es', 'fr', 'ar'],
    );
  }

  final Map<String, KeyValueStore> spaces = {};
  late final ProgressStores inner;
  late final StartedLanguageStores started;
}

void main() {
  test('a language with no word and no character is not started', () {
    final rig = _Rig();
    expect(rig.started.hasProgress('es'), isFalse);
    expect(rig.started.hasProgress('fr'), isFalse);
    expect(rig.started.languagesWithProgress, isEmpty);
  });

  test('a made Town character starts its language, with no word saved', () {
    final rig = _Rig(towns: {'es': _save(), 'ar': _save()});
    expect(rig.inner.hasProgress('es'), isFalse);
    expect(rig.started.hasProgress('es'), isTrue);
    expect(rig.started.hasProgress('ar'), isTrue);
    expect(rig.started.hasProgress('fr'), isFalse);
    expect(rig.started.languagesWithProgress, ['es', 'ar']);
  });

  test('saved words start a language, listed first and once', () {
    final rig = _Rig(towns: {'es': _save(), 'fr': _save()});
    rig.inner.forLanguage(Language.spanish).heard('hola', save: true);
    expect(rig.started.hasProgress('es'), isTrue);
    expect(rig.started.languagesWithProgress.where((c) => c == 'es'), ['es']);
    expect(rig.started.languagesWithProgress, containsAll(['es', 'fr']));
    expect(rig.started.languagesWithProgress.first, 'es');
  });

  test('an unreadable save, one with no character, or a language with no '
      'Town is not started, and nothing throws', () {
    final rig = _Rig(
      towns: {'es': '{not json', 'fr': _save(created: false), 'ar': '[1, 2]'},
    );
    for (final code in ['es', 'fr', 'ar', 'xx', 'it']) {
      expect(rig.started.hasProgress(code), isFalse, reason: code);
      expect(rig.started.townCharacterMade(code), isFalse, reason: code);
    }
    expect(rig.started.languagesWithProgress, isEmpty);
  });

  test('a region code is read as its language, and a storage that throws '
      'is not started', () {
    final rig = _Rig(towns: {'fr': _save()});
    expect(rig.started.townCharacterMade('fr-FR'), isTrue);
    final failing = StartedLanguageStores(
      rig.inner,
      (_) => throw StateError('storage closed'),
      () => const ['es'],
    );
    expect(failing.hasProgress('es'), isFalse);
    expect(failing.languagesWithProgress, isEmpty);
  });

  test('everything else is the stores it wraps', () {
    final rig = _Rig();
    expect(rig.started.currentLanguageCode, 'es');
    rig.started.currentLanguageCode = 'fr';
    expect(rig.inner.currentLanguageCode, 'fr');
    expect(rig.started.streak, rig.inner.streak);
    expect(rig.started.minutes, rig.inner.minutes);
    expect(
      identical(
        rig.started.forLanguage(Language.spanish),
        rig.inner.forLanguage(Language.spanish),
      ),
      isTrue,
    );
  });
}
