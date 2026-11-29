/// Noche tokens and shared widgets, widget-level contracts, [PixelView], and
/// the minimal legacy compatibility pieces still referenced by downstream
/// packages pending their Noche migration (story N1.4 / #82).
library;

export 'package:coqui_ui/src/buttons.dart';
export 'package:coqui_ui/src/cards.dart';
@Deprecated(
  'Import PictureRef, PictureSource, Services, FeatureTab, FeatureModule, '
  'PixelView, and pixelViewScale from package:coqui_wiring/coqui_wiring.dart '
  'instead. Removed in follow-up #355.',
)
export 'package:coqui_wiring/coqui_wiring.dart'
    show
        FeatureModule,
        FeatureTab,
        PictureRef,
        PictureSource,
        PixelView,
        Services,
        pixelViewScale;
export 'package:coqui_ui/src/fades.dart';
export 'package:coqui_ui/src/game_tiles.dart';
export 'package:coqui_ui/src/icons.dart';
export 'package:coqui_ui/src/labels.dart';
export 'package:coqui_ui/src/layout.dart';
export 'package:coqui_ui/src/lesson_frame.dart';
export 'package:coqui_ui/src/noche_a11y.dart';
export 'package:coqui_ui/src/noche_chrome.dart';
export 'package:coqui_ui/src/noche_controls.dart';
export 'package:coqui_ui/src/noche_data.dart';
export 'package:coqui_ui/src/noche_icons.dart';
export 'package:coqui_ui/src/noche_mic.dart';
export 'package:coqui_ui/src/noche_motion.dart';
export 'package:coqui_ui/src/noche_motion_pieces.dart';
export 'package:coqui_ui/src/noche_tokens.dart';
export 'package:coqui_ui/src/pressable.dart' show Pressable;
export 'package:coqui_ui/src/speech_bubble.dart';
export 'package:coqui_ui/src/tab_bar.dart';
export 'package:coqui_ui/src/text_styles.dart';
export 'package:coqui_ui/src/theme.dart';
export 'package:coqui_ui/src/tokens.dart';
