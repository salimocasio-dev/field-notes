import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_town/src/room/room_speech_turn.dart';
import 'package:flutter_test/flutter_test.dart';

TownItem _item(
  String id,
  String lemma, {
  Map<String, String> forms = const {},
  List<String> synonyms = const [],
}) => TownItem(
  id: id,
  lemma: lemma,
  kind: ItemKind.values.first,
  level: CefrLevel.a1,
  forms: forms,
  synonyms: synonyms,
);

final _pack = FakeTownPack(
  language: Language.spanish,
  items: {
    'target': _item(
      'target',
      'vaso',
      forms: {'plural': 'vasos', 'gender': 'masculine', 'article': 'el'},
      synonyms: ['copa'],
    ),
    'bed': _item('bed', 'cama'),
    'cupboard': _item('cupboard', 'mueble'),
    'dresser': _item('dresser', 'mueble'),
    'locked': _item('locked', 'llave'),
    'home': _item('home', 'radio'),
  },
);

TownTouchArea _area(String id, String? itemId) =>
    TownTouchArea(id: id, itemId: itemId, x: 0, y: 0, w: 1, h: 1);

({TownSpeechOutcomeKind kind, String? matchedItemId}) _grade(
  String? said, {
  String? error,
  double? confidence,
}) => RoomSpeechTurn.evaluateLocalA1Speech(
  pack: _pack,
  result: SpeechResult(
    alternatives: [?said],
    error: error,
    confidence: confidence,
  ),
  targetId: 'target',
  touchAreas: [
    _area('a_target', 'target'),
    _area('a_dresser', 'dresser'),
    _area('a_cupboard', 'cupboard'),
    _area('a_bed', 'bed'),
    _area('a_locked', 'locked'),
    _area('a_bare', null),
  ],
  lockedTouchAreaIds: const {'a_locked'},
  homeItemIds: const ['home', 'target'],
);

void main() {
  const accepted = (
    kind: TownSpeechOutcomeKind.accepted,
    matchedItemId: 'target',
  );
  const missed = (kind: TownSpeechOutcomeKind.missed, matchedItemId: null);
  const unrecognized = (
    kind: TownSpeechOutcomeKind.unrecognized,
    matchedItemId: null,
  );

  test('the target is accepted by lemma, form or synonym', () {
    expect(_grade('vaso'), accepted);
    expect(_grade(' Vasos '), accepted);
    expect(_grade('copa'), accepted);
  });

  test('gender and article are not ways to say the item', () {
    expect(_grade('masculine'), missed);
    expect(_grade('el'), missed);
  });

  test('another item of the room is a wrong valid item', () {
    expect(_grade('cama'), (
      kind: TownSpeechOutcomeKind.wrongValidItem,
      matchedItemId: 'bed',
    ));
    expect(_grade('radio'), (
      kind: TownSpeechOutcomeKind.wrongValidItem,
      matchedItemId: 'home',
    ));
  });

  test('the first matching item by sorted id wins', () {
    expect(_grade('mueble').matchedItemId, 'cupboard');
  });

  test('a locked touch area does not count', () {
    expect(_grade('llave'), missed);
  });

  test('a word that is nothing in the room is a miss', () {
    expect(_grade('perro'), missed);
  });

  test('low or broken confidence and errors are unrecognized', () {
    expect(_grade('vaso', confidence: 0.49), unrecognized);
    expect(_grade('vaso', confidence: double.nan), unrecognized);
    expect(_grade('vaso', confidence: double.infinity), unrecognized);
    expect(_grade('vaso', error: 'network'), unrecognized);
    expect(_grade(null), unrecognized);
    expect(_grade('   '), unrecognized);
  });

  test('enough confidence and a blank error are graded', () {
    expect(_grade('vaso', confidence: 0.5), accepted);
    expect(_grade('vaso', error: ' '), accepted);
  });
}
