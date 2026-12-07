/// Widget-level wiring contracts ([PictureRef], [PictureSource], [Services],
/// [FeatureTab], [FeatureModule]), layout extensions ([LanguageLayout],
/// [LanguageDirectionLayout], [NeedAreaLayout], [NeedSeverityLayout]), and
/// [PixelView].
library;

export 'package:coqui_wiring/src/contracts.dart';
export 'package:coqui_wiring/src/language_layout.dart';
export 'package:coqui_wiring/src/pixel_view.dart'
    show
        PixelFrameMetrics,
        PixelFrameMetricsCallback,
        PixelView,
        pixelViewScale;
export 'package:coqui_wiring/src/town_need_layout.dart';
