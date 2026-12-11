import 'dart:convert';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:test/test.dart';

class _PlainPack implements TownPack {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TurnsPack implements TownPack, HouseTurnsTownPack {
  _TurnsPack(this.houseTurns);

  @override
  final HouseTurns? houseTurns;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Map<String, Object?> canonical() =>
    jsonDecode(jsonEncode(_canonical)) as Map<String, Object?>;

final _canonical = <String, Object?>{
  'schemaVersion': 1,
  'slots': [
    {
      'id': 'slot_a',
      'stepName': 'step_one',
      'shape': 'elige',
      'modelLineKeys': {'yes': 'line_1', 'no': 'line_2'},
      'options': [
        {
          'id': 'yes',
          'coreItemId': 'item_x',
          'bonusItemIds': ['item_y', 'item_z'],
          'phrases': ['phrase one', 'phrase two'],
        },
        {
          'id': 'no',
          'coreItemId': 'item_w',
          'bonusItemIds': ['item_v'],
          'phrases': ['phrase three'],
        },
      ],
      'redirects': [
        {
          'phrases': ['phrase four'],
          'replayLineKey': 'line_3',
        },
      ],
      'passPhrases': ['phrase five', 'phrase six'],
    },
    {
      'id': 'slot_b',
      'stepName': 'step_two',
      'shape': 'plain',
      'options': [
        {'id': 'plain', 'coreItemId': 'item_q'},
      ],
    },
  ],
};

HouseTurns parse([Map<String, Object?>? json]) =>
    HouseTurns.fromJson(json ?? canonical());

Map<String, Object?> slot(Map<String, Object?> json, int i) =>
    (json['slots'] as List)[i] as Map<String, Object?>;

void main() {
  group('parsing', () {
    test('reads the canonical shape', () {
      final t = parse();
      expect(t.schemaVersion, 1);
      expect(t.slots, hasLength(2));
      final a = t.slots[0];
      expect(a.id, 'slot_a');
      expect(a.stepName, 'step_one');
      expect(a.shape, HouseTurnShape.elige);
      expect(a.modelLineKeys, {'yes': 'line_1', 'no': 'line_2'});
      expect(a.options, hasLength(2));
      expect(a.options[0].id, 'yes');
      expect(a.options[0].coreItemId, 'item_x');
      expect(a.options[0].bonusItemIds, ['item_y', 'item_z']);
      expect(a.options[0].phrases, ['phrase one', 'phrase two']);
      expect(a.options[1].id, 'no');
      expect(a.options[1].coreItemId, 'item_w');
      expect(a.options[1].bonusItemIds, ['item_v']);
      expect(a.options[1].phrases, ['phrase three']);
      expect(a.redirects, hasLength(1));
      expect(a.redirects[0].phrases, ['phrase four']);
      expect(a.redirects[0].replayLineKey, 'line_3');
      expect(a.passPhrases, ['phrase five', 'phrase six']);
    });

    test('absent optional fields become empty collections', () {
      final b = parse().slots[1];
      expect(b.shape, HouseTurnShape.plain);
      expect(b.modelLineKeys, isEmpty);
      expect(b.redirects, isEmpty);
      expect(b.passPhrases, isEmpty);
      expect(b.options.single.id, 'plain');
      expect(b.options.single.bonusItemIds, isEmpty);
      expect(b.options.single.phrases, isEmpty);
    });

    test('explicit null on an optional field throws', () {
      void expectNull(void Function(Map<String, Object?>) setNull) {
        final j = canonical();
        setNull(j);
        expect(() => HouseTurns.fromJson(j), throwsFormatException);
      }

      Map<String, Object?> opt(Map<String, Object?> j) =>
          (slot(j, 0)['options'] as List)[0] as Map<String, Object?>;
      Map<String, Object?> red(Map<String, Object?> j) =>
          (slot(j, 0)['redirects'] as List)[0] as Map<String, Object?>;
      expectNull((j) => slot(j, 0)['modelLineKeys'] = null);
      expectNull((j) => slot(j, 0)['options'] = null);
      expectNull((j) => slot(j, 0)['redirects'] = null);
      expectNull((j) => slot(j, 0)['passPhrases'] = null);
      expectNull((j) => opt(j)['bonusItemIds'] = null);
      expectNull((j) => opt(j)['phrases'] = null);
      expectNull((j) => red(j)['phrases'] = null);
    });

    test('schemaVersion range', () {
      expect(
        parse(canonical()..['schemaVersion'] = 9007199254740991).schemaVersion,
        9007199254740991,
      );
      for (final v in <num>[9007199254740992.0, 1e300]) {
        expect(
          () => parse(canonical()..['schemaVersion'] = v),
          throwsFormatException,
        );
      }
    });

    test('a redirect without phrases has none', () {
      final r = HouseTurnRedirect.fromJson({'replayLineKey': 'line_9'});
      expect(r.phrases, isEmpty);
    });

    test('schemaVersion 1.0 is accepted as 1', () {
      final j = canonical()..['schemaVersion'] = 1.0;
      expect(parse(j).schemaVersion, 1);
    });

    test('a higher schemaVersion is not capped; unknown keys are ignored', () {
      final j = canonical()
        ..['schemaVersion'] = 7
        ..['extra'] = 'ignored';
      slot(j, 0)['extra'] = 3;
      expect(parse(j).schemaVersion, 7);
      expect(HouseTurns.currentSchemaVersion, 1);
    });

    test('an empty slots list is fine', () {
      expect(parse({'schemaVersion': 1, 'slots': []}).slots, isEmpty);
    });

    test('slotById and slotForStep hit and miss', () {
      final t = parse();
      expect(t.slotById('slot_b'), same(t.slots[1]));
      expect(t.slotById('nope'), isNull);
      expect(t.slotForStep('step_one'), same(t.slots[0]));
      expect(t.slotForStep('nope'), isNull);
    });
  });

  group('unmodifiable', () {
    test('every collection throws on mutation', () {
      final t = parse();
      final a = t.slots[0];
      expect(() => t.slots.add(a), throwsUnsupportedError);
      expect(() => a.modelLineKeys['k'] = 'v', throwsUnsupportedError);
      expect(() => a.options.clear(), throwsUnsupportedError);
      expect(() => a.redirects.clear(), throwsUnsupportedError);
      expect(() => a.passPhrases.add('x'), throwsUnsupportedError);
      expect(() => a.options[0].bonusItemIds.add('x'), throwsUnsupportedError);
      expect(() => a.options[0].phrases.add('x'), throwsUnsupportedError);
      expect(() => a.redirects[0].phrases.add('x'), throwsUnsupportedError);
    });

    test('constructors copy their inputs', () {
      final slots = <HouseTurnSlot>[];
      final keys = {'yes': 'line_1'};
      final options = <HouseTurnOption>[];
      final redirects = <HouseTurnRedirect>[];
      final pass = ['phrase one'];
      final bonus = ['item_y'];
      final phrases = ['phrase two'];
      final option = HouseTurnOption(
        id: 'yes',
        coreItemId: 'item_x',
        bonusItemIds: bonus,
        phrases: phrases,
      );
      final redirect = HouseTurnRedirect(
        phrases: phrases,
        replayLineKey: 'line_3',
      );
      final s = HouseTurnSlot(
        id: 'slot_a',
        stepName: 'step_one',
        shape: HouseTurnShape.elige,
        modelLineKeys: keys,
        options: options,
        redirects: redirects,
        passPhrases: pass,
      );
      final t = HouseTurns(schemaVersion: 1, slots: slots);
      slots.add(s);
      keys['no'] = 'line_2';
      options.add(option);
      redirects.add(redirect);
      pass.add('phrase three');
      bonus.add('item_z');
      phrases.add('phrase four');
      expect(t.slots, isEmpty);
      expect(s.modelLineKeys, {'yes': 'line_1'});
      expect(s.options, isEmpty);
      expect(s.redirects, isEmpty);
      expect(s.passPhrases, ['phrase one']);
      expect(option.bonusItemIds, ['item_y']);
      expect(option.phrases, ['phrase two']);
      expect(redirect.phrases, ['phrase two']);
    });
  });

  group('equality', () {
    test('independent parses are equal with equal hash codes', () {
      final a = parse();
      final b = parse();
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a.slots[0], b.slots[0]);
      expect(a.slots[0].hashCode, b.slots[0].hashCode);
      expect(a.slots[0].options[0], b.slots[0].options[0]);
      expect(a.slots[0].options[0].hashCode, b.slots[0].options[0].hashCode);
      expect(a.slots[0].redirects[0], b.slots[0].redirects[0]);
      expect(
        a.slots[0].redirects[0].hashCode,
        b.slots[0].redirects[0].hashCode,
      );
    });

    test('a change in schemaVersion or a slot breaks HouseTurns equality', () {
      final base = parse();
      expect(base, isNot(parse(canonical()..['schemaVersion'] = 2)));
      final j = canonical();
      slot(j, 1)['id'] = 'slot_c';
      expect(base, isNot(parse(j)));
      final fewer = canonical()
        ..['slots'] = [(canonical()['slots'] as List).first];
      expect(base, isNot(parse(fewer)));
    });

    test('each HouseTurnSlot field matters', () {
      HouseTurnSlot changed(void Function(Map<String, Object?>) f) {
        final j = canonical();
        f(slot(j, 0));
        return parse(j).slots[0];
      }

      final base = parse().slots[0];
      expect(base, isNot(changed((s) => s['id'] = 'slot_z')));
      expect(base, isNot(changed((s) => s['stepName'] = 'step_z')));
      expect(base, isNot(changed((s) => s['shape'] = 'plain')));
      expect(
        base,
        isNot(changed((s) => (s['modelLineKeys'] as Map)['yes'] = 'line_9')),
      );
      expect(base, isNot(changed((s) => (s['options'] as List).removeLast())));
      expect(
        base,
        isNot(
          changed(
            (s) => (s['redirects'] as List)[0] = {'replayLineKey': 'line_3'},
          ),
        ),
      );
      expect(
        base,
        isNot(changed((s) => (s['passPhrases'] as List).add('phrase seven'))),
      );
    });

    test('list order matters', () {
      final j = canonical();
      slot(j, 0)['passPhrases'] = ['phrase six', 'phrase five'];
      expect(parse().slots[0], isNot(parse(j).slots[0]));
      final k = canonical();
      (slot(k, 0)['options'] as List).insert(
        0,
        (slot(k, 0)['options'] as List).removeLast(),
      );
      expect(parse().slots[0], isNot(parse(k).slots[0]));
    });

    test('each HouseTurnOption field matters', () {
      final base = HouseTurnOption(
        id: 'yes',
        coreItemId: 'item_x',
        bonusItemIds: ['item_y'],
        phrases: ['phrase one'],
      );
      expect(
        base,
        HouseTurnOption(
          id: 'yes',
          coreItemId: 'item_x',
          bonusItemIds: ['item_y'],
          phrases: ['phrase one'],
        ),
      );
      expect(
        base,
        isNot(
          HouseTurnOption(
            id: 'no',
            coreItemId: 'item_x',
            bonusItemIds: ['item_y'],
            phrases: ['phrase one'],
          ),
        ),
      );
      expect(
        base,
        isNot(
          HouseTurnOption(
            id: 'yes',
            coreItemId: 'item_q',
            bonusItemIds: ['item_y'],
            phrases: ['phrase one'],
          ),
        ),
      );
      expect(
        base,
        isNot(
          HouseTurnOption(
            id: 'yes',
            coreItemId: 'item_x',
            bonusItemIds: ['item_z'],
            phrases: ['phrase one'],
          ),
        ),
      );
      expect(
        base,
        isNot(
          HouseTurnOption(
            id: 'yes',
            coreItemId: 'item_x',
            bonusItemIds: ['item_y'],
            phrases: ['phrase two'],
          ),
        ),
      );
    });

    test('each HouseTurnRedirect field matters', () {
      final base = HouseTurnRedirect(
        phrases: ['phrase one'],
        replayLineKey: 'line_1',
      );
      expect(
        base,
        HouseTurnRedirect(phrases: ['phrase one'], replayLineKey: 'line_1'),
      );
      expect(
        base.hashCode,
        HouseTurnRedirect(
          phrases: ['phrase one'],
          replayLineKey: 'line_1',
        ).hashCode,
      );
      expect(
        base,
        isNot(
          HouseTurnRedirect(phrases: ['phrase two'], replayLineKey: 'line_1'),
        ),
      );
      expect(
        base,
        isNot(
          HouseTurnRedirect(phrases: ['phrase one'], replayLineKey: 'line_2'),
        ),
      );
    });

    test('toString names the ids', () {
      final t = parse();
      expect(t.toString(), isNotEmpty);
      expect(t.toString(), contains('slot_a'));
      expect(t.slots[0].toString(), contains('slot_a'));
      expect(t.slots[0].options[0].toString(), contains('yes'));
      expect(t.slots[0].options[0].toString(), contains('item_x'));
      expect(t.slots[0].redirects[0].toString(), contains('line_3'));
    });
  });

  group('HouseTurnShape', () {
    test('reads plain and elige and round-trips', () {
      expect(HouseTurnShape.fromJson('plain'), HouseTurnShape.plain);
      expect(HouseTurnShape.fromJson('elige'), HouseTurnShape.elige);
      for (final s in HouseTurnShape.values) {
        expect(HouseTurnShape.fromJson(s.toJson()), s);
      }
    });

    test('anything else throws FormatException', () {
      for (final bad in <Object?>['Plain', 'other', '', null, 3]) {
        expect(() => HouseTurnShape.fromJson(bad), throwsFormatException);
      }
    });
  });

  group('malformed input', () {
    void bad(String name, void Function(Map<String, Object?>) mutate) {
      test(name, () {
        final j = canonical();
        mutate(j);
        expect(() => HouseTurns.fromJson(j), throwsFormatException);
      });
    }

    test('non-map root', () {
      expect(() => HouseTurns.fromJson(null), throwsFormatException);
      expect(() => HouseTurns.fromJson('text'), throwsFormatException);
      expect(() => HouseTurns.fromJson([]), throwsFormatException);
      expect(() => HouseTurns.fromJson({1: 2}), throwsFormatException);
    });

    bad('missing schemaVersion', (j) => j.remove('schemaVersion'));
    bad('zero schemaVersion', (j) => j['schemaVersion'] = 0);
    bad('negative schemaVersion', (j) => j['schemaVersion'] = -1);
    bad('fractional schemaVersion', (j) => j['schemaVersion'] = 1.5);
    bad('string schemaVersion', (j) => j['schemaVersion'] = '1');
    bad('nan schemaVersion', (j) => j['schemaVersion'] = double.nan);
    bad('missing slots', (j) => j.remove('slots'));
    bad('slots not a list', (j) => j['slots'] = {'a': 1});
    bad('slot not a map', (j) => (j['slots'] as List)[0] = 'text');
    bad('missing slot id', (j) => slot(j, 0).remove('id'));
    bad('empty slot id', (j) => slot(j, 0)['id'] = '');
    bad('numeric slot id', (j) => slot(j, 0)['id'] = 4);
    bad('missing stepName', (j) => slot(j, 0).remove('stepName'));
    bad('empty stepName', (j) => slot(j, 0)['stepName'] = '');
    bad('missing shape', (j) => slot(j, 0).remove('shape'));
    bad('unknown shape', (j) => slot(j, 0)['shape'] = 'other');
    bad(
      'modelLineKeys non-string value',
      (j) => (slot(j, 0)['modelLineKeys'] as Map)['yes'] = 5,
    );
    bad('modelLineKeys not a map', (j) => slot(j, 0)['modelLineKeys'] = ['a']);
    bad('options not a list', (j) => slot(j, 0)['options'] = 'text');
    bad('option not a map', (j) => (slot(j, 0)['options'] as List)[0] = 1);
    bad(
      'option id not allowed',
      (j) => ((slot(j, 0)['options'] as List)[0] as Map)['id'] = 'maybe',
    );
    bad(
      'option id missing',
      (j) => ((slot(j, 0)['options'] as List)[0] as Map).remove('id'),
    );
    bad(
      'missing coreItemId',
      (j) => ((slot(j, 0)['options'] as List)[0] as Map).remove('coreItemId'),
    );
    bad(
      'empty coreItemId',
      (j) => ((slot(j, 0)['options'] as List)[0] as Map)['coreItemId'] = '',
    );
    bad(
      'phrases containing a non-string',
      (j) => ((slot(j, 0)['options'] as List)[0] as Map)['phrases'] = ['a', 2],
    );
    bad(
      'bonusItemIds not a list',
      (j) => ((slot(j, 0)['options'] as List)[0] as Map)['bonusItemIds'] = 'a',
    );
    bad('redirects not a list', (j) => slot(j, 0)['redirects'] = 3);
    bad(
      'redirect missing replayLineKey',
      (j) =>
          ((slot(j, 0)['redirects'] as List)[0] as Map).remove('replayLineKey'),
    );
    bad(
      'redirect phrases not strings',
      (j) => ((slot(j, 0)['redirects'] as List)[0] as Map)['phrases'] = [1],
    );
    bad('passPhrases not a list', (j) => slot(j, 0)['passPhrases'] = 'a');
    bad('passPhrases non-string', (j) => slot(j, 0)['passPhrases'] = [1]);
    bad('duplicate slot id', (j) => slot(j, 1)['id'] = 'slot_a');
    bad('duplicate stepName', (j) => slot(j, 1)['stepName'] = 'step_one');
    bad(
      'duplicate option id within a slot',
      (j) => ((slot(j, 0)['options'] as List)[1] as Map)['id'] = 'yes',
    );
  });

  group('TownPackHouseTurns', () {
    test('is null for a pack that implements only TownPack', () {
      final TownPack pack = _PlainPack();
      expect(pack.houseTurns, isNull);
    });

    test('returns the turns of a pack that implements HouseTurnsTownPack', () {
      final turns = parse();
      final TownPack pack = _TurnsPack(turns);
      expect(pack.houseTurns, same(turns));
    });

    test('a pack that implements it with null gives null', () {
      final TownPack pack = _TurnsPack(null);
      expect(pack.houseTurns, isNull);
    });
  });
}
