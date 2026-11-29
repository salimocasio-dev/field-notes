import 'package:coqui_ui/coqui_ui.dart' as ui;
import 'package:coqui_wiring/coqui_wiring.dart' as wiring;
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('coqui_ui temporarily forwards all 7 coqui_wiring symbols', () {
    // ignore: deprecated_export_use
    expect(ui.PictureRef, equals(wiring.PictureRef));
    // ignore: deprecated_export_use
    expect(ui.PictureSource, equals(wiring.PictureSource));
    // ignore: deprecated_export_use
    expect(ui.Services, equals(wiring.Services));
    // ignore: deprecated_export_use
    expect(ui.FeatureTab, equals(wiring.FeatureTab));
    // ignore: deprecated_export_use
    expect(ui.FeatureModule, equals(wiring.FeatureModule));
    // ignore: deprecated_export_use
    expect(ui.PixelView, equals(wiring.PixelView));
    // ignore: deprecated_export_use
    expect(identical(ui.pixelViewScale, wiring.pixelViewScale), isTrue);
  });
}
