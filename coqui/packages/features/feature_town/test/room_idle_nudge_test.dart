import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/play/room_script.dart';
import 'package:feature_town/src/room/room_idle_nudge.dart';
import 'package:feature_town/src/room/room_screen_host.dart';
import 'package:feature_town/src/room/room_session.dart';
import 'package:flutter_test/flutter_test.dart';

/// Counts how often the nudge asks for the idle routine of an unscripted room.
/// Anything the nudge should not touch here throws.
class _Host implements RoomScreenHost {
  bool kidMode = true;
  bool drawerOpen = false;

  /// How many times a due nudge reached its own checks.
  int fired = 0;
  bool _arming = false;

  void arm(RoomIdleNudge nudge) {
    _arming = true;
    nudge.reset();
    _arming = false;
  }

  @override
  bool get mounted => true;
  @override
  Null get roomHost {
    // Read once by reset, and once first thing by a due nudge.
    if (!_arming) fired++;
    return null;
  }

  @override
  bool get hasActiveScript => roomHost != null;
  @override
  RoomScript? get activeScript => null;

  @override
  bool get isA1KidMode => _arming && kidMode;
  @override
  String? get activeCompanionId => 'companion';
  @override
  TownActivePrompt? get effectiveActivePrompt => null;
  @override
  bool get isSleepTransitionActive => false;
  @override
  bool get isItemsDrawerOpen => drawerOpen;
  @override
  Duration get idleNudgeDelay => const Duration(seconds: 5);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('a reset starts the wait again, and cancel stops it', (
    tester,
  ) async {
    final host = _Host();
    final nudge = RoomIdleNudge(host, RoomSession());

    host.arm(nudge);
    await tester.pump(const Duration(seconds: 4));
    host.arm(nudge);
    await tester.pump(const Duration(seconds: 4));
    expect(host.fired, 0);
    await tester.pump(const Duration(seconds: 1));
    expect(host.fired, 1);

    host.arm(nudge);
    nudge.cancel();
    await tester.pump(const Duration(seconds: 10));
    expect(host.fired, 1);
  });

  testWidgets('no wait starts outside kid mode or with the drawer open', (
    tester,
  ) async {
    final host = _Host()..kidMode = false;
    final nudge = RoomIdleNudge(host, RoomSession());

    host.arm(nudge);
    await tester.pump(const Duration(seconds: 10));
    host
      ..kidMode = true
      ..drawerOpen = true;
    host.arm(nudge);
    await tester.pump(const Duration(seconds: 10));
    expect(host.fired, 0);
  });
}
