import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_town/feature_town.dart';
import 'package:feature_town/src/character_creator_screen.dart';
import 'package:feature_town/src/wording.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('TownModule exposes town tab and renders FeatureDevApp', (
    tester,
  ) async {
    const module = TownModule();
    final services = fakeServices();

    expect(module.id, 'town');
    final tab = module.tab(services);
    expect(tab, isNotNull);
    expect(tab!.id, 'town');
    expect(tab.label, TownWording.tabLabel);

    expect(module.screenFor(const TabRoute('map'), services), isNull);
    expect(module.screenFor(const StoryRoute('la-lluvia'), services), isNull);
    expect(module.screenFor(const PlaceRoute('casa'), services), isNull);

    await tester.pumpWidget(FeatureDevApp(module: module, services: services));
    await tester.pump();
    expect(find.byKey(CharacterCreatorScreen.screenKey), findsOneWidget);
    expect(find.text(TownWording.creatorTitle), findsOneWidget);
  });
}
