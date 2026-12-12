import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_wiring/coqui_wiring.dart';

/// One snapshot per visit/progress change, and again when the call starts.
/// Keep both skills for grading even when a word needs only one chip.
class CallPlan {
  CallPlan._(
    this.speaking,
    this.listeningCount,
    this.mouth,
    this.ear,
    this.open,
  );

  static const minimum = 20;
  static const _openKey = 'speakingUnlocked';
  final Set<String> speaking;
  final int listeningCount;
  final Set<String> mouth;
  final Set<String> ear;
  final bool open;
  late final review = {...mouth, ...ear}.toList();

  factory CallPlan.read(ProgressStore progress) {
    final speaking = <String>{};
    var listening = 0;
    for (final record in progress.words) {
      if (progress.openForSpeaking(record.w)) speaking.add(record.w);
      if (record.ear.etapa > 0) listening++;
    }
    final level = progress.levelResult;
    // checkPlacementStage returns the *next* stage (at least A1) even
    // when every result was below A1. Check the actual skills instead.
    final results = progress.skillCheckResults;
    final placed = results.isNotEmpty
        ? CheckSkill.values.every((s) => results[s]?.level.isStage == true)
        : level?['log'] is List &&
              CheckLevel.tryParse(level?['cefr']?.toString())?.isStage == true;
    return CallPlan._(
      speaking,
      listening,
      progress.due(Skill.mouth).where(speaking.contains).toSet(),
      progress.due(Skill.ear).toSet(),
      speaking.length >= minimum ||
          placed ||
          progress.setting(_openKey) == true,
    ).._remember(progress);
  }

  /// Retain access if an ear lapse later drops the count. A profile reset
  /// clears this alongside the words, unlike a device-wide preference.
  void _remember(ProgressStore progress) {
    if (open && progress.setting(_openKey) != true) {
      progress.setSetting(_openKey, true);
    }
  }
}

/// A tap may start exactly one matching route. A deep link, reload or the
/// shell probing screenFor must never start a paid session on its own.
abstract final class CallLaunch {
  static final _pending =
      Expando<({CallRoute route, int at, ProgressStore owner})>();

  static void request(Services s, CallRoute route) {
    _pending[s.call] = (route: route, at: s.clock.nowMs(), owner: s.progress);
    s.nav.go(route);
  }

  static bool take(Services s, CallRoute route) {
    final tap = _pending[s.call];
    _pending[s.call] = null;
    if (tap == null ||
        !identical(tap.owner, s.progress) ||
        tap.route != route) {
      return false;
    }
    final age = s.clock.nowMs() - tap.at;
    return age >= 0 && age < 5000;
  }
}
