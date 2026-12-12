import 'dart:async';
import 'dart:math' as math;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:flutter/foundation.dart';

/// Local projection until the account supplies metered call time. Only
/// connected milliseconds count. A null plan allowance is genuinely unset.
class CallMinutes extends ChangeNotifier {
  CallMinutes(this.plan, this.clock, this.storage);

  static final _meters = Expando<CallMinutes>();
  static CallMinutes of(Services s) {
    final meter = _meters[s.call];
    if (meter != null &&
        identical(meter.plan, s.entitlements) &&
        identical(meter.clock, s.clock)) {
      return meter;
    }
    return _meters[s.call] = CallMinutes(
      s.entitlements,
      s.clock,
      s.storage('speak'),
    );
  }

  final Entitlements plan;
  final Clock clock;
  final KeyValueStore? storage;
  static const minute = 60000;
  static const goodbyeMs = 10000;
  bool get canStart => (remainingMs ?? minute) > goodbyeMs;
  final _used = <String, int>{};
  Future<void> _writes = Future.value();

  DateTime get now => DateTime.fromMillisecondsSinceEpoch(clock.nowMs());
  static DateTime nextMonth(DateTime date) =>
      DateTime(date.year, date.month + 1);
  Duration get untilRefill => nextMonth(now).difference(now);
  String _key(DateTime date) => 'usedMs-${date.year}-${date.month}';

  int _spent(String key) => _used.putIfAbsent(
    key,
    () => math.max(0, int.tryParse(storage?.read(key) ?? '') ?? 0),
  );

  int? remainingAt(int time) {
    final minutes = plan.callMinutes(plan.plan);
    if (minutes == null) return null;
    final key = _key(DateTime.fromMillisecondsSinceEpoch(time));
    return math.max(0, minutes * minute - _spent(key));
  }

  int? get remainingMs => remainingAt(clock.nowMs());
  int? get displayMinutes {
    final ms = remainingMs;
    return ms == null ? null : (ms / minute).ceil();
  }

  /// Charge [from, to) once, splitting a call spanning midnight on the 1st.
  /// Stop at the first exhausted allowance even after a suspended clock.
  int spend(int from, int to) {
    if (plan.callMinutes(plan.plan) == null) return to;
    var cursor = from;
    while (cursor < to) {
      final date = DateTime.fromMillisecondsSinceEpoch(cursor);
      final key = _key(date);
      final balance = remainingAt(cursor)!;
      final end = math.min(to, nextMonth(date).millisecondsSinceEpoch);
      final charge = math.min(balance, end - cursor);
      if (charge == 0) break;
      final used = _used[key] = _spent(key) + charge;
      cursor += charge;
      // Serialize writes even when leaving while a previous write is pending.
      if (storage != null) {
        _writes = _writes.then((_) => storage!.write(key, '$used')).catchError((
          Object _,
        ) {
          // Keep the in-memory debit on devices that cannot persist locally.
        });
      }
      notifyListeners();
      if (charge == balance && cursor < end) break;
    }
    return cursor;
  }
}
