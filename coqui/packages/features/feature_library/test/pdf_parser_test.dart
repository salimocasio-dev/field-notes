import 'dart:convert';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_library/src/book_importer.dart';
import 'package:feature_library/src/pdf_parser.dart';
import 'package:feature_library/src/reading.dart';
import 'package:feature_library/src/text_encodings.dart';
import 'package:feature_library/src/wording.dart';
import 'package:flutter_test/flutter_test.dart';

import 'import_fakes.dart';
import 'pdf_fixtures.dart';

Future<ParsedBook> _read(Uint8List bytes, {String name = 'libro.pdf'}) async {
  final opened = openPdfDocument(PickedImportFile(name: name, bytes: bytes));
  final extraction = await extractPdfPages(opened, stepYield: () async {});
  return buildPdfBook(opened, extraction, Language.spanish);
}

Matcher _fails(String reason, {bool locked = false}) => throwsA(
  isA<ImportFailure>()
      .having((f) => f.reason, 'reason', reason)
      .having((f) => f.locked, 'locked', locked),
);

BookImporter _importer({
  ScannedPageReader? reader,
  bool isWeb = false,
  FakeKeyValueStore? space,
}) => BookImporter(
  store: ReadingStore(space ?? FakeKeyValueStore()),
  progress: FakeProgressStore(),
  language: Language.spanish,
  clock: FakeClock(),
  scannedPageReader: reader,
  isWeb: isWeb,
  stepYield: () async {},
);

/// A one-page file whose only font is [font], drawn by [content].
Uint8List _onePage(String content, {String font = helvetica}) =>
    pagedPdf([content], font: font);

void main() {
  group('Digital PDF text', () {
    test('two WinAnsi Helvetica pages: Spanish accents, Info title and author, '
        'paragraphs by the gap between lines', () async {
      final bytes = pagedPdf(
        [
          textAt(
                72,
                720,
                'El niño pequeño comió el plátano maduro en la cocina grande',
              ) +
              textAt(
                72,
                706,
                'mientras su abuela preparaba café con leche para todos los demás.',
              ) +
              textAt(
                72,
                678,
                '¿Quién llamó a la puerta? ¡Nadie lo sabía todavía, señor!',
              ) +
              textAt(72, 664, 'Después volvió la calma: sí, ú y ó.'),
          textAt(
            72,
            720,
            'Otro día comenzó con lluvia y viento en la montaña azul.',
          ),
        ],
        infoEntries:
            '/Title (Cuentos de la montaña) /Author ${utf16Hex('Ana Pérez')}',
      );

      final book = await _read(bytes);

      expect(book.paragraphs, [
        'El niño pequeño comió el plátano maduro en la cocina grande mientras su abuela preparaba café con leche para todos los demás.',
        '¿Quién llamó a la puerta? ¡Nadie lo sabía todavía, señor! Después volvió la calma: sí, ú y ó.',
        'Otro día comenzó con lluvia y viento en la montaña azul.',
      ]);
      expect(book.body, book.paragraphs.join('\n\n'));
      expect(book.title, 'Cuentos de la montaña');
      expect(book.author, 'Ana Pérez');
      expect(book.format, 'PDF');
      expect(book.chapters, isNull);
      expect(book.byteSize, bytes.length);
      expect(book.estimatedPages, greaterThan(0));
    });

    test(
      'title falls back to the file name, and a Word export name is cleaned',
      () async {
        final plain = await _read(
          _onePage(textAt(72, 700, 'Hola.')),
          name: 'Mi cuaderno.PDF',
        );
        expect(plain.title, 'Mi cuaderno');
        expect(plain.author, isNull);

        final exported = await _read(
          pagedPdf(
            [textAt(72, 700, 'Hola.')],
            infoEntries:
                '/Title (Microsoft Word - Informe final.docx) /Author ()',
          ),
        );
        expect(exported.title, 'Informe final');
        expect(exported.author, isNull);

        final utf8Title = await _read(
          pagedPdf(
            [textAt(72, 700, 'Hola.')],
            // The UTF-8 mark, then "Año" in UTF-8.
            infoEntries: '/Title <EFBBBF41C3B16F>',
          ),
        );
        expect(utf8Title.title, 'Año');
      },
    );

    test('Type0 Identity-H with ToUnicode (bfchar, both bfrange forms), Flate, '
        'a PDF 1.5 cross-reference stream and an object stream', () async {
      const cmap = '''
/CIDInit /ProcSet findresource begin
12 dict begin
begincmap
/CIDSystemInfo << /Registry (Adobe) /Ordering (UCS) /Supplement 0 >> def
/CMapName /Adobe-Identity-UCS def
1 begincodespacerange <0000> <FFFF> endcodespacerange
3 beginbfchar
<0001> <0048>
<0002> <00F1>
<0003> <00660069>
endbfchar
2 beginbfrange
<0010> <0013> <0061>
<0020> <0023> [<006F> <006C> <D83DDE00> <0020>]
endbfrange
endcmap
end
end
''';
      for (final predictor in [false, true]) {
        final writer = PdfWriter();
        final root = writer.reserve();
        final tree = writer.reserve();
        final toUnicode = writer.addStream(cmap, compress: true);
        final descendant = writer.add(
          '<< /Type /Font /Subtype /CIDFontType2 /BaseFont /ABCDEF+Letra '
          '/DW 1000 /W [1 [600 600 600] 16 35 500] >>',
        );
        final font = writer.add(
          '<< /Type /Font /Subtype /Type0 /BaseFont /ABCDEF+Letra '
          '/Encoding /Identity-H /DescendantFonts [$descendant 0 R] '
          '/ToUnicode $toUnicode 0 R >>',
        );
        // "Hola cabaña d 😀fi"
        final content = writer.addStream(
          'BT /F2 12 Tf 72 720 Td '
          '<0001 0020 0021 0010 0023 0012 0010 0011 0010 0002 0010 0023 '
          '0013 0023 0022 0003> Tj ET',
          compress: true,
        );
        final length = writer.reserve();
        final page = writer.add(
          '<< /Type /Page /Parent $tree 0 R /Contents [$content 0 R] '
          '/Resources << /Font << /F2 $font 0 R >> >> >>',
        );
        writer
          ..set(length, '0')
          ..set(tree, '<< /Type /Pages /Count 1 /Kids [$page 0 R] >>')
          ..set(root, '<< /Type /Catalog /Pages $tree 0 R >>');
        final bytes = writer.build(
          root: root,
          xrefStream: true,
          predictor: predictor,
          compressed: {root, tree, font, descendant, page, length},
        );

        final text = latin1.decode(bytes);
        expect(text, contains('/Type /ObjStm'));
        expect(text, contains('/Type /XRef'));
        expect(text, isNot(contains('trailer')));
        final book = await _read(bytes);
        expect(book.paragraphs, ['Hola cabaña d 😀fi'], reason: '$predictor');
      }
    });

    test(
      'Differences glyph names: aacute, ntilde, uni00F1, the fi ligature',
      () async {
        const font =
            '<< /Type /Font /Subtype /Type1 /BaseFont /Letra '
            '/Encoding << /Type /Encoding /BaseEncoding /WinAnsiEncoding '
            '/Differences [1 /aacute /ntilde /uni00F1 /fi /g12 /iexclam] >> >>';
        final book = await _read(
          _onePage(
            // Octal escapes name the codes of the Differences array.
            'BT /F1 12 Tf 72 700 Td '
            r'(\006Ma\002ana m\001s, a\003o \004nal\005!) Tj ET',
            font: font,
          ),
        );
        expect(book.paragraphs, ['¡Mañana más, año final!']);
      },
    );

    test('glyph name table and the three base encodings', () {
      expect(glyphText('space'), ' ');
      expect(glyphText('asciitilde'), '~');
      expect(glyphText('questiondown'), '¿');
      expect(glyphText('exclamdown'), '¡');
      expect(glyphText('Ntilde'), 'Ñ');
      expect(glyphText('udieresis'), 'ü');
      expect(glyphText('ydieresis'), 'ÿ');
      expect(glyphText('Amacron'), 'Ā');
      expect(glyphText('dotlessi'), 'ı');
      expect(glyphText('zcaron'), 'ž');
      expect(glyphText('longs'), 'ſ');
      expect(glyphText('guillemotleft'), '«');
      expect(glyphText('guillemotright'), '»');
      expect(glyphText('quotedblleft'), '“');
      expect(glyphText('quoteright'), '’');
      expect(glyphText('endash'), '–');
      expect(glyphText('emdash'), '—');
      expect(glyphText('ellipsis'), '…');
      expect(glyphText('bullet'), '•');
      expect(glyphText('fl'), 'fl');
      expect(glyphText('u1F600'), '😀');
      expect(glyphText('uni00410042'), 'AB');
      expect(glyphText('a.sc'), 'a');
      expect(glyphText('f_t'), 'ft');
      expect(glyphText('g12'), isNull);
      expect(glyphText('cid42'), isNull);
      expect(winAnsiEncoding[0xF1], 'ñ');
      expect(winAnsiEncoding[0x93], '“');
      expect(macRomanEncoding[0x96], 'ñ');
      expect(macRomanEncoding[0xC0], '¿');
      expect(standardEncoding[0x27], '’');
      expect(standardEncoding[0xBF], '¿');
    });

    test('TJ gaps and x gaps become spaces; hyphenated words close up; page '
        'numbers and a running header are dropped; a paragraph crosses a '
        'page', () async {
      String page(String number, String body) =>
          textAt(72, 760, 'Revista del barrio') +
          body +
          textAt(300, 40, number);
      final pages = [
        page(
          'Página 1',
          'BT /F1 12 Tf 72 720 Td [(Una) -300 (fra) -50 (se)] TJ ET\n'
              // Helvetica without widths is 500 a glyph: 6 points here.
              '${textAt(130, 720, 'con huecos')}'
              '${textAt(196, 720, 'pala')}'
              '${textAt(220.5, 720, 'bra')}'
              '${textAt(72, 706, 'y una lista bastante larga que se hace exten-')}'
              '${textAt(72, 692, 'sa en la calle donde vive toda la gente de la')}',
        ),
        page('2', textAt(72, 720, 'otra parte sin cortar nada del todo.')),
        page(
          '- 3 -',
          linesFrom(720, [
            'Esta línea larga llega casi hasta el borde derecho de la hoja blanca',
            'y termina.',
            'Otra idea empieza en la línea siguiente sin más espacio entre ellas.',
          ]),
        ),
        page('iv', textAt(72, 720, 'La última página tiene su propio texto.')),
      ];

      final book = await _read(pagedPdf(pages, compress: true));

      expect(book.paragraphs, [
        'Una frase con huecos palabra y una lista bastante larga que se hace extensa en la calle donde vive toda la gente de la otra parte sin cortar nada del todo.',
        'Esta línea larga llega casi hasta el borde derecho de la hoja blanca y termina.',
        'Otra idea empieza en la línea siguiente sin más espacio entre ellas.',
        'La última página tiene su propio texto.',
      ]);

      // With fewer than four pages the repeated first line stays.
      final short = await _read(pagedPdf(pages.sublist(1, 4)));
      expect(short.paragraphs.join(' '), contains('Revista del barrio'));
      expect(short.paragraphs.join(' '), isNot(contains('- 3 -')));
    });

    test('a hyphenated word is closed up across a page; a mi or di line is not '
        'a page number', () async {
      final book = await _read(
        pagedPdf([
          textAt(72, 720, 'Esto no ter-'),
          linesFrom(720, ['mina aquí, dijo', 'mi', 'tía.']),
        ]),
      );
      expect(book.paragraphs, ['Esto no termina aquí, dijo mi tía.']);
    });

    test('T*, quote operators, TL, TD, spacing, cm, forms with a matrix and '
        'inline pictures', () async {
      final bytes = pagedPdf(
        [
          'q 1 0 0 1 10 0 cm\n'
              'BT /F1 12 Tf 14 TL 62 720 Td (Primera línea) Tj T* (segunda línea) Tj\n'
              "(tercera línea) ' 1 0 (cuarta línea) \" 0 -14 TD (quinta línea) Tj ET Q\n"
              // An inline picture whose bytes hold "EI" and a stray "(".
              'BI /W 4 /H 1 /CS /G /BPC 8 ID (EI( EI\n'
              'BI /W 4 /H 1 /CS /G /BPC 8 /F /AHx ID 00FF00FF> EI\n'
              '/Fm1 Do /Falta Do 5 5 m 10 10 l S\n',
        ],
        xObjects: {
          'Fm1': (writer) => writer.addStream(
            textAt(0, 0, 'y la forma.'),
            entries:
                '/Type /XObject /Subtype /Form /Matrix [1 0 0 1 72 650] '
                '/BBox [0 0 612 792]',
          ),
        },
      );
      final book = await _read(bytes);
      expect(book.paragraphs, [
        'Primera línea segunda línea tercera línea cuarta línea quinta línea y la forma.',
      ]);
    });

    test('turned pages read like upright ones', () async {
      final book = await _read(
        _onePage(
          'BT /F1 12 Tf 0 1 -1 0 100 72 Tm (Una línea girada) Tj '
          '0 -14 Td (y la siguiente.) Tj ET',
        ),
      );
      expect(book.paragraphs, ['Una línea girada y la siguiente.']);
    });

    test('ASCII85, ASCIIHex, LZW, RunLength, filter chains and the TIFF '
        'predictor', () async {
      final content = linesFrom(720, [
        for (var i = 0; i < 40; i++) 'La misma frase larga se repite número $i',
      ]);
      final expected = (await _read(_onePage(content))).paragraphs;
      final raw = latin1.encode(content);

      Future<List<String>> through(
        String filter,
        List<int> data, [
        String parms = '',
      ]) async {
        final writer = PdfWriter();
        final root = writer.reserve();
        final tree = writer.reserve();
        final font = writer.add(helvetica);
        final stream = writer.addStream(
          data,
          entries: '/Filter $filter $parms',
        );
        final page = writer.add(
          '<< /Type /Page /Parent $tree 0 R /Contents $stream 0 R '
          '/Resources << /Font << /F1 $font 0 R >> >> >>',
        );
        writer
          ..set(tree, '<< /Type /Pages /Count 1 /Kids [$page 0 R] >>')
          ..set(root, '<< /Type /Catalog /Pages $tree 0 R >>');
        return (await _read(writer.build(root: root))).paragraphs;
      }

      expect(await through('/ASCII85Decode', _ascii85(raw)), expected);
      expect(await through('/ASCIIHexDecode', _asciiHex(raw)), expected);
      expect(await through('/LZWDecode', _lzw(raw)), expected);
      expect(await through('/RunLengthDecode', _runLength(raw)), expected);
      expect(
        await through('[/ASCII85Decode /FlateDecode]', _ascii85(flate(raw))),
        expected,
      );
      // TIFF predictor 2 over one row of 8-bit samples.
      final differences = [
        for (var i = 0; i < raw.length; i++)
          (raw[i] - (i % 64 == 0 ? 0 : raw[i - 1])) & 0xFF,
      ];
      expect(
        await through(
          '/FlateDecode',
          flate(differences),
          '/DecodeParms << /Predictor 2 /Columns 64 >>',
        ),
        expected,
      );
      // A wrong checksum does not matter.
      final damaged = List<int>.of(flate(raw));
      damaged[damaged.length - 1] ^= 0xFF;
      expect(await through('/FlateDecode', damaged), expected);
    });
  });

  group('Chapters from the outline', () {
    Uint8List outlined(
      int items, {
      List<String>? pages,
      String Function(PdfWriter writer, PageNumbers pages)? catalog,
    }) => pagedPdf(
      pages ??
          [
            textAt(72, 720, 'Palabras antes del primer capítulo.'),
            textAt(72, 720, 'Texto del amanecer.'),
            textAt(72, 720, 'Texto de la tarde.'),
            textAt(72, 720, 'Texto de la noche.'),
          ],
      infoEntries: '/Title (El día)',
      catalog:
          catalog ??
          (writer, page) {
            final outlines = writer.reserve();
            final first = writer.reserve();
            final second = writer.reserve();
            final third = writer.reserve();
            final child = writer.add(
              '<< /Title (Hijo) /Dest [${page[0]} 0 R /Fit] >>',
            );
            final leaf = writer.add(
              '<< /Names [(cap2) << /D [${page[2]} 0 R /Fit] >>] >>',
            );
            writer.set(
              first,
              '<< /Title (Amanecer) /Dest [${page[1]} 0 R /XYZ 0 0 0] '
              '/First $child 0 R ${items > 1 ? '/Next $second 0 R' : ''} >>',
            );
            writer.set(
              second,
              '<< /Title ${utf16Hex('La tarde')} /Dest (cap2) /Next $third 0 R >>',
            );
            // The last entry points back to the first: a loop to survive.
            writer.set(
              third,
              '<< /Title (La noche) /A << /S /GoTo /D [${page[3]} 0 R /Fit] >> '
              '/Next $first 0 R >>',
            );
            writer.set(outlines, '<< /Type /Outlines /First $first 0 R >>');
            return '/Outlines $outlines 0 R '
                '/Names << /Dests << /Kids [$leaf 0 R] >> >>';
          },
    );

    test('an explicit, a named and an action destination make three chapters '
        'and a preamble', () async {
      final book = await _read(outlined(3));
      expect(
        [for (final c in book.chapters!) c.title],
        ['El día', 'Amanecer', 'La tarde', 'La noche'],
      );
      expect(
        [for (final c in book.chapters!) c.paragraphs],
        [
          ['Palabras antes del primer capítulo.'],
          ['Texto del amanecer.'],
          ['Texto de la tarde.'],
          ['Texto de la noche.'],
        ],
      );
      expect(book.paragraphs.length, 4);
    });

    test('one outline item leaves the book flat', () async {
      final book = await _read(outlined(1));
      expect(book.chapters, isNull);
      expect(book.paragraphs.length, 4);
    });

    test('an entry on a blank page makes no chapter', () async {
      final book = await _read(
        outlined(
          3,
          pages: [
            textAt(72, 720, 'Antes.'),
            textAt(72, 720, 'Texto del amanecer.'),
            '',
            textAt(72, 720, 'Texto de la noche.'),
          ],
        ),
      );
      expect(
        [for (final c in book.chapters!) c.title],
        ['El día', 'Amanecer', 'La noche'],
      );
      expect(book.paragraphs, [
        'Antes.',
        'Texto del amanecer.',
        'Texto de la noche.',
      ]);
    });

    test('one chapter left with words leaves the book flat, preamble '
        'included', () async {
      final book = await _read(
        outlined(
          3,
          pages: [
            textAt(72, 720, 'Antes.'),
            textAt(72, 720, 'Texto del amanecer.'),
            '',
            '',
          ],
        ),
      );
      expect(book.chapters, isNull);
      expect(book.paragraphs, ['Antes.', 'Texto del amanecer.']);
      expect(book.body, book.paragraphs.join('\n\n'));
    });

    test('named destinations in /Dests, a later item taking a shared page, an '
        'item that leads nowhere', () async {
      final book = await _read(
        outlined(
          3,
          catalog: (writer, page) {
            final outlines = writer.reserve();
            final items = [for (var i = 0; i < 4; i++) writer.reserve()];
            writer
              ..set(
                items[0],
                '<< /Title (Se pierde) /Dest [${page[1]} 0 R /Fit] /Next ${items[1]} 0 R >>',
              )
              ..set(
                items[1],
                '<< /Title (Gana) /Dest /uno /Next ${items[2]} 0 R >>',
              )
              ..set(
                items[2],
                '<< /Title (Roto) /Dest (nada) /Next ${items[3]} 0 R >>',
              )
              ..set(
                items[3],
                '<< /Title (Noche) /Dest [${page[3]} 0 R /Fit] >>',
              )
              ..set(outlines, '<< /First ${items[0]} 0 R >>');
            return '/Outlines $outlines 0 R '
                '/Dests << /uno [${page[1]} 0 R /Fit] >>';
          },
        ),
      );
      expect(
        [for (final c in book.chapters!) c.title],
        ['El día', 'Gana', 'Noche'],
      );
      expect(book.chapters![1].paragraphs, [
        'Texto del amanecer.',
        'Texto de la tarde.',
      ]);
    });

    test('a paragraph does not run into the next chapter', () async {
      final book = await _read(
        outlined(
          3,
          pages: [
            textAt(72, 720, 'Antes'),
            textAt(72, 720, 'amanece y'),
            textAt(72, 720, 'sigue la tarde'),
            textAt(72, 720, 'cae la noche'),
          ],
        ),
      );
      expect(book.paragraphs, [
        'Antes',
        'amanece y',
        'sigue la tarde',
        'cae la noche',
      ]);
    });
  });

  group('Damaged, protected and oversized files', () {
    final page = textAt(72, 720, 'Texto recuperado.');

    test('wrong cross-reference offsets are recovered by scanning', () async {
      for (final bytes in [
        pagedPdf([page], offsetError: 7, infoEntries: '/Title (Rescate)'),
        pagedPdf(
          [page],
          offsetError: 7,
          xrefStream: true,
          objectStream: true,
          infoEntries: '/Title (Rescate)',
        ),
        pagedPdf(
          [page],
          junkBefore: 'junk before the header\n',
          infoEntries: '/Title (Rescate)',
        ),
      ]) {
        final book = await _read(bytes);
        expect(book.paragraphs, ['Texto recuperado.']);
        expect(book.title, 'Rescate');
      }
    });

    test('a file without startxref is recovered by scanning', () async {
      final text = latin1.decode(pagedPdf([page]));
      final cut = text.substring(0, text.lastIndexOf('startxref'));
      final book = await _read(Uint8List.fromList(latin1.encode(cut)));
      expect(book.paragraphs, ['Texto recuperado.']);
    });

    test(
      'an incremental update and its /Prev chain: the newer page wins',
      () async {
        final base = pagedPdf([textAt(72, 720, 'Texto viejo.')]);
        final text = latin1.decode(base);
        final stream = int.parse(
          RegExp(r'/Contents (\d+) 0 R').firstMatch(text)![1]!,
        );
        final size = int.parse(RegExp(r'/Size (\d+)').firstMatch(text)![1]!);
        final updated = appendUpdate(
          base,
          {stream: textAt(72, 720, 'Texto nuevo.')},
          root: 1,
          size: size,
        );
        expect((await _read(updated)).paragraphs, ['Texto nuevo.']);
      },
    );

    test('a wrong stream length falls back to endstream', () async {
      final text = latin1
          .decode(pagedPdf([page]))
          .replaceFirst(RegExp(r'/Length \d+'), '/Length 3');
      final book = await _read(Uint8List.fromList(latin1.encode(text)));
      expect(book.paragraphs, ['Texto recuperado.']);
    });

    test('truncated and non-PDF bytes are refused', () async {
      final whole = pagedPdf([page]);
      for (final bytes in [
        Uint8List.fromList(utf8.encode('Esto no es un PDF.')),
        Uint8List(0),
        Uint8List.fromList(utf8.encode('%PDF-1.4')),
        Uint8List.sublistView(whole, 0, 60),
        Uint8List.fromList([
          ...latin1.encode('%PDF-1.4\n'),
          ...List.filled(4000, 0x5B),
        ]),
        // The header must be near the start.
        Uint8List.fromList([...List.filled(2000, 0x20), ...whole]),
      ]) {
        await expectLater(_read(bytes), _fails(LibraryWording.errorInvalidPdf));
      }
    });

    test('a protected file is refused, with or without a good table', () async {
      for (final error in [0, 5]) {
        for (final stream in [false, true]) {
          final bytes = pagedPdf(
            [page],
            offsetError: error,
            xrefStream: stream,
            trailerEntries: '/Encrypt << /Filter /Standard /V 2 >>',
          );
          await expectLater(
            _read(bytes),
            _fails(LibraryWording.errorProtectedPdf, locked: true),
          );
        }
      }
    });

    test('a stream over 16 MB is refused', () async {
      final bytes = pagedPdf([' ' * (16 * 1024 * 1024 + 1)], compress: true);
      expect(bytes.length, lessThan(100 * 1024));
      await expectLater(_read(bytes), _fails(LibraryWording.errorInvalidPdf));
    });

    test('more than 64 MB of decoded content is refused', () async {
      final big = ' ' * (15 * 1024 * 1024);
      await expectLater(
        _read(pagedPdf([big, big, big, big, big], compress: true)),
        _fails(LibraryWording.errorInvalidPdf),
      );
    });

    test('forms nested past eight and page trees past 64 are refused', () async {
      var number = 0;
      final loop = pagedPdf(
        ['/Fm1 Do\n'],
        xObjects: {
          'Fm1': (writer) {
            number = writer.reserve();
            writer.setStream(
              number,
              '/Fm1 Do\n',
              entries:
                  '/Subtype /Form /Resources << /XObject << /Fm1 $number 0 R >> >>',
            );
            return number;
          },
        },
      );
      await expectLater(_read(loop), _fails(LibraryWording.errorInvalidPdf));

      final writer = PdfWriter();
      final root = writer.reserve();
      var node = writer.add('<< /Type /Page >>');
      for (var i = 0; i < 70; i++) {
        node = writer.add('<< /Type /Pages /Kids [$node 0 R] >>');
      }
      writer.set(root, '<< /Type /Catalog /Pages $node 0 R >>');
      await expectLater(
        _read(writer.build(root: root)),
        _fails(LibraryWording.errorInvalidPdf),
      );
    });

    test('a page tree that loops is read once', () async {
      final writer = PdfWriter();
      final root = writer.reserve();
      final tree = writer.reserve();
      final font = writer.add(helvetica);
      final content = writer.addStream(page);
      final leaf = writer.add(
        '<< /Type /Page /Contents $content 0 R '
        '/Resources << /Font << /F1 $font 0 R >> >> >>',
      );
      writer
        ..set(tree, '<< /Type /Pages /Kids [$leaf 0 R $tree 0 R $leaf 0 R] >>')
        ..set(root, '<< /Type /Catalog /Pages $tree 0 R >>');
      final book = await _read(writer.build(root: root));
      expect(book.paragraphs, ['Texto recuperado.']);
    });

    test(
      'random damage never escapes as anything but an import failure',
      () async {
        final whole = pagedPdf(
          [page, textAt(72, 720, 'Otra.')],
          compress: true,
          xrefStream: true,
          objectStream: true,
        );
        var seed = 7;
        int next(int below) {
          seed = (seed * 1103515245 + 12345) & 0x7FFFFFFF;
          return (seed >> 8) % below;
        }

        for (var round = 0; round < 300; round++) {
          final bytes = Uint8List.fromList(whole);
          for (var k = 0; k <= next(12); k++) {
            bytes[16 + next(bytes.length - 16)] = next(256);
          }
          try {
            await _read(bytes);
          } on ImportFailure {
            // The only way a damaged file may fail.
          }
        }
      },
    );

    test('a file with no words and no pictures is empty', () async {
      await expectLater(
        _read(pagedPdf(['0 0 m 10 10 l S'])),
        _fails(LibraryWording.errorEmptyText),
      );
    });
  });

  group('The importer: PDF and scanned pages', () {
    Uint8List twoScans() => scannedPdf([
      drawPicture,
      // A page number drawn as text does not make a page digital.
      drawPicture + textAt(300, 40, '2'),
    ], infoEntries: '/Title (Escaneo)');

    test('reports three steps and page progress', () async {
      final states = <ImportJobState>[];
      final result = await _importer().importFile(
        PickedImportFile(
          name: 'dos.pdf',
          bytes: pagedPdf([textAt(72, 720, 'Una.'), textAt(72, 720, 'Dos.')]),
        ),
        jobId: 'j',
        onProgress: states.add,
      );
      expect(
        [for (final s in states) (s.step, s.pagesDone, s.pagesTotal)],
        [
          (1, null, null),
          (2, null, null),
          (2, 1, 2),
          (2, 2, 2),
          (3, null, null),
        ],
      );
      expect(states.every((s) => !s.scannedPages && !s.webPage), isTrue);
      expect(result.book.format, LibraryWording.formatPdf);
      expect(result.book.body, 'Una.\n\nDos.');
    });

    test('reads scanned pages on the device and keeps page order', () async {
      final reader = StubScannedPageReader([
        'Primera hoja,\nleída de la foto.\n\nOtro bloque.',
        'Segunda hoja.',
      ]);
      final states = <ImportJobState>[];
      final bytes = twoScans();
      final result = await _importer(reader: reader).importFile(
        PickedImportFile(name: 'escaneo.pdf', bytes: bytes),
        jobId: 'j',
        onProgress: states.add,
      );
      expect(reader.asked, [
        [0, 1],
      ]);
      expect(reader.pdfs.single, bytes);
      expect(result.book.title, 'Escaneo');
      expect(
        result.book.body,
        'Primera hoja, leída de la foto.\n\nOtro bloque.\n\nSegunda hoja.',
      );
      expect(
        [
          for (final s in states.where((s) => s.scannedPages))
            (s.step, s.pagesDone, s.pagesTotal),
        ],
        [(2, 0, 2), (2, 1, 2), (2, 2, 2)],
      );
    });

    test('puts scanned and digital pages back in page order', () async {
      final reader = StubScannedPageReader(['La portada.', 'La lámina.']);
      final result = await _importer(reader: reader).importFile(
        PickedImportFile(
          name: 'mixto.pdf',
          bytes: scannedPdf([
            drawPicture,
            textAt(72, 720, 'Texto digital uno.'),
            drawPicture,
            textAt(72, 720, 'Texto digital dos.'),
          ]),
        ),
        jobId: 'j',
      );
      expect(reader.asked, [
        [0, 2],
      ]);
      expect(
        result.book.body,
        'La portada.\n\nTexto digital uno.\n\nLa lámina.\n\nTexto digital dos.',
      );
    });

    test('without a reader, a scanned cover is skipped and counted', () async {
      for (final isWeb in [true, false]) {
        final result = await _importer(isWeb: isWeb).importFile(
          PickedImportFile(
            name: 'portada.pdf',
            bytes: scannedPdf([drawPicture, textAt(72, 720, 'Solo el texto.')]),
          ),
          jobId: 'j',
        );
        expect(result.book.body, 'Solo el texto.');
        expect(result.skippedScannedPages, 1);
        expect(result.book.skippedScannedPages, 1);
      }

      final twoSkipped = await _importer().importFile(
        PickedImportFile(
          name: 'varias.pdf',
          bytes: scannedPdf([
            drawPicture,
            textAt(72, 720, 'Texto digital.'),
            drawPicture,
          ]),
        ),
        jobId: 'j2',
      );
      expect(twoSkipped.skippedScannedPages, 2);
      expect(twoSkipped.book.skippedScannedPages, 2);
    });

    test('scanned pages with no reader say so, by platform', () async {
      final file = PickedImportFile(name: 'escaneo.pdf', bytes: twoScans());
      await expectLater(
        _importer(isWeb: true).importFile(file, jobId: 'j'),
        _fails(LibraryWording.errorScannedOnWeb),
      );
      await expectLater(
        _importer().importFile(file, jobId: 'j'),
        _fails(LibraryWording.errorScannedUnavailable),
      );
    });

    test('a reader that fails, or answers short, is a calm failure', () async {
      final file = PickedImportFile(name: 'escaneo.pdf', bytes: twoScans());
      await expectLater(
        _importer(reader: StubScannedPageReader.failing())
            .importFile(file, jobId: 'j'),
        _fails(LibraryWording.errorScannedFailed),
      );
      await expectLater(
        _importer(reader: StubScannedPageReader(['una sola']))
            .importFile(file, jobId: 'j'),
        _fails(LibraryWording.errorScannedFailed),
      );
    });

    test('scanned pages with no text found leave nothing to read', () async {
      final space = FakeKeyValueStore();
      await expectLater(
        _importer(
          reader: StubScannedPageReader(['', '  \n ']),
          space: space,
        ).importFile(
          PickedImportFile(name: 'blanco.pdf', bytes: twoScans()),
          jobId: 'j',
        ),
        _fails(LibraryWording.errorEmptyText),
      );
      expect(space.read('texts'), isNull);
    });
  });
}

List<int> _ascii85(List<int> data) {
  final out = <int>[0x3C, 0x7E];
  for (var i = 0; i < data.length; i += 4) {
    final length = data.length - i < 4 ? data.length - i : 4;
    var value = 0;
    for (var k = 0; k < 4; k++) {
      value = value * 256 + (k < length ? data[i + k] : 0);
    }
    if (value == 0 && length == 4) {
      out.add(0x7A);
      continue;
    }
    final digits = List<int>.filled(5, 0);
    for (var k = 4; k >= 0; k--) {
      digits[k] = value % 85 + 0x21;
      value ~/= 85;
    }
    out.addAll(digits.take(length + 1));
  }
  return out..addAll([0x7E, 0x3E]);
}

List<int> _asciiHex(List<int> data) => latin1.encode(
  '${[for (final b in data) b.toRadixString(16).padLeft(2, '0')].join(' ')}>',
);

List<int> _runLength(List<int> data) {
  final out = <int>[];
  var i = 0;
  while (i < data.length) {
    var run = 1;
    while (i + run < data.length && run < 128 && data[i + run] == data[i]) {
      run++;
    }
    if (run > 1) {
      out.addAll([257 - run, data[i]]);
    } else {
      out.addAll([0, data[i]]);
    }
    i += run;
  }
  return out..add(128);
}

/// LZW as PDF writes it, with the early code width change.
List<int> _lzw(List<int> data) {
  final out = <int>[];
  var buffer = 0;
  var bits = 0;
  var width = 9;
  void put(int code) {
    buffer = ((buffer << width) | code) & 0xFFFFFF;
    bits += width;
    while (bits >= 8) {
      out.add((buffer >> (bits - 8)) & 0xFF);
      bits -= 8;
    }
  }

  var table = <String, int>{};
  var next = 258;
  put(256);
  var current = '';
  for (final byte in data) {
    final char = String.fromCharCode(byte);
    final longer = current + char;
    if (current.isEmpty || table.containsKey(longer)) {
      current = longer;
      continue;
    }
    put(current.length == 1 ? current.codeUnitAt(0) : table[current]!);
    table[longer] = next++;
    // The reader's table is one entry behind the writer's.
    if (next >= (1 << width) && width < 12) width++;
    if (next >= 4095) {
      put(256);
      table = {};
      next = 258;
      width = 9;
    }
    current = char;
  }
  if (current.isNotEmpty) {
    put(current.length == 1 ? current.codeUnitAt(0) : table[current]!);
    next++;
    if (next >= (1 << width) && width < 12) width++;
  }
  put(257);
  if (bits > 0) out.add((buffer << (8 - bits)) & 0xFF);
  return out;
}
