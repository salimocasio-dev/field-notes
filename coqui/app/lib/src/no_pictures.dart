/// A picture source that draws nothing. The level check's old picture quiz and the scenes' pictures are gone, so the
/// shell gives features this: every picture is an empty box and there is nothing to bake.
library;

import 'package:coqui_wiring/coqui_wiring.dart' show PictureRef, PictureSource;
import 'package:material_ui/material_ui.dart';

/// A [PictureSource] with no pictures.
class NoPictures implements PictureSource {
  const NoPictures();

  @override
  Widget of(
    PictureRef ref, {
    int width = 196,
    int height = 104,
    bool animated = false,
  }) => const SizedBox.shrink();

  @override
  Future<void> warm(Iterable<PictureRef> refs) async {}
}
