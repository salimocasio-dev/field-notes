/// A text reader for digital PDFs, in pure Dart, the same on the web and on
/// phones. It reads words, paragraphs and the book's own outline; it never
/// decodes a picture, only notes that a page draws one.
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_library/src/book_importer.dart';
import 'package:feature_library/src/reading.dart';
import 'package:feature_library/src/text_encodings.dart';
import 'package:feature_library/src/wording.dart';

const int _maxStreamBytes = 16 * 1024 * 1024;
const int _maxTotalBytes = 64 * 1024 * 1024;

/// Content run through the interpreter, counting every time a form is drawn
/// again: it stops a small file that draws the same forms without end.
const int _maxInterpretedBytes = 256 * 1024 * 1024;
const int _maxSyntaxDepth = 64;
const int _maxFormDepth = 8;
const int _maxPageTreeDepth = 64;
const int _maxNameTreeDepth = 32;
const int _maxRefChain = 32;
const int _maxPages = 20000;
const int _maxXrefSections = 512;
const int _maxXrefEntries = 2000000;
const int _maxObjectsPerStream = 100000;
const int _maxMapEntries = 200000;
const int _maxOutlineItems = 10000;

Never _invalid() => throw const ImportFailure(LibraryWording.errorInvalidPdf);

/// Runs one step of the reader: anything that goes wrong inside a damaged file
/// is the same "couldn't read" failure.
T _guard<T>(T Function() step) {
  try {
    return step();
  } on ImportFailure {
    rethrow;
  } on Object {
    _invalid();
  }
}

// ---------------------------------------------------------------------------
// Objects and syntax
// ---------------------------------------------------------------------------

class _Name {
  const _Name(this.value);
  final String value;
}

class _Ref {
  const _Ref(this.number);
  final int number;
}

class _Str {
  _Str(this.bytes);
  final Uint8List bytes;
}

class _Keyword {
  const _Keyword(this.value);
  static const _Keyword end = _Keyword('');
  final String value;
}

class _PdfStream {
  _PdfStream(this.dict, this.start);

  final Map<String, Object?> dict;

  /// Where the stream's bytes begin in the file.
  final int start;
  Uint8List? decoded;
  bool unreadable = false;
}

bool _isSpace(int c) =>
    c == 0x20 || c == 0x0A || c == 0x0D || c == 0x09 || c == 0x0C || c == 0x00;

bool _isDelimiter(int c) =>
    c == 0x28 ||
    c == 0x29 ||
    c == 0x3C ||
    c == 0x3E ||
    c == 0x5B ||
    c == 0x5D ||
    c == 0x7B ||
    c == 0x7D ||
    c == 0x2F ||
    c == 0x25;

bool _isRegular(int c) => !_isSpace(c) && !_isDelimiter(c);

bool _isDigit(int c) => c >= 0x30 && c <= 0x39;

int _hexValue(int c) {
  if (c >= 0x30 && c <= 0x39) return c - 0x30;
  if (c >= 0x41 && c <= 0x46) return c - 0x41 + 10;
  if (c >= 0x61 && c <= 0x66) return c - 0x61 + 10;
  return -1;
}

bool _matchesAt(Uint8List data, int at, String word) {
  if (at < 0 || at + word.length > data.length) return false;
  for (var i = 0; i < word.length; i++) {
    if (data[at + i] != word.codeUnitAt(i)) return false;
  }
  return true;
}

int _indexOfWord(Uint8List data, String word, int from) {
  final first = word.codeUnitAt(0);
  for (var i = from; i + word.length <= data.length; i++) {
    if (data[i] == first && _matchesAt(data, i, word)) return i;
  }
  return -1;
}

/// Reads PDF objects, and the words of content streams and CMaps.
class _Reader {
  _Reader(this.data, [this.pos = 0, this.allowRefs = true]);

  final Uint8List data;
  int pos;
  final bool allowRefs;

  bool get atEnd => pos >= data.length;

  void skipSpace() {
    while (pos < data.length) {
      final c = data[pos];
      if (_isSpace(c)) {
        pos++;
      } else if (c == 0x25) {
        while (pos < data.length && data[pos] != 0x0A && data[pos] != 0x0D) {
          pos++;
        }
      } else {
        return;
      }
    }
  }

  int? readUnsigned() {
    skipSpace();
    final start = pos;
    var value = 0;
    while (pos < data.length && _isDigit(data[pos]) && pos - start < 15) {
      value = value * 10 + (data[pos] - 0x30);
      pos++;
    }
    return pos == start ? null : value;
  }

  String readRegular() {
    skipSpace();
    final start = pos;
    while (pos < data.length && _isRegular(data[pos])) {
      pos++;
    }
    return String.fromCharCodes(data, start, pos);
  }

  bool matchKeyword(String word) {
    skipSpace();
    if (!_matchesAt(data, pos, word)) return false;
    final after = pos + word.length;
    if (after < data.length && _isRegular(data[after])) return false;
    pos = after;
    return true;
  }

  /// The next object. Bare words come back as a [_Keyword], and the end of the
  /// data as [_Keyword.end]. Every call that is not at the end moves forward.
  Object? readObject([int depth = 0]) {
    if (depth > _maxSyntaxDepth) _invalid();
    skipSpace();
    if (atEnd) return _Keyword.end;
    final c = data[pos];
    switch (c) {
      case 0x2F:
        return _readName();
      case 0x28:
        return _readLiteralString();
      case 0x3C:
        if (pos + 1 < data.length && data[pos + 1] == 0x3C) {
          pos += 2;
          return _readDictionary(depth);
        }
        return _readHexString();
      case 0x5B:
        pos++;
        return _readArray(depth);
      case 0x3E:
        if (pos + 1 < data.length && data[pos + 1] == 0x3E) {
          pos += 2;
          return const _Keyword('>>');
        }
        pos++;
        return const _Keyword('>');
      case 0x29 || 0x5D || 0x7B || 0x7D:
        pos++;
        return _Keyword(String.fromCharCode(c));
    }
    if (_isDigit(c) || c == 0x2B || c == 0x2D || c == 0x2E) {
      return _readNumberOrRef();
    }
    final word = readRegular();
    return switch (word) {
      'true' => true,
      'false' => false,
      'null' => null,
      _ => _Keyword(word),
    };
  }

  Object _readNumberOrRef() {
    final start = pos;
    var plain = true;
    while (pos < data.length) {
      final c = data[pos];
      if (_isDigit(c)) {
        pos++;
      } else if (c == 0x2B || c == 0x2D || c == 0x2E) {
        plain = false;
        pos++;
      } else {
        break;
      }
    }
    final text = String.fromCharCodes(data, start, pos);
    final num value =
        int.tryParse(text) ??
        double.tryParse(text) ??
        double.tryParse(text.replaceFirst(RegExp(r'^[+-]+(?=[+-])'), '')) ??
        0;
    if (allowRefs && plain && value is int) {
      final save = pos;
      if (readUnsigned() != null && matchKeyword('R')) {
        return _Ref(value);
      }
      pos = save;
    }
    return value;
  }

  _Name _readName() {
    pos++;
    final out = <int>[];
    while (pos < data.length && _isRegular(data[pos])) {
      final c = data[pos];
      if (c == 0x23 && pos + 2 < data.length) {
        final high = _hexValue(data[pos + 1]);
        final low = _hexValue(data[pos + 2]);
        if (high >= 0 && low >= 0) {
          out.add(high * 16 + low);
          pos += 3;
          continue;
        }
      }
      out.add(c);
      pos++;
    }
    return _Name(String.fromCharCodes(out));
  }

  _Str _readLiteralString() {
    pos++;
    final out = <int>[];
    var depth = 1;
    while (pos < data.length) {
      final c = data[pos++];
      if (c == 0x5C) {
        if (atEnd) break;
        final e = data[pos++];
        switch (e) {
          case 0x6E:
            out.add(0x0A);
          case 0x72:
            out.add(0x0D);
          case 0x74:
            out.add(0x09);
          case 0x62:
            out.add(0x08);
          case 0x66:
            out.add(0x0C);
          case 0x0D:
            if (!atEnd && data[pos] == 0x0A) pos++;
          case 0x0A:
            break;
          default:
            if (e >= 0x30 && e <= 0x37) {
              var value = e - 0x30;
              for (var i = 0; i < 2 && !atEnd; i++) {
                final d = data[pos];
                if (d < 0x30 || d > 0x37) break;
                value = value * 8 + (d - 0x30);
                pos++;
              }
              out.add(value & 0xFF);
            } else {
              out.add(e);
            }
        }
        continue;
      }
      if (c == 0x28) {
        depth++;
      } else if (c == 0x29) {
        depth--;
        if (depth == 0) break;
      } else if (c == 0x0D) {
        if (!atEnd && data[pos] == 0x0A) pos++;
        out.add(0x0A);
        continue;
      }
      out.add(c);
    }
    return _Str(Uint8List.fromList(out));
  }

  _Str _readHexString() {
    pos++;
    final out = <int>[];
    var high = -1;
    while (pos < data.length) {
      final c = data[pos++];
      if (c == 0x3E) break;
      final value = _hexValue(c);
      if (value < 0) continue;
      if (high < 0) {
        high = value;
      } else {
        out.add(high * 16 + value);
        high = -1;
      }
    }
    if (high >= 0) out.add(high * 16);
    return _Str(Uint8List.fromList(out));
  }

  List<Object?> _readArray(int depth) {
    final out = <Object?>[];
    while (true) {
      final value = readObject(depth + 1);
      if (value is _Keyword) {
        if (value.value == ']' || identical(value, _Keyword.end)) return out;
        continue;
      }
      out.add(value);
    }
  }

  Map<String, Object?> _readDictionary(int depth) {
    final out = <String, Object?>{};
    while (true) {
      final key = readObject(depth + 1);
      if (key is _Keyword) {
        if (key.value == '>>' || identical(key, _Keyword.end)) return out;
        continue;
      }
      if (key is! _Name) continue;
      final value = readObject(depth + 1);
      if (value is _Keyword) {
        if (value.value == '>>' || identical(value, _Keyword.end)) return out;
        continue;
      }
      out[key.value] = value;
    }
  }
}

// ---------------------------------------------------------------------------
// Filters
// ---------------------------------------------------------------------------

void _checkSize(int length) {
  if (length > _maxStreamBytes) _invalid();
}

Uint8List? _inflate(Uint8List data) {
  try {
    return const ZLibDecoder().decodeBytes(
      data,
      throwOnError: true,
      maxOutputSize: _maxStreamBytes,
    );
  } on ArchiveLimitException {
    _invalid();
  } on Object {
    // A bad header or checksum: the deflate data may still be whole.
  }
  if (data.length <= 2) return null;
  try {
    final out = const ZLibDecoder().decodeBytes(
      Uint8List.sublistView(data, 2),
      raw: true,
      maxOutputSize: _maxStreamBytes,
    );
    return out.isEmpty ? null : out;
  } on ArchiveLimitException {
    _invalid();
  } on Object {
    return null;
  }
}

Uint8List _asciiHex(Uint8List data) {
  final bytes = <int>[];
  var high = -1;
  for (final c in data) {
    if (c == 0x3E) break;
    final value = _hexValue(c);
    if (value < 0) continue;
    if (high < 0) {
      high = value;
    } else {
      bytes.add(high * 16 + value);
      high = -1;
    }
  }
  if (high >= 0) bytes.add(high * 16);
  return Uint8List.fromList(bytes);
}

Uint8List _ascii85(Uint8List data) {
  final out = <int>[];
  var i = 0;
  while (i < data.length && _isSpace(data[i])) {
    i++;
  }
  if (_matchesAt(data, i, '<~')) i += 2;
  var value = 0;
  var count = 0;
  void emit(int bytes) {
    var divisor = 16777216;
    for (var k = 0; k < bytes; k++) {
      out.add((value ~/ divisor) % 256);
      divisor ~/= 256;
    }
    _checkSize(out.length);
  }

  for (; i < data.length; i++) {
    final c = data[i];
    if (c == 0x7E) break;
    if (c == 0x7A && count == 0) {
      value = 0;
      emit(4);
      continue;
    }
    if (c < 0x21 || c > 0x75) continue;
    value = value * 85 + (c - 0x21);
    count++;
    if (count == 5) {
      emit(4);
      value = 0;
      count = 0;
    }
  }
  if (count > 1) {
    for (var k = count; k < 5; k++) {
      value = value * 85 + 84;
    }
    emit(count - 1);
  }
  return Uint8List.fromList(out);
}

Uint8List _runLength(Uint8List data) {
  final out = <int>[];
  var i = 0;
  while (i < data.length) {
    final length = data[i++];
    if (length == 128) break;
    if (length < 128) {
      final end = math.min(i + length + 1, data.length);
      out.addAll(Uint8List.sublistView(data, i, end));
      i = end;
    } else {
      if (i >= data.length) break;
      final byte = data[i++];
      for (var k = 0; k < 257 - length; k++) {
        out.add(byte);
      }
    }
    _checkSize(out.length);
  }
  return Uint8List.fromList(out);
}

Uint8List? _lzw(Uint8List data, int earlyChange) {
  final prefix = Int32List(4096);
  final suffix = Uint8List(4096);
  final first = Uint8List(4096);
  for (var i = 0; i < 256; i++) {
    suffix[i] = i;
    first[i] = i;
    prefix[i] = -1;
  }
  final out = <int>[];
  final reversed = <int>[];
  void write(int code) {
    reversed.clear();
    for (var c = code; c >= 0; c = prefix[c]) {
      reversed.add(suffix[c]);
    }
    for (var i = reversed.length - 1; i >= 0; i--) {
      out.add(reversed[i]);
    }
    _checkSize(out.length);
  }

  var next = 258;
  var width = 9;
  var previous = -1;
  var buffer = 0;
  var bits = 0;
  var at = 0;
  while (true) {
    while (bits < width && at < data.length) {
      buffer = ((buffer << 8) | data[at++]) & 0xFFFFFF;
      bits += 8;
    }
    if (bits < width) break;
    final code = (buffer >> (bits - width)) & ((1 << width) - 1);
    bits -= width;
    if (code == 256) {
      next = 258;
      width = 9;
      previous = -1;
      continue;
    }
    if (code == 257) break;
    if (previous < 0) {
      if (code > 255) return null;
      write(code);
      previous = code;
      continue;
    }
    if (code > next || (code == next && next >= 4096)) return null;
    if (next < 4096) {
      prefix[next] = previous;
      first[next] = first[previous];
      suffix[next] = code == next ? first[previous] : first[code];
      next++;
    }
    write(code);
    previous = code;
    if (next + earlyChange >= (1 << width) && width < 12) width++;
  }
  return Uint8List.fromList(out);
}

Uint8List? _unpredict(
  Uint8List data, {
  required int predictor,
  required int colors,
  required int bitsPerComponent,
  required int columns,
}) {
  if (predictor <= 1) return data;
  if (colors < 1 ||
      colors > 32 ||
      columns < 1 ||
      columns > (1 << 20) ||
      !const {1, 2, 4, 8, 16}.contains(bitsPerComponent)) {
    return null;
  }
  final rowBytes = (colors * bitsPerComponent * columns + 7) ~/ 8;
  final pixelBytes = (colors * bitsPerComponent + 7) ~/ 8;
  if (rowBytes > _maxStreamBytes) return null;

  if (predictor == 2) {
    if (bitsPerComponent != 8 && bitsPerComponent != 16) return null;
    final out = Uint8List.fromList(data);
    for (var row = 0; row < out.length; row += rowBytes) {
      final end = math.min(row + rowBytes, out.length);
      if (bitsPerComponent == 8) {
        for (var i = row + colors; i < end; i++) {
          out[i] = (out[i] + out[i - colors]) & 0xFF;
        }
      } else {
        for (var i = row + colors * 2; i + 1 < end; i += 2) {
          final j = i - colors * 2;
          final value =
              (out[i] * 256 + out[i + 1] + out[j] * 256 + out[j + 1]) & 0xFFFF;
          out[i] = value >> 8;
          out[i + 1] = value & 0xFF;
        }
      }
    }
    return out;
  }
  if (predictor < 10) return null;

  final out = <int>[];
  var previous = Uint8List(rowBytes);
  for (var at = 0; at < data.length; at += rowBytes + 1) {
    final type = data[at];
    final length = math.min(rowBytes, data.length - at - 1);
    final row = Uint8List(rowBytes);
    for (var i = 0; i < length; i++) {
      final left = i >= pixelBytes ? row[i - pixelBytes] : 0;
      final up = previous[i];
      final upLeft = i >= pixelBytes ? previous[i - pixelBytes] : 0;
      final int guess;
      switch (type) {
        case 1:
          guess = left;
        case 2:
          guess = up;
        case 3:
          guess = (left + up) >> 1;
        case 4:
          final p = left + up - upLeft;
          final pa = (p - left).abs();
          final pb = (p - up).abs();
          final pc = (p - upLeft).abs();
          guess = pa <= pb && pa <= pc ? left : (pb <= pc ? up : upLeft);
        default:
          guess = 0;
      }
      row[i] = (data[at + 1 + i] + guess) & 0xFF;
    }
    out.addAll(Uint8List.sublistView(row, 0, length));
    previous = row;
  }
  return Uint8List.fromList(out);
}

// ---------------------------------------------------------------------------
// The file: cross-reference table, objects, streams, pages
// ---------------------------------------------------------------------------

/// Where an object is: [kind] 0 is free, 1 is at byte [position], 2 is number
/// [index] inside the object stream numbered [position].
class _XrefEntry {
  const _XrefEntry.free() : kind = 0, position = 0, index = 0;
  const _XrefEntry.at(this.position) : kind = 1, index = 0;
  const _XrefEntry.inStream(this.position, this.index) : kind = 2;

  final int kind;
  final int position;
  final int index;
}

class _ObjectStream {
  const _ObjectStream(this.data, this.first, this.entries);

  final Uint8List data;
  final int first;
  final List<({int number, int offset})> entries;
}

class _PageNode {
  const _PageNode(this.number, this.dict, this.resources);

  final int? number;
  final Map<String, Object?> dict;
  final Map<String, Object?>? resources;
}

class _PdfDocument {
  _PdfDocument(this.bytes);

  final Uint8List bytes;
  final Map<int, _XrefEntry> _xref = {};
  final Map<String, Object?> trailer = {};
  final Map<int, Object?> _cache = {};
  final Set<int> _loading = {};
  final Map<int, _ObjectStream?> _objectStreams = {};
  final Map<Object, _Font> _fonts = {};
  int _decodedTotal = 0;
  int _interpretedTotal = 0;

  // Opening ------------------------------------------------------------------

  void load() {
    final read = _readCrossReference();
    if (read) {
      _checkEncryption();
      if (dictOf(trailer['Root']) != null) return;
    }
    _rebuild();
    if (dictOf(trailer['Root']) == null) _invalid();
  }

  void _checkEncryption() {
    if (trailer['Encrypt'] != null) {
      throw const ImportFailure(LibraryWording.errorProtectedPdf, locked: true);
    }
  }

  /// Follows `startxref` through every section, newest first. False when the
  /// table is missing or any of it points somewhere wrong.
  bool _readCrossReference() {
    try {
      var at = bytes.length - 9;
      while (at >= 0 && !_matchesAt(bytes, at, 'startxref')) {
        at--;
      }
      if (at < 0) return false;
      var next = _Reader(bytes, at + 9).readUnsigned();
      final visited = <int>{};
      while (next != null) {
        if (!visited.add(next) || visited.length > _maxXrefSections) break;
        final section = _readSection(next);
        if (section == null) return false;
        section.entries.forEach((k, v) => _xref.putIfAbsent(k, () => v));
        section.trailer.forEach((k, v) => trailer.putIfAbsent(k, () => v));
        final previous = section.trailer['Prev'];
        next = previous is int ? previous : null;
      }
      if (_xref.isEmpty || trailer['Root'] == null) return false;
      for (final entry in _xref.entries) {
        if (entry.value.kind == 1 &&
            !_isObjectAt(entry.value.position, entry.key)) {
          return false;
        }
      }
      return true;
    } on ImportFailure {
      rethrow;
    } on Object {
      return false;
    }
  }

  bool _isObjectAt(int offset, int number) {
    if (offset < 0 || offset >= bytes.length) return false;
    final reader = _Reader(bytes, offset);
    return reader.readUnsigned() == number &&
        reader.readUnsigned() != null &&
        reader.matchKeyword('obj');
  }

  ({Map<int, _XrefEntry> entries, Map<String, Object?> trailer})? _readSection(
    int offset, {
    bool hybrid = false,
  }) {
    if (offset < 0 || offset >= bytes.length) return null;
    final reader = _Reader(bytes, offset);
    final entries = <int, _XrefEntry>{};
    if (!hybrid && reader.matchKeyword('xref')) {
      var firstSubsection = true;
      while (!reader.matchKeyword('trailer')) {
        final listedStart = reader.readUnsigned();
        final count = reader.readUnsigned();
        if (listedStart == null || count == null || count > _maxXrefEntries) {
          return null;
        }
        var start = listedStart;
        for (var i = 0; i < count; i++) {
          final position = reader.readUnsigned();
          final generation = reader.readUnsigned();
          final kind = reader.readRegular();
          if (position == null || generation == null || kind.isEmpty) {
            return null;
          }
          // Some writers number their first subsection from 1 by mistake.
          if (i == 0 &&
              firstSubsection &&
              start == 1 &&
              kind == 'f' &&
              generation == 65535) {
            start = 0;
          }
          entries[start + i] = kind == 'n' && position > 0
              ? _XrefEntry.at(position)
              : const _XrefEntry.free();
        }
        firstSubsection = false;
        if (entries.length > _maxXrefEntries) return null;
      }
      final dict = reader.readObject();
      if (dict is! Map<String, Object?>) return null;
      final extra = dict['XRefStm'];
      if (extra is int) {
        final stream = _readSection(extra, hybrid: true);
        stream?.entries.forEach((number, entry) {
          final listed = entries[number];
          if (listed == null || listed.kind == 0) entries[number] = entry;
        });
      }
      return (entries: entries, trailer: dict);
    }

    final parsed = _parseObjectAt(offset);
    final stream = parsed?.value;
    if (stream is! _PdfStream || nameOf(stream.dict['Type']) != 'XRef') {
      return null;
    }
    final data = decode(stream);
    final widths = stream.dict['W'];
    final size = stream.dict['Size'];
    if (data == null || widths is! List || widths.length < 3 || size is! int) {
      return null;
    }
    final w = [for (final v in widths.take(3)) v is int ? v : -1];
    if (w.any((v) => v < 0 || v > 8)) return null;
    final rowLength = w[0] + w[1] + w[2];
    if (rowLength == 0) return null;
    final rawIndex = stream.dict['Index'];
    final index = rawIndex is List ? rawIndex : <Object?>[0, size];
    var at = 0;
    int field(int width) {
      var value = 0;
      for (var i = 0; i < width; i++) {
        value = value * 256 + data[at++];
      }
      return value;
    }

    for (var pair = 0; pair + 1 < index.length; pair += 2) {
      final start = index[pair];
      final count = index[pair + 1];
      if (start is! int || count is! int) return null;
      for (var i = 0; i < count && at + rowLength <= data.length; i++) {
        final kind = w[0] == 0 ? 1 : field(w[0]);
        final second = field(w[1]);
        final third = field(w[2]);
        entries[start + i] = switch (kind) {
          1 => _XrefEntry.at(second),
          2 => _XrefEntry.inStream(second, third),
          _ => const _XrefEntry.free(),
        };
        if (entries.length > _maxXrefEntries) return null;
      }
    }
    return (entries: entries, trailer: stream.dict);
  }

  /// Finds every `n g obj` in the file, the last definition of a number
  /// winning, and the newest trailer.
  void _rebuild() {
    _xref.clear();
    trailer.clear();
    _cache.clear();
    _objectStreams.clear();

    final found = <({int number, int offset})>[];
    for (var i = 0; i + 3 <= bytes.length; i++) {
      if (bytes[i] != 0x6F || !_matchesAt(bytes, i, 'obj')) continue;
      if (i + 3 < bytes.length && _isRegular(bytes[i + 3])) continue;
      var k = i - 1;
      bool back(bool Function(int) test) {
        final from = k;
        while (k >= 0 && test(bytes[k])) {
          k--;
        }
        return k != from;
      }

      if (!back(_isSpace) || !back(_isDigit) || !back(_isSpace)) continue;
      final numberEnd = k + 1;
      if (!back(_isDigit) || numberEnd - (k + 1) > 10) continue;
      if (k >= 0 && _isRegular(bytes[k])) continue;
      final number = int.parse(String.fromCharCodes(bytes, k + 1, numberEnd));
      found.add((number: number, offset: k + 1));
      if (found.length > _maxXrefEntries) _invalid();
    }
    for (final object in found) {
      _xref[object.number] = _XrefEntry.at(object.offset);
    }

    final trailers = <({int position, Map<String, Object?> dict})>[];
    var at = _indexOfWord(bytes, 'trailer', 0);
    while (at >= 0) {
      try {
        final dict = _Reader(bytes, at + 7).readObject();
        if (dict is Map<String, Object?>) {
          trailers.add((position: at, dict: dict));
        }
      } on Object {
        // Not a trailer after all.
      }
      at = _indexOfWord(bytes, 'trailer', at + 7);
    }
    final objectStreams = <({int number, int offset})>[];
    for (final object in found) {
      Object? value;
      try {
        value = _parseObjectAt(object.offset)?.value;
      } on Object {
        continue;
      }
      if (value is! _PdfStream) continue;
      final type = value.dict['Type'];
      if (type is! _Name) continue;
      if (type.value == 'XRef' && value.dict['Root'] != null) {
        trailers.add((position: object.offset, dict: value.dict));
      } else if (type.value == 'ObjStm') {
        objectStreams.add(object);
      }
    }
    trailers.sort((a, b) => a.position.compareTo(b.position));
    for (final t in trailers) {
      for (final key in const ['Root', 'Info', 'Encrypt']) {
        final value = t.dict[key];
        if (value != null) trailer[key] = value;
      }
    }
    _checkEncryption();

    final definedAt = {for (final o in found) o.number: o.offset};
    for (final stream in objectStreams) {
      final winner = _xref[stream.number];
      if (winner?.kind != 1 || winner?.position != stream.offset) continue;
      final contents = _objectStream(stream.number);
      if (contents == null) continue;
      for (var i = 0; i < contents.entries.length; i++) {
        final number = contents.entries[i].number;
        if ((definedAt[number] ?? -1) > stream.offset) continue;
        definedAt[number] = stream.offset;
        _xref[number] = _XrefEntry.inStream(stream.number, i);
        _cache.remove(number);
      }
    }
  }

  // Objects ------------------------------------------------------------------

  ({int number, Object? value})? _parseObjectAt(int offset) {
    final reader = _Reader(bytes, offset);
    final number = reader.readUnsigned();
    if (number == null ||
        reader.readUnsigned() == null ||
        !reader.matchKeyword('obj')) {
      return null;
    }
    var value = reader.readObject();
    if (value is _Keyword) value = null;
    if (value is Map<String, Object?> && reader.matchKeyword('stream')) {
      var start = reader.pos;
      if (start < bytes.length && bytes[start] == 0x0D) start++;
      if (start < bytes.length && bytes[start] == 0x0A) start++;
      value = _PdfStream(value, start);
    }
    return (number: number, value: value);
  }

  Object? _load(int number) {
    if (_cache.containsKey(number)) return _cache[number];
    final entry = _xref[number];
    if (entry == null || entry.kind == 0) return null;
    if (!_loading.add(number)) return null;
    try {
      Object? value;
      if (entry.kind == 1) {
        final parsed = _parseObjectAt(entry.position);
        if (parsed != null && parsed.number == number) value = parsed.value;
      } else {
        value = _loadFromStream(entry, number);
      }
      _cache[number] = value;
      return value;
    } finally {
      _loading.remove(number);
    }
  }

  _ObjectStream? _objectStream(int streamNumber) {
    if (_objectStreams.containsKey(streamNumber)) {
      return _objectStreams[streamNumber];
    }
    final stream = _load(streamNumber);
    if (stream is! _PdfStream) return null;
    final data = decode(stream);
    final count = intOf(stream.dict['N']);
    final first = intOf(stream.dict['First']);
    _ObjectStream? result;
    if (data != null &&
        count != null &&
        first != null &&
        count >= 0 &&
        count <= _maxObjectsPerStream &&
        first >= 0 &&
        first <= data.length) {
      final reader = _Reader(data);
      final entries = <({int number, int offset})>[];
      for (var i = 0; i < count; i++) {
        final number = reader.readUnsigned();
        final offset = reader.readUnsigned();
        if (number == null || offset == null) break;
        entries.add((number: number, offset: offset));
      }
      result = _ObjectStream(data, first, entries);
    }
    _objectStreams[streamNumber] = result;
    return result;
  }

  Object? _loadFromStream(_XrefEntry entry, int number) {
    final stream = _objectStream(entry.position);
    if (stream == null) return null;
    final listed =
        entry.index < stream.entries.length &&
            stream.entries[entry.index].number == number
        ? stream.entries[entry.index]
        : stream.entries.where((e) => e.number == number).firstOrNull;
    if (listed == null) return null;
    final at = stream.first + listed.offset;
    if (at < 0 || at >= stream.data.length) return null;
    final value = _Reader(stream.data, at).readObject();
    return value is _Keyword ? null : value;
  }

  Object? resolve(Object? value) {
    var current = value;
    for (var i = 0; current is _Ref; i++) {
      if (i >= _maxRefChain) return null;
      current = _load(current.number);
    }
    return current;
  }

  Map<String, Object?>? dictOf(Object? value) => switch (resolve(value)) {
    final Map<String, Object?> map => map,
    final _PdfStream stream => stream.dict,
    _ => null,
  };

  List<Object?>? arrayOf(Object? value) {
    final resolved = resolve(value);
    return resolved is List<Object?> ? resolved : null;
  }

  String? nameOf(Object? value) {
    final resolved = resolve(value);
    return resolved is _Name ? resolved.value : null;
  }

  int? intOf(Object? value) {
    final resolved = resolve(value);
    return resolved is num && resolved.isFinite ? resolved.toInt() : null;
  }

  double? doubleOf(Object? value) {
    final resolved = resolve(value);
    return resolved is num ? resolved.toDouble() : null;
  }

  // Streams ------------------------------------------------------------------

  Uint8List _rawBytes(_PdfStream stream) {
    final start = math.min(stream.start, bytes.length);
    final length = intOf(stream.dict['Length']);
    if (length != null && length >= 0 && start + length <= bytes.length) {
      var after = start + length;
      while (after < bytes.length && _isSpace(bytes[after])) {
        after++;
      }
      if (_matchesAt(bytes, after, 'endstream')) {
        return Uint8List.sublistView(bytes, start, start + length);
      }
    }
    var end = _indexOfWord(bytes, 'endstream', start);
    if (end < 0) end = bytes.length;
    if (end > start && bytes[end - 1] == 0x0A) end--;
    if (end > start && bytes[end - 1] == 0x0D) end--;
    return Uint8List.sublistView(bytes, start, end);
  }

  /// The decoded bytes of [stream], or null when it is damaged or uses a
  /// filter this reader does not decode (every picture filter).
  Uint8List? decode(_PdfStream stream) {
    final done = stream.decoded;
    if (done != null) return done;
    if (stream.unreadable) return null;

    final rawFilter = resolve(stream.dict['Filter']);
    final filters = rawFilter is List<Object?>
        ? rawFilter
        : (rawFilter == null ? const <Object?>[] : [rawFilter]);
    final rawParms = resolve(stream.dict['DecodeParms'] ?? stream.dict['DP']);

    Uint8List? data = _rawBytes(stream);
    for (var i = 0; i < filters.length && data != null; i++) {
      final parms = rawParms is List<Object?>
          ? (i < rawParms.length ? dictOf(rawParms[i]) : null)
          : dictOf(rawParms);
      int parameter(String key, int fallback) => intOf(parms?[key]) ?? fallback;
      Uint8List? predicted(Uint8List? decoded) => decoded == null
          ? null
          : _unpredict(
              decoded,
              predictor: parameter('Predictor', 1),
              colors: parameter('Colors', 1),
              bitsPerComponent: parameter('BitsPerComponent', 8),
              columns: parameter('Columns', 1),
            );
      data = switch (nameOf(filters[i])) {
        'FlateDecode' || 'Fl' => predicted(_inflate(data)),
        'LZWDecode' ||
        'LZW' => predicted(_lzw(data, parameter('EarlyChange', 1))),
        'ASCIIHexDecode' || 'AHx' => _asciiHex(data),
        'ASCII85Decode' || 'A85' => _ascii85(data),
        'RunLengthDecode' || 'RL' => _runLength(data),
        'Crypt' => data,
        _ => null,
      };
      if (data != null) _checkSize(data.length);
    }
    if (data == null) {
      stream.unreadable = true;
      return null;
    }
    _checkSize(data.length);
    _decodedTotal += data.length;
    if (_decodedTotal > _maxTotalBytes) _invalid();
    return stream.decoded = data;
  }

  void countInterpreted(int length) {
    _interpretedTotal += math.max(length, 64);
    if (_interpretedTotal > _maxInterpretedBytes) _invalid();
  }

  // Pages --------------------------------------------------------------------

  List<_PageNode> pageNodes() {
    final root = dictOf(trailer['Root']);
    final top = root?['Pages'];
    if (dictOf(top) == null) _invalid();
    final out = <_PageNode>[];
    final visited = <int>{};
    void walk(Object? node, Map<String, Object?>? inherited, int depth) {
      if (depth > _maxPageTreeDepth) _invalid();
      if (node is _Ref && !visited.add(node.number)) return;
      final dict = dictOf(node);
      if (dict == null) return;
      final resources = dictOf(dict['Resources']) ?? inherited;
      final type = nameOf(dict['Type']);
      final kids = arrayOf(dict['Kids']);
      if (type == 'Page' || (kids == null && type != 'Pages')) {
        out.add(_PageNode(node is _Ref ? node.number : null, dict, resources));
        if (out.length > _maxPages) _invalid();
        return;
      }
      for (final kid in kids ?? const <Object?>[]) {
        walk(kid, resources, depth + 1);
      }
    }

    walk(top, null, 0);
    return out;
  }

  PdfPage readPage(_PageNode node) {
    final contents = resolve(node.dict['Contents']);
    final parts = contents is List<Object?> ? contents : [contents];
    final joined = BytesBuilder(copy: false);
    var failed = false;
    for (final part in parts) {
      final stream = resolve(part);
      if (stream is! _PdfStream) continue;
      final data = decode(stream);
      if (data == null) {
        failed = true;
        continue;
      }
      joined
        ..add(data)
        ..addByte(0x0A);
      if (joined.length > _maxTotalBytes) _invalid();
    }
    final interpreter = _Interpreter(this);
    interpreter.run(joined.takeBytes(), node.resources, _GraphicsState(), 0);
    return PdfPage._(
      interpreter.collector.finish(),
      drawsImage: interpreter.drawsImage,
      damaged: failed || interpreter.damaged,
    );
  }

  _Font font(Object? reference) {
    final dict = dictOf(reference);
    if (dict == null) return _Font.fallback;
    final Object key = reference is _Ref ? reference.number : dict;
    return _fonts.putIfAbsent(key, () => _buildFont(this, dict));
  }
}

// ---------------------------------------------------------------------------
// Fonts
// ---------------------------------------------------------------------------

/// Single-byte and multi-byte code ranges of a CMap.
class _CodeRange {
  const _CodeRange(this.length, this.low, this.high);
  final int length;
  final int low;
  final int high;
}

class _CMap {
  final Map<int, String> unicode = {};
  final List<_CodeRange> codeSpace = [];
}

int _codeOf(Uint8List bytes, [int start = 0, int? length]) {
  var value = 0;
  final end = math.min(bytes.length, start + (length ?? bytes.length));
  for (var i = start; i < end; i++) {
    value = value * 256 + bytes[i];
  }
  return value;
}

List<int> _utf16Units(Uint8List bytes) {
  if (bytes.length == 1) return [bytes[0]];
  return [
    for (var i = 0; i + 1 < bytes.length; i += 2) bytes[i] * 256 + bytes[i + 1],
  ];
}

_CMap _parseCMap(Uint8List data) {
  final map = _CMap();
  final reader = _Reader(data, 0, false);
  final operands = <Object?>[];

  String? target(Object? value) {
    if (value is _Str) return String.fromCharCodes(_utf16Units(value.bytes));
    if (value is _Name) return glyphText(value.value);
    return null;
  }

  void put(int code, String? text) {
    if (text != null && map.unicode.length < _maxMapEntries) {
      map.unicode[code] = text;
    }
  }

  while (true) {
    final value = reader.readObject();
    if (identical(value, _Keyword.end)) break;
    if (value is! _Keyword) {
      if (operands.length < _maxMapEntries) operands.add(value);
      continue;
    }
    switch (value.value) {
      case 'endcodespacerange':
        for (var i = 0; i + 1 < operands.length; i += 2) {
          final low = operands[i];
          final high = operands[i + 1];
          if (low is _Str &&
              high is _Str &&
              low.bytes.isNotEmpty &&
              low.bytes.length <= 4 &&
              map.codeSpace.length < 256) {
            map.codeSpace.add(
              _CodeRange(
                low.bytes.length,
                _codeOf(low.bytes),
                _codeOf(high.bytes),
              ),
            );
          }
        }
      case 'endbfchar':
        for (var i = 0; i + 1 < operands.length; i += 2) {
          final source = operands[i];
          if (source is _Str) {
            put(_codeOf(source.bytes), target(operands[i + 1]));
          }
        }
      case 'endbfrange':
        for (var i = 0; i + 2 < operands.length; i += 3) {
          final low = operands[i];
          final high = operands[i + 1];
          final destination = operands[i + 2];
          if (low is! _Str || high is! _Str) continue;
          final first = _codeOf(low.bytes);
          final count = math.min(_codeOf(high.bytes) - first + 1, 65536);
          if (destination is List<Object?>) {
            for (var k = 0; k < count && k < destination.length; k++) {
              put(first + k, target(destination[k]));
            }
          } else if (destination is _Str) {
            final units = _utf16Units(destination.bytes);
            if (units.isEmpty) continue;
            final last = units.last;
            for (var k = 0; k < count; k++) {
              if (map.unicode.length >= _maxMapEntries) break;
              units[units.length - 1] = (last + k) & 0xFFFF;
              put(first + k, String.fromCharCodes(units));
            }
          }
        }
    }
    operands.clear();
  }
  return map;
}

class _Font {
  _Font({
    required this.composite,
    this.toUnicode,
    this.table = const [],
    this.widths = const {},
    this.widthRanges = const [],
    this.codeSpace = const [],
    this.defaultWidth = 500,
    this.widthScale = 1,
  });

  /// What a text operator uses when its font is missing.
  static final _Font fallback = _Font(
    composite: false,
    table: standardEncoding,
  );

  /// Type0: codes are more than one byte.
  final bool composite;
  final Map<int, String>? toUnicode;

  /// A simple font's text for each of the 256 codes.
  final List<String?> table;
  final Map<int, double> widths;
  final List<({int first, int last, double width})> widthRanges;

  /// How a composite font's bytes split into codes; two bytes when empty.
  final List<_CodeRange> codeSpace;
  final double defaultWidth;
  final double widthScale;

  double _width(int code) {
    final listed = widths[code];
    if (listed != null) return listed * widthScale;
    for (final range in widthRanges) {
      if (code >= range.first && code <= range.last) {
        return range.width * widthScale;
      }
    }
    return defaultWidth;
  }

  int _codeLength(Uint8List bytes, int at) {
    var value = 0;
    for (var length = 1; length <= 4 && at + length <= bytes.length; length++) {
      value = value * 256 + bytes[at + length - 1];
      for (final range in codeSpace) {
        if (range.length == length &&
            value >= range.low &&
            value <= range.high) {
          return length;
        }
      }
    }
    return 2;
  }

  /// Calls [emit] for each glyph of a shown string: its text (null when it
  /// cannot be mapped), its width in thousandths, and whether word spacing
  /// applies to it.
  void glyphs(
    Uint8List bytes,
    void Function(String? text, double width, bool wordSpace) emit,
  ) {
    if (!composite) {
      for (final code in bytes) {
        emit(
          toUnicode?[code] ?? table.elementAtOrNull(code),
          _width(code),
          code == 32,
        );
      }
      return;
    }
    var at = 0;
    while (at < bytes.length) {
      final length = codeSpace.isEmpty ? 2 : _codeLength(bytes, at);
      final code = _codeOf(bytes, at, length);
      at += length;
      emit(toUnicode?[code], _width(code), length == 1 && code == 32);
    }
  }
}

List<String?>? _namedEncoding(String? name) => switch (name) {
  'WinAnsiEncoding' => winAnsiEncoding,
  'MacRomanEncoding' => macRomanEncoding,
  'StandardEncoding' => standardEncoding,
  _ => null,
};

_Font _buildFont(_PdfDocument doc, Map<String, Object?> dict) {
  final subtype = doc.nameOf(dict['Subtype']);
  final unicodeStream = doc.resolve(dict['ToUnicode']);
  final unicodeData = unicodeStream is _PdfStream
      ? doc.decode(unicodeStream)
      : null;
  final cmap = unicodeData == null ? null : _parseCMap(unicodeData);
  final toUnicode = cmap == null || cmap.unicode.isEmpty ? null : cmap.unicode;
  final encoding = doc.resolve(dict['Encoding']);

  if (subtype == 'Type0') {
    var codeSpace = const <_CodeRange>[];
    if (encoding is _PdfStream) {
      final data = doc.decode(encoding);
      if (data != null) codeSpace = _parseCMap(data).codeSpace;
    } else if (encoding is! _Name || !encoding.value.startsWith('Identity')) {
      codeSpace = cmap?.codeSpace ?? const [];
    }
    final descendants = doc.arrayOf(dict['DescendantFonts']);
    final descendant = descendants == null || descendants.isEmpty
        ? null
        : doc.dictOf(descendants.first);
    final widths = <int, double>{};
    final ranges = <({int first, int last, double width})>[];
    final listed = doc.arrayOf(descendant?['W']) ?? const <Object?>[];
    var i = 0;
    while (i + 1 < listed.length && widths.length < _maxMapEntries) {
      final first = doc.intOf(listed[i]);
      final second = doc.resolve(listed[i + 1]);
      if (second is List<Object?>) {
        for (var k = 0; k < second.length; k++) {
          final width = doc.doubleOf(second[k]);
          if (first != null && width != null) widths[first + k] = width;
        }
        i += 2;
      } else {
        final last = doc.intOf(second);
        final width = i + 2 < listed.length
            ? doc.doubleOf(listed[i + 2])
            : null;
        if (first != null && last != null && width != null) {
          ranges.add((first: first, last: last, width: width));
        }
        i += 3;
      }
    }
    return _Font(
      composite: true,
      toUnicode: toUnicode,
      codeSpace: codeSpace,
      widths: widths,
      widthRanges: ranges,
      defaultWidth: doc.doubleOf(descendant?['DW']) ?? 1000,
    );
  }

  final baseFont = (doc.nameOf(dict['BaseFont']) ?? '').split('+').last;
  final pictorial = baseFont == 'Symbol' || baseFont == 'ZapfDingbats';
  var table = pictorial
      ? const <String?>[]
      : (subtype == 'TrueType' ? winAnsiEncoding : standardEncoding);
  if (encoding is _Name) {
    table = _namedEncoding(encoding.value) ?? table;
  } else if (encoding is Map<String, Object?>) {
    final base =
        _namedEncoding(doc.nameOf(encoding['BaseEncoding'])) ??
        (pictorial ? const <String?>[] : standardEncoding);
    final changed = List<String?>.generate(256, base.elementAtOrNull);
    var code = 0;
    for (final item
        in doc.arrayOf(encoding['Differences']) ?? const <Object?>[]) {
      final value = doc.resolve(item);
      if (value is int) {
        code = value;
      } else if (value is _Name) {
        if (code >= 0 && code < 256) changed[code] = glyphText(value.value);
        code++;
      }
    }
    table = changed;
  }

  final widths = <int, double>{};
  final firstChar = doc.intOf(dict['FirstChar']) ?? 0;
  final listed = doc.arrayOf(dict['Widths']) ?? const <Object?>[];
  for (var i = 0; i < listed.length && i < 256; i++) {
    final width = doc.doubleOf(listed[i]);
    if (width != null) widths[firstChar + i] = width;
  }
  // A Type3 font measures its glyphs in its own units.
  var scale = 1.0;
  if (subtype == 'Type3') {
    final matrix = doc.arrayOf(dict['FontMatrix']);
    final across = matrix == null || matrix.isEmpty
        ? null
        : doc.doubleOf(matrix.first);
    if (across != null) scale = across.abs() * 1000;
  }
  return _Font(
    composite: false,
    toUnicode: toUnicode,
    table: table,
    widths: widths,
    widthScale: scale,
  );
}

// ---------------------------------------------------------------------------
// Content streams
// ---------------------------------------------------------------------------

class _Matrix {
  const _Matrix(this.a, this.b, this.c, this.d, this.e, this.f);

  static const _Matrix identity = _Matrix(1, 0, 0, 1, 0, 0);

  final double a;
  final double b;
  final double c;
  final double d;
  final double e;
  final double f;

  _Matrix operator *(_Matrix m) => _Matrix(
    a * m.a + b * m.c,
    a * m.b + b * m.d,
    c * m.a + d * m.c,
    c * m.b + d * m.d,
    e * m.a + f * m.c + m.e,
    e * m.b + f * m.d + m.f,
  );

  _Matrix moved(double x, double y) => _Matrix(1, 0, 0, 1, x, y) * this;
}

class _GraphicsState {
  _Matrix ctm = _Matrix.identity;
  _Font? font;
  double size = 0;
  double charSpace = 0;
  double wordSpace = 0;
  double horizontal = 1;
  double leading = 0;
  double rise = 0;

  _GraphicsState copy() => _GraphicsState()
    ..ctm = ctm
    ..font = font
    ..size = size
    ..charSpace = charSpace
    ..wordSpace = wordSpace
    ..horizontal = horizontal
    ..leading = leading
    ..rise = rise;
}

/// A line of text as the page drew it: [y] is its baseline (higher is up),
/// [startX] and [endX] where it begins and ends along the baseline.
class _Line {
  _Line(this.text, this.y, this.startX, this.endX);

  final String text;
  final double y;
  final double startX;
  final double endX;
}

final RegExp _spacesRe = RegExp(r'[\s ]+');
final RegExp _controlRe = RegExp(
  r'[\u0000-\u0008\u000E-\u001F\u007F-\u0084\u0086-\u009F�]',
);

String _cleanLine(String raw) {
  var text = expandLigatures(raw).replaceAll(_controlRe, '').trim();
  // A soft hyphen shows only where it breaks a line.
  if (text.endsWith('­')) {
    text = '${text.substring(0, text.length - 1)}-';
  }
  return text.replaceAll('­', '').replaceAll(_spacesRe, ' ').trim();
}

/// Puts shown strings together into lines, in the order the page draws them.
class _TextCollector {
  final List<_Line> _lines = [];
  final StringBuffer _text = StringBuffer();
  bool _open = false;
  bool _endsWithSpace = false;
  double _y = 0;
  double _size = 0;
  double _startX = 0;
  double _endX = 0;

  /// A wide gap inside a `TJ` array asks for a space before the next string.
  bool spaceBefore = false;

  void add(String text, double x0, double x1, double y, double size) {
    if (_open && (y - _y).abs() < 0.5 * math.max(size, _size)) {
      if ((spaceBefore || x0 - _endX > 0.15 * size) &&
          !_endsWithSpace &&
          !text.startsWith(_spacesRe)) {
        _text.write(' ');
      }
      _startX = math.min(_startX, x0);
    } else {
      _close();
      _open = true;
      _startX = x0;
    }
    _text.write(text);
    _endsWithSpace = text.endsWith(' ') || text.endsWith(' ');
    _y = y;
    _size = size;
    _endX = x1;
    spaceBefore = false;
  }

  void _close() {
    if (!_open) return;
    final cleaned = _cleanLine(_text.toString());
    if (cleaned.isNotEmpty) {
      _lines.add(_Line(cleaned, _y, _startX, _endX));
    }
    _text.clear();
    _open = false;
    _endsWithSpace = false;
  }

  List<_Line> finish() {
    _close();
    return _lines;
  }
}

class _Interpreter {
  _Interpreter(this.doc);

  final _PdfDocument doc;
  final _TextCollector collector = _TextCollector();
  bool drawsImage = false;
  bool damaged = false;

  void run(
    Uint8List content,
    Map<String, Object?>? resources,
    _GraphicsState initial,
    int depth,
  ) {
    doc.countInterpreted(content.length);
    final reader = _Reader(content, 0, false);
    final saved = <_GraphicsState>[];
    final operands = <Object?>[];
    var state = initial;
    var textMatrix = _Matrix.identity;
    var lineMatrix = _Matrix.identity;

    /// The last [count] operands as numbers, or null when they are not there.
    List<double>? numbers(int count) {
      if (operands.length < count) return null;
      final out = <double>[];
      for (final value in operands.sublist(operands.length - count)) {
        if (value is! num) return null;
        out.add(value.toDouble());
      }
      return out;
    }

    double? number() => numbers(1)?.first;

    void nextLine(double x, double y) {
      lineMatrix = lineMatrix.moved(x, y);
      textMatrix = lineMatrix;
    }

    void show(Object? value) {
      if (value is! _Str) return;
      final buffer = StringBuffer();
      var advance = 0.0;
      (state.font ?? _Font.fallback).glyphs(value.bytes, (text, width, space) {
        advance +=
            (width / 1000 * state.size +
                state.charSpace +
                (space ? state.wordSpace : 0)) *
            state.horizontal;
        if (text != null) buffer.write(text);
      });
      final before = textMatrix * state.ctm;
      textMatrix = textMatrix.moved(advance, 0);
      final after = textMatrix * state.ctm;
      if (buffer.isEmpty) return;

      // Positions are measured along and across the text's own direction, so
      // turned pages read like upright ones.
      var ux = before.a;
      var uy = before.b;
      final length = math.sqrt(ux * ux + uy * uy);
      if (length > 0) {
        ux /= length;
        uy /= length;
      } else {
        ux = 1;
        uy = 0;
      }
      final x0 = before.c * state.rise + before.e;
      final y0 = before.d * state.rise + before.f;
      final x1 = after.c * state.rise + after.e;
      final y1 = after.d * state.rise + after.f;
      var size =
          state.size.abs() *
          math.sqrt(before.c * before.c + before.d * before.d);
      if (!(size > 0)) size = 1;
      collector.add(
        buffer.toString(),
        x0 * ux + y0 * uy,
        x1 * ux + y1 * uy,
        y0 * ux - x0 * uy,
        size,
      );
    }

    while (true) {
      final value = reader.readObject();
      if (identical(value, _Keyword.end)) break;
      if (value is! _Keyword) {
        if (operands.length >= 100) operands.clear();
        operands.add(value);
        continue;
      }
      switch (value.value) {
        case 'q':
          if (saved.length < 512) saved.add(state.copy());
        case 'Q':
          if (saved.isNotEmpty) state = saved.removeLast();
        case 'cm':
          final m = numbers(6);
          if (m != null) {
            state.ctm = _Matrix(m[0], m[1], m[2], m[3], m[4], m[5]) * state.ctm;
          }
        case 'BT':
          textMatrix = _Matrix.identity;
          lineMatrix = _Matrix.identity;
        case 'Tf':
          if (operands.length >= 2) {
            final name = operands[operands.length - 2];
            final size = number();
            if (name is _Name && size != null) {
              final fonts = doc.dictOf(resources?['Font']);
              state
                ..font = doc.font(fonts?[name.value])
                ..size = size;
            }
          }
        case 'Tm':
          final m = numbers(6);
          if (m != null) {
            lineMatrix = _Matrix(m[0], m[1], m[2], m[3], m[4], m[5]);
            textMatrix = lineMatrix;
          }
        case 'Td':
          final m = numbers(2);
          if (m != null) nextLine(m[0], m[1]);
        case 'TD':
          final m = numbers(2);
          if (m != null) {
            state.leading = -m[1];
            nextLine(m[0], m[1]);
          }
        case 'T*':
          nextLine(0, -state.leading);
        case 'TL':
          state.leading = number() ?? state.leading;
        case 'Tc':
          state.charSpace = number() ?? state.charSpace;
        case 'Tw':
          state.wordSpace = number() ?? state.wordSpace;
        case 'Tz':
          final scale = number();
          if (scale != null) state.horizontal = scale / 100;
        case 'Ts':
          state.rise = number() ?? state.rise;
        case 'Tj':
          show(operands.lastOrNull);
        case "'":
          nextLine(0, -state.leading);
          show(operands.lastOrNull);
        case '"':
          if (operands.length >= 3) {
            final wordSpace = operands[operands.length - 3];
            final charSpace = operands[operands.length - 2];
            if (wordSpace is num && charSpace is num) {
              state
                ..wordSpace = wordSpace.toDouble()
                ..charSpace = charSpace.toDouble();
              nextLine(0, -state.leading);
              show(operands.last);
            }
          }
        case 'TJ':
          final parts = operands.lastOrNull;
          if (parts is List<Object?>) {
            for (final part in parts) {
              if (part is num) {
                textMatrix = textMatrix.moved(
                  -part / 1000 * state.size * state.horizontal,
                  0,
                );
                if (part <= -200) collector.spaceBefore = true;
              } else {
                show(part);
              }
            }
          }
        case 'Do':
          final name = operands.lastOrNull;
          if (name is _Name) _draw(name.value, resources, state, depth);
        case 'BI':
          _skipInlineImage(reader);
          drawsImage = true;
      }
      operands.clear();
    }
  }

  void _draw(
    String name,
    Map<String, Object?>? resources,
    _GraphicsState state,
    int depth,
  ) {
    final objects = doc.dictOf(resources?['XObject']);
    final stream = doc.resolve(objects?[name]);
    if (stream is! _PdfStream) return;
    final subtype = doc.nameOf(stream.dict['Subtype']);
    if (subtype == 'Image') {
      drawsImage = true;
      return;
    }
    if (subtype != 'Form') return;
    if (depth >= _maxFormDepth) _invalid();
    final content = doc.decode(stream);
    if (content == null) {
      damaged = true;
      return;
    }
    final inner = state.copy();
    final matrix = doc.arrayOf(stream.dict['Matrix']);
    if (matrix != null && matrix.length >= 6) {
      final m = [for (final v in matrix) doc.doubleOf(v) ?? 0];
      inner.ctm = _Matrix(m[0], m[1], m[2], m[3], m[4], m[5]) * state.ctm;
    }
    run(
      content,
      doc.dictOf(stream.dict['Resources']) ?? resources,
      inner,
      depth + 1,
    );
  }

  /// Moves [reader] past `BI … ID … EI`: the picture's bytes are not words.
  void _skipInlineImage(_Reader reader) {
    final parameters = <String, Object?>{};
    while (true) {
      final value = reader.readObject();
      if (identical(value, _Keyword.end)) return;
      if (value is _Keyword) {
        if (value.value == 'ID') break;
        continue;
      }
      if (value is _Name) parameters[value.value] = reader.readObject();
    }
    final data = reader.data;
    if (!reader.atEnd && _isSpace(data[reader.pos])) {
      final wasReturn = data[reader.pos] == 0x0D;
      reader.pos++;
      if (wasReturn && !reader.atEnd && data[reader.pos] == 0x0A) reader.pos++;
    }

    // An unfiltered picture's length follows from its size.
    Object? either(String long, String short) =>
        parameters[long] ?? parameters[short];
    if (either('Filter', 'F') == null) {
      final width = either('Width', 'W');
      final height = either('Height', 'H');
      final mask = either('ImageMask', 'IM') == true;
      final bits = mask ? 1 : either('BitsPerComponent', 'BPC');
      final space = either('ColorSpace', 'CS');
      final colors = mask
          ? 1
          : switch (space is _Name ? space.value : null) {
              'DeviceGray' || 'G' => 1,
              'DeviceRGB' || 'RGB' => 3,
              'DeviceCMYK' || 'CMYK' => 4,
              _ => null,
            };
      if (width is int && height is int && bits is int && colors != null) {
        final length = (width * colors * bits + 7) ~/ 8 * height;
        if (length >= 0 && reader.pos + length <= data.length) {
          final after = _Reader(data, reader.pos + length, false);
          if (after.matchKeyword('EI')) {
            reader.pos = after.pos;
            return;
          }
        }
      }
    }

    bool readsAsContent(int from) {
      for (var i = from; i < from + 6 && i < data.length; i++) {
        final c = data[i];
        if (!_isSpace(c) && (c < 0x20 || c > 0x7E)) return false;
      }
      return true;
    }

    for (var i = reader.pos; i + 1 < data.length; i++) {
      if (data[i] == 0x45 &&
          data[i + 1] == 0x49 &&
          (i == reader.pos || _isSpace(data[i - 1])) &&
          (i + 2 >= data.length || !_isRegular(data[i + 2])) &&
          readsAsContent(i + 2)) {
        reader.pos = i + 2;
        return;
      }
    }
    reader.pos = data.length;
  }
}

// ---------------------------------------------------------------------------
// Title, author and outline
// ---------------------------------------------------------------------------

/// A text string of the file's own metadata.
String? _textString(Object? value) {
  if (value is! _Str) return null;
  final b = value.bytes;
  final String raw;
  if (b.length >= 2 && b[0] == 0xFE && b[1] == 0xFF) {
    raw = String.fromCharCodes(_utf16Units(Uint8List.sublistView(b, 2)));
  } else if (b.length >= 3 && b[0] == 0xEF && b[1] == 0xBB && b[2] == 0xBF) {
    raw = utf8.decode(Uint8List.sublistView(b, 3), allowMalformed: true);
  } else {
    raw = String.fromCharCodes([for (final c in b) pdfDocCodePoint(c)]);
  }
  final cleaned = expandLigatures(raw)
      .replaceAll(_spacesRe, ' ')
      .replaceAll(_controlRe, '')
      .trim();
  return cleaned.isEmpty ? null : cleaned;
}

final RegExp _wordPrefixRe = RegExp(
  r'^Microsoft Word - ',
  caseSensitive: false,
);
final RegExp _titleExtensionRe = RegExp(
  r'\.(?:docx?|pdf|odt|txt)$',
  caseSensitive: false,
);

({String title, String? author}) _metadata(_PdfDocument doc, String fileName) {
  final info = doc.dictOf(doc.trailer['Info']);
  var title = _textString(doc.resolve(info?['Title'])) ?? '';
  title = title
      .replaceFirst(_wordPrefixRe, '')
      .replaceFirst(_titleExtensionRe, '')
      .trim();
  return (
    title: title.isEmpty ? deriveBookTitleFromFileName(fileName) : title,
    author: _textString(doc.resolve(info?['Author'])),
  );
}

/// The outline's top-level entries that lead to a page of this file.
List<({String title, int page})> _outline(
  _PdfDocument doc,
  List<_PageNode> pages,
) {
  final root = doc.dictOf(doc.trailer['Root']);
  final pageByObject = <int, int>{
    for (var i = 0; i < pages.length; i++)
      if (pages[i].number != null) pages[i].number!: i,
  };

  Map<String, Object?>? named;
  Map<String, Object?> namedDestinations() {
    final known = named;
    if (known != null) return known;
    final out = <String, Object?>{...?doc.dictOf(root?['Dests'])};
    final visited = <int>{};
    void walk(Object? node, int depth) {
      if (depth > _maxNameTreeDepth) _invalid();
      if (node is _Ref && !visited.add(node.number)) return;
      final dict = doc.dictOf(node);
      if (dict == null) return;
      final names = doc.arrayOf(dict['Names']) ?? const <Object?>[];
      for (var i = 0; i + 1 < names.length; i += 2) {
        final key = _textString(doc.resolve(names[i]));
        if (key != null && out.length < _maxMapEntries) {
          out.putIfAbsent(key, () => names[i + 1]);
        }
      }
      for (final kid in doc.arrayOf(dict['Kids']) ?? const <Object?>[]) {
        walk(kid, depth + 1);
      }
    }

    walk(doc.dictOf(root?['Names'])?['Dests'], 0);
    return named = out;
  }

  int? pageOf(Object? destination, int depth) {
    if (depth > 4) return null;
    final value = doc.resolve(destination);
    if (value is List<Object?> && value.isNotEmpty) {
      final first = value.first;
      if (first is _Ref) return pageByObject[first.number];
      if (first is int && first >= 0 && first < pages.length) return first;
      return null;
    }
    if (value is Map<String, Object?>) return pageOf(value['D'], depth + 1);
    final name = value is _Name ? value.value : _textString(value);
    if (name == null) return null;
    return pageOf(namedDestinations()[name], depth + 1);
  }

  final out = <({String title, int page})>[];
  final visited = <int>{};
  var item = doc.dictOf(root?['Outlines'])?['First'];
  for (var i = 0; item != null && i < _maxOutlineItems; i++) {
    if (item is _Ref && !visited.add(item.number)) break;
    final dict = doc.dictOf(item);
    if (dict == null) break;
    var destination = dict['Dest'];
    if (destination == null) {
      final action = doc.dictOf(dict['A']);
      if (doc.nameOf(action?['S']) == 'GoTo') destination = action?['D'];
    }
    final title = _textString(doc.resolve(dict['Title']));
    final page = pageOf(destination, 0);
    if (title != null && page != null) out.add((title: title, page: page));
    item = dict['Next'];
  }
  return out;
}

// ---------------------------------------------------------------------------
// Lines into paragraphs and chapters
// ---------------------------------------------------------------------------

final RegExp _pageNumberRe = RegExp(
  r'^(?:(?:page|p[aá]gina)\s*)?[-–—]?\s*'
  r'(?:\d{1,6}|(?=[ivxl])(?:xl|l?x{0,3})(?:ix|iv|v?i{0,3}))'
  r'\s*[-–—]?$',
  caseSensitive: false,
);
final RegExp _sentenceEndRe = RegExp(r'[.!?:»"”…]$');
final RegExp _brokenWordRe = RegExp(r'\p{L}[-‐]$', unicode: true);
final RegExp _lowerStartRe = RegExp(r'^\p{Ll}', unicode: true);
final RegExp _letterRe = RegExp(r'\p{L}', unicode: true);

/// Two pieces of one paragraph, closing up a word broken with a hyphen.
String _join(String first, String second) {
  if (_brokenWordRe.hasMatch(first) && _lowerStartRe.hasMatch(second)) {
    return '${first.substring(0, first.length - 1)}$second';
  }
  return '$first $second';
}

List<String> _paragraphs(List<_Line> lines) {
  if (lines.isEmpty) return const [];
  final gaps = [
    for (var i = 1; i < lines.length; i++)
      if (lines[i - 1].y - lines[i].y > 0) lines[i - 1].y - lines[i].y,
  ]..sort();
  final median = gaps.isEmpty ? 0.0 : gaps[(gaps.length - 1) ~/ 2];
  var left = lines.first.startX;
  var right = lines.first.endX;
  for (final line in lines) {
    left = math.min(left, line.startX);
    right = math.max(right, line.endX);
  }

  final out = <String>[];
  var current = lines.first.text;
  for (var i = 1; i < lines.length; i++) {
    final previous = lines[i - 1];
    final line = lines[i];
    final apart = median > 0 && (previous.y - line.y).abs() > 1.4 * median;
    final endedShort =
        previous.endX - left < 0.75 * (right - left) &&
        _sentenceEndRe.hasMatch(previous.text);
    if (apart || endedShort) {
      out.add(current);
      current = line.text;
    } else {
      current = _join(current, line.text);
    }
  }
  out.add(current);
  return out;
}

/// Each page's lines without page numbers, and without a running header or
/// footer when the file has four pages or more.
List<List<_Line>> _bodyLines(List<PdfPage> pages) {
  final out = [
    for (final page in pages)
      page.hasLetters
          ? [
              for (final line in page._lines)
                if (!_pageNumberRe.hasMatch(line.text)) line,
            ]
          : <_Line>[],
  ];
  if (pages.length < 4) return out;
  Set<String> repeated(Iterable<String> edges) {
    final counts = <String, int>{};
    for (final text in edges) {
      counts[text] = (counts[text] ?? 0) + 1;
    }
    return {
      for (final entry in counts.entries)
        if (entry.value * 2 >= pages.length) entry.key,
    };
  }

  final headers = repeated([
    for (final lines in out)
      if (lines.isNotEmpty) lines.first.text,
  ]);
  final footers = repeated([
    for (final lines in out)
      if (lines.isNotEmpty) lines.last.text,
  ]);
  for (final lines in out) {
    if (lines.isNotEmpty && footers.contains(lines.last.text)) {
      lines.removeLast();
    }
    if (lines.isNotEmpty && headers.contains(lines.first.text)) {
      lines.removeAt(0);
    }
  }
  return out;
}

/// The paragraphs of pages [from] to [to] (not included), a paragraph that
/// runs on to the next page staying whole.
List<String> _joinPages(List<List<String>> pages, int from, int to) {
  final out = <String>[];
  var previousPage = -2;
  for (var i = from; i < to; i++) {
    final paragraphs = pages[i];
    if (paragraphs.isEmpty) continue;
    var start = 0;
    if (out.isNotEmpty &&
        previousPage == i - 1 &&
        !_sentenceEndRe.hasMatch(out.last) &&
        _lowerStartRe.hasMatch(paragraphs.first)) {
      out.last = _join(out.last, paragraphs.first);
      start = 1;
    }
    out.addAll(paragraphs.skip(start));
    previousPage = i;
  }
  return out;
}

// ---------------------------------------------------------------------------
// The reader's steps
// ---------------------------------------------------------------------------

/// An opened PDF: its header, cross-reference table and protection checked.
class OpenedPdf {
  OpenedPdf._(this._doc, {required this.fileName, required this.byteSize});

  final String fileName;
  final int byteSize;
  final _PdfDocument _doc;
}

/// What was read off one page.
class PdfPage {
  PdfPage._(this._lines, {required this.drawsImage, required this.damaged});

  final List<_Line> _lines;

  /// The page draws a picture.
  final bool drawsImage;

  /// Part of the page could not be decoded.
  final bool damaged;

  late final bool hasLetters = _lines.any((l) => _letterRe.hasMatch(l.text));

  /// A picture with no words: a scanned page.
  bool get isScanned => !hasLetters && drawsImage;
}

/// Every page of an opened PDF.
class PdfExtraction {
  PdfExtraction._(this.pages, this._nodes);

  final List<PdfPage> pages;
  final List<_PageNode> _nodes;

  /// The 0-based indexes of the scanned pages.
  List<int> get scannedPageIndexes => [
    for (var i = 0; i < pages.length; i++)
      if (pages[i].isScanned) i,
  ];

  bool get hasTextPages => pages.any((p) => p.hasLetters);
}

/// Step 1 of PDF import: finds the header and the cross-reference table, and
/// refuses a protected file.
OpenedPdf openPdfDocument(PickedImportFile file) {
  final bytes = file.bytes;
  final head = Uint8List.sublistView(bytes, 0, math.min(bytes.length, 1024));
  if (_indexOfWord(head, '%PDF-', 0) < 0) _invalid();
  return _guard(() {
    final doc = _PdfDocument(bytes)..load();
    return OpenedPdf._(doc, fileName: file.name, byteSize: file.byteSize);
  });
}

/// Step 2 of PDF import: reads the words of each page, letting the screen draw
/// between pages.
Future<PdfExtraction> extractPdfPages(
  OpenedPdf opened, {
  required Future<void> Function() stepYield,
  void Function(int done, int total)? onPageProgress,
}) async {
  final doc = opened._doc;
  final nodes = _guard(doc.pageNodes);
  final pages = <PdfPage>[];
  for (var i = 0; i < nodes.length; i++) {
    pages.add(_guard(() => doc.readPage(nodes[i])));
    onPageProgress?.call(i + 1, nodes.length);
    await stepYield();
  }
  return PdfExtraction._(pages, nodes);
}

/// Puts the book together. [scannedText] holds the text read off scanned
/// pages, by 0-based page index, a blank line between blocks.
ParsedBook buildPdfBook(
  OpenedPdf opened,
  PdfExtraction extraction,
  Language language, {
  Map<int, String> scannedText = const {},
  int skippedScannedPages = 0,
}) => _guard(() {
  final doc = opened._doc;
  final lines = _bodyLines(extraction.pages);
  final byPage = [
    for (var i = 0; i < lines.length; i++)
      scannedText.containsKey(i)
          ? parsePlainTextParagraphs(scannedText[i]!)
          : _paragraphs(lines[i]),
  ];
  final all = _joinPages(byPage, 0, byPage.length);
  if (all.isEmpty) {
    if (extraction.pages.any((p) => p.damaged)) _invalid();
    throw const ImportFailure(LibraryWording.errorEmptyText);
  }
  final meta = _metadata(doc, opened.fileName);

  // Chapters come from the file's own outline only.
  final listed = _outline(doc, extraction._nodes);
  final indexed = [
    for (var i = 0; i < listed.length; i++) (order: i, item: listed[i]),
  ];
  indexed.sort((a, b) {
    final byPageIndex = a.item.page.compareTo(b.item.page);
    return byPageIndex != 0 ? byPageIndex : a.order.compareTo(b.order);
  });
  // Of two entries on one page, the later one has the page.
  final starts = <({String title, int page})>[];
  for (final entry in indexed) {
    if (starts.isNotEmpty && starts.last.page == entry.item.page) {
      starts.removeLast();
    }
    starts.add(entry.item);
  }

  List<ReadingChapter>? chapters;
  if (starts.length >= 2) {
    final built = <ReadingChapter>[];
    for (var i = 0; i < starts.length; i++) {
      final end = i + 1 < starts.length ? starts[i + 1].page : byPage.length;
      final paragraphs = _joinPages(byPage, starts[i].page, end);
      if (paragraphs.isEmpty) continue;
      built.add(
        ReadingChapter(
          label: null,
          title: starts[i].title,
          paragraphs: paragraphs,
        ),
      );
    }
    // One chapter with words in it is no division: the book stays flat.
    if (built.length >= 2) {
      final preamble = _joinPages(byPage, 0, starts.first.page);
      chapters = [
        if (preamble.isNotEmpty)
          ReadingChapter(label: null, title: meta.title, paragraphs: preamble),
        ...built,
      ];
    }
  }

  final paragraphs = chapters != null
      ? [for (final c in chapters) ...c.paragraphs]
      : all;
  final body = paragraphs.join('\n\n');
  return ParsedBook(
    title: meta.title,
    author: meta.author,
    paragraphs: paragraphs,
    body: body,
    chapters: chapters,
    format: LibraryWording.formatPdf,
    byteSize: opened.byteSize,
    estimatedPages: estimateBookPagesFromText(
      ReadingText(
        id: '${personalBookPrefix}preview',
        title: meta.title,
        author: meta.author,
        body: body,
        generated: false,
        chapters: chapters,
      ),
      language,
    ),
    skippedScannedPages: skippedScannedPages,
  );
});
