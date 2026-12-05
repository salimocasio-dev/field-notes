/// Widget-level wiring contracts ([PictureRef], [PictureSource], [Services],
/// [FeatureTab], [FeatureModule]), language layout extensions ([LanguageLayout],
/// [LanguageDirectionLayout]), and [PixelView].
library;

export 'package:coqui_wiring/src/contracts.dart';
export 'package:coqui_wiring/src/language_layout.dart';
export 'package:coqui_wiring/src/pixel_view.dart'
    show
        PixelFrameMetrics,
        PixelFrameMetricsCallback,
        PixelView,
        PressablePixelScope,
        pixelViewScale;
