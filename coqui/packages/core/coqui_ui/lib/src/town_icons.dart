/// Town-specific wordless vector icons on Noche's 24 x 24 SVG viewBox.
///
/// Kept separate from `NocheIcons.all` so existing icon-count assertions and
/// board goldens remain unchanged.
library;

import 'package:coqui_ui/src/noche_icons.dart';

/// Vector icons for Town need areas and Character Creator categories/parts.
abstract final class TownIcons {
  // ---------------------------------------------------------------------------
  // Need areas (wordless, zero letters/digits, phone-readable at 24 px)
  // ---------------------------------------------------------------------------

  /// Steaming bowl for [NeedArea.hungry].
  static const hungry = NocheIconData([
    NocheIconShape('M3.5 12h17'),
    NocheIconShape('M5 12a7 7 0 0 0 14 0'),
    NocheIconShape('M9 20h6'),
    NocheIconShape('M8.5 8.5c-1-1 1-2.2 0-3.5'),
    NocheIconShape('M12 8c-1-1 1-2.2 0-3.5'),
    NocheIconShape('M15.5 8.5c-1-1 1-2.2 0-3.5'),
  ], strokeWidth: 2.2);

  /// Crescent moon for [NeedArea.tired] (no "Zzz" letters).
  static const tired = NocheIconData([
    NocheIconShape('M20 13.5A8 8 0 1 1 10.5 4a6.5 6.5 0 0 0 9.5 9.5z'),
  ], strokeWidth: 2.2);

  /// Sweeping broom for [NeedArea.messyHome].
  static const messyHome = NocheIconData([
    NocheIconShape('M19.5 4.5 12 12'),
    NocheIconShape('M9.5 9.5l5 5'),
    NocheIconShape('M9.5 9.5 4 15.5l4.5 4.5 6-5.5'),
    NocheIconShape('M6 17.5l3.5-3.5'),
    NocheIconShape('M8.5 19.5l3-3'),
  ], strokeWidth: 2.2);

  /// Sealed envelope for [NeedArea.bills] (no currency symbols/numbers).
  static final bills = NocheIconData([
    NocheIconShape(nocheSvgRect(3, 5, 18, 14, 2)),
    const NocheIconShape('M3.5 7l8.5 6 8.5-6'),
  ], strokeWidth: 2.2);

  /// Rounded speech bubble with heart mark for [NeedArea.lonely].
  static const lonely = NocheIconData([
    NocheIconShape(
      'M20 11.5a8 7.5 0 0 1-8 7.5 8.4 8.4 0 0 1-3.8-.9L4 19.5l1.2-3.6'
      'A7.2 7.2 0 0 1 4 11.5a8 7.5 0 0 1 8-7.5 8 7.5 0 0 1 8 7.5z',
    ),
    NocheIconShape(
      'M12 14.2l-2.3-2.2a1.6 1.6 0 0 1 2.3-2.2 1.6 1.6 0 0 1 2.3 2.2z',
      fill: true,
      stroke: false,
    ),
  ], strokeWidth: 2.2);

  // ---------------------------------------------------------------------------
  // Character creator categories & parts (24 x 24, clean stroke 2)
  // ---------------------------------------------------------------------------

  /// Shirt / torso silhouette.
  static const body = NocheIconData([
    NocheIconShape('M8 4l2 2h4l2-2 4 3-2 4-2-1v9H8v-9l-2 1-2-4z'),
  ], strokeWidth: 2);

  /// Stylized wave / head hair silhouette.
  static const hairStyle = NocheIconData([
    NocheIconShape(
      'M6 13.5C5.5 7.5 8.5 4.5 12 4.5C15.5 4.5 18.5 7.5 18 13.5'
      'c-1.5-2-3.3-2.8-6-2.8c-2.7 0-4.5.8-6 2.8z',
      fill: true,
    ),
    NocheIconShape('M7.5 13.5a4.5 5.5 0 0 0 9 0'),
  ], strokeWidth: 2);

  /// Gear / accessory satchel silhouette.
  static final gear = NocheIconData([
    const NocheIconShape('M8 8V6a4 4 0 0 1 8 0v2'),
    NocheIconShape(nocheSvgRect(5, 8, 14, 12, 2.5)),
    const NocheIconShape('M5 13h14M10 13v2.5h4V13'),
  ], strokeWidth: 2);

  /// Pair of eyeglasses.
  static final glasses = NocheIconData([
    NocheIconShape(nocheSvgRect(3, 9.5, 7, 5.5, 2)),
    NocheIconShape(nocheSvgRect(14, 9.5, 7, 5.5, 2)),
    const NocheIconShape('M10 12h4'),
  ], strokeWidth: 2);

  /// Baseball cap / sun hat.
  static const cap = NocheIconData([
    NocheIconShape('M3.5 15v-1.5a5.5 5.5 0 0 1 11 0V15'),
    NocheIconShape('M3.5 15H20a1.5 1.5 0 0 1 0 3H4.5a1 1 0 0 1-1-1z'),
    NocheIconShape('M9 8V6.5'),
  ], strokeWidth: 2);

  /// Backpack.
  static final backpack = NocheIconData([
    NocheIconShape(nocheSvgRect(6, 7, 12, 13, 3)),
    const NocheIconShape('M9.5 7V5a2.5 2.5 0 0 1 5 0v2'),
    NocheIconShape(nocheSvgRect(8.5, 13, 7, 4.5, 1)),
    const NocheIconShape('M6 11h12'),
  ], strokeWidth: 2);

  /// All Town icons by name for validation and gallery inspection.
  static Map<String, NocheIconData> get all => {
    'hungry': hungry,
    'tired': tired,
    'messyHome': messyHome,
    'bills': bills,
    'lonely': lonely,
    'body': body,
    'hairStyle': hairStyle,
    'gear': gear,
    'glasses': glasses,
    'cap': cap,
    'backpack': backpack,
  };
}
