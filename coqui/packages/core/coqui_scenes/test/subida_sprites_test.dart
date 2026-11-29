// El camino al fuerte's own sprites (lib/src/subida/subida_sprites.dart): dimensions match subida-sheet.json's
// spot boxes and subida-preview.html's stand-ins, every sprite has drawn ink, and state variants differ visually.
import 'package:coqui_pixel/coqui_pixel.dart';
import 'package:coqui_scenes/src/subida/subida_sprites.dart';
import 'package:flutter_test/flutter_test.dart';

int _ink(Sprite s) {
  var n = 0;
  for (final p in s.px) {
    if (p >>> 24 != 0) n++;
  }
  return n;
}

bool _same(Sprite a, Sprite b) {
  if (a.w != b.w || a.h != b.h) return false;
  for (var i = 0; i < a.px.length; i++) {
    if (a.px[i] != b.px[i]) return false;
  }
  return true;
}

void main() {
  test('preview-matching sprites keep subida-sheet.json box dimensions', () {
    expect((mkFarolSubida().w, mkFarolSubida().h), (8, 10));
    expect((mkBandera().w, mkBandera().h), (16, 10));
    expect((mkCartel().w, mkCartel().h), (30, 30));
    expect((mkCanasta().w, mkCanasta().h), (12, 10));
    expect((mkComida().w, mkComida().h), (20, 10));
    expect((mkJugos().w, mkJugos().h), (16, 12));
    expect((mkBola().w, mkBola().h), (8, 8));
    expect((mkHamaca().w, mkHamaca().h), (50, 12));
  });

  test('every sprite in subidaSpritesSheet has opaque pixels', () {
    final sheet = subidaSpritesSheet();
    expect(sheet.length, greaterThanOrEqualTo(30));
    for (final (name, s) in sheet) {
      expect(_ink(s), greaterThan(0), reason: '$name has no drawn pixels');
    }
  });

  test('state variants differ visually', () {
    expect(_same(mkFarolSubida(lit: true), mkFarolSubida(lit: false)), isFalse);
    expect(_same(mkBandera(wave: 0), mkBandera(wave: 1)), isFalse);
    expect(
      _same(
        mkCartel(),
        mkCartel(jugo: true, hielo: true, shine: 'cartel_quien'),
      ),
      isFalse,
    );
    expect(_same(mkCanasta(lanterns: 3), mkCanasta(lanterns: 0)), isFalse);
    expect(_same(mkHamaca(), mkHamaca(occupant: 'carmen')), isFalse);
    expect(
      _same(mkHamaca(occupant: 'carmen'), mkHamaca(occupant: 'piraguero')),
      isFalse,
    );
    final basePira = mkPersona(SUBIDA_WHO['piraguero']!, 'idle', false, false);
    expect(_same(basePira, subidaWithCap(basePira)), isFalse);
  });
}
