part of 'subida.dart';

extension on Subida {
  void _placePerson(
    String who,
    String spot, {
    String? pose,
    List<double>? uvOverride,
  }) {
    final at = uvOverride != null
        ? _p.atUv(uvOverride[0], uvOverride[1], uvOverride[2])
        : _p.at(spot);
    final p = _person(who);
    p['x'] = at.x;
    p['y'] = at.y;
    p['z'] = at.z;
    p['spot'] = spot;
    if (pose != null) {
      p['pose'] = pose;
    } else if (p['pose'] == 'mano' ||
        p['pose'] == 'barriga' ||
        p['pose'] == 'abanico' ||
        p['pose'] == 'bosteza' ||
        p['pose'] == 'hombros') {
      p['pose'] = 'idle';
    }
    p['vis'] = 1;
  }

  Future<void> _moveFrogTo(String target, {List<double>? uvOverride}) async {
    SubidaAt at;
    String resolved = target;
    if (uvOverride != null) {
      at = _p.atUv(uvOverride[0], uvOverride[1], uvOverride[2]);
    } else {
      // OPEN: story 108 `ir` to `gancho_bandera` routes frog onto the left merlon beside the pole so
      // `bandera` and `gancho_bandera` remain 100% clear (`hooks-flag`).
      if (target == 'gancho_bandera') {
        resolved = 'gancho_bandera_merlon';
        at = _p.atUv(-0.9, 0.02, 2.5);
      } else if (_n(W['story']) == 110 && target == 'ante_puerta') {
        // OPEN: story 110 routes `ante_puerta` beside the gate (`u=-1.25, v=1.5`) so arriving guests at `camino1` never overlap coqui.
        resolved = 'junto_puerta_clear';
        at = _p.atUv(-1.25, 1.5, 0.0);
      } else if (_n(W['story']) == 110 && target == 'mesa_comida') {
        // OPEN: story 110 beat 9 `ir mesa_comida` routes frog in front of the food end of the table so the table
        // never hides him (`frog-seen`) and he stays clear of the guest already behind `mesa_comida`.
        resolved = 'mesa_comida_frente';
        at = _p.atUv(1.6, 3.1, 0.0);
      } else {
        if (!_p.has(target)) return;
        at = _p.at(target);
      }
    }
    final L = _frogAt(at);
    final q = W['cq'] as Map<String, dynamic>;
    final fx = ((q['x'] as num?) ?? L[0]).toDouble();
    final fy = ((q['y'] as num?) ?? L[1]).toDouble();
    final dx = L[0] - fx, dy = L[1] - fy;
    final dist = math.sqrt(dx * dx + dy * dy);
    if (dist >= 2) {
      final steps = (dist / 18).ceil().clamp(1, 5);
      for (var i = 1; i <= steps; i++) {
        final t = i / steps;
        q['x'] = _round(fx + dx * t).toDouble();
        q['y'] = _round(fy + dy * t).toDouble();
        q['dy'] = i < steps ? -4.0 : 0.0;
        await wait(60);
      }
    }
    _setFrogAt(resolved, at);
  }

  String? _occupantAt(String spot, {String? except}) {
    for (final en in _gente.entries) {
      if (en.key == except) continue;
      final p = en.value as Map<String, dynamic>;
      if (p['vis'] != 0 && p['spot'] == spot) return en.key;
    }
    return null;
  }

  Map<String, Act> _buildOwnActs() => {
    'marca': (o) => _run(o, () async {
      final m = W['marcas'];
      final list = m is List ? List<dynamic>.from(m) : <dynamic>[null, null];
      final idx = list.indexWhere((e) => e == null);
      if (idx >= 0) list[idx] = o['que'];
      W['marcas'] = list;
      await wait(140);
    }),
    'ya': (_) async {
      final pending = List<Future<void>>.from(_loose);
      _loose.clear();
      if (pending.isNotEmpty) await Future.wait(pending);
    },
    'llega': (o) => _run(o, () async {
      final quien = o['quien'] as String?;
      final a = o['a'] as String?;
      if (quien == null || a == null) return;
      final storyNum = _n(W['story']);
      if (a == 'hamaca_dentro') {
        final p = _person(quien);
        p['vis'] = 0;
        p['spot'] = 'hamaca_dentro';
        p['pose'] = 'idle';
        W['hamacaOccupant'] = quien;
        await wait(180);
        return;
      }
      if (W['hamacaOccupant'] == quien) {
        W['hamacaOccupant'] = null;
      }
      // OPEN: in story 108 beat 5, Luis goes to `camino4` while Carmen is still at `camino4` before moving to
      // `arbol`; Carmen steps aside to `camino_lado` (with her basket beside her) so the two never overlap.
      if (storyNum == 108 && a == 'camino4') {
        final prev = _occupantAt('camino4', except: quien);
        if (prev != null) {
          _placePerson(prev, 'camino_lado');
        }
      }
      // OPEN: in story 110 beat 9, Abuela goes to `mesa_jugos` where a guest already settled in round A/B/final;
      // the settled guest steps aside to `bajo_arbol1` so `mesa-waist` and `sprites-apart` hold.
      if (storyNum == 110 && whoIsAbuela(quien) && a == 'mesa_jugos') {
        W['abuelaMatch'] = 0;
        final prev = _occupantAt('mesa_jugos', except: quien);
        if (prev != null && _p.has('bajo_arbol1')) {
          _placePerson(prev, 'bajo_arbol1');
        }
      }
      if (!_p.has(a)) return;
      _placePerson(quien, a, pose: 'idle');
      if (storyNum == 108 && quien == 'carmen' && a == 'arbol') {
        W['canastaAt'] = 'canasta';
        // OPEN: when Carmen sits by the tree for the game, Luis, the boy, and the girl have walked down the path
        // until step 9 ("Luis comes back up the path"), keeping `junto_carmen` clear (`frog-seen`).
        for (final other in const ['luis', 'nino', 'nina']) {
          final op = _person(other);
          op['vis'] = 0;
          op['pose'] = 'idle';
        }
      }
      await wait(180);
    }),
    'sale': (o) => _run(o, () async {
      final quien = o['quien'] as String?;
      if (quien != null) {
        final p = _person(quien);
        p['vis'] = 0;
        p['pose'] = 'idle';
      }
      await wait(140);
    }),
    'ir': (o) => _run(o, () async {
      final a = o['a'] as String?;
      if (a != null) await _moveFrogTo(a);
    }),
    'gesto': (o) => _run(o, () async {
      final quien = (o['quien'] as String?) ?? 'abuela';
      final que = (o['que'] as String?) ?? 'si';
      if (quien == 'coqui') {
        final q = W['cq'] as Map<String, dynamic>;
        q['dy'] = que == 'saluda' ? -2.0 : -1.0;
        await wait(240);
        q['dy'] = 0.0;
        return;
      }
      final p = _person(quien);
      if (que == 'mano') {
        p['pose'] = 'mano';
        await wait(140);
        return;
      }
      p['pose'] = switch (que) {
        'saluda' => 'saluda0',
        'senala' => 'senala',
        'rie' => 'rie',
        'barriga' => 'barriga',
        'abanico' => 'abanico',
        'bosteza' => 'bosteza',
        'hombros' => 'hombros',
        'mira' => 'mira',
        _ => 'idle',
      };
      await wait(200);
      if (que == 'saluda') {
        p['pose'] = 'saluda1';
        await wait(160);
      }
      if (que != 'barriga' && que != 'abanico' && que != 'bosteza') {
        p['pose'] = 'idle';
      }
    }),

    /* ---------- Story 108: La fiesta ---------- */
    'bandera108': (o) => _run(o, () async {
      for (final wv in const [1, 2, 1, 2, 0]) {
        W['flagWave'] = wv;
        await wait(90);
      }
    }),
    'ganchos108': (o) => _run(o, () async {
      W['carmenLantern'] = 1;
      for (final hook in const [
        'gancho_puerta',
        'gancho_muralla',
        'gancho_bandera',
      ]) {
        W['hookShine'] = hook;
        await wait(220);
      }
      W['hookShine'] = null;
      W['carmenLantern'] = 0;
    }),
    'farol108': (o) => _run(o, () async {
      final donde = (o['donde'] as String?) ?? 'muralla';
      final ok = _n(o['ok']) == 1;
      W['canastaLanterns'] = (_n(W['canastaLanterns']) - 1).clamp(0, 3);
      W['frogLantern'] = 1;
      if (ok) {
        final hookSpot = switch (donde) {
          'bandera' => 'gancho_bandera',
          'puerta' => 'gancho_puerta',
          _ => 'gancho_muralla',
        };
        await _moveFrogTo(hookSpot);
        final hung = Map<String, int>.from(
          (W['farolHung'] as Map?) ?? const {},
        );
        hung[donde] = 1;
        W['farolHung'] = hung;
        W['frogLantern'] = 0;
        // OPEN: return to `junto_carmen` at end of `farol108(ok: 1)` so the hung lantern stays clear (`hooks-flag`).
        await _moveFrogTo('junto_carmen');
      } else {
        final holdSpot = switch (donde) {
          'bandera' => 'gancho_bandera',
          'puerta' => 'ante_puerta',
          _ => 'gancho_muralla',
        };
        await _moveFrogTo(holdSpot);
        await wait(160);
        W['frogLantern'] = 0;
        final at = _frogPoint(W['cq'] as Map<String, dynamic>);
        final baseSx = _round(at.sx);
        final baseSy = _round(at.sy);
        for (var step = 1; step <= 4; step++) {
          W['gustLantern'] = {
            'x': baseSx + step * 5,
            'y': (baseSy - 18 - step * 8).clamp(0, 215),
          };
          await wait(70);
        }
        W['gustLantern'] = null;
        await _moveFrogTo('junto_carmen');
      }
    }),
    'faroles': (o) => _run(o, () async {
      final raw = (o['donde'] as String?) ?? '';
      final parts = raw.split(',').map((e) => e.trim()).toList();
      final hung = Map<String, int>.from((W['farolHung'] as Map?) ?? const {});
      hung['muralla'] = parts.contains('muralla') ? 1 : 0;
      hung['bandera'] = parts.contains('bandera') ? 1 : 0;
      W['farolHung'] = hung;
      await wait(120);
    }),
    'final108': (o) => _run(o, () async {
      W['canastaLanterns'] = 0;
      final hung = Map<String, int>.from((W['farolHung'] as Map?) ?? const {});
      hung['puerta'] = 1;
      W['farolHung'] = hung;
      W['farolLit'] = 1;
      final total =
          (hung['muralla'] == 1 ? 1 : 0) +
          (hung['bandera'] == 1 ? 1 : 0) +
          (hung['puerta'] == 1 ? 1 : 0);
      W['final108'] = total;
      // OPEN: frog hops to right of the gate (`u=1.15, v=0.9`) in `final108` so `luis` (`camino1`) and `carmen` (`arbol`) stay clear.
      await _moveFrogTo(
        'ante_puerta_derecha',
        uvOverride: const [1.15, 0.9, 0.0],
      );
      await wait(160);
    }),

    /* ---------- Story 109: ¿De quién? ¿Cuándo? ---------- */
    'cartel109': (o) => _run(o, () async {
      final cual = (o['cual'] as String?) ?? 'cartel_quien';
      W['cartelShine'] = cual;
      await wait(240);
      W['cartelShine'] = null;
    }),
    'lista109': (o) => _run(o, () async {
      final que = (o['que'] as String?) ?? 'jugo';
      if (que == 'jugo') W['cartelJugo'] = 1;
      if (que == 'hielo') W['cartelHielo'] = 1;
      await wait(160);
    }),
    'pregunta109': (o) => _run(o, () async {
      final quien = (o['quien'] as String?) ?? 'senora';
      final ok = _n(o['ok']) == 1;
      if (ok) {
        final count = (_n(W['invitados109']) + 1).clamp(1, 3);
        W['invitados109'] = count;
        // OPEN: guests who go up wait beside abuela at two synthetic gate-side spots (`u=1.25, v=0.8` and
        // `u=-1.0, v=0.8`) and `entra` so up to 3 guests fit clear of `puerta_abuela`, `camino1`, and `cartel`.
        switch (count) {
          case 1:
            _placePerson(
              quien,
              'gate_guest_1',
              uvOverride: const [1.25, 0.8, 0.0],
            );
          case 2:
            _placePerson(quien, 'entra');
          default:
            _placePerson(
              quien,
              'gate_guest_2',
              uvOverride: const [-1.0, 0.8, 0.0],
            );
        }
        await wait(200);
      } else {
        final p = _person(quien);
        p['pose'] = 'hombros';
        await wait(160);
        _placePerson(quien, 'sale_grama', pose: 'idle');
        await wait(160);
        p['vis'] = 0;
        p['pose'] = 'idle';
      }
    }),
    'invitados': (o) => _run(o, () async {
      final n = _n(o['n']).clamp(0, 3);
      W['invitados109'] = n;
      // OPEN: when `invitados(n=0)` starts the turn in beat 4, piraguero has moved on off `junto_cartel`
      // so the first passer-by can take `camino1` without colliding with `junto_cartel`.
      if (n == 0 && _n(W['story']) == 109) {
        final pi = _person('piraguero');
        pi['vis'] = 0;
        pi['pose'] = 'idle';
      }
      await wait(120);
    }),
    'final109': (o) => _run(o, () async {
      final n = _n(o['n']).clamp(1, 3);
      W['final109'] = n;
      await wait(160);
    }),
    'piragua109': (o) => _run(o, () async {
      W['piraguaFx'] = 1;
      await wait(180);
    }),

    /* ---------- Story 110: Vamos a jugar ---------- */
    'lleva110': (o) => _run(o, () async {
      final quien = (o['quien'] as String?) ?? 'piraguero';
      final a = (o['a'] as String?) ?? 'comida';
      final ok = _n(o['ok']) == 1;
      Future<void> moveFrogToDest(String dest) async {
        switch (dest) {
          case 'comida':
            await _moveFrogTo('mesa_comida');
          case 'jugos':
            await _moveFrogTo(
              'mesa_jugos_frente',
              uvOverride: const [2.5, 3.1, 0.0],
            );
          case 'hamaca':
            await _moveFrogTo(
              'hamaca_frente',
              uvOverride: const [-0.7, 6.2, 0.0],
            );
          default:
            await _moveFrogTo('grama3');
        }
      }

      if (ok) {
        await moveFrogToDest(a);
        if (a == 'hamaca') {
          final p = _person(quien);
          p['vis'] = 0;
          p['spot'] = 'hamaca_dentro';
          p['pose'] = 'idle';
          W['hamacaOccupant'] = quien;
        } else {
          final dest = a == 'jugos' ? 'mesa_jugos' : 'mesa_comida';
          _placePerson(quien, dest, pose: 'idle');
        }
        W['encendidos'] = (_n(W['encendidos']) + 1).clamp(0, 3);
        await wait(200);
        await _moveFrogTo('ante_puerta');
      } else {
        await moveFrogToDest(a);
        // OPEN: if the wrong-touch place already holds a settled guest from round A, place the lost guest at a
        // clear nearby spot (`camino_lado`, `(2.9, 3.6, 0)`, or `(-0.4, 6.4, 0)`); Luis runs in to fetch him.
        switch (a) {
          case 'comida':
            if (_occupantAt('mesa_comida', except: quien) != null) {
              _placePerson(quien, 'camino_lado', pose: 'mira');
            } else {
              _placePerson(quien, 'mesa_comida', pose: 'mira');
            }
          case 'jugos':
            if (_occupantAt('mesa_jugos', except: quien) != null) {
              _placePerson(
                quien,
                'jugos_frente',
                pose: 'mira',
                uvOverride: const [2.9, 3.6, 0.0],
              );
            } else {
              _placePerson(quien, 'mesa_jugos', pose: 'mira');
            }
          case 'hamaca':
            _placePerson(
              quien,
              'hamaca_lado',
              pose: 'mira',
              uvOverride: const [-0.4, 6.4, 0.0],
            );
          default:
            _placePerson(quien, 'grama2', pose: 'mira');
        }
        await wait(160);
        _placePerson('luis', 'grama1', pose: 'senala');
        await wait(160);
        _person('luis')['vis'] = 0;
        _person('luis')['pose'] = 'idle';
        _person(quien)['vis'] = 0;
        _person(quien)['pose'] = 'idle';
        await _moveFrogTo('ante_puerta');
      }
    }),
    'juegan110': (o) => _run(o, () async {
      await _moveFrogTo('grama3');
      for (final sp in const ['grama1', 'grama2', 'grama3', 'bola']) {
        W['bolaSpot'] = sp;
        await wait(100);
      }
    }),
    'despeja110': (o) => _run(o, () async {
      for (final who in const ['pepe', 'maestra', 'luis', 'carmen']) {
        final p = _person(who);
        p['vis'] = 0;
        p['pose'] = 'idle';
      }
      W['hamacaOccupant'] = null;
      W['bolaSpot'] = 'bola';
      W['abuelaMatch'] = 1;
      await wait(160);
    }),
    'encendidos': (o) => _run(o, () async {
      W['encendidos'] = _n(o['n']).clamp(0, 3);
      await wait(120);
    }),
    'final110': (o) => _run(o, () async {
      final n = _n(o['n']).clamp(1, 3);
      W['encendidos'] = n;
      W['final110'] = n;
      await wait(180);
    }),
  };
}

bool whoIsAbuela(String who) => who == 'abuela';
