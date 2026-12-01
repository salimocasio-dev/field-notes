import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_town/feature_town.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('TownModule scaffold exposes id and renders FeatureDevApp', (
    tester,
  ) async {
    const module = TownModule();
    final services = fakeServices();

    expect(module.id, 'town');
    expect(module.tab(services), isNull);
    expect(module.screenFor(const TabRoute('map'), services), isNull);
    expect(module.screenFor(const StoryRoute('la-lluvia'), services), isNull);
    expect(module.screenFor(const PlaceRoute('casa'), services), isNull);

    await tester.pumpWidget(FeatureDevApp(module: module, services: services));
    expect(find.text('town: nothing to show'), findsOneWidget);
  });
}
