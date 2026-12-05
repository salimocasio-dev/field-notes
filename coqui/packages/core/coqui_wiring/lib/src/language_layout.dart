import 'dart:ui' show Locale, TextDirection;

import 'package:coqui_contracts/coqui_contracts.dart';

/// Converts a [LanguageDirection] to a Flutter layout direction.
extension LanguageDirectionLayout on LanguageDirection {
  /// The Flutter [TextDirection] for this direction.
  TextDirection get uiTextDirection =>
      this == LanguageDirection.rtl ? TextDirection.rtl : TextDirection.ltr;
}

/// Provides Flutter layout values for a [Language].
extension LanguageLayout on Language {
  /// The Flutter [TextDirection] for [Language.direction].
  TextDirection get uiTextDirection => direction.uiTextDirection;

  /// The Flutter [Locale] for [Language.code].
  Locale get uiLocale => Locale(code);
}
