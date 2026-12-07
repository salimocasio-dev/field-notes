import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart' show TownNeedKind, TownNeedLevel;
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('every NeedArea maps to the TownNeedKind of the same name', () {
    expect(NeedArea.values, hasLength(TownNeedKind.values.length));
    expect(NeedArea.hungry.uiNeedKind, TownNeedKind.hungry);
    expect(NeedArea.tired.uiNeedKind, TownNeedKind.tired);
    expect(NeedArea.messyHome.uiNeedKind, TownNeedKind.messyHome);
    expect(NeedArea.bills.uiNeedKind, TownNeedKind.bills);
    expect(NeedArea.lonely.uiNeedKind, TownNeedKind.lonely);
  });

  test('every NeedSeverity maps to the TownNeedLevel of the same name', () {
    expect(NeedSeverity.values, hasLength(TownNeedLevel.values.length));
    expect(NeedSeverity.none.uiNeedLevel, TownNeedLevel.none);
    expect(NeedSeverity.low.uiNeedLevel, TownNeedLevel.low);
    expect(NeedSeverity.medium.uiNeedLevel, TownNeedLevel.medium);
    expect(NeedSeverity.high.uiNeedLevel, TownNeedLevel.high);
  });
}
