import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart'
    hide
        ImportFilePicker,
        PickedImportFile,
        FetchedWebPage,
        WebPageBlockedException;
import 'package:coqui_testing/coqui_testing.dart';
import 'package:feature_library/src/book_importer.dart';
import 'package:feature_library/src/import_sources.dart';
import 'package:feature_library/src/reading.dart';
import 'package:feature_library/src/web_page_parser.dart';
import 'package:feature_library/src/wording.dart';
import 'package:flutter_test/flutter_test.dart';

import 'import_fakes.dart';
import 'pdf_fixtures.dart';

ParsedBook _parse(
  Object html, {
  String? contentType = 'text/html; charset=utf-8',
  String url = 'https://ejemplo.pr/notas/uno',
}) => parseWebPage(
  bytes: html is String
      ? Uint8List.fromList(utf8.encode(html))
      : html as Uint8List,
  contentType: contentType,
  url: Uri.parse(url),
  language: Language.spanish,
);

Matcher _fails(String reason, {bool locked = false}) => throwsA(
  isA<ImportFailure>()
      .having((f) => f.reason, 'reason', reason)
      .having((f) => f.locked, 'locked', locked),
);

BookImporter _importer() => BookImporter(
  store: ReadingStore(FakeKeyValueStore()),
  progress: FakeProgressStore(),
  language: Language.spanish,
  clock: FakeClock(),
  stepYield: () async {},
);

void main() {
  group('Web addresses', () {
    test('a missing scheme gets https; only web addresses pass', () {
      String? read(String typed) => parseWebPageAddress(typed)?.toString();
      expect(read(' ejemplo.pr/notas '), 'https://ejemplo.pr/notas');
      expect(read('http://ejemplo.pr'), 'http://ejemplo.pr');
      expect(read('HTTPS://Ejemplo.pr/A'), 'https://ejemplo.pr/A');
      expect(read('ejemplo.pr:8080/x'), 'https://ejemplo.pr:8080/x');
      expect(read('localhost:3000'), 'https://localhost:3000');
      for (final bad in [
        '',
        '   ',
        'palabra',
        'hola mundo.com',
        'ftp://ejemplo.pr',
        'mailto:ana@ejemplo.pr',
        '.com',
        'a..b',
        'com.',
        'example',
        'https://.com/nota',
        'http://a..b',
        'javascript:alert(1)',
        'file:///etc/hosts',
        'https://',
        'https://...',
        'https://sinpunto',
        '//ejemplo.pr',
      ]) {
        expect(read(bad), isNull, reason: bad);
      }
    });

    test('shared text with one address and few words is a link', () {
      expect(
        sharedWebAddress('  https://ejemplo.pr/a?b=1#c  '),
        'https://ejemplo.pr/a?b=1#c',
      );
      expect(
        sharedWebAddress('Mira esto: https://ejemplo.pr/a.'),
        'https://ejemplo.pr/a',
      );
      expect(
        sharedWebAddress('(ver https://es.wiki.org/wiki/Coqui_(rana))'),
        'https://es.wiki.org/wiki/Coqui_(rana)',
      );
      final thirty = List.filled(30, 'palabra').join(' ');
      expect(
        sharedWebAddress('$thirty - | https://ejemplo.pr'),
        'https://ejemplo.pr',
      );
      expect(sharedWebAddress('$thirty más https://ejemplo.pr'), isNull);
      expect(sharedWebAddress('https://a.pr y https://b.pr'), isNull);
      expect(sharedWebAddress('Solo palabras, sin enlace.'), isNull);
      expect(sharedWebAddress('www.ejemplo.pr'), isNull);
    });

    test('file names for fetched documents', () {
      String name(String url) => webFileName(Uri.parse(url), 'pdf');
      expect(name('https://a.pr/docs/Gu%C3%ADa.pdf?x=1'), 'Guía.pdf');
      expect(name('https://a.pr/docs/informe.PDF'), 'informe.PDF');
      expect(name('https://a.pr/descargar/'), 'descargar.pdf');
      expect(name('https://a.pr'), 'a.pr.pdf');
    });

    test('content kind comes from the header, else from the first bytes', () {
      WebContentKind kind(String? type, String body) =>
          webContentKind(type, Uint8List.fromList(utf8.encode(body)));
      expect(kind('application/pdf', 'x'), WebContentKind.pdf);
      expect(kind('application/octet-stream', '%PDF-1.7'), WebContentKind.pdf);
      expect(kind('text/plain; charset=utf-8', '<html>'), WebContentKind.text);
      expect(kind('TEXT/HTML', 'x'), WebContentKind.html);
      expect(kind('application/xhtml+xml', 'x'), WebContentKind.html);
      expect(kind(null, '  <!DOCTYPE HTML><p>x'), WebContentKind.html);
      expect(kind(null, '\n<html lang="es">'), WebContentKind.html);
      expect(kind(null, 'solo texto'), WebContentKind.unsupported);
      expect(kind('image/png', 'x'), WebContentKind.unsupported);
      expect(kind('application/json', '{}'), WebContentKind.unsupported);
    });
  });

  group('HTML pages', () {
    test('reads the article, not the navigation, aside, scripts or hidden '
        'parts', () {
      final book = _parse('''
<!doctype html>
<html><head>
  <title>Noticias del barrio</title>
  <meta name="author" content=" Ana  Pérez ">
  <style>p { color: red } </style>
  <script>var a = "<p>no</p>";</script>
</head>
<body>
  <nav><a href="/">Inicio</a><p>Menú</p></nav>
  <header><p>Cabecera</p></header>
  <article><p>Corto.</p></article>
  <article>
    <!-- <p>comentado</p> -->
    <h1>Noticias del barrio</h1>
    <p>La plaza <em>vieja</em> abrió<br>hoy.<br/>Todos fueron.
    <div role="navigation"><p>Más notas</p></div>
    <aside><p>Anuncio</p></aside>
    <p hidden>Escondido</p>
    <p aria-hidden="true">Invisible</p>
    <div role="banner">Banner</div>
    <div role="contentinfo">Pie</div>
    <div role="complementary">Lado</div>
    <form><p>Escribe tu correo</p></form>
    <button>Compartir</button><select><option>Uno</option></select>
    <iframe src="x"><p>Marco</p></iframe>
    <noscript><p>Sin guion</p></noscript>
    <template><p>Plantilla</p></template>
    <svg><title>Dibujo</title><text>Letras</text></svg>
    <math><mi>x</mi></math>
    <figure><img src="a.jpg" alt="no"><figcaption>La plaza al mediodía.</figcaption></figure>
    <ul><li>Música<li>Comida</ul>
    <dl><dt>Hora</dt><dd>Las doce</dd></dl>
    <table><tr><th>Día</th><td>Sábado</td></tr></table>
    <div>Texto suelto <blockquote><p>Una cita.</p></blockquote> y el final.</div>
    <pre>verso uno
  verso   dos
</pre>
  </article>
  <footer><p>Derechos</p></footer>
</body></html>
''');

      expect(book.paragraphs, [
        'La plaza vieja abrió hoy. Todos fueron.',
        'La plaza al mediodía.',
        'Música',
        'Comida',
        'Hora',
        'Las doce',
        'Día',
        'Sábado',
        'Texto suelto',
        'Una cita.',
        'y el final.',
        'verso uno',
        'verso dos',
      ]);
      expect(book.title, 'Noticias del barrio');
      expect(book.author, 'Ana Pérez');
      expect(book.chapters, isNull);
      expect(book.format, 'Web page');
      expect(book.body, book.paragraphs.join('\n\n'));
    });

    test('decodes named, decimal, hex and non-breaking space entities', () {
      final book = _parse(
        '<p title="a &amp; b">Pap&aacute; so&#241;&#xF1;a&nbsp;&nbsp;con '
        '&ldquo;caf&eacute;&rdquo; &#150; 5 < 6 &amp; &nada; &#x110000; AT&T</p>',
      );
      expect(book.paragraphs, [
        'Papá soñña con “café” – 5 < 6 & &nada; � AT&T',
      ]);
    });

    test('reads windows-1252 named by a meta tag', () {
      for (final meta in [
        '<meta charset="windows-1252">',
        '<meta http-equiv="Content-Type" content="text/html; charset=windows-1252">',
        '<META CHARSET=cp1252>',
      ]) {
        final bytes = Uint8List.fromList([
          ...latin1.encode('<html><head>$meta<title>A'),
          0xF1, // ñ
          ...latin1.encode('o</title></head><body><p>'),
          0x93, 0x48, 0x6F, 0x6C, 0x61, 0x94, 0x20, 0x97, 0x20, 0xBF,
          ...latin1.encode('Qu'),
          0xE9,
          ...latin1.encode('?</p></body></html>'),
        ]);
        final book = _parse(bytes, contentType: 'text/html');
        expect(book.title, 'Año', reason: meta);
        expect(book.paragraphs, ['“Hola” — ¿Qué?'], reason: meta);
      }
    });

    test('the header charset wins; unknown and broken bytes still read', () {
      final latin = Uint8List.fromList(
        latin1.encode('<meta charset="utf-8"><p>Niño</p>'),
      );
      expect(
        _parse(latin, contentType: 'text/html; charset=ISO-8859-1').paragraphs,
        ['Niño'],
      );
      expect(
        _parse(latin, contentType: 'text/html; charset="latin1"').paragraphs,
        ['Niño'],
      );
      expect(
        _parse(latin, contentType: 'text/html; charset=us-ascii').paragraphs,
        ['Ni�o'],
      );
      expect(_parse(latin, contentType: 'text/html').paragraphs, ['Ni�o']);
      final utf = Uint8List.fromList([
        0xEF,
        0xBB,
        0xBF,
        ...utf8.encode('<p>Sí</p>'),
      ]);
      expect(
        _parse(utf, contentType: 'text/html; charset=shift_jis').paragraphs,
        ['Sí'],
      );
    });

    test('title: og:title, then <title> whole, then the first heading, then '
        'the host', () {
      expect(
        _parse(
          '<head><title>Otro | Sitio</title>'
          '<meta property="og:title" content="El título &amp; más"></head>'
          '<body><p>x</p></body>',
        ).title,
        'El título & más',
      );
      expect(
        _parse('<title>  Nota - El Diario | Portada </title><p>x</p>').title,
        'Nota - El Diario | Portada',
      );
      expect(
        _parse('<header><h1>En la <b>cabecera</b></h1></header><p>x</p>').title,
        'En la cabecera',
      );
      expect(_parse('<p>x</p>').title, 'ejemplo.pr');
      expect(_parse('<p>x</p>').author, isNull);
    });

    test('h2 and h3 headings make chapters, with a preamble', () {
      final book = _parse('''
<title>Guía</title>
<main>
  <h1>Guía</h1>
  <p>Antes de empezar.</p>
  <h2><a href="#a">El mar</a></h2>
  <p>Azul.</p>
  <h4>Detalle</h4>
  <h3>La arena</h3>
  <p>Fina.</p>
  <h2>Vacío</h2>
</main>
<div><p>Fuera del contenido.</p></div>
''');
      expect(
        [for (final c in book.chapters!) c.title],
        ['Guía', 'El mar', 'La arena'],
      );
      expect(
        [for (final c in book.chapters!) c.paragraphs],
        [
          ['Antes de empezar.'],
          ['Azul.', 'Detalle'],
          ['Fina.'],
        ],
      );
    });

    test('no headings, or only one, stays flat', () {
      expect(_parse('<p>Uno.</p><p>Dos.</p>').chapters, isNull);
      final one = _parse('<h1>Otra cosa</h1><h2>Solo uno</h2><p>Texto.</p>');
      expect(one.chapters, isNull);
      expect(one.paragraphs, ['Solo uno', 'Texto.']);
    });

    test('a heading with nothing under it is no chapter', () {
      final book = _parse(
        '<h2>El mar</h2><p>Azul.</p><h2>Vacío</h2><h3>La arena</h3><p>Fina.</p>',
      );
      expect([for (final c in book.chapters!) c.title], ['El mar', 'La arena']);
      expect(book.paragraphs, ['Azul.', 'Fina.']);
    });

    test('fewer than two chapters with words leave the page flat, preamble '
        'included', () {
      for (final empty in ['h2', 'h3']) {
        final book = _parse(
          '<p>Antes.</p><$empty>Vacío</$empty><h2>La arena</h2><p>Fina.</p>',
        );
        expect(book.chapters, isNull, reason: empty);
        expect(book.paragraphs, [
          'Antes.',
          'Vacío',
          'La arena',
          'Fina.',
        ], reason: empty);
        expect(book.body, book.paragraphs.join('\n\n'), reason: empty);
      }
      final none = _parse('<p>Antes.</p><h2>Uno</h2><h3>Dos</h3>');
      expect(none.chapters, isNull);
      expect(none.paragraphs, ['Antes.', 'Uno', 'Dos']);
    });

    test('content root: <main>, then role=main, then <body>', () {
      expect(_parse('<div>fuera</div><main><p>dentro</p></main>').paragraphs, [
        'dentro',
      ]);
      expect(
        _parse('<div>fuera</div><div role="main"><p>dentro</p></div>')
            .paragraphs,
        ['dentro'],
      );
      expect(_parse('<body><div>todo</div></body></html>cola').paragraphs, [
        'todo',
        'cola',
      ]);
      // An empty article does not hide the page.
      expect(_parse('<article></article><p>texto</p>').paragraphs, ['texto']);
    });

    test('survives broken markup', () {
      final book = _parse(
        '<div><p>Uno<p>Dos</div></span><p>Tres <b>cuatro</p> cinco</b>'
        '<![CDATA[<seis>]]><br x="a>b" y=\'c\' z=d> siete <? x ?></ >'
        '<textarea><p>ocho</textarea><p unclosed="',
      );
      expect(book.paragraphs.join(' / '), contains('Uno / Dos / Tres cuatro'));
      expect(book.paragraphs.join(' '), contains('<seis> siete'));
      final deep = _parse('${'<div>' * 5000}hondo${'</div>' * 5000}');
      expect(deep.paragraphs, ['hondo']);
    });

    test('what is in the head is never a paragraph, closed or not', () {
      expect(_parse('<head><title>T</title><p>Cuerpo.</p>').paragraphs, [
        'Cuerpo.',
      ]);
      expect(_parse('<html><head><title>T</title><body>Cuerpo.').paragraphs, [
        'Cuerpo.',
      ]);
    });

    test('a page without words says so', () {
      for (final html in [
        '',
        '<html><body></body></html>',
        '<nav><p>Menú</p></nav><script>x()</script>',
        '<title>Solo título</title><h1>Solo título</h1>',
      ]) {
        expect(
          () => _parse(html),
          _fails(LibraryWording.errorWebPageNoText),
          reason: html,
        );
      }
    });
  });

  group('The importer: web pages', () {
    test(
      'shows the host with no size while fetching, then the three steps',
      () async {
        final arrives = Completer<FetchedWebPage>();
        final fetcher = FakeWebPageFetcher((_) => arrives.future);
        final states = <ImportJobState>[];
        final done = _importer().importWebPage(
          Uri.parse('https://ejemplo.pr/nota'),
          fetcher: fetcher,
          jobId: 'j',
          onProgress: states.add,
        );
        await Future<void>.delayed(Duration.zero);
        expect(states.single.fileName, 'ejemplo.pr');
        expect(states.single.byteSize, 0);
        expect(states.single.step, 1);
        expect(states.single.webPage, isTrue);

        final page = fetched('https://ejemplo.pr/nota', '<p>Hola.</p>');
        arrives.complete(page);
        final result = await done;
        expect(
          [for (final s in states) (s.step, s.fileName, s.byteSize)],
          [
            (1, 'ejemplo.pr', 0),
            (2, 'ejemplo.pr', page.bytes.length),
            (3, 'ejemplo.pr', page.bytes.length),
          ],
        );
        expect(result.book.format, LibraryWording.formatWebPage);
        expect(result.book.body, 'Hola.');
        expect(fetcher.asked, [Uri.parse('https://ejemplo.pr/nota')]);
      },
    );

    test(
      'a PDF address goes through the PDF flow, titled by its path and shown '
      'under its host',
      () async {
        for (final type in ['application/pdf', null]) {
          final states = <ImportJobState>[];
          final result = await _importer().importWebPage(
            Uri.parse('https://ejemplo.pr/ir'),
            fetcher: FakeWebPageFetcher(
              (_) async => fetched(
                'https://cdn.ejemplo.pr/docs/Recetario.pdf',
                pagedPdf([textAt(72, 720, 'Arroz con gandules.')]),
                contentType: type,
              ),
            ),
            jobId: 'j',
            onProgress: states.add,
          );
          expect(result.book.format, LibraryWording.formatPdf);
          expect(result.book.title, 'Recetario');
          expect(result.book.body, 'Arroz con gandules.');
          expect(states.map((s) => s.step).toSet(), {1, 2, 3});
          expect(states.map((s) => (s.fileName, s.webPage)).toSet(), {
            ('ejemplo.pr', true),
          });
        }
      },
    );

    test(
      'plain text goes through the text file flow, in its charset',
      () async {
        final states = <ImportJobState>[];
        final result = await _importer().importWebPage(
          Uri.parse('https://ejemplo.pr/poemas/mar'),
          fetcher: FakeWebPageFetcher(
            (url) async => fetched(
              '$url',
              Uint8List.fromList(latin1.encode('El niño\nmira.\n\nEl mar.')),
              contentType: 'text/plain; charset=iso-8859-1',
            ),
          ),
          jobId: 'j',
          onProgress: states.add,
        );
        expect(states.map((s) => s.step).toSet(), {1, 2, 3});
        expect(states.map((s) => (s.fileName, s.webPage)).toSet(), {
          ('ejemplo.pr', true),
        });
        expect(result.book.format, LibraryWording.formatTxt);
        expect(result.book.title, 'mar');
        expect(result.book.body, 'El niño mira.\n\nEl mar.');
      },
    );

    test('blocked, failed, too large and unsupported answers', () async {
      Future<Object?> run(Future<FetchedWebPage> Function(Uri) answer) =>
          _importer().importWebPage(
            Uri.parse('https://ejemplo.pr'),
            fetcher: FakeWebPageFetcher(answer),
            jobId: 'j',
          );
      await expectLater(
        run((_) async => throw const WebPageBlockedException()),
        _fails(LibraryWording.errorWebPageOnWeb),
      );
      await expectLater(
        run((_) async => throw TimeoutException('slow')),
        _fails(LibraryWording.errorWebPageCouldNotOpen),
      );
      await expectLater(
        run((_) async => throw StateError('HTTP 404')),
        _fails(LibraryWording.errorWebPageCouldNotOpen),
      );
      await expectLater(
        run((url) async => fetched('$url', Uint8List(maxWebPageBytes + 1))),
        _fails(LibraryWording.errorWebPageCouldNotOpen),
      );
      await expectLater(
        run((url) async => fetched('$url', 'GIF89a', contentType: 'image/gif')),
        _fails(LibraryWording.errorWebPageUnsupported),
      );
      await expectLater(
        run((url) async => fetched('$url', '<nav>Menú</nav>')),
        _fails(LibraryWording.errorWebPageNoText),
      );
    });
  });
}
