import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart' show TownNeedKind, TownNeedLevel;

/// Converts a [NeedArea] to the plain kind `coqui_ui` draws.
extension NeedAreaLayout on NeedArea {
  /// The [TownNeedKind] for this area.
  TownNeedKind get uiNeedKind => switch (this) {
    NeedArea.hungry => TownNeedKind.hungry,
    NeedArea.tired => TownNeedKind.tired,
    NeedArea.messyHome => TownNeedKind.messyHome,
    NeedArea.bills => TownNeedKind.bills,
    NeedArea.lonely => TownNeedKind.lonely,
  };
}

/// Converts a [NeedSeverity] to the plain level `coqui_ui` draws.
extension NeedSeverityLayout on NeedSeverity {
  /// The [TownNeedLevel] for this severity.
  TownNeedLevel get uiNeedLevel => switch (this) {
    NeedSeverity.none => TownNeedLevel.none,
    NeedSeverity.low => TownNeedLevel.low,
    NeedSeverity.medium => TownNeedLevel.medium,
    NeedSeverity.high => TownNeedLevel.high,
  };
}
