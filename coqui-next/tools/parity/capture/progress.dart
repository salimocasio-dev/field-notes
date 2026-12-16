import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_progress/coqui_progress.dart';
import 'package:coqui_progress/src/study_calendar.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

List<Json> schedulerScenarios() {
  final initialWords = {
    'pan': {
      'w': 'pan',
      'ear': {
        ...SkillRecord().toJson(),
        'n': 4,
        'bien': 4,
        'etapa': 4,
        'paso': 3,
        'gap': 2,
        'ultima': baseMs - 2 * dayMs,
        'due': baseMs,
        'aciertos': [
          baseMs - 20 * dayMs,
          baseMs - 5 * dayMs,
          baseMs - 2 * dayMs,
        ],
      },
    },
  };

  Json run(String id, List<(int, bool, int?)> grades, {bool legacy = false}) {
    final kv = wordStorage(initialWords);
    final clock = FakeClock(baseMs);
    final store = PalabrasStore(
      kv,
      clock,
      utcOffset: Duration.zero,
      palabrasJsScheduler: legacy,
    );
    addTearDown(store.dispose);
    final steps = <Json>[];
    for (final (atMs, ok, responseMs) in grades) {
      clock.now = atMs;
      final result = store.answer('pan', Skill.ear, ok: ok, ms: responseMs);
      steps.add(
        step('answer', {
          'atMs': atMs,
          'word': 'pan',
          'skill': 'ear',
          'ok': ok,
          'responseMs': responseMs,
        }, result.toJson()),
      );
    }
    if (legacy) {
      final reloaded = PalabrasStore(kv, clock, utcOffset: Duration.zero);
      addTearDown(reloaded.dispose);
      steps.add(
        step('reload', {
          'legacyScheduler': false,
        }, reloaded.word('pan')!.ear.toJson()),
      );
    }
    return scenario(id, {
      'initialWords': initialWords,
      'utcOffsetMinutes': 0,
      'startMs': baseMs,
      'legacyScheduler': legacy,
    }, steps);
  }

  return [
    run('on_time_2000_ms', [(baseMs, true, 2000)]),
    run('on_time_2001_ms', [(baseMs, true, 2001)]),
    run('three_misses', [
      for (var n = 0; n < 3; n++) (baseMs + n * 10 * minuteMs, false, null),
    ]),
    run('legacy_park_and_clear', [
      for (var n = 0; n < 3; n++) (baseMs + n * 10 * minuteMs, false, null),
    ], legacy: true),
  ];
}

List<Json> calendarScenarios() {
  Json capture(String id, DateTime start, {int? fixedOffsetMinutes}) {
    final calendar = StudyCalendar(
      fixedOffsetMinutes == null ? null : Duration(minutes: fixedOffsetMinutes),
    );
    final atMs = start.millisecondsSinceEpoch;
    final due = calendar.nextMorning(atMs);
    final local = calendar.dateAt(due);
    expect(local.hour, 4);
    final elapsedHours = (due - atMs) / (60 * minuteMs);
    if (id == 'spring_forward') expect(elapsedHours, 23);
    if (id == 'fall_back') expect(elapsedHours, 25);
    return scenario(
      id,
      {'fixedOffsetMinutes': fixedOffsetMinutes},
      [
        step(
          'nextMorning',
          {'atMs': atMs},
          {
            'startDayKey': calendar.dayKey(atMs),
            'nextDayKey': calendar.dayKey(due),
            'dueMs': due,
            'civilHour': local.hour,
            'startOffsetMinutes':
                fixedOffsetMinutes ?? start.toLocal().timeZoneOffset.inMinutes,
            'dueOffsetMinutes':
                fixedOffsetMinutes ?? local.timeZoneOffset.inMinutes,
            'elapsedHours': elapsedHours,
          },
        ),
      ],
    );
  }

  return [
    capture('spring_forward', DateTime.utc(2026, 3, 7, 9)),
    capture('fall_back', DateTime.utc(2026, 10, 31, 8)),
    capture(
      'fixed_offset',
      DateTime.utc(2026, 3, 7, 22, 45),
      fixedOffsetMinutes: 345,
    ),
  ];
}

List<Json> placementScenarios() => [
  for (final skill in [Skill.read, Skill.mouth]) _capturePlacement(skill),
];

Json _capturePlacement(Skill skill) {
  final other = skill == Skill.read ? Skill.mouth : Skill.read;
  final initialWords = {
    'sol': {
      'w': 'sol',
      skill.name: {'etapa': 2, 'n': 1, 'bien': 1, 'due': baseMs},
    },
    'luna': {
      'w': 'luna',
      'primera': baseMs - dayMs,
      'met': true,
      'recheck': true,
      'ear': {'etapa': 2, 'n': 4, 'due': baseMs},
      other.name: {'etapa': 2, 'bien': 1, 'extra': 'other skill'},
      skill.name: {'extra': 'target skill'},
    },
  };
  final kv = wordStorage(initialWords);
  final clock = FakeClock(baseMs);
  final store = PalabrasStore(kv, clock, utcOffset: Duration.zero);
  addTearDown(store.dispose);
  const words = ['luna', 'sol', 'nube', 'LUNA', '  nube  ', 'mar'];
  const minDays = 2;
  const maxDays = 5;
  final rng = FakeRng(seed);

  final placed = store.presumeSkillSpread(
    skill,
    words,
    rng: rng,
    minDays: minDays,
    maxDays: maxDays,
  );
  final afterPlacement = wordsOf(store);
  final drawsAfterPlacement = rng.draws;
  final skipped = store.presumeSkillSpread(
    skill,
    words,
    rng: rng,
    minDays: minDays,
    maxDays: maxDays,
  );
  final reloaded = PalabrasStore(kv, clock, utcOffset: Duration.zero);
  addTearDown(reloaded.dispose);
  expect(placed, ['luna', 'nube', 'mar']);
  expect(skipped, isEmpty);
  expect(wordsOf(reloaded), afterPlacement);
  return scenario(
    skill.name,
    {
      'startMs': baseMs,
      'utcOffsetMinutes': 0,
      'seed': seed,
      'initialWords': initialWords,
    },
    [
      step(
        'presumeSkillSpread',
        {
          'skill': skill.name,
          'words': words,
          'minDays': minDays,
          'maxDays': maxDays,
        },
        {
          'placed': placed,
          'words': afterPlacement,
          'draws': drawsAfterPlacement,
        },
      ),
      step(
        'presumeSkillSpread',
        {
          'skill': skill.name,
          'words': words,
          'minDays': minDays,
          'maxDays': maxDays,
        },
        {'placed': skipped, 'words': wordsOf(store), 'draws': rng.draws},
      ),
      step('reload', {}, {
        'matchesPlacement': reloaded.export() == store.export(),
      }),
    ],
  );
}

List<Json> wordKeyScenarios() {
  Json merge(String id, Json initialWords, String from, String into) {
    final kv = wordStorage(initialWords);
    final clock = FakeClock(baseMs);
    final store = PalabrasStore(kv, clock);
    addTearDown(store.dispose);
    final input = {'from': from, 'into': into};
    final changed = store.mergeWordKey(from, into);
    final after = wordsOf(store);
    final reloaded = PalabrasStore(kv, clock);
    addTearDown(reloaded.dispose);
    expect(wordsOf(reloaded), after);
    return scenario(
      id,
      {'startMs': baseMs, 'initialWords': initialWords},
      [
        step('mergeWordKey', input, {'changed': changed, 'words': after}),
        step('reload', {}, {'words': wordsOf(reloaded)}),
        step('mergeWordKey', input, {
          'changed': reloaded.mergeWordKey(from, into),
          'words': wordsOf(reloaded),
        }),
      ],
    );
  }

  final idOnly = {
    'item_bed': {
      'w': 'item_bed',
      'primera': 25,
      'oida': 2,
      'met': true,
      'recheck': true,
      'ear': {'etapa': 2, 'due': baseMs},
      'annotation': ['retained'],
    },
  };
  return [
    scenario('normalization', {}, [
      for (final word in [
        '  CAMA  ',
        'cama',
        '\t¿CÓMO\n  ESTÁS?  ',
        '¿como estás?',
        'papa',
        'papá',
        'cama!',
        '  \n',
      ])
        step('wordProgressKey', {'word': word}, wordProgressKey(word)),
    ]),
    // Explicit merges use exact storage keys, unlike wordProgressKey.
    merge('missing_exact_key', idOnly, ' item_BED ', '  CAMA  '),
    merge('same_key', idOnly, 'item_bed', 'item_bed'),
    merge('move', idOnly, 'item_bed', 'cama'),
    merge(
      'recheck_already_passed',
      {
        ...idOnly,
        'cama': {'w': 'cama', 'met': true, 'primera': 0},
      },
      'item_bed',
      'cama',
    ),
    merge(
      'collision',
      {
        'item_bed': {
          'w': 'item_bed',
          'primera': 75,
          'oida': 4,
          'met': true,
          'recheck': true,
          'ear': {
            'etapa': 3,
            'bien': 1,
            'ultima': 10,
            'aciertos': [10],
            'gap': 1.25,
          },
          'mouth': {'etapa': 2, 'bien': 5, 'ultima': 1000},
          'read': {'etapa': '2', 'bien': 3, 'ultima': 50, 'sourceSlot': true},
          'sourceOnly': [1, 2],
          'shared': {'from': 1},
        },
        'cama': {
          'w': 'cama',
          'primera': 100,
          'oida': 6,
          'ear': {'etapa': 2, 'bien': 100, 'ultima': 100},
          'mouth': {'etapa': 2, 'bien': 6, 'ultima': 10, 'due': 123.5},
          'read': {'etapa': 2, 'bien': 3, 'ultima': 40},
          'destinationOnly': null,
          'shared': {'into': 2},
        },
      },
      'item_bed',
      'cama',
    ),
    merge(
      'destination_tie',
      {
        'item_bed': {
          'w': 'item_bed',
          for (final skill in Skill.values)
            skill.name: {'etapa': '2', 'bien': '3', 'ultima': 100, 'due': 200},
        },
        'cama': {
          'w': 'cama',
          for (final skill in Skill.values)
            skill.name: {'etapa': 2, 'bien': 3, 'ultima': 100, 'due': 300},
        },
      },
      'item_bed',
      'cama',
    ),
  ];
}

List<Json> rngScenarios() => [
  for (final sampleSeed in [0, 1, seed, -1, 0xffffffff, 0x100000001])
    _rngVector(sampleSeed),
];

Json _rngVector(int sampleSeed) {
  final rng = Mulberry32(sampleSeed);
  const count = 10;
  return scenario(
    'seed_$sampleSeed',
    {'seed': sampleSeed},
    [
      step(
        'next',
        {'count': count},
        [for (var i = 0; i < count; i++) rng.next()],
      ),
    ],
  );
}
