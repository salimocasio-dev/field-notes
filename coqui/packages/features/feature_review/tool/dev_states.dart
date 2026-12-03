// The reference states of the dev entry: a lesson on a virtual clock, played by a script up to the instant a
// reference picture (coqui/ref/pantallas/) was taken, and held there. Used by `tool/dev_main.dart?state=...` and
// by the screenshot script (tool/shots.mjs).
import 'package:feature_review/src/logic/lesson_base.dart';
import 'package:feature_review/src/logic/level_check.dart';

import 'support/virtual_time.dart';

/// The states of the level check (screen "nivel").
const levelStates = <String, String>{
  'explicacion': 'vacio',
  'pregunta-suena': 'vacio',
  'pregunta-tocada': 'vacio',
  'resultado-11-historias': 'vacio',
  'resultado-1-historia': 'vacio',
  'resultado-desde-el-principio': 'vacio',
};

/// Plays the level check [s] to [state] and stops there.
Future<void> playLevelState(
  LevelCheckSession s,
  VirtualTime vt,
  String state,
  Future<void> Function() press,
) async {
  await vt.settle();
  if (state == 'explicacion') return;
  await press();
  switch (state) {
    case 'pregunta-suena':
      await vt.runUntil(() => s.speaking > 0);
      await vt.advance(300);
    case 'pregunta-tocada':
      await vt.runUntil(() => s.ready);
      await vt.advance(150);
      s.touch(1);
      await vt.advance(100);
    case 'resultado-11-historias':
      // as the reference was made: the first item is touched wrong (the picture before it, "pregunta-tocada"),
      // then right on every item up to story 11 and wrong after
      await _levelToEnd(s, vt, (story) => story <= 11, firstWrong: true);
    case 'resultado-1-historia':
      await _levelToEnd(s, vt, (story) => story <= 1);
    case 'resultado-desde-el-principio':
      await _levelToEnd(s, vt, (story) => false);
  }
}

Future<void> _levelToEnd(
  LevelCheckSession s,
  VirtualTime vt,
  bool Function(int story) right, {
  bool firstWrong = false,
}) async {
  var acted = -1;
  for (var i = 0; i < 1000000 && s.screen != LessonScreen.end; i++) {
    final ps = s.panels;
    if (ps != null && s.ready && acted != s.index) {
      acted = s.index;
      final r = ps.indexWhere((p) => p.right);
      final ok = right(s.currentStory ?? 0) && !(firstWrong && s.index == 0);
      s.touch(ok ? r : (r + 1) % 4);
    }
    if (!vt.fireNext()) break;
    await vt.settle();
  }
  await vt.advance(200);
}
