/// The byte encodings and glyph names the PDF and web page readers need.
library;

/// Windows-1252 where it differs from Latin-1: bytes 0x80 to 0x9F.
const Map<int, int> windows1252High = {
  0x80: 0x20AC, 0x82: 0x201A, 0x83: 0x0192, 0x84: 0x201E, 0x85: 0x2026,
  0x86: 0x2020, 0x87: 0x2021, 0x88: 0x02C6, 0x89: 0x2030, 0x8A: 0x0160,
  0x8B: 0x2039, 0x8C: 0x0152, 0x8E: 0x017D, 0x91: 0x2018, 0x92: 0x2019,
  0x93: 0x201C, 0x94: 0x201D, 0x95: 0x2022, 0x96: 0x2013, 0x97: 0x2014,
  0x98: 0x02DC, 0x99: 0x2122, 0x9A: 0x0161, 0x9B: 0x203A, 0x9C: 0x0153,
  0x9E: 0x017E, 0x9F: 0x0178, //
};

/// PDFDocEncoding where it differs from Latin-1: 0x18 to 0x1F and 0x80 to 0x9F.
const Map<int, int> _pdfDocHigh = {
  0x18: 0x02D8, 0x19: 0x02C7, 0x1A: 0x02C6, 0x1B: 0x02D9, 0x1C: 0x02DD,
  0x1D: 0x02DB, 0x1E: 0x02DA, 0x1F: 0x02DC, 0x80: 0x2022, 0x81: 0x2020,
  0x82: 0x2021, 0x83: 0x2026, 0x84: 0x2014, 0x85: 0x2013, 0x86: 0x0192,
  0x87: 0x2044, 0x88: 0x2039, 0x89: 0x203A, 0x8A: 0x2212, 0x8B: 0x2030,
  0x8C: 0x201E, 0x8D: 0x201C, 0x8E: 0x201D, 0x8F: 0x2018, 0x90: 0x2019,
  0x91: 0x201A, 0x92: 0x2122, 0x93: 0xFB01, 0x94: 0xFB02, 0x95: 0x0141,
  0x96: 0x0152, 0x97: 0x0160, 0x98: 0x0178, 0x99: 0x017D, 0x9A: 0x0131,
  0x9B: 0x0142, 0x9C: 0x0153, 0x9D: 0x0161, 0x9E: 0x017E, 0x9F: 0xFFFD, //
};

/// The character a PDFDocEncoding byte stands for.
int pdfDocCodePoint(int byte) => _pdfDocHigh[byte] ?? byte;

const List<int> _macRomanHigh = [
  0x00C4, 0x00C5, 0x00C7, 0x00C9, 0x00D1, 0x00D6, 0x00DC, 0x00E1, //
  0x00E0, 0x00E2, 0x00E4, 0x00E3, 0x00E5, 0x00E7, 0x00E9, 0x00E8,
  0x00EA, 0x00EB, 0x00ED, 0x00EC, 0x00EE, 0x00EF, 0x00F1, 0x00F3,
  0x00F2, 0x00F4, 0x00F6, 0x00F5, 0x00FA, 0x00F9, 0x00FB, 0x00FC,
  0x2020, 0x00B0, 0x00A2, 0x00A3, 0x00A7, 0x2022, 0x00B6, 0x00DF,
  0x00AE, 0x00A9, 0x2122, 0x00B4, 0x00A8, 0x2260, 0x00C6, 0x00D8,
  0x221E, 0x00B1, 0x2264, 0x2265, 0x00A5, 0x00B5, 0x2202, 0x2211,
  0x220F, 0x03C0, 0x222B, 0x00AA, 0x00BA, 0x03A9, 0x00E6, 0x00F8,
  0x00BF, 0x00A1, 0x00AC, 0x221A, 0x0192, 0x2248, 0x2206, 0x00AB,
  0x00BB, 0x2026, 0x00A0, 0x00C0, 0x00C3, 0x00D5, 0x0152, 0x0153,
  0x2013, 0x2014, 0x201C, 0x201D, 0x2018, 0x2019, 0x00F7, 0x25CA,
  0x00FF, 0x0178, 0x2044, 0x00A4, 0x2039, 0x203A, 0xFB01, 0xFB02,
  0x2021, 0x00B7, 0x201A, 0x201E, 0x2030, 0x00C2, 0x00CA, 0x00C1,
  0x00CB, 0x00C8, 0x00CD, 0x00CE, 0x00CF, 0x00CC, 0x00D3, 0x00D4,
  0xF8FF, 0x00D2, 0x00DA, 0x00DB, 0x00D9, 0x0131, 0x02C6, 0x02DC,
  0x00AF, 0x02D8, 0x02D9, 0x02DA, 0x00B8, 0x02DD, 0x02DB, 0x02C7,
];

const Map<int, int> _standardHigh = {
  0xA1: 0x00A1, 0xA2: 0x00A2, 0xA3: 0x00A3, 0xA4: 0x2044, 0xA5: 0x00A5,
  0xA6: 0x0192, 0xA7: 0x00A7, 0xA8: 0x00A4, 0xA9: 0x0027, 0xAA: 0x201C,
  0xAB: 0x00AB, 0xAC: 0x2039, 0xAD: 0x203A, 0xAE: 0xFB01, 0xAF: 0xFB02,
  0xB1: 0x2013, 0xB2: 0x2020, 0xB3: 0x2021, 0xB4: 0x00B7, 0xB6: 0x00B6,
  0xB7: 0x2022, 0xB8: 0x201A, 0xB9: 0x201E, 0xBA: 0x201D, 0xBB: 0x00BB,
  0xBC: 0x2026, 0xBD: 0x2030, 0xBF: 0x00BF, 0xC1: 0x0060, 0xC2: 0x00B4,
  0xC3: 0x02C6, 0xC4: 0x02DC, 0xC5: 0x00AF, 0xC6: 0x02D8, 0xC7: 0x02D9,
  0xC8: 0x00A8, 0xCA: 0x02DA, 0xCB: 0x00B8, 0xCD: 0x02DD, 0xCE: 0x02DB,
  0xCF: 0x02C7, 0xD0: 0x2014, 0xE1: 0x00C6, 0xE3: 0x00AA, 0xE8: 0x0141,
  0xE9: 0x00D8, 0xEA: 0x0152, 0xEB: 0x00BA, 0xF1: 0x00E6, 0xF5: 0x0131,
  0xF8: 0x0142, 0xF9: 0x00F8, 0xFA: 0x0153, 0xFB: 0x00DF, //
};

String? _ascii(int code) =>
    code >= 0x20 && code <= 0x7E ? String.fromCharCode(code) : null;

/// PDF's WinAnsiEncoding: the text of each of the 256 codes.
final List<String?> winAnsiEncoding = List<String?>.generate(256, (code) {
  if (code < 0x80) return _ascii(code);
  if (code == 0xAD) return '-';
  if (code >= 0xA0) return String.fromCharCode(code);
  final mapped = windows1252High[code];
  return mapped == null ? null : String.fromCharCode(mapped);
}, growable: false);

/// PDF's MacRomanEncoding.
final List<String?> macRomanEncoding = List<String?>.generate(
  256,
  (code) => code < 0x80
      ? _ascii(code)
      : String.fromCharCode(_macRomanHigh[code - 0x80]),
  growable: false,
);

/// PDF's StandardEncoding.
final List<String?> standardEncoding = List<String?>.generate(256, (code) {
  if (code == 0x27) return '’';
  if (code == 0x60) return '‘';
  if (code < 0x80) return _ascii(code);
  final mapped = _standardHigh[code];
  return mapped == null ? null : String.fromCharCode(mapped);
}, growable: false);

/// Glyph names of the characters from U+0020 on, in order.
const String _asciiNames =
    'space exclam quotedbl numbersign dollar percent ampersand quotesingle '
    'parenleft parenright asterisk plus comma hyphen period slash zero one two '
    'three four five six seven eight nine colon semicolon less equal greater '
    'question at A B C D E F G H I J K L M N O P Q R S T U V W X Y Z '
    'bracketleft backslash bracketright asciicircum underscore grave a b c d e '
    'f g h i j k l m n o p q r s t u v w x y z braceleft bar braceright '
    'asciitilde';

/// Glyph names of the characters from U+00A0 on, in order.
const String _latin1Names =
    'nbspace exclamdown cent sterling currency yen brokenbar section dieresis '
    'copyright ordfeminine guillemotleft logicalnot sfthyphen registered '
    'macron degree plusminus twosuperior threesuperior acute mu paragraph '
    'periodcentered cedilla onesuperior ordmasculine guillemotright '
    'onequarter onehalf threequarters questiondown Agrave Aacute Acircumflex '
    'Atilde Adieresis Aring AE Ccedilla Egrave Eacute Ecircumflex Edieresis '
    'Igrave Iacute Icircumflex Idieresis Eth Ntilde Ograve Oacute Ocircumflex '
    'Otilde Odieresis multiply Oslash Ugrave Uacute Ucircumflex Udieresis '
    'Yacute Thorn germandbls agrave aacute acircumflex atilde adieresis aring '
    'ae ccedilla egrave eacute ecircumflex edieresis igrave iacute icircumflex '
    'idieresis eth ntilde ograve oacute ocircumflex otilde odieresis divide '
    'oslash ugrave uacute ucircumflex udieresis yacute thorn ydieresis';

/// Glyph names of Latin Extended-A, U+0100 to U+017F, in order.
const String _latinExtendedNames =
    'Amacron amacron Abreve abreve Aogonek aogonek Cacute cacute Ccircumflex '
    'ccircumflex Cdotaccent cdotaccent Ccaron ccaron Dcaron dcaron Dcroat '
    'dcroat Emacron emacron Ebreve ebreve Edotaccent edotaccent Eogonek '
    'eogonek Ecaron ecaron Gcircumflex gcircumflex Gbreve gbreve Gdotaccent '
    'gdotaccent Gcommaaccent gcommaaccent Hcircumflex hcircumflex Hbar hbar '
    'Itilde itilde Imacron imacron Ibreve ibreve Iogonek iogonek Idotaccent '
    'dotlessi IJ ij Jcircumflex jcircumflex Kcommaaccent kcommaaccent '
    'kgreenlandic Lacute lacute Lcommaaccent lcommaaccent Lcaron lcaron Ldot '
    'ldot Lslash lslash Nacute nacute Ncommaaccent ncommaaccent Ncaron ncaron '
    'napostrophe Eng eng Omacron omacron Obreve obreve Ohungarumlaut '
    'ohungarumlaut OE oe Racute racute Rcommaaccent rcommaaccent Rcaron '
    'rcaron Sacute sacute Scircumflex scircumflex Scedilla scedilla Scaron '
    'scaron Tcommaaccent tcommaaccent Tcaron tcaron Tbar tbar Utilde utilde '
    'Umacron umacron Ubreve ubreve Uring uring Uhungarumlaut uhungarumlaut '
    'Uogonek uogonek Wcircumflex wcircumflex Ycircumflex ycircumflex '
    'Ydieresis Zacute zacute Zdotaccent zdotaccent Zcaron zcaron longs';

const Map<String, int> _otherNames = {
  'iexclam': 0x00A1,
  'softhyphen': 0x00AD,
  'middot': 0x00B7,
  'Tcedilla': 0x0162,
  'tcedilla': 0x0163,
  'florin': 0x0192,
  'circumflex': 0x02C6,
  'caron': 0x02C7,
  'breve': 0x02D8,
  'dotaccent': 0x02D9,
  'ring': 0x02DA,
  'ogonek': 0x02DB,
  'tilde': 0x02DC,
  'hungarumlaut': 0x02DD,
  'figuredash': 0x2012,
  'endash': 0x2013,
  'emdash': 0x2014,
  'horizontalbar': 0x2015,
  'quoteleft': 0x2018,
  'quoteright': 0x2019,
  'quotesinglbase': 0x201A,
  'quotereversed': 0x201B,
  'quotedblleft': 0x201C,
  'quotedblright': 0x201D,
  'quotedblbase': 0x201E,
  'dagger': 0x2020,
  'daggerdbl': 0x2021,
  'bullet': 0x2022,
  'ellipsis': 0x2026,
  'perthousand': 0x2030,
  'minute': 0x2032,
  'second': 0x2033,
  'guilsinglleft': 0x2039,
  'guilsinglright': 0x203A,
  'fraction': 0x2044,
  'Euro': 0x20AC,
  'trademark': 0x2122,
  'minus': 0x2212,
};

const Map<String, String> _ligatureNames = {
  'ff': 'ff',
  'fi': 'fi',
  'fl': 'fl',
  'ffi': 'ffi',
  'ffl': 'ffl',
};

final Map<String, String> _glyphNames = () {
  final out = <String, String>{};
  void run(String names, int first) {
    var code = first;
    for (final name in names.split(' ')) {
      out[name] = String.fromCharCode(code++);
    }
  }

  run(_asciiNames, 0x20);
  run(_latin1Names, 0xA0);
  run(_latinExtendedNames, 0x100);
  for (final entry in _otherNames.entries) {
    out[entry.key] = String.fromCharCode(entry.value);
  }
  out.addAll(_ligatureNames);
  return out;
}();

final RegExp _uniNameRe = RegExp(r'^uni((?:[0-9A-Fa-f]{4})+)$');
final RegExp _uNameRe = RegExp(r'^u([0-9A-Fa-f]{4,6})$');

/// The text a glyph name stands for, or null when it names no known character
/// (as a bare glyph number like `g12` does).
String? glyphText(String name) {
  final known = _glyphNames[name];
  if (known != null) return known;

  final uni = _uniNameRe.firstMatch(name);
  if (uni != null) {
    final hex = uni[1]!;
    return String.fromCharCodes([
      for (var i = 0; i < hex.length; i += 4)
        int.parse(hex.substring(i, i + 4), radix: 16),
    ]);
  }
  final u = _uNameRe.firstMatch(name);
  if (u != null) {
    final code = int.parse(u[1]!, radix: 16);
    return code <= 0x10FFFF ? String.fromCharCode(code) : null;
  }
  // `a.sc` is a form of `a`; `f_t` is two glyphs drawn as one.
  final dot = name.indexOf('.');
  if (dot > 0) return glyphText(name.substring(0, dot));
  if (name.contains('_')) {
    final parts = [for (final part in name.split('_')) _glyphNames[part]];
    if (parts.every((p) => p != null)) return parts.join();
  }
  return null;
}

const List<String> _ligatures = ['ff', 'fi', 'fl', 'ffi', 'ffl', 'st', 'st'];
final RegExp _ligatureRe = RegExp(r'[ﬀ-ﬆ]');

/// Ligature characters as the letters they are drawn from.
String expandLigatures(String text) => text.replaceAllMapped(
  _ligatureRe,
  (m) => _ligatures[m[0]!.codeUnitAt(0) - 0xFB00],
);
