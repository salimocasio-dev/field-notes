// Small PDFs made by the tests: objects, a correct cross-reference table or
// stream, Flate, object streams, and offsets that can be made wrong.
//
// Strings are written as Latin-1, so a character up to U+00FF in a content
// stream is that byte (which is WinAnsiEncoding for Spanish letters).
import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// Bytes of a stream written with Flate.
List<int> flate(List<int> data) => const ZLibEncoder().encodeBytes(data);

class _Object {
  _Object(this.body, [this.stream]);

  final String body;
  final List<int>? stream;
}

/// Builds one PDF file object by object.
class PdfWriter {
  final Map<int, _Object> _objects = {};
  int _next = 1;

  /// A number for an object whose body is set later.
  int reserve() => _next++;

  void set(int number, String body) => _objects[number] = _Object(body);

  int add(String body) {
    final number = reserve();
    set(number, body);
    return number;
  }

  /// A stream object; [entries] are the dictionary's other entries.
  void setStream(
    int number,
    Object data, {
    String entries = '',
    bool compress = false,
  }) {
    var bytes = data is String ? latin1.encode(data) : data as List<int>;
    var all = entries;
    if (compress) {
      bytes = flate(bytes);
      all = '$all /Filter /FlateDecode';
    }
    _objects[number] = _Object('<< $all /Length ${bytes.length} >>', bytes);
  }

  int addStream(Object data, {String entries = '', bool compress = false}) {
    final number = reserve();
    setStream(number, data, entries: entries, compress: compress);
    return number;
  }

  /// The file. With [xrefStream], the cross-reference is a stream (PDF 1.5)
  /// and the objects in [compressed] go into an object stream; [predictor]
  /// writes that stream with the PNG "up" predictor. [offsetError] moves every
  /// listed offset away from its object.
  Uint8List build({
    required int root,
    int? info,
    bool xrefStream = false,
    bool predictor = false,
    Set<int> compressed = const {},
    int offsetError = 0,
    String trailerEntries = '',
    String junkBefore = '',
  }) {
    final out = <int>[];
    void write(String text) => out.addAll(latin1.encode(text));
    write('$junkBefore%PDF-1.5\n%âãÏÓ\n');

    final offsets = <int, int>{};
    void writeObject(int number, _Object object) {
      offsets[number] = out.length;
      write('$number 0 obj\n${object.body}\n');
      final stream = object.stream;
      if (stream != null) {
        write('stream\n');
        out.addAll(stream);
        write('\nendstream\n');
      }
      write('endobj\n');
    }

    final inStream = [
      for (final number in _objects.keys)
        if (compressed.contains(number)) number,
    ];
    for (final entry in _objects.entries) {
      if (!compressed.contains(entry.key)) writeObject(entry.key, entry.value);
    }

    var holder = 0;
    if (inStream.isNotEmpty) {
      holder = reserve();
      final bodies = StringBuffer();
      final index = StringBuffer();
      for (final number in inStream) {
        index.write('$number ${bodies.length} ');
        bodies.write('${_objects[number]!.body}\n');
      }
      final bytes = flate(latin1.encode('$index$bodies'));
      writeObject(
        holder,
        _Object(
          '<< /Type /ObjStm /N ${inStream.length} /First ${index.length} '
          '/Filter /FlateDecode /Length ${bytes.length} >>',
          bytes,
        ),
      );
    }

    final trailer =
        '/Root $root 0 R ${info == null ? '' : '/Info $info 0 R'} '
        '$trailerEntries';
    if (!xrefStream) {
      final start = out.length;
      write('xref\n0 $_next\n0000000000 65535 f \n');
      for (var number = 1; number < _next; number++) {
        final offset = offsets[number];
        write(
          offset == null
              ? '0000000000 00000 f \n'
              : '${(offset + offsetError).toString().padLeft(10, '0')} '
                    '00000 n \n',
        );
      }
      write('trailer\n<< /Size $_next $trailer >>\n');
      write('startxref\n$start\n%%EOF\n');
      return Uint8List.fromList(out);
    }

    final self = reserve();
    offsets[self] = out.length;
    final rows = <List<int>>[];
    List<int> row(int type, int second, int third) => [
      type,
      (second >> 24) & 0xFF,
      (second >> 16) & 0xFF,
      (second >> 8) & 0xFF,
      second & 0xFF,
      (third >> 8) & 0xFF,
      third & 0xFF,
    ];
    for (var number = 0; number < _next; number++) {
      final position = inStream.indexOf(number);
      if (position >= 0) {
        rows.add(row(2, holder, position));
      } else if (offsets[number] != null) {
        rows.add(row(1, offsets[number]! + offsetError, 0));
      } else {
        rows.add(row(0, 0, number == 0 ? 65535 : 0));
      }
    }
    var data = <int>[];
    if (predictor) {
      var previous = List<int>.filled(7, 0);
      for (final r in rows) {
        data.add(2);
        for (var i = 0; i < 7; i++) {
          data.add((r[i] - previous[i]) & 0xFF);
        }
        previous = r;
      }
    } else {
      data = [for (final r in rows) ...r];
    }
    final bytes = flate(data);
    final parms = predictor
        ? '/DecodeParms << /Predictor 12 /Columns 7 >>'
        : '';
    final start = out.length;
    write(
      '$self 0 obj\n<< /Type /XRef /Size $_next /W [1 4 2] $trailer '
      '/Filter /FlateDecode $parms /Length ${bytes.length} >>\nstream\n',
    );
    out.addAll(bytes);
    write('\nendstream\nendobj\nstartxref\n$start\n%%EOF\n');
    return Uint8List.fromList(out);
  }
}

/// An incremental update appended to [base]: new bodies for some objects, and
/// a table for just those, pointing back at the old one with `/Prev`.
Uint8List appendUpdate(
  Uint8List base,
  Map<int, String> streams, {
  required int root,
  required int size,
}) {
  final text = latin1.decode(base);
  final previous = int.parse(
    RegExp(r'startxref\s+(\d+)').allMatches(text).last[1]!,
  );
  final out = List<int>.of(base);
  void write(String s) => out.addAll(latin1.encode(s));
  final offsets = <int, int>{};
  for (final entry in streams.entries) {
    offsets[entry.key] = out.length;
    write(
      '${entry.key} 0 obj\n<< /Length ${entry.value.length} >>\nstream\n'
      '${entry.value}\nendstream\nendobj\n',
    );
  }
  final start = out.length;
  write('xref\n');
  for (final entry in offsets.entries) {
    write(
      '${entry.key} 1\n${entry.value.toString().padLeft(10, '0')} 00000 n \n',
    );
  }
  write('trailer\n<< /Size $size /Root $root 0 R /Prev $previous >>\n');
  write('startxref\n$start\n%%EOF\n');
  return Uint8List.fromList(out);
}

/// A literal string of a content stream, with its brackets escaped.
String pdfString(String text) =>
    '(${text.replaceAll(r'\', r'\\').replaceAll('(', r'\(').replaceAll(')', r'\)')})';

/// One line of text at ([x], [y]) in font `/F1`.
String textAt(num x, num y, String text, {num size = 12}) =>
    'BT /F1 $size Tf $x $y Td ${pdfString(text)} Tj ET\n';

/// Lines of text from ([x], [y]) down, [leading] apart.
String linesFrom(num y, List<String> lines, {num x = 72, num leading = 14}) => [
  for (var i = 0; i < lines.length; i++) textAt(x, y - i * leading, lines[i]),
].join();

const String helvetica =
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica '
    '/Encoding /WinAnsiEncoding >>';

/// A UTF-16BE text string with its byte order mark, as a hex string.
String utf16Hex(String text) {
  final out = StringBuffer('<FEFF');
  for (final unit in text.codeUnits) {
    out.write(unit.toRadixString(16).padLeft(4, '0'));
  }
  out.write('>');
  return out.toString();
}

/// The numbers of the objects [pagedPdf] made, for extending it.
typedef PageNumbers = List<int>;

/// A PDF with one page per entry of [contents]. Every page has the font `/F1`
/// ([font]) and the XObjects named in [xObjects]. [catalog] adds entries to
/// the catalog once the page objects have numbers.
Uint8List pagedPdf(
  List<String> contents, {
  String font = helvetica,
  Map<String, int Function(PdfWriter writer)> xObjects = const {},
  String Function(PdfWriter writer, PageNumbers pages)? catalog,
  String? infoEntries,
  bool compress = false,
  bool xrefStream = false,
  bool predictor = false,
  bool objectStream = false,
  int offsetError = 0,
  String trailerEntries = '',
  String junkBefore = '',
}) {
  final writer = PdfWriter();
  final root = writer.reserve();
  final tree = writer.reserve();
  final fontNumber = writer.add(font);
  final objects = {
    for (final entry in xObjects.entries) entry.key: entry.value(writer),
  };
  final xObjectEntries = objects.isEmpty
      ? ''
      : '/XObject << '
            '${[for (final e in objects.entries) '/${e.key} ${e.value} 0 R'].join(' ')} >>';
  final resources = writer.add(
    '<< /Font << /F1 $fontNumber 0 R >> $xObjectEntries >>',
  );
  final pages = <int>[];
  for (final content in contents) {
    final stream = writer.addStream(content, compress: compress);
    pages.add(
      writer.add(
        '<< /Type /Page /Parent $tree 0 R /MediaBox [0 0 612 792] '
        '/Contents $stream 0 R >>',
      ),
    );
  }
  writer.set(
    tree,
    '<< /Type /Pages /Count ${pages.length} /Resources $resources 0 R '
    '/Kids [${[for (final p in pages) '$p 0 R'].join(' ')}] >>',
  );
  final extra = catalog?.call(writer, pages) ?? '';
  writer.set(root, '<< /Type /Catalog /Pages $tree 0 R $extra >>');
  final info = infoEntries == null ? null : writer.add('<< $infoEntries >>');
  return writer.build(
    root: root,
    info: info,
    xrefStream: xrefStream,
    predictor: predictor,
    compressed: objectStream
        ? {root, tree, fontNumber, resources, ...pages, ?info}
        : const {},
    offsetError: offsetError,
    trailerEntries: trailerEntries,
    junkBefore: junkBefore,
  );
}

/// A picture XObject that must never be decoded (its data is not a JPEG).
int pictureObject(PdfWriter writer) => writer.addStream(
  [0xFF, 0xD8, 0x00],
  entries:
      '/Type /XObject /Subtype /Image /Width 8 /Height 8 '
      '/ColorSpace /DeviceGray /BitsPerComponent 8 /Filter /DCTDecode',
);

/// Content that draws the picture `/Im1` over the page.
const String drawPicture = 'q 612 0 0 792 0 0 cm /Im1 Do Q\n';

/// A scanned page's file: [contents] may use [drawPicture].
Uint8List scannedPdf(List<String> contents, {String? infoEntries}) => pagedPdf(
  contents,
  xObjects: const {'Im1': pictureObject},
  infoEntries: infoEntries,
);
