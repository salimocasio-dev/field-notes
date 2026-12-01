// Bubble-over-cards path enumeration and headless runner helpers for the 9
// scenes in places 1-3 (`banco`, `camino`, `nevera`, `lago`, `sala`, `patio`,
// `campo`, `estufa`, `mesa`).
import 'dart:convert';
import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_pixel/coqui_pixel.dart' show Scene, jsTruthy;
import 'package:feature_story/feature_story.dart';

import 'package:coqui_story_checks/coqui_story_checks.dart';

/// The 9 scenes checked for speech-bubble-over-answer-card overlap.
const List<String> bubbleCardScenes = [
  'banco',
  'camino',
  'nevera',
  'lago',
  'sala',
  'patio',
  'campo',
  'estufa',
  'mesa',
];

/// Returns the deduplicated story IDs for each scene in [bubbleCardScenes],
/// preserving course order (`stories`, `pictureStories`, `routines` per place).
Future<Map<String, List<String>>> storiesForBubbleCardScenes(
  DiskCourse course,
) async {
  final out = <String, List<String>>{
    for (final s in bubbleCardScenes) s: <String>[],
  };
  final seen = <String>{};
  for (final p in course.places) {
    for (final id in [...p.stories, ...p.pictureStories, ...p.routines]) {
      if (!seen.add(id)) continue;
      final story = await course.story(id);
      final scene = story['scene'];
      if (scene is String && out.containsKey(scene)) {
        out[scene]!.add(id);
      }
    }
  }
  return out;
}

final RegExp _varRef = RegExp(r'\$([a-z]+)');

String _sub(Object? value, Map<String, String> env) {
  if (value is! String) return value == null ? '' : '$value';
  return value.replaceAllMapped(_varRef, (m) {
    final v = env[m[1]!];
    return v ?? m[0]!;
  });
}

String _condVarName(String cond) {
  var e = cond;
  if (e.startsWith('!')) e = e.substring(1);
  final eq = e.indexOf('=');
  return eq < 0 ? e : e.substring(0, eq);
}

List<String> _condVars(String cond) {
  final vars = <String>[_condVarName(cond)];
  final eq = cond.indexOf('=');
  if (eq >= 0) {
    final rhs = cond.substring(eq + 1);
    for (final m in _varRef.allMatches(rhs)) {
      final name = m[1]!;
      if (!vars.contains(name)) vars.add(name);
    }
  }
  return vars;
}

bool _condVarsInEnv(String cond, Map<String, String> env) =>
    _condVars(cond).every(env.containsKey);

bool _evalCond(String cond, Map<String, String> env) {
  var e = cond;
  final neg = e.startsWith('!');
  if (neg) e = e.substring(1);
  final eq = e.indexOf('=');
  final r = eq < 0
      ? jsTruthy(env[e])
      : (env[e.substring(0, eq)] ?? '') == _sub(e.substring(eq + 1), env);
  return neg ? !r : r;
}

String _signature(Map<String, String> env) {
  final keys = env.keys.toList()..sort();
  return jsonEncode({for (final k in keys) k: env[k]});
}

List<Map<String, String>> _dedupEnvs(List<Map<String, String>> envs) {
  final seen = <String>{};
  final out = <Map<String, String>>[];
  for (final e in envs) {
    if (seen.add(_signature(e))) out.add(e);
  }
  return out;
}

List<Map<String, String>> _dealReparte(
  Map<String, String> env,
  List<String> names,
  List<String> ops,
) {
  final boundValues = <String>{
    for (final k in names)
      if (env.containsKey(k)) env[k]!,
  };
  final unbound = <String>[
    for (final k in names)
      if (!env.containsKey(k)) k,
  ];
  if (unbound.isEmpty) return [env];
  final rem = <String>[
    for (final o in ops)
      if (!boundValues.contains(o)) o,
  ];
  final out = <Map<String, String>>[];
  final used = List<bool>.filled(rem.length, false);
  final chosen = <String>[];

  void permute(int idx) {
    if (idx == unbound.length) {
      final next = Map<String, String>.of(env);
      for (var i = 0; i < unbound.length; i++) {
        next[unbound[i]] = chosen[i];
      }
      out.add(next);
      return;
    }
    if (chosen.length == rem.length) {
      final next = Map<String, String>.of(env);
      for (var i = 0; i < chosen.length; i++) {
        next[unbound[i]] = chosen[i];
      }
      out.add(next);
      return;
    }
    for (var j = 0; j < rem.length; j++) {
      if (used[j]) continue;
      used[j] = true;
      chosen.add(rem[j]);
      permute(idx + 1);
      chosen.removeLast();
      used[j] = false;
    }
  }

  permute(0);
  return out.isEmpty ? [env] : out;
}

List<Map<String, String>> _branchPick(
  List<Map<String, String>> cur,
  String varName,
  List<dynamic> rawOptions,
  String? otherName,
) {
  final next = <Map<String, String>>[];
  for (final env in cur) {
    if (env.containsKey(varName)) {
      next.add(env);
      continue;
    }
    final ops = [for (final o in rawOptions) _sub(o, env)];
    for (final v in ops) {
      final copy = Map<String, String>.of(env)..[varName] = v;
      if (otherName != null && otherName.isNotEmpty) {
        String? otherVal;
        for (final x in ops) {
          if (x != v) {
            otherVal = x;
            break;
          }
        }
        if (otherVal != null) copy[otherName] = otherVal;
      }
      next.add(copy);
    }
  }
  return _dedupEnvs(next);
}

List<Map<String, String>> _walkSteps(
  Object? steps,
  List<Map<String, String>> initial, {
  int? maxCombinations,
}) {
  if (steps is! List) return initial;
  var cur = initial;
  for (final st in steps) {
    if (st is! Map) continue;
    if (st['draw'] is String) {
      cur = _branchPick(
        cur,
        st['draw'] as String,
        (st['options'] as List?) ?? const [],
        st['other'] is String ? st['other'] as String : null,
      );
    } else if (st['reparte'] is List) {
      final names = [for (final k in st['reparte'] as List) '$k'];
      final rawOps = (st['options'] as List?) ?? const [];
      final seen = <String>{};
      final next = <Map<String, String>>[];
      for (final env in cur) {
        final ops = [for (final o in rawOps) _sub(o, env)];
        for (final e in _dealReparte(env, names, ops)) {
          if (seen.add(_signature(e))) {
            next.add(e);
            if (maxCombinations != null && next.length >= maxCombinations) {
              break;
            }
          }
        }
        if (maxCombinations != null && next.length >= maxCombinations) break;
      }
      cur = next;
    } else if (jsTruthy(st['decide']) &&
        st['as'] is String &&
        !jsTruthy(st['pick'])) {
      cur = _branchPick(
        cur,
        st['as'] as String,
        (st['options'] as List?) ?? const [],
        st['other'] is String ? st['other'] as String : null,
      );
      cur = _walkNestedStepLists(st, cur, maxCombinations: maxCombinations);
    } else if (st['calc'] is String && st['cond'] is String) {
      final calcVar = st['calc'] as String;
      final cond = st['cond'] as String;
      final next = <Map<String, String>>[];
      for (final env in cur) {
        if (!_condVarsInEnv(cond, env)) {
          next.add(env);
        } else {
          final ok = _evalCond(cond, env);
          final rawVal = ok ? st['then'] : st['else'];
          final copy = Map<String, String>.of(env);
          if (rawVal == null || rawVal == false) {
            copy[calcVar] = '';
          } else {
            copy[calcVar] = _sub(rawVal, env);
          }
          next.add(copy);
        }
      }
      cur = _dedupEnvs(next);
    } else if (st['if'] is String) {
      final cond = st['if'] as String;
      final seen = <String>{};
      final next = <Map<String, String>>[];
      void addAllDedup(List<Map<String, String>> items) {
        for (final e in items) {
          if (seen.add(_signature(e))) {
            next.add(e);
            if (maxCombinations != null && next.length >= maxCombinations) {
              return;
            }
          }
        }
      }

      for (final env in cur) {
        if (_condVarsInEnv(cond, env)) {
          final branch = _evalCond(cond, env) ? st['then'] : st['else'];
          addAllDedup(
            _walkSteps(branch, [env], maxCombinations: maxCombinations),
          );
        } else {
          addAllDedup(
            _walkSteps(st['then'], [env], maxCombinations: maxCombinations),
          );
          if (maxCombinations == null || next.length < maxCombinations) {
            addAllDedup(
              _walkSteps(st['else'], [env], maxCombinations: maxCombinations),
            );
          }
        }
        if (maxCombinations != null && next.length >= maxCombinations) break;
      }
      cur = next;
    } else {
      cur = _walkNestedStepLists(st, cur, maxCombinations: maxCombinations);
    }
    if (maxCombinations != null && cur.length > maxCombinations) {
      return cur.sublist(0, maxCombinations);
    }
  }
  return cur;
}

List<Map<String, String>> _walkNestedStepLists(
  Map<dynamic, dynamic> st,
  List<Map<String, String>> cur, {
  int? maxCombinations,
}) {
  var acc = cur;
  for (final key in const ['lead', 'after', 'then', 'else', 'wrong', 'right']) {
    final val = st[key];
    if (val is List) {
      acc = _walkSteps(val, acc, maxCombinations: maxCombinations);
    }
  }
  final gratis = st['gratis'];
  if (gratis is Map) {
    for (final v in gratis.values) {
      if (v is List) {
        acc = _walkSteps(v, acc, maxCombinations: maxCombinations);
      }
    }
  }
  if (st['elige'] != null && st['options'] is List) {
    for (final opt in st['options'] as List) {
      final branch = st['$opt'];
      if (branch is List) {
        acc = _walkSteps(branch, acc, maxCombinations: maxCombinations);
      }
    }
  }
  return acc;
}

/// Enumerates all reachable variable draw combinations in execution order
/// across `[story['beats'], story['final']]`.
///
/// When [maxCombinations] is provided, stops once that many combinations are
/// reached so stories with large cartesian products do not exhaust memory.
List<Map<String, String>> storyDrawsOf(
  Map<String, dynamic> story, {
  int? maxCombinations,
}) {
  final steps = <Object?>[
    ...((story['beats'] as List?) ?? const <Object?>[]),
    ...((story['final'] as List?) ?? const <Object?>[]),
  ];
  final res = _walkSteps(steps, const [
    <String, String>{},
  ], maxCombinations: maxCombinations);
  return res.isEmpty ? [const <String, String>{}] : res;
}

List<List<Object?>> _splitRounds(Map<String, dynamic> story) {
  final rounds = <List<Object?>>[];
  var current = <Object?>[];
  for (final st in (story['beats'] as List?) ?? const <Object?>[]) {
    if (st is Map && st['dots'] != null) {
      if (current.isNotEmpty) {
        rounds.add(current);
        current = <Object?>[];
      }
    }
    current.add(st);
  }
  if (current.isNotEmpty) rounds.add(current);
  final fin = (story['final'] as List?) ?? const <Object?>[];
  if (fin.isNotEmpty) rounds.add(fin);
  return rounds;
}

String _deltaSig(Map<String, String> base, Map<String, String> ext) {
  final delta = <String, String>{
    for (final e in ext.entries)
      if (base[e.key] != e.value) e.key: e.value,
  };
  return _signature(delta);
}

List<Map<String, String>> _expandStepAcrossPool(
  List<Map<String, String>> cur,
  int stepIndex,
  List<String> boundKeys,
  List<Map<String, String>> Function(Map<String, String> env) expandFn,
  int maxPoolSize,
) {
  final perBase = <List<Map<String, String>>>[
    for (final base in cur) expandFn(base),
  ];
  final updated = <Map<String, String>>[];
  final seenSigs = <String>{};
  final seenPairs = <String>{};

  void record(Map<String, String> base, Map<String, String> ext) {
    seenSigs.add(_deltaSig(base, ext));
    for (final k in boundKeys) {
      final v = ext[k];
      if (v != null) seenPairs.add('$k=$v');
    }
  }

  for (var i = 0; i < cur.length; i++) {
    final base = cur[i];
    final exts = perBase[i];
    if (exts.isEmpty) {
      updated.add(base);
      continue;
    }
    final picked = exts[(i + stepIndex) % exts.length];
    record(base, picked);
    updated.add(picked);
  }

  // Ensure every (varName, option) pair across this step appears in `updated`.
  while (true) {
    Map<String, String>? bestBase;
    Map<String, String>? bestExt;
    var bestGain = 0;
    for (var i = 0; i < cur.length; i++) {
      final base = cur[i];
      for (final ext in perBase[i]) {
        var gain = 0;
        for (final k in boundKeys) {
          final v = ext[k];
          if (v != null && !seenPairs.contains('$k=$v')) gain++;
        }
        if (gain > bestGain) {
          bestGain = gain;
          bestBase = base;
          bestExt = ext;
        }
      }
    }
    if (bestExt == null || bestGain == 0) break;
    if (boundKeys.length > 1 && updated.length >= maxPoolSize) break;
    record(bestBase!, bestExt);
    updated.add(bestExt);
  }

  // For steps with small permutation/option spaces (<= maxPoolSize), also
  // ensure every distinct delta signature appears up to maxPoolSize.
  final allSmall = perBase.every((exts) => exts.length <= maxPoolSize);
  if (allSmall) {
    for (var i = 0; i < cur.length && updated.length < maxPoolSize; i++) {
      final base = cur[i];
      for (final ext in perBase[i]) {
        if (updated.length >= maxPoolSize) break;
        final sig = _deltaSig(base, ext);
        if (!seenSigs.contains(sig)) {
          record(base, ext);
          updated.add(ext);
        }
      }
    }
  }

  return _dedupEnvs(updated);
}

List<Map<String, String>> _coverStepsIndividually(
  Object? steps,
  List<Map<String, String>> initial,
  int maxPoolSize, {
  Map<String, String>? otherVars,
  Map<String, List<dynamic>>? stepOptions,
  Map<String, List<String>>? reparteGroups,
  List<Map<dynamic, dynamic>>? priorCalcs,
  List<int>? stepCounter,
}) {
  if (steps is! List) return initial;
  final others = otherVars ?? <String, String>{};
  final optionsByVar = stepOptions ?? <String, List<dynamic>>{};
  final reparteByVar = reparteGroups ?? <String, List<String>>{};
  final calcs = priorCalcs ?? <Map<dynamic, dynamic>>[];
  final counter = stepCounter ?? <int>[0];

  List<Map<String, String>> coverNested(
    Map<dynamic, dynamic> st,
    List<Map<String, String>> cur,
  ) {
    var acc = cur;
    for (final key in const [
      'lead',
      'after',
      'then',
      'else',
      'wrong',
      'right',
    ]) {
      final val = st[key];
      if (val is List) {
        acc = _coverStepsIndividually(
          val,
          acc,
          maxPoolSize,
          otherVars: others,
          stepOptions: optionsByVar,
          reparteGroups: reparteByVar,
          priorCalcs: calcs,
          stepCounter: counter,
        );
      }
    }
    final gratis = st['gratis'];
    if (gratis is Map) {
      for (final v in gratis.values) {
        if (v is List) {
          acc = _coverStepsIndividually(
            v,
            acc,
            maxPoolSize,
            otherVars: others,
            stepOptions: optionsByVar,
            reparteGroups: reparteByVar,
            priorCalcs: calcs,
            stepCounter: counter,
          );
        }
      }
    }
    if (st['elige'] != null && st['options'] is List) {
      for (final opt in st['options'] as List) {
        final branch = st['$opt'];
        if (branch is List) {
          acc = _coverStepsIndividually(
            branch,
            acc,
            maxPoolSize,
            otherVars: others,
            stepOptions: optionsByVar,
            reparteGroups: reparteByVar,
            priorCalcs: calcs,
            stepCounter: counter,
          );
        }
      }
    }
    return acc;
  }

  var cur = initial;
  for (final st in steps) {
    if (st is! Map) continue;
    if (st['draw'] is String) {
      final varName = st['draw'] as String;
      final rawOps = (st['options'] as List?) ?? const [];
      final otherName = st['other'] is String ? st['other'] as String : null;
      optionsByVar[varName] = rawOps;
      if (otherName != null && otherName.isNotEmpty) {
        others[varName] = otherName;
      }
      final stepIdx = counter[0]++;
      cur = _expandStepAcrossPool(
        cur,
        stepIdx,
        [varName],
        (env) => _branchPick([env], varName, rawOps, otherName),
        maxPoolSize,
      );
    } else if (st['reparte'] is List) {
      final names = [for (final k in st['reparte'] as List) '$k'];
      final rawOps = (st['options'] as List?) ?? const [];
      for (final k in names) {
        reparteByVar[k] = names;
      }
      final stepIdx = counter[0]++;
      cur = _expandStepAcrossPool(cur, stepIdx, names, (env) {
        final ops = [for (final o in rawOps) _sub(o, env)];
        return _dealReparte(env, names, ops);
      }, maxPoolSize);
    } else if (jsTruthy(st['decide']) &&
        st['as'] is String &&
        !jsTruthy(st['pick'])) {
      final varName = st['as'] as String;
      final rawOps = (st['options'] as List?) ?? const [];
      final otherName = st['other'] is String ? st['other'] as String : null;
      optionsByVar[varName] = rawOps;
      if (otherName != null && otherName.isNotEmpty) {
        others[varName] = otherName;
      }
      final stepIdx = counter[0]++;
      cur = _expandStepAcrossPool(
        cur,
        stepIdx,
        [varName],
        (env) => _branchPick([env], varName, rawOps, otherName),
        maxPoolSize,
      );
      cur = coverNested(st, cur);
    } else if (st['calc'] is String && st['cond'] is String) {
      final calcVar = st['calc'] as String;
      final cond = st['cond'] as String;
      String evalCalcValue(Map<String, String> env) {
        final ok = _evalCond(cond, env);
        final rawVal = ok ? st['then'] : st['else'];
        return (rawVal == null || rawVal == false) ? '' : _sub(rawVal, env);
      }

      var sawThen = false;
      var sawElse = false;
      final evaluatedIndices = <int>[];
      final next = <Map<String, String>>[];
      for (final env in cur) {
        if (!_condVarsInEnv(cond, env)) {
          next.add(env);
        } else {
          final ok = _evalCond(cond, env);
          if (ok) {
            sawThen = true;
          } else {
            sawElse = true;
          }
          evaluatedIndices.add(next.length);
          next.add(Map<String, String>.of(env)..[calcVar] = evalCalcValue(env));
        }
      }

      if (evaluatedIndices.isNotEmpty && !(sawThen && sawElse)) {
        final wantOk = !sawThen;
        final condVars = _condVars(cond);
        final valuesByVar = <String, List<String>>{
          for (final v in condVars)
            v: {
              for (final env in next)
                if (env.containsKey(v)) env[v]!,
            }.toList(),
        };

        Map<String, String>? flippedRow;
        outer:
        for (final idx in evaluatedIndices) {
          final baseRow = next[idx];
          for (final v in condVars) {
            final oldVal = baseRow[v];
            if (oldVal == null) continue;
            for (final altVal in valuesByVar[v] ?? const <String>[]) {
              if (altVal == oldVal) continue;
              final candidate = Map<String, String>.of(baseRow)..[v] = altVal;
              final otherKey = others[v];
              if (otherKey != null && otherKey.isNotEmpty) {
                final rawOps = optionsByVar[v];
                String? otherVal;
                if (rawOps != null) {
                  for (final o in rawOps) {
                    final subbed = _sub(o, candidate);
                    if (subbed != altVal) {
                      otherVal = subbed;
                      break;
                    }
                  }
                }
                otherVal ??= oldVal;
                candidate[otherKey] = otherVal;
              }
              final repGroup = reparteByVar[v];
              if (repGroup != null) {
                for (final mate in repGroup) {
                  if (mate != v && candidate[mate] == altVal) {
                    candidate[mate] = oldVal;
                    break;
                  }
                }
              }
              for (final prior in calcs) {
                final pVar = prior['calc'] as String;
                final pCond = prior['cond'] as String;
                if (_condVarsInEnv(pCond, candidate)) {
                  final pOk = _evalCond(pCond, candidate);
                  final pRaw = pOk ? prior['then'] : prior['else'];
                  candidate[pVar] = (pRaw == null || pRaw == false)
                      ? ''
                      : _sub(pRaw, candidate);
                }
              }
              if (_condVarsInEnv(cond, candidate) &&
                  _evalCond(cond, candidate) == wantOk) {
                candidate[calcVar] = evalCalcValue(candidate);
                flippedRow = candidate;
                break outer;
              }
            }
          }
        }
        if (flippedRow != null) {
          next.add(flippedRow);
        }
      }
      calcs.add(st);
      cur = _dedupEnvs(next);
    } else if (st['if'] is String) {
      final cond = st['if'] as String;
      final thenEnvs = <Map<String, String>>[];
      final elseEnvs = <Map<String, String>>[];
      for (final env in cur) {
        if (_condVarsInEnv(cond, env)) {
          if (_evalCond(cond, env)) {
            thenEnvs.add(env);
          } else {
            elseEnvs.add(env);
          }
        } else {
          thenEnvs.add(env);
          elseEnvs.add(env);
        }
      }
      final next = <Map<String, String>>[];
      if (thenEnvs.isNotEmpty) {
        next.addAll(
          _coverStepsIndividually(
            st['then'],
            thenEnvs,
            maxPoolSize,
            otherVars: others,
            stepOptions: optionsByVar,
            reparteGroups: reparteByVar,
            priorCalcs: calcs,
            stepCounter: counter,
          ),
        );
      }
      if (elseEnvs.isNotEmpty) {
        next.addAll(
          _coverStepsIndividually(
            st['else'],
            elseEnvs,
            maxPoolSize,
            otherVars: others,
            stepOptions: optionsByVar,
            reparteGroups: reparteByVar,
            priorCalcs: calcs,
            stepCounter: counter,
          ),
        );
      }
      cur = _dedupEnvs(next);
    } else {
      cur = coverNested(st, cur);
    }
  }
  return cur;
}

/// Returns all reachable draw combinations when total count <= [exhaustiveLimit],
/// or otherwise a deterministic covering list of valid reachable draw maps that
/// covers every reachable round-local tuple of every `dots` round and `final`,
/// falling back to step-wise covering for any round that exceeds
/// [exhaustiveLimit].
List<Map<String, String>> coveringDrawsOf(
  Map<String, dynamic> story, {
  int exhaustiveLimit = 16,
}) {
  final probe = storyDrawsOf(story, maxCombinations: exhaustiveLimit + 1);
  if (probe.length <= exhaustiveLimit) return probe;

  final rounds = _splitRounds(story);
  var pool = <Map<String, String>>[const <String, String>{}];
  for (final roundSteps in rounds) {
    final perBase = <List<Map<String, String>>>[];
    var exceedsLimit = false;
    for (final base in pool) {
      final walked = _walkSteps(roundSteps, [
        base,
      ], maxCombinations: exhaustiveLimit + 1);
      if (walked.length > exhaustiveLimit) {
        exceedsLimit = true;
        break;
      }
      perBase.add(walked);
    }
    if (exceedsLimit) {
      pool = _coverStepsIndividually(roundSteps, pool, exhaustiveLimit);
      continue;
    }

    final seenTuples = <String>{};
    final updated = <Map<String, String>>[];

    for (var i = 0; i < pool.length; i++) {
      final base = pool[i];
      final exts = perBase[i];
      if (exts.isEmpty) {
        updated.add(base);
        continue;
      }
      var picked = exts.first;
      for (final ext in exts) {
        final sig = _deltaSig(base, ext);
        if (!seenTuples.contains(sig)) {
          picked = ext;
          break;
        }
      }
      seenTuples.add(_deltaSig(base, picked));
      updated.add(picked);
    }

    for (var i = 0; i < pool.length; i++) {
      final base = pool[i];
      for (final ext in perBase[i]) {
        final sig = _deltaSig(base, ext);
        if (seenTuples.add(sig)) {
          updated.add(ext);
        }
      }
    }
    pool = _dedupEnvs(updated);
  }
  return pool.isEmpty ? [const <String, String>{}] : pool;
}

/// Finds the ordered list of choice-letter indices controlling `decide` choices
/// by running an `'r'`-only baseline and flipping each slot `0..maxProbe-1` to `'w'`.
Future<List<int>> storyDecisionLetters(
  CourseCatalog course,
  Scene Function(Rng rng) make,
  Map<String, dynamic> story, {
  Map<String, String> draws = const {},
}) async {
  final baseTrace = await play(
    story: story,
    plan: 'right',
    draws: draws,
    seed: 1,
    sceneFor: make,
    course: course,
    progress: ToolProgress(),
    startFrog: startFrogOf,
    frogShadow: frogShadowOf,
  );
  final baseChoices = (baseTrace['choices'] as List?) ?? const [];
  final decideCount = baseChoices.where((c) => c['kind'] == 'decide').length;
  if (decideCount == 0) return const <int>[];
  final baseSpeechAll =
      ((baseTrace['speech'] as Map?)?['events'] as List?) ?? const [];
  final baseSpeech = [
    for (final e in baseSpeechAll)
      if (e is Map && e.containsKey('turn')) e,
  ];

  // Fast path: every `letterFor()` call on an `'r'`-only run comes from either
  // a `speechEvents` turn or a `choices` entry in time order. Verify the
  // inferred indices in a single run before falling back to linear probing.
  final timeline =
      <({int t, int seq, bool isDecide})>[
        for (var idx = 0; idx < baseSpeech.length; idx++)
          (t: (baseSpeech[idx]['t'] as num).toInt(), seq: idx, isDecide: false),
        for (var idx = 0; idx < baseChoices.length; idx++)
          (
            t: (baseChoices[idx]['t'] as num).toInt(),
            seq: baseSpeech.length + idx,
            isDecide: baseChoices[idx]['kind'] == 'decide',
          ),
      ]..sort((a, b) {
        final c = a.t.compareTo(b.t);
        return c != 0 ? c : a.seq.compareTo(b.seq);
      });
  final candidateAt = <int>[
    for (var idx = 0; idx < timeline.length; idx++)
      if (timeline[idx].isDecide) idx,
  ];
  if (candidateAt.length == decideCount) {
    final verifyLen = math.max(
      16,
      (candidateAt.isEmpty ? 0 : candidateAt.last + 1) + 8,
    );
    final verify = await play(
      story: story,
      plan: 'alternate',
      letters: choiceLettersForPattern(
        candidateAt,
        List.filled(candidateAt.length, 'w').join(),
        length: verifyLen,
      ),
      draws: draws,
      seed: 1,
      sceneFor: make,
      course: course,
      progress: ToolProgress(),
      startFrog: startFrogOf,
      frogShadow: frogShadowOf,
    );
    final verifyDecides = [
      for (final c in verify['choices'] as List)
        if (c['kind'] == 'decide') c['letter'],
    ];
    if (verifyDecides.length == decideCount &&
        verifyDecides.every((l) => l == 'w')) {
      return candidateAt;
    }
  }

  final maxProbe = math.max(16, baseChoices.length + baseSpeech.length + 8);

  final at = <int>[];
  for (var i = 0; i < maxProbe && at.length < decideCount; i++) {
    final probeLetters = (List.filled(maxProbe, 'r')..[i] = 'w').join();
    final t = await play(
      story: story,
      plan: 'alternate',
      letters: probeLetters,
      draws: draws,
      seed: 1,
      sceneFor: make,
      course: course,
      progress: ToolProgress(),
      startFrog: startFrogOf,
      frogShadow: frogShadowOf,
    );
    final ch = [
      for (final c in t['choices'] as List)
        if (c['kind'] == 'decide') c['letter'],
    ];
    for (var k = 0; k < ch.length; k++) {
      if (ch[k] == 'w' && at.length == k) {
        at.add(i);
      }
    }
  }
  return at;
}

/// Generates all `2^count` `'r'`/`'w'` strings of length [count] (`['']` when 0).
List<String> decisionPatterns(int count) {
  if (count <= 0) return const [''];
  final total = 1 << count;
  return [
    for (var mask = 0; mask < total; mask++)
      [
        for (var bit = count - 1; bit >= 0; bit--)
          ((mask >> bit) & 1) == 1 ? 'w' : 'r',
      ].join(),
  ];
}

/// Builds a choice-letter string with [pattern] placed at decision indices [at].
String choiceLettersForPattern(
  List<int> at,
  String pattern, {
  int length = 32,
  String fill = 'r',
}) {
  final n = math.max(length, at.isEmpty ? 0 : at.last + 1);
  final letters = List.filled(n, fill);
  for (var k = 0; k < at.length && k < pattern.length; k++) {
    letters[at[k]] = pattern[k];
  }
  return letters.join();
}

/// Diagnostic record for a frame where a speech bubble overlaps an answer card.
class BubbleOverlap {
  const BubbleOverlap({
    required this.scene,
    required this.story,
    required this.draws,
    required this.plan,
    required this.letters,
    required this.seed,
    required this.allOpen,
    required this.frame,
    required this.clipId,
    required this.who,
    required this.kind,
    required this.bubble,
    required this.cardKey,
    required this.card,
  });

  final String scene;
  final String story;
  final Map<String, String> draws;
  final String plan;
  final String? letters;
  final int seed;
  final bool allOpen;
  final int frame;
  final String? clipId;
  final String? who;
  final BubbleKind? kind;
  final List<double> bubble;
  final String cardKey;
  final List<double> card;

  Map<String, dynamic> toJson() => {
    'scene': scene,
    'story': story,
    'draws': draws,
    'plan': plan,
    'letters': letters,
    'seed': seed,
    'allOpen': allOpen,
    'frame': frame,
    'clipId': clipId,
    'who': who,
    'kind': kind?.name,
    'bubble': bubble,
    'cardKey': cardKey,
    'card': card,
  };

  @override
  String toString() => jsonEncode(toJson());
}

/// Result of playing one path with `onBubble` overlap checking enabled.
class BubbleCheckResult {
  const BubbleCheckResult({
    required this.scene,
    required this.story,
    required this.draws,
    required this.plan,
    required this.letters,
    required this.seed,
    required this.allOpen,
    required this.end,
    required this.errors,
    required this.cardFrames,
    required this.drawnBubbleFrames,
    required this.noBubbleFrames,
    required this.overlaps,
    required this.decisionsPlayed,
  });

  final String scene;
  final String story;
  final Map<String, String> draws;
  final String plan;
  final String? letters;
  final int seed;
  final bool allOpen;
  final String end;
  final List<String> errors;
  final int cardFrames;
  final int drawnBubbleFrames;
  final int noBubbleFrames;
  final List<BubbleOverlap> overlaps;
  final String decisionsPlayed;

  Map<String, dynamic> toJson() => {
    'scene': scene,
    'story': story,
    'draws': draws,
    'plan': plan,
    'letters': letters,
    'seed': seed,
    'allOpen': allOpen,
    'end': end,
    'errors': errors,
    'cardFrames': cardFrames,
    'drawnBubbleFrames': drawnBubbleFrames,
    'noBubbleFrames': noBubbleFrames,
    'overlaps': [for (final o in overlaps) o.toJson()],
    'decisionsPlayed': decisionsPlayed,
  };
}

/// Plays [story] headlessly with `onBubble` enabled and records every frame's
/// card/bubble overlap check.
Future<BubbleCheckResult> playBubbleCardsCheck({
  required CourseCatalog course,
  required Scene Function(Rng rng) sceneFor,
  required Map<String, dynamic> story,
  String plan = 'right',
  String? letters,
  Map<String, String> draws = const {},
  int seed = 1,
  bool allOpen = true,
  ({double width, double height})? stageSize,
}) async {
  final sceneId = story['scene'] as String;
  final storyId = story['id'] as String;
  var cardFrames = 0;
  var drawnBubbleFrames = 0;
  var noBubbleFrames = 0;
  final overlaps = <BubbleOverlap>[];
  final parityErrors = <String>[];

  final t = await play(
    story: story,
    plan: plan,
    letters: letters,
    draws: draws,
    seed: seed,
    sceneFor: sceneFor,
    course: course,
    progress: ToolProgress(),
    allOpen: allOpen,
    startFrog: startFrogOf,
    frogShadow: frogShadowOf,
    stageSize: stageSize ?? storyStageSize(),
    onBubble: (BubbleFrame f) {
      cardFrames++;
      final b = f.bubble;
      if (b == null) {
        noBubbleFrames++;
        return;
      }
      drawnBubbleFrames++;
      var anyMeet = false;
      for (var i = 0; i < f.cards.length; i++) {
        if (boxesMeet(b, f.cards[i])) {
          anyMeet = true;
          overlaps.add(
            BubbleOverlap(
              scene: sceneId,
              story: storyId,
              draws: draws,
              plan: plan,
              letters: letters,
              seed: seed,
              allOpen: allOpen,
              frame: f.frame,
              clipId: f.clipId,
              who: f.who,
              kind: f.kind,
              bubble: List<double>.of(b),
              cardKey: f.cardKeys[i],
              card: List<double>.of(f.cards[i]),
            ),
          );
        }
      }
      if (f.coversCard != anyMeet) {
        parityErrors.add(
          'BubbleFrame.coversCard (${f.coversCard}) != boxesMeet ($anyMeet) at frame ${f.frame}',
        );
        if (f.coversCard && !anyMeet) {
          overlaps.add(
            BubbleOverlap(
              scene: sceneId,
              story: storyId,
              draws: draws,
              plan: plan,
              letters: letters,
              seed: seed,
              allOpen: allOpen,
              frame: f.frame,
              clipId: f.clipId,
              who: f.who,
              kind: f.kind,
              bubble: List<double>.of(b),
              cardKey: '<coversCard-parity>',
              card: const <double>[],
            ),
          );
        }
      }
    },
  );

  final errors = <String>[
    for (final e in (t['errors'] as List?) ?? const []) '$e',
    ...parityErrors,
  ];
  final decisionsPlayed = [
    for (final c in (t['choices'] as List?) ?? const [])
      if (c['kind'] == 'decide') c['letter'],
  ].join();

  return BubbleCheckResult(
    scene: sceneId,
    story: storyId,
    draws: draws,
    plan: plan,
    letters: letters,
    seed: seed,
    allOpen: allOpen,
    end: '${t['end']}',
    errors: errors,
    cardFrames: cardFrames,
    drawnBubbleFrames: drawnBubbleFrames,
    noBubbleFrames: noBubbleFrames,
    overlaps: overlaps,
    decisionsPlayed: decisionsPlayed,
  );
}
