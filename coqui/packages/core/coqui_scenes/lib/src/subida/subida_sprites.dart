// Scene-specific sprites and cast outfits of El camino al fuerte (place 10, El fuerte, scene 1: `subida`, order 74):
// - Preview-matching core props (subida-preview.html `THING` & `hamaca`, exact subida-sheet.json box dimensions):
//   farol (8 x 10, unlit & lit), bandera (16 x 10, waving frames), cartel (30 x 30, optional jugo/hielo foot items
//   and cartel_quien / cartel_cuando shine), canasta (12 x 10, 0..3 lanterns), comida (20 x 10), jugos (16 x 12),
//   bola (8 x 8), hamaca (50 x 12, empty, Carmen, or guest occupant).
// - Additional Needs sprites (historia/notas/guiones/subida.md):
//   ganchoBrilla (10 x 10 hook twinkle), piragua (8 x 11), estrellas (15 x 9), corazon (11 x 10).
// - Cast outfits (`SUBIDA_WHO`) matching subida-preview.html (`PEPE`, `MAESTRA`, `PIRA`, `SENORA`, `JOVEN`, `BOY`, `FAM`),
//   plus `nina`, red cap (`subidaWithCap`), dog beside `nino` in 108, and held props/gestures (`barriga`, `abanico`,
//   `bosteza`, `hombros`, `lista`, `match`, `platoGlass`).
// ignore_for_file: non_constant_identifier_names, constant_identifier_names

import 'dart:math' as math;

import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_scenes/src/colmado/colmado_cast.dart' show inkBottom;

int _h(String s) => hexColour(s);

List<int> _ramp(List<String> hs) => [for (final s in hs) _h(s)];

Sprite _mk(int w, int h, void Function(Buf b) draw, {bool outline = true}) {
  final b = Buf(w, h);
  draw(b);
  return outline ? b.outline().done() : b.done();
}

Sprite _overlayOn(Sprite base, void Function(Buf b) paint) {
  final b = Buf(base.w, base.h);
  for (var py = 0; py < base.h; py++) {
    for (var px = 0; px < base.w; px++) {
      final c = base.px[py * base.w + px];
      if (c >>> 24 != 0) b.px(px, py, c);
    }
  }
  paint(b);
  return b.done();
}

/* ---------- Cast outfits (subida-preview.html + FAM) ---------- */

/// Cast definitions matching subida-preview.html (`PEPE`, `MAESTRA`, `PIRA`, `SENORA`, `JOVEN`, `BOY`, `FAM`).
final Map<String, Who> SUBIDA_WHO = {
  'abuelo': FAM['abuelo']!,
  'luis': FAM['hermano']!,
  'carmen': FAM['hermana']!,
  'pepe': Who(
    piel: PIEL['b']!,
    pelo: PELO['blanco']!,
    peinado: 'corto',
    ropa: RP.orng,
    abajo: RP.stone,
    bigote: true,
  ),
  'maestra': Who(
    piel: PIEL['a']!,
    pelo: PELO['negro']!,
    peinado: 'largo',
    ropa: RP.blue,
    falda: true,
    zapato: _h('#3A2414'),
  ),
  'piraguero': Who(
    piel: PIEL['c']!,
    pelo: PELO['negro']!,
    peinado: 'corto',
    ropa: _ramp(const ['#C8C8D0', '#E4E4EA', '#F6F6FA', '#FFFFFF']),
    abajo: RP.stone,
    bigote: true,
  ),
  'senora': Who(
    piel: PIEL['a']!,
    pelo: PELO['castano']!,
    peinado: 'corto',
    ropa: RP.grn,
    falda: true,
    zapato: _h('#F2F2F8'),
  ),
  'joven': Who(
    piel: PIEL['c']!,
    pelo: PELO['negro']!,
    peinado: 'corto',
    ropa: RP.teal,
    abajo: RP.blue,
    zapato: _h('#F2F2F8'),
  ),
  'nino': Who(
    nino: true,
    piel: PIEL['c']!,
    pelo: PELO['negro']!,
    peinado: 'corto',
    ropa: RP.yel,
    abajo: RP.blue,
    zapato: _h('#F2F2F8'),
  ),
  'nina': Who(
    nino: true,
    piel: PIEL['b']!,
    pelo: PELO['castano']!,
    peinado: 'largo',
    ropa: RP.red,
    falda: true,
    zapato: _h('#F2F2F8'),
    lazo: _h('#F8C838'),
  ),
};

/// Draws the piragüero's red cap onto a `mkPersona` sprite matching subida-preview.html `hat`.
Sprite subidaWithCap(Sprite base) => _overlayOn(base, (b) {
  final cap = Buf(48, 12);
  cap.ell(
    24,
    5.2,
    7.4,
    4.4,
    _ramp(const ['#9A1C1C', '#D0403A', '#EC6050', '#FA9080']),
  );
  cap.rect(16, 7, 16, 2, _h('#D0403A'));
  final cSpr = cap.outline().done();
  for (var y = 0; y < cSpr.h; y++) {
    for (var x = 0; x < cSpr.w; x++) {
      final px = cSpr.px[y * cSpr.w + x];
      if (px >>> 24 != 0) b.px(x, y, px);
    }
  }
});

/// Overlays a held prop, gesture, or dog companion onto a Subida cast sprite.
Sprite mkPersonaSubidaExtra(
  Sprite base, {
  bool cap = false,
  bool dog = false,
  bool roll = false,
  bool list = false,
  bool match = false,
  bool belly = false,
  bool fan = false,
  int fanPhase = 0,
  bool yawn = false,
  bool shrug = false,
  bool carryPlate = false,
  bool carryGlass = false,
}) {
  final s = cap ? subidaWithCap(base) : base;
  if (!dog &&
      !roll &&
      !list &&
      !match &&
      !belly &&
      !fan &&
      !yawn &&
      !shrug &&
      !carryPlate &&
      !carryGlass) {
    return s;
  }
  return _overlayOn(s, (b) {
    if (roll) {
      // Luis's rolled paper under his arm (story 108 opening).
      b.rect(PX + 5, 22, 3, 9, _h('#2A1810'));
      b.rect(PX + 6, 23, 2, 7, _h('#FFFBEA'));
    }
    if (list) {
      // Abuela's/Luis's guest list in hand (story 109).
      b.rect(PX + 7, 23, 5, 7, _h('#2A1810'));
      b.rect(PX + 8, 24, 3, 5, _h('#FFFBEA'));
      b.px(PX + 9, 25, _h('#7A5A40'));
      b.px(PX + 9, 27, _h('#7A5A40'));
    }
    if (match) {
      // Abuela's long match for lighting the gate lanterns (story 110).
      b.rect(PX + 8, 17, 1, 9, _h('#92602E'));
      b.rect(PX + 8, 15, 2, 2, _h('#F8A030'));
      b.px(PX + 8, 14, _h('#FFF4B0'));
    }
    if (dog) {
      // Small dog sitting beside the boy (story 108 step 4, inside the 48 px sprite width).
      b.rect(PX - 15, 42, 7, 8, _h('#2A1810'));
      b.rect(PX - 14, 43, 5, 6, _h('#C88648'));
      b.rect(PX - 15, 40, 5, 4, _h('#2A1810'));
      b.rect(PX - 14, 41, 3, 2, _h('#E0A464'));
      b.px(PX - 14, 41, _h('#20140A'));
      b.px(PX - 8, 45, _h('#C88648'));
    }
    if (belly) {
      b.rect(PX - 3, 28, 6, 3, _h('#E8A468'));
    }
    if (fan) {
      final fy = fanPhase % 2 == 0 ? 18 : 16;
      b.rect(PX + 7, fy, 5, 4, _h('#F4E8C8'));
      b.rect(PX + 8, fy + 1, 3, 2, _h('#E06040'));
    }
    if (yawn) {
      b.rect(PX - 1, 16, 2, 3, _h('#5A1C1C'));
    }
    if (shrug) {
      b.rect(PX - 8, 22, 3, 2, _h('#E8D0A8'));
      b.rect(PX + 5, 22, 3, 2, _h('#E8D0A8'));
    }
    if (carryPlate) {
      b.ell(PX + 9, 27, 4.5, 1.5, [
        _h('#A8A8B8'),
        _h('#D0D0DC'),
        _h('#F4F4FA'),
      ]);
      b.rect(PX + 7, 26, 4, 1, _h('#E0A040'));
    }
    if (carryGlass) {
      b.rect(PX + 8, 23, 3, 5, _h('#2A1810'));
      b.rect(PX + 9, 24, 2, 3, _h('#F2A650'));
    }
  });
}

/* ---------- Preview-matching props (exact subida-sheet.json / subida-preview.html dimensions) ---------- */

/// 8 x 10 paper lantern (`THING.farol` / `THING.farolLuz`).
Sprite mkFarolSubida({bool lit = false}) => _mk(8, 10, (b) {
  b.px(4, 1, _h('#6A5E50'));
  b.rect(3, 2, 2, 1, _h('#6A5E50'));
  b.ell(
    4,
    5.6,
    3,
    3,
    lit
        ? _ramp(const ['#E0A020', '#F8C838', '#FFE070', '#FFF4B0'])
        : _ramp(const ['#A82A26', '#D0403A', '#EC6050', '#FA9080']),
  );
  b.rect(2, 8, 4, 1, _h('#6A5E50'));
});

/// 16 x 10 waving flag (`THING.bandera`), with subtle [wave] phase (0..2).
Sprite mkBandera({int wave = 0}) => _mk(16, 10, (b) {
  final dy1 = wave == 1 ? 1 : (wave == 2 ? -1 : 0);
  b.rect(1, 1, 7, 8, _h('#2E6CD0'));
  b.rect(1, 4, 7, 2, _h('#FFFBEA'));
  b.rect(1, 1, 7, 1, _h('#4A8CE8'));
  final yR = (1 + dy1).clamp(1, 2);
  b.rect(8, yR, 7, 7, _h('#2E6CD0'));
  b.rect(8, yR + 3, 7, 2, _h('#FFFBEA'));
  b.rect(8, yR, 7, 1, _h('#4A8CE8'));
  b.px(14, yR, _h('#2A1810'));
  b.px(14, yR + 6, _h('#2A1810'));
});

/// 30 x 30 Luis's paper on the tree (`THING.cartel`), with optional foot items (`jugo`, `hielo`) and round-picture [shine].
Sprite mkCartel({bool jugo = false, bool hielo = false, String? shine}) =>
    _mk(30, 30, (b) {
      b.rect(1, 1, 28, 28, _h('#FFFBEA'));
      b.rect(1, 1, 28, 1, _h('#E8E0C8'));
      b.rect(1, 28, 28, 1, _h('#D8CCB0'));
      // Fort + 3 lanterns at top
      b.rect(4, 9, 22, 5, _h('#D8BC8A'));
      for (var x = 4; x < 26; x += 6) {
        b.rect(x, 7, 3, 2, _h('#D8BC8A'));
      }
      b.rect(13, 10, 4, 4, _h('#4A3A2A'));
      b.rect(14, 8, 2, 1, _h('#4A3A2A'));
      for (final x in const [7, 15, 22]) {
        b.rect(x, 3, 2, 3, _h('#D0403A'));
      }
      // Left round picture: abuela's face (cols 2..13, rows 16..27)
      b.ell(8, 22, 6, 6, [_h('#F0E0C0')]);
      b.ell(8, 20.2, 5, 4, [_h('#C8C8D4')]);
      b.ell(8, 22.4, 3.2, 3.6, PIEL['a']!);
      b.px(7, 22, _h('#20140A'));
      b.px(9, 22, _h('#20140A'));
      b.rect(7, 24, 3, 1, _h('#7A2A1A'));
      // Right round picture: moon over clock (cols 16..27, rows 16..27)
      b.ell(22, 22, 6, 6, [_h('#2A3A78')]);
      b.ell(19.4, 19.6, 2.2, 2.2, [_h('#FFF4B0')]);
      b.ell(24.2, 24.4, 3.1, 3.1, [_h('#FFFFFF')]);
      b.px(24, 22, _h('#2A1810'));
      b.px(24, 23, _h('#2A1810'));
      b.px(25, 25, _h('#2A1810'));
      b.px(26, 25, _h('#2A1810'));
      // Optional foot icons added by `lista109` (`jugo` at left foot, `hielo` at right foot)
      if (jugo) {
        b.rect(1, 25, 3, 4, _h('#F2A650'));
        b.rect(1, 25, 3, 1, _h('#FFE070'));
      }
      if (hielo) {
        b.rect(25, 25, 4, 4, _h('#9CCBF5'));
        b.rect(25, 25, 4, 1, _h('#FFFFFF'));
      }
      // Optional golden ring around `cartel_quien` or `cartel_cuando`
      if (shine == 'cartel_quien') {
        b.rect(2, 16, 12, 1, _h('#FFE070'));
        b.rect(2, 27, 12, 1, _h('#FFE070'));
        b.rect(2, 16, 1, 12, _h('#FFE070'));
        b.rect(13, 16, 1, 12, _h('#FFE070'));
      } else if (shine == 'cartel_cuando') {
        b.rect(16, 16, 12, 1, _h('#FFE070'));
        b.rect(16, 27, 12, 1, _h('#FFE070'));
        b.rect(16, 16, 1, 12, _h('#FFE070'));
        b.rect(27, 16, 1, 12, _h('#FFE070'));
      }
    });

/// 12 x 10 Carmen's basket (`THING.canasta`) holding 0..3 lanterns.
Sprite mkCanasta({int lanterns = 3}) => _mk(12, 10, (b) {
  b.rect(1, 5, 10, 4, _h('#B88040'));
  b.rect(1, 5, 10, 1, _h('#D8A460'));
  for (var x = 2; x < 11; x += 3) {
    b.rect(x, 6, 1, 3, _h('#92602E'));
  }
  if (lanterns >= 1) b.ell(3.5, 4, 1.6, 1.6, [_h('#D0403A')]);
  if (lanterns >= 2) b.ell(6, 3.4, 1.6, 1.6, [_h('#F8C838')]);
  if (lanterns >= 3) b.ell(8.5, 4, 1.6, 1.6, [_h('#D0403A')]);
  b.line(2, 5, 6, 1, _h('#6E4220'));
  b.line(6, 1, 10, 5, _h('#6E4220'));
});

/// 20 x 10 dish of food on the party table (`THING.comida`).
Sprite mkComida() => _mk(20, 10, (b) {
  b.ell(10, 7, 8.6, 2.2, [_h('#A8A8B8'), _h('#D0D0DC'), _h('#F4F4FA')]);
  b.ell(6, 5, 3.4, 2.6, [_h('#B8601C'), _h('#DC8430'), _h('#F2A650')]);
  b.ell(11, 4.6, 3.4, 2.8, [_h('#389838'), _h('#4CBC58'), _h('#84DC78')]);
  b.ell(15, 5.4, 2.6, 2.2, [_h('#D0403A'), _h('#EC6050'), _h('#FA9080')]);
});

/// 16 x 12 two jugs of juice on the party table (`THING.jugos`).
Sprite mkJugos() => _mk(16, 12, (b) {
  for (final x in const [1, 9]) {
    b.rect(x + 1, 4, 5, 7, _h('#F2A650'));
    b.rect(x + 1, 4, 5, 1, _h('#FFE070'));
    b.rect(x + 2, 2, 3, 2, _h('#F4F4FA'));
    b.rect(x + 6, 5, 1, 3, _h('#D8D8E4'));
  }
});

/// 8 x 8 ball on the grass (`THING.bola`).
Sprite mkBola() => _mk(8, 8, (b) {
  b.ell(4, 4, 3, 3, [
    _h('#A82A26'),
    _h('#D0403A'),
    _h('#EC6050'),
    _h('#FA9080'),
  ]);
  b.line(2, 3, 6, 5, _h('#FFFBEA'));
});

/// 50 x 12 hammock between its two posts (`hamaca`), empty or with [occupant] (`'carmen'`, `'piraguero'`, `'senora'`, `'joven'`).
Sprite mkHamaca({String? occupant}) => _mk(50, 12, (b) {
  double yc(int x) => 3 + 5 * math.sin(math.pi * (x + .5) / 50);
  for (var x = 1; x < 49; x++) {
    final y = (yc(x) + 0.5).floor();
    b.rect(x, y, 1, 3, _h('#E8D8A8'));
    b.px(x, y, _h('#FFFBEA'));
    b.px(x, y + 2, _h('#B89A6A'));
    if (x % 5 == 0) b.px(x, y + 1, _h('#B89A6A'));
  }
  b.line(0, 1, 3, 4, _h('#6E4220'));
  b.line(49, 1, 46, 4, _h('#6E4220'));
  if (occupant != null) {
    final (shirtHi, shirt, skin, hair) = switch (occupant) {
      'piraguero' => (_h('#FFFFFF'), _h('#E4E4EA'), PIEL['c']!, _h('#20140A')),
      'senora' => (_h('#78DC84'), _h('#489A2E'), PIEL['a']!, _h('#6E4220')),
      'joven' => (_h('#C8CC5C'), _h('#949024'), PIEL['c']!, _h('#20140A')),
      _ => (_h('#FF8FB8'), _h('#E0609A'), PIEL['a']!, _h('#44260E')),
    };
    for (var x = 13; x < 40; x++) {
      final y = (yc(x) + 0.5).floor();
      b.rect(x, y - 2, 1, 3, shirt);
      b.px(x, y - 2, shirtHi);
    }
    b.ell(9, 4.6, 3.1, 3, [_h('#F2F2F8')]);
    b.ell(9, 4.2, 2.7, 2.7, skin);
    b.rect(6, 2, 7, 1, hair);
    b.px(6, 3, hair);
    b.px(12, 3, hair);
    b.px(8, 4, _h('#20140A'));
    b.px(10, 4, _h('#20140A'));
  }
});

/* ---------- Additional Needs sprites ---------- */

/// 10 x 10 golden shine sparkle around a hook (`ganchos108`).
Sprite mkGanchoBrilla() => _mk(10, 10, (b) {
  final c = _h('#FFE070');
  final w = _h('#FFFBEA');
  b.rect(4, 1, 2, 8, c);
  b.rect(1, 4, 8, 2, c);
  b.px(2, 2, c);
  b.px(7, 2, c);
  b.px(2, 7, c);
  b.px(7, 7, c);
  b.rect(4, 4, 2, 2, w);
}, outline: false);

/// 8 x 11 small piragua (`piragua109`).
Sprite mkPiraguaSubida() => _mk(8, 11, (b) {
  b.rect(2, 5, 4, 4, _h('#F4F4FA'));
  b.rect(3, 9, 2, 1, _h('#D8D8E4'));
  b.ell(4, 4, 2.6, 2.4, [_h('#D0403A'), _h('#EC6050'), _h('#F8C838')]);
  b.px(4, 2, _h('#FFF4B0'));
});

/// 15 x 9 three celebration stars.
Sprite mkEstrellasSubida() => _mk(15, 9, (b) {
  for (final (sx, sy) in const [(2, 4), (7, 1), (12, 4)]) {
    b.rect(sx - 1, sy, 3, 3, _h('#F8C838'));
    b.px(sx, sy - 1, _h('#FFE880'));
    b.px(sx, sy + 3, _h('#FFE880'));
    b.px(sx - 2, sy + 1, _h('#FFE880'));
    b.px(sx + 2, sy + 1, _h('#FFE880'));
  }
});

/// 11 x 10 pink celebration heart.
Sprite mkCorazonSubida() => _mk(11, 10, (b) {
  final c = _h('#E85878');
  final hi = _h('#FA98B0');
  b.rect(2, 2, 3, 2, c);
  b.rect(6, 2, 3, 2, c);
  b.rect(1, 3, 9, 2, c);
  b.rect(2, 5, 7, 2, c);
  b.rect(4, 7, 3, 1, c);
  b.px(5, 8, c);
  b.px(3, 3, hi);
});

/// All El camino al fuerte sprites, for the content lane's sheet (`tool/make_subida_sprites_test.dart`).
List<(String, Sprite)> subidaSpritesSheet() => [
  ('farol', mkFarolSubida(lit: false)),
  ('farol_lit', mkFarolSubida(lit: true)),
  ('bandera', mkBandera(wave: 0)),
  ('bandera_wave', mkBandera(wave: 1)),
  ('cartel', mkCartel()),
  (
    'cartel_jugo_hielo',
    mkCartel(jugo: true, hielo: true, shine: 'cartel_quien'),
  ),
  ('canasta', mkCanasta(lanterns: 3)),
  ('canasta_empty', mkCanasta(lanterns: 0)),
  ('comida', mkComida()),
  ('jugos', mkJugos()),
  ('bola', mkBola()),
  ('hamaca', mkHamaca()),
  ('hamaca_carmen', mkHamaca(occupant: 'carmen')),
  ('hamaca_piraguero', mkHamaca(occupant: 'piraguero')),
  ('gancho_brilla', mkGanchoBrilla()),
  ('piragua', mkPiraguaSubida()),
  ('estrellas', mkEstrellasSubida()),
  ('corazon', mkCorazonSubida()),
  ('abuela', mkAbuela('idle', false)),
  ('abuela_lista', mkPersonaSubidaExtra(mkAbuela('idle', false), list: true)),
  ('abuela_match', mkPersonaSubidaExtra(mkAbuela('idle', false), match: true)),
  ('luis', mkPersona(SUBIDA_WHO['luis']!, 'idle', false, false)),
  (
    'luis_roll',
    mkPersonaSubidaExtra(
      mkPersona(SUBIDA_WHO['luis']!, 'idle', false, false),
      roll: true,
    ),
  ),
  ('carmen', mkPersona(SUBIDA_WHO['carmen']!, 'idle', false, false)),
  ('pepe', mkPersona(SUBIDA_WHO['pepe']!, 'idle', false, false)),
  (
    'pepe_barriga',
    mkPersonaSubidaExtra(
      mkPersona(SUBIDA_WHO['pepe']!, 'idle', false, false),
      belly: true,
    ),
  ),
  ('maestra', mkPersona(SUBIDA_WHO['maestra']!, 'idle', false, false)),
  (
    'maestra_abanico',
    mkPersonaSubidaExtra(
      mkPersona(SUBIDA_WHO['maestra']!, 'idle', false, false),
      fan: true,
    ),
  ),
  (
    'piraguero',
    mkPersonaSubidaExtra(
      mkPersona(SUBIDA_WHO['piraguero']!, 'idle', false, false),
      cap: true,
    ),
  ),
  ('senora', mkPersona(SUBIDA_WHO['senora']!, 'idle', false, false)),
  ('joven', mkPersona(SUBIDA_WHO['joven']!, 'idle', false, false)),
  ('nino', mkPersona(SUBIDA_WHO['nino']!, 'idle', false, false)),
  (
    'nino_perro',
    mkPersonaSubidaExtra(
      mkPersona(SUBIDA_WHO['nino']!, 'idle', false, false),
      dog: true,
    ),
  ),
  ('nina', mkPersona(SUBIDA_WHO['nina']!, 'idle', false, false)),
];

/// Bottom ink anchor helper re-exported for `subida.dart`.
int subidaInkBottom(Sprite s) => inkBottom(s);
