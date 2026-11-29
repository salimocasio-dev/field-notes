// Every scene is in exactly one place, and the public registry lists the scenes the generated one does, in its order.
// On the web a place's code is downloaded when a sheet of it is loaded; the tests here hold on every platform.
import 'package:coqui_scenes/coqui_scenes.dart';
import 'package:coqui_scenes/src/registry.dart' as generated;
import 'package:flutter_test/flutter_test.dart';

import 'support/sheet_bundle.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('scenePlaces, convertedScenes, the generated registry and sceneRegistry list the same scenes', () {
    expect(scenePlaces.keys.toSet(), convertedScenes);
    expect(scenePlaces.keys.toSet(), generated.sceneRegistry.keys.toSet());
    expect(scenePlaces.length, 40);
    expect(sceneRegistry.keys.toSet(), scenePlaces.keys.toSet());
    expect(sceneRegistry.keys.toList(), generated.sceneRegistry.keys.toList());
  });

  test(
    'every scene is in a place of the course: ten places, four scenes each',
    () {
      final byPlace = <String, List<String>>{};
      for (final e in scenePlaces.entries) {
        (byPlace[e.value] ??= []).add(e.key);
      }
      expect(byPlace.keys.toSet(), {
        'casa',
        'parque',
        'cocina',
        'colmado',
        'calle',
        'plaza',
        'playa',
        'fonda',
        'casa2',
        'fuerte',
      });
      for (final e in byPlace.entries) {
        expect(e.value.length, 4, reason: '${e.key}: ${e.value}');
      }
    },
  );

  test('loadPlaceScenes of a place id with no library completes, and its code counts as loaded', () async {
    await loadPlaceScenes('no-such-place');
    expect(placeScenesLoaded('no-such-place'), isTrue);
  });

  test('loadSheet makes a scene ready: its place is loaded and the scene can be made', () async {
    final bundle = SheetBundle();
    await loadSheet('camino', bundle: bundle);
    expect(placeScenesLoaded(scenePlaces['camino']!), isTrue);
    expect(sceneRegistry['camino']!(), isNotNull);
    // asking again for a sheet already read still leaves its place loaded
    await loadSheet('camino', bundle: bundle);
    expect(placeScenesLoaded('parque'), isTrue);
  });

  test('loadPlaceScenes of a real place loads it', () async {
    await loadPlaceScenes('fuerte');
    expect(placeScenesLoaded('fuerte'), isTrue);
  });
}
