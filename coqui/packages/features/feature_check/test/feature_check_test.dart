import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_check/feature_check.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('CheckModule scaffold exposes id and renders FeatureDevApp', (
    tester,
  ) async {
    const module = CheckModule();
    final services = fakeServices();

    expect(module.id, 'check');
    expect(module.tab(services), isNull);
    expect(module.screenFor(const TabRoute('map'), services), isNull);
    expect(module.screenFor(const LevelCheckRoute(), services), isNull);

    await tester.pumpWidget(FeatureDevApp(module: module, services: services));
    expect(find.text('check: nothing to show'), findsOneWidget);
  });
}
