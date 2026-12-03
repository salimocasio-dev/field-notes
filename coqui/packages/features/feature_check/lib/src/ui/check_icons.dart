import 'package:coqui_ui/coqui_ui.dart';

/// Board-exact icons for `feature_check` (`Noche-Nivel.dc.html`), using
/// `NocheIconData` on a 24 × 24 viewBox.
abstract final class CheckIcons {
  /// Listening ear (`Noche-Nivel.dc.html`).
  static const ear = NocheIconData([
    NocheIconShape('M7 9a5 5 0 0 1 10 0c0 3-3 4-3 7a3 3 0 0 1-5.5 1.6'),
    NocheIconShape('M10 9.5a2 2 0 0 1 4 0'),
  ], strokeWidth: 2);

  /// Writing pencil (`Noche-Nivel.dc.html`).
  static const pencil = NocheIconData([
    NocheIconShape('M4 20l1-4L16 5l3 3L8 19z'),
    NocheIconShape('M14 7l3 3'),
  ], strokeWidth: 2);

  /// Forward chevron (`Noche-Nivel.dc.html`, mirrors in RTL).
  static const chevronForward = NocheIconData(
    [NocheIconShape('M9 5l7 7-7 7')],
    strokeWidth: 2.2,
    matchTextDirection: true,
  );
}
