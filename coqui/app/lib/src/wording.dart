/// The words of the shell's Town bar (`town_bar.dart`). The bar's tests read the same ones.
library;

import 'package:coqui_contracts/coqui_contracts.dart' show Language;

/// What a screen reader says of the language button, for the language [englishName].
String languageButtonLabel(String englishName) => 'Language: $englishName';

// Repaso, Videos and the Town's own name are not among a course's tab names.
const Map<String, String> _reviewNames = {
  'es': 'Repaso',
  'fr': 'Révision',
  'ar': 'المراجعة',
};
const Map<String, String> _videosNames = {
  'es': 'Videos',
  'fr': 'Vidéos',
  'ar': 'الفيديو',
};
const Map<String, String> _townNames = {
  'es': 'Pueblo',
  'fr': 'Ville',
  'ar': 'المدينة',
};

String _base(Language language) => language.code.split('-').first;

/// Repaso's name in [language] (the Spanish one for a language not listed).
String reviewName(Language language) =>
    _reviewNames[_base(language)] ?? _reviewNames['es']!;

/// The Videos page's name in [language] (the Spanish one for a language not listed).
String videosName(Language language) =>
    _videosNames[_base(language)] ?? _videosNames['es']!;

/// The Town's name in [language] (its map tab's name for a language not listed).
String townName(Language language) =>
    _townNames[_base(language)] ??
    language.tabNames['map'] ??
    _townNames['es']!;
