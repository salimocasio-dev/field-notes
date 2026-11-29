// The web build's scene code: a place's scenes are not there until a sheet of it is loaded. In a browser only (the VM
// links every place in). Sheets are read from the test fixtures (SheetBundle), as the other browser tests read them.
@TestOn('browser')
library;

import 'package:coqui_pixel/coqui_pixel.dart' show Scene;
import 'package:coqui_scenes/coqui_scenes.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/sheet_bundle.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // fuerte is touched by this test alone
  test('a place is not loaded until loadSheet of one of its scenes; then its scene can be made', () async {
    expect(scenePlaces['subida'], 'fuerte');
    expect(placeScenesLoaded('fuerte'), isFalse);
    expect(() => sceneRegistry['subida']!(), throwsStateError);

    await loadSheet('subida', bundle: SheetBundle());

    expect(placeScenesLoaded('fuerte'), isTrue);
    expect(sceneRegistry['subida']!(), isA<Scene>());
  });
}
