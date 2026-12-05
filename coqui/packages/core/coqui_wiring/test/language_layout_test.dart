import 'dart:ui' show Locale, TextDirection;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('maps both language directions to Flutter text directions', () {
    expect(LanguageDirection.ltr.uiTextDirection, TextDirection.ltr);
    expect(LanguageDirection.rtl.uiTextDirection, TextDirection.rtl);
  });

  test('lays out Spanish left to right with the es locale', () {
    final spanish = Language.spanish;
    expect(spanish.uiTextDirection, TextDirection.ltr);
    expect(spanish.uiLocale, const Locale('es'));
  });

  test('lays out French left to right with the fr locale', () {
    final french = _language(
      code: 'fr',
      englishName: 'French',
      nativeName: 'Français',
      recognitionLocale: 'fr-FR',
      direction: LanguageDirection.ltr,
      script: 'Latn',
    );

    expect(french.uiTextDirection, TextDirection.ltr);
    expect(french.uiLocale, const Locale('fr'));
  });

  test('lays out Arabic right to left with the ar locale', () {
    final arabic = _language(
      code: 'ar',
      englishName: 'Arabic',
      nativeName: 'العربية',
      recognitionLocale: 'ar-MA',
      direction: LanguageDirection.rtl,
      script: 'Arab',
    );

    expect(arabic.uiTextDirection, TextDirection.rtl);
    expect(arabic.uiLocale, const Locale('ar'));
  });
}

Language _language({
  required String code,
  required String englishName,
  required String nativeName,
  required String recognitionLocale,
  required LanguageDirection direction,
  required String script,
}) => Language(
  code: code,
  englishName: englishName,
  nativeName: nativeName,
  recognitionLocale: recognitionLocale,
  direction: direction,
  script: script,
  partnerName: 'Test partner',
  callAgentId: 'test-agent',
  micWords: {for (final key in languageMicKeys) key: key},
  tabNames: {for (final key in languageTabKeys) key: key},
);
