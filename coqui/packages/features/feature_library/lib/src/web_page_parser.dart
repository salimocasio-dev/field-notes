/// Web pages: the address the learner types or shares, what it answers with,
/// and the words of an HTML page.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:coqui_contracts/coqui_contracts.dart'
    hide ImportFilePicker, PickedImportFile;
import 'package:feature_library/src/book_importer.dart';
import 'package:feature_library/src/reading.dart';
import 'package:feature_library/src/text_encodings.dart';
import 'package:feature_library/src/wording.dart';
import 'package:xml/xml.dart';

/// The largest web address body the importer reads.
const int maxWebPageBytes = 20 * 1024 * 1024;

/// How deep elements may nest before later ones stop holding children.
const int _maxHtmlDepth = 256;

/// Shared text with at most this many words beside its one address is a link.
const int _maxWordsBesideLink = 30;

// ---------------------------------------------------------------------------
// Addresses
// ---------------------------------------------------------------------------

final RegExp _anySpaceRe = RegExp(r'\s');
final RegExp _manySpacesRe = RegExp(r'[\s ]+');

// A name before a colon is a scheme, unless a port number follows.
final RegExp _schemeRe = RegExp(r'^[A-Za-z][A-Za-z0-9+.-]*:(?!\d)');

/// The web address [typed], with `https://` put in front when it has no
/// scheme, or null when it is not one.
Uri? parseWebPageAddress(String typed) {
  final trimmed = typed.trim();
  if (trimmed.isEmpty || trimmed.contains(_anySpaceRe)) return null;
  final uri = Uri.tryParse(
    _schemeRe.hasMatch(trimmed) ? trimmed : 'https://$trimmed',
  );
  if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
    return null;
  }
  final host = uri.host;
  if (host.contains('%')) return null;
  if (host != 'localhost') {
    final labels = host.split('.');
    if (labels.length < 2 || labels.any((l) => l.isEmpty)) return null;
  }
  return uri;
}

final RegExp _httpAddressRe = RegExp(
  r'https?://[^\s<>"]+',
  caseSensitive: false,
);
final RegExp _wordRe = RegExp(r'[\p{L}\p{N}]', unicode: true);

/// The address in shared [text] when the text is one http(s) address with at
/// most a few words beside it; null when the text is words to read.
String? sharedWebAddress(String text) {
  final trimmed = text.trim();
  final matches = _httpAddressRe.allMatches(trimmed).toList();
  if (matches.length != 1) return null;
  var address = matches.single[0]!;
  // The sentence's own punctuation is not part of the address.
  int count(String c) => c.allMatches(address).length;
  while (address.isNotEmpty) {
    final last = address[address.length - 1];
    final trailing =
        '.,;:!?\'»”’'.contains(last) ||
        (last == ')' && count(')') > count('(')) ||
        (last == ']' && count(']') > count('[')) ||
        (last == '}' && count('}') > count('{'));
    if (!trailing) break;
    address = address.substring(0, address.length - 1);
  }
  final start = matches.single.start;
  final rest = trimmed.replaceRange(start, start + address.length, ' ');
  final words = rest.split(_manySpacesRe).where(_wordRe.hasMatch).length;
  return words <= _maxWordsBesideLink ? address : null;
}

/// The file name a fetched document goes by: the address's last path segment,
/// or its host, ending in [extension].
String webFileName(Uri url, String extension) {
  String? segment;
  try {
    segment = url.pathSegments.where((s) => s.trim().isNotEmpty).lastOrNull;
  } on FormatException {
    segment = null;
  }
  final base = segment ?? url.host;
  return base.toLowerCase().endsWith('.$extension') ? base : '$base.$extension';
}

// ---------------------------------------------------------------------------
// What an address answered with
// ---------------------------------------------------------------------------

/// The kinds of answer the importer can read, and the rest.
enum WebContentKind { pdf, text, html, unsupported }

/// What a body is, from its Content-Type header, or else from how it starts.
WebContentKind webContentKind(String? contentType, Uint8List bytes) {
  final type = (contentType ?? '').split(';').first.trim().toLowerCase();
  final head = latin1
      .decode(Uint8List.sublistView(bytes, 0, bytes.length.clamp(0, 2048)))
      .toLowerCase();
  if (type == 'application/pdf' || head.startsWith('%pdf-')) {
    return WebContentKind.pdf;
  }
  if (type == 'text/plain') return WebContentKind.text;
  if (type == 'text/html' ||
      type == 'application/xhtml+xml' ||
      head.contains('<html') ||
      head.contains('<!doctype html')) {
    return WebContentKind.html;
  }
  return WebContentKind.unsupported;
}

final RegExp _headerCharsetRe = RegExp(
  r'''charset\s*=\s*["']?\s*([A-Za-z0-9_.:-]+)''',
  caseSensitive: false,
);
final RegExp _metaCharsetRe = RegExp(
  r'''<meta\s[^>]*?charset\s*=\s*["']?\s*([A-Za-z0-9_.:-]+)''',
  caseSensitive: false,
);

/// The charset a Content-Type header names, in lower case, or null.
String? headerCharset(String? contentType) => contentType == null
    ? null
    : _headerCharsetRe.firstMatch(contentType)?[1]?.toLowerCase();

/// [bytes] as text in [charset]. An unknown charset is read as UTF-8, and
/// bytes that do not fit become replacement characters.
String decodeCharset(Uint8List bytes, String? charset) {
  final String text;
  switch (charset) {
    case 'iso-8859-1' || 'iso_8859-1' || 'latin1':
      text = latin1.decode(bytes);
    case 'windows-1252' || 'cp1252':
      text = String.fromCharCodes([
        for (final b in bytes) windows1252High[b] ?? b,
      ]);
    case 'us-ascii' || 'ascii':
      text = ascii.decode(bytes, allowInvalid: true);
    default:
      text = utf8.decode(bytes, allowMalformed: true);
  }
  return text.startsWith('﻿') ? text.substring(1) : text;
}

/// An HTML body as text: the header's charset, else the page's own `<meta>`,
/// else UTF-8.
String _decodeHtml(Uint8List bytes, String? contentType) {
  var charset = headerCharset(contentType);
  if (charset == null) {
    final head = latin1.decode(
      Uint8List.sublistView(bytes, 0, bytes.length.clamp(0, 2048)),
    );
    charset = _metaCharsetRe.firstMatch(head)?[1]?.toLowerCase();
  }
  return decodeCharset(bytes, charset);
}

// ---------------------------------------------------------------------------
// A tolerant HTML tree
// ---------------------------------------------------------------------------

sealed class _Node {}

final class _Text extends _Node {
  _Text(this.text);
  final String text;
}

final class _Element extends _Node {
  _Element(this.name, [this.attributes = const {}]);
  final String name;
  final Map<String, String> attributes;
  final List<_Node> children = [];
}

const Set<String> _voidElements = {
  'area',
  'base',
  'br',
  'col',
  'command',
  'embed',
  'frame',
  'hr',
  'img',
  'input',
  'keygen',
  'link',
  'meta',
  'param',
  'source',
  'track',
  'wbr',
};

const Set<String> _rawTextElements = {'script', 'style', 'textarea', 'title'};

const Set<String> _headingElements = {'h1', 'h2', 'h3', 'h4', 'h5', 'h6'};

/// Elements that start a paragraph of their own.
const Set<String> _blockElements = {
  'address',
  'article',
  'aside',
  'blockquote',
  'body',
  'caption',
  'center',
  'dd',
  'details',
  'div',
  'dl',
  'dt',
  'fieldset',
  'figcaption',
  'figure',
  'footer',
  'header',
  'hr',
  'html',
  'legend',
  'li',
  'main',
  'menu',
  'nav',
  'ol',
  'p',
  'section',
  'summary',
  'table',
  'tbody',
  'td',
  'tfoot',
  'th',
  'thead',
  'tr',
  'ul',
};

/// An open `<p>` is closed by a new block, unless one of these is nearer.
final Set<String> _paragraphBoundaries = _blockElements.difference(const {'p'});

/// What may sit in `<head>`; anything else ends it, closed or not.
const Set<String> _headElements = {
  'base',
  'head',
  'html',
  'link',
  'meta',
  'noscript',
  'script',
  'style',
  'template',
  'title',
};

const Set<String> _removedElements = {
  // Never shown on the page.
  'head',
  'title',
  'script',
  'style',
  'noscript',
  'template',
  'svg',
  'math',
  'iframe',
  'nav',
  'header',
  'footer',
  'aside',
  'form',
  'button',
  'select',
};

const Set<String> _removedRoles = {
  'navigation',
  'banner',
  'contentinfo',
  'complementary',
};

final RegExp _entityRe = RegExp(
  r'&(#[xX][0-9A-Fa-f]{1,8}|#[0-9]{1,8}|[A-Za-z][A-Za-z0-9]{0,31});',
);

String _decodeEntities(String raw) {
  if (!raw.contains('&')) return raw;
  return raw.replaceAllMapped(_entityRe, (m) {
    final body = m[1]!;
    if (!body.startsWith('#')) {
      return const XmlDefaultEntityMapping.html5().decodeEntity(body) ?? m[0]!;
    }
    final hex = body.startsWith('#x') || body.startsWith('#X');
    var code = int.parse(body.substring(hex ? 2 : 1), radix: hex ? 16 : 10);
    // Pages write Windows-1252 numbers where Unicode has control codes.
    code = windows1252High[code] ?? code;
    final valid =
        code > 0 && code <= 0x10FFFF && !(code >= 0xD800 && code <= 0xDFFF);
    return String.fromCharCode(valid ? code : 0xFFFD);
  });
}

bool _isLetter(int c) => (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A);

bool _isHtmlSpace(int c) =>
    c == 0x20 || c == 0x0A || c == 0x0D || c == 0x09 || c == 0x0C;

/// Reads [html] the forgiving way a browser does: unclosed and stray tags are
/// not errors.
_Element _parseHtml(String html) {
  final root = _Element('#root');
  final stack = <_Element>[root];
  final length = html.length;

  void addText(String text) {
    if (text.isNotEmpty) stack.last.children.add(_Text(text));
  }

  /// Closes the nearest open element named in [names], unless one named in
  /// [boundaries] is nearer.
  void closeOpen(Set<String> names, Set<String> boundaries) {
    for (var i = stack.length - 1; i > 0; i--) {
      if (names.contains(stack[i].name)) {
        stack.removeRange(i, stack.length);
        return;
      }
      if (boundaries.contains(stack[i].name)) return;
    }
  }

  void open(_Element element, {required bool selfClosing}) {
    final name = element.name;
    if (!_headElements.contains(name)) closeOpen(const {'head'}, const {});
    if (_blockElements.contains(name) || _headingElements.contains(name)) {
      closeOpen(const {'p'}, _paragraphBoundaries);
    }
    switch (name) {
      case 'li':
        closeOpen(const {'li'}, const {'ul', 'ol', 'menu'});
      case 'dt' || 'dd':
        closeOpen(const {'dt', 'dd'}, const {'dl'});
      case 'tr':
        closeOpen(const {'tr'}, const {'table'});
      case 'td' || 'th':
        closeOpen(const {'td', 'th'}, const {'tr', 'table'});
    }
    stack.last.children.add(element);
    if (!selfClosing &&
        !_voidElements.contains(name) &&
        stack.length < _maxHtmlDepth) {
      stack.add(element);
    }
  }

  /// The index just after the next `>` from [from].
  int pastTag(int from) {
    final end = html.indexOf('>', from);
    return end < 0 ? length : end + 1;
  }

  var i = 0;
  while (i < length) {
    final less = html.indexOf('<', i);
    if (less < 0) {
      addText(_decodeEntities(html.substring(i)));
      break;
    }
    if (less > i) addText(_decodeEntities(html.substring(i, less)));
    if (html.startsWith('<!--', less)) {
      final end = html.indexOf('-->', less + 2);
      i = end < 0 ? length : end + 3;
      continue;
    }
    if (html.startsWith('<![CDATA[', less)) {
      final end = html.indexOf(']]>', less + 9);
      addText(html.substring(less + 9, end < 0 ? length : end));
      i = end < 0 ? length : end + 3;
      continue;
    }
    final next = less + 1 < length ? html.codeUnitAt(less + 1) : 0;
    if (next == 0x21 || next == 0x3F) {
      i = pastTag(less + 1);
      continue;
    }
    var at = less + 1;
    final closing = next == 0x2F;
    if (closing) at++;
    if (at >= length || !_isLetter(html.codeUnitAt(at))) {
      if (closing) {
        i = pastTag(at);
      } else {
        addText('<');
        i = less + 1;
      }
      continue;
    }
    bool endsName(int c) => _isHtmlSpace(c) || c == 0x2F || c == 0x3E;
    final nameStart = at;
    while (at < length && !endsName(html.codeUnitAt(at))) {
      at++;
    }
    final name = html.substring(nameStart, at).toLowerCase();
    if (closing) {
      // What follows `</body>` still belongs to the page.
      if (name != 'body' && name != 'html') {
        closeOpen({name}, const {});
      }
      i = pastTag(at);
      continue;
    }

    final attributes = <String, String>{};
    var selfClosing = false;
    while (at < length) {
      final c = html.codeUnitAt(at);
      if (c == 0x3E) break;
      if (_isHtmlSpace(c) || c == 0x2F) {
        selfClosing = c == 0x2F;
        at++;
        continue;
      }
      selfClosing = false;
      final keyStart = at++;
      while (at < length &&
          !endsName(html.codeUnitAt(at)) &&
          html.codeUnitAt(at) != 0x3D) {
        at++;
      }
      final key = html.substring(keyStart, at).toLowerCase();
      while (at < length && _isHtmlSpace(html.codeUnitAt(at))) {
        at++;
      }
      var value = '';
      if (at < length && html.codeUnitAt(at) == 0x3D) {
        at++;
        while (at < length && _isHtmlSpace(html.codeUnitAt(at))) {
          at++;
        }
        if (at < length &&
            (html.codeUnitAt(at) == 0x22 || html.codeUnitAt(at) == 0x27)) {
          final quote = html[at];
          final end = html.indexOf(quote, at + 1);
          value = html.substring(at + 1, end < 0 ? length : end);
          at = end < 0 ? length : end + 1;
        } else {
          final valueStart = at;
          while (at < length &&
              !_isHtmlSpace(html.codeUnitAt(at)) &&
              html.codeUnitAt(at) != 0x3E) {
            at++;
          }
          value = html.substring(valueStart, at);
        }
      }
      attributes.putIfAbsent(key, () => _decodeEntities(value));
    }
    i = at < length ? at + 1 : length;

    final element = _Element(name, attributes);
    open(element, selfClosing: selfClosing);
    if (_rawTextElements.contains(name) && !selfClosing) {
      final end =
          RegExp(
            '</$name(?=[\\s/>])',
            caseSensitive: false,
          ).allMatches(html, i).firstOrNull?.start ??
          length;
      final raw = html.substring(i, end);
      final decoded = name == 'title' || name == 'textarea';
      element.children.add(_Text(decoded ? _decodeEntities(raw) : raw));
      if (identical(stack.last, element)) stack.removeLast();
      i = end < length ? pastTag(end) : length;
    }
  }
  return root;
}

// ---------------------------------------------------------------------------
// The page's words
// ---------------------------------------------------------------------------

bool _isRemoved(_Element element) =>
    _removedElements.contains(element.name) ||
    element.attributes.containsKey('hidden') ||
    element.attributes['aria-hidden']?.trim().toLowerCase() == 'true' ||
    _removedRoles.contains(element.attributes['role']?.trim().toLowerCase());

final RegExp _invisibleRe = RegExp(
  r'[\u0000-\u0008\u000E-\u001F\u007F-\u009F­​﻿]',
);

String _collapse(String raw) =>
    raw.replaceAll(_invisibleRe, '').replaceAll(_manySpacesRe, ' ').trim();

/// Every element under [from] in page order, leaving out what [skip] names.
Iterable<_Element> _elements(
  _Element from,
  bool Function(_Element) skip,
) sync* {
  for (final child in from.children) {
    if (child is! _Element || skip(child)) continue;
    yield child;
    yield* _elements(child, skip);
  }
}

/// All the visible text inside [element]; [lineBreak] stands for each `<br>`.
void _collectText(_Element element, StringBuffer out, String lineBreak) {
  for (final child in element.children) {
    switch (child) {
      case _Text(:final text):
        out.write(text);
      case _Element():
        if (_isRemoved(child)) continue;
        if (child.name == 'br') {
          out.write(lineBreak);
          continue;
        }
        final block = _blockElements.contains(child.name);
        if (block) out.write(lineBreak);
        _collectText(child, out, lineBreak);
        if (block) out.write(lineBreak);
    }
  }
}

String _textOf(_Element element) {
  final out = StringBuffer();
  _collectText(element, out, ' ');
  return _collapse(out.toString());
}

/// One paragraph of the page; [heading] is 1 to 6 for a heading, else 0.
typedef _Block = ({String text, int heading});

List<_Block> _blocks(_Element root) {
  final out = <_Block>[];
  final buffer = StringBuffer();

  void add(String raw, [int heading = 0]) {
    final text = _collapse(raw);
    if (text.isNotEmpty) out.add((text: text, heading: heading));
  }

  void flush() {
    add(buffer.toString());
    buffer.clear();
  }

  void walk(_Element element) {
    for (final child in element.children) {
      switch (child) {
        case _Text(:final text):
          buffer.write(text);
        case _Element():
          if (_isRemoved(child)) continue;
          if (child.name == 'br') {
            buffer.write(' ');
          } else if (_headingElements.contains(child.name)) {
            flush();
            add(_textOf(child), int.parse(child.name.substring(1)));
          } else if (child.name == 'pre') {
            flush();
            final lines = StringBuffer();
            _collectText(child, lines, '\n');
            lines.toString().split('\n').forEach(add);
          } else if (_blockElements.contains(child.name)) {
            flush();
            walk(child);
            flush();
          } else {
            walk(child);
          }
      }
    }
  }

  if (_headingElements.contains(root.name)) {
    add(_textOf(root), int.parse(root.name.substring(1)));
  } else {
    walk(root);
  }
  flush();
  return out;
}

/// The element holding the page's own text.
_Element _contentRoot(_Element document) {
  final visible = _elements(document, _isRemoved).toList();
  _Element? article;
  var longest = 0;
  for (final element in visible) {
    if (element.name != 'article') continue;
    final length = _textOf(element).length;
    if (length > longest) {
      article = element;
      longest = length;
    }
  }
  return article ??
      visible.where((e) => e.name == 'main').firstOrNull ??
      visible
          .where((e) => e.attributes['role']?.trim().toLowerCase() == 'main')
          .firstOrNull ??
      visible.where((e) => e.name == 'body').firstOrNull ??
      document;
}

/// Reads an HTML page into a [ParsedBook]: its title and author, its
/// paragraphs, and chapters where two headings or more have words under them.
ParsedBook parseWebPage({
  required Uint8List bytes,
  required String? contentType,
  required Uri url,
  required Language language,
}) {
  final document = _parseHtml(_decodeHtml(bytes, contentType));
  final everything = _elements(
    document,
    (e) => e.name == 'svg' || e.name == 'math' || e.name == 'template',
  ).toList();

  String? meta(String key, List<String> attributes) {
    for (final element in everything) {
      if (element.name != 'meta') continue;
      if (!attributes.any(
        (a) => element.attributes[a]?.trim().toLowerCase() == key,
      )) {
        continue;
      }
      final content = _collapse(element.attributes['content'] ?? '');
      if (content.isNotEmpty) return content;
    }
    return null;
  }

  String? firstText(String name) => everything
      .where((e) => e.name == name)
      .map(_textOf)
      .where((text) => text.isNotEmpty)
      .firstOrNull;

  final title =
      meta('og:title', const ['property', 'name']) ??
      firstText('title') ??
      firstText('h1') ??
      url.host;
  final author = meta('author', const ['name']);

  final root = _contentRoot(document);
  final titleKey = title.toLowerCase();
  final blocks = [
    for (final block in _blocks(root))
      if (block.heading != 1 || block.text.toLowerCase() != titleKey) block,
  ];
  if (blocks.isEmpty) {
    throw const ImportFailure(LibraryWording.errorWebPageNoText);
  }

  bool startsChapter(_Block b) => b.heading == 2 || b.heading == 3;
  List<ReadingChapter>? chapters;
  if (blocks.where(startsChapter).length >= 2) {
    final preamble = <String>[];
    final headed = <({String title, List<String> paragraphs})>[];
    for (final block in blocks) {
      if (startsChapter(block)) {
        headed.add((title: block.text, paragraphs: <String>[]));
      } else if (headed.isEmpty) {
        preamble.add(block.text);
      } else {
        headed.last.paragraphs.add(block.text);
      }
    }
    final filled = [
      for (final chapter in headed)
        if (chapter.paragraphs.isNotEmpty)
          ReadingChapter(
            label: null,
            title: chapter.title,
            paragraphs: chapter.paragraphs,
          ),
    ];
    // One chapter with words in it is no division: the page stays flat.
    if (filled.length >= 2) {
      chapters = [
        if (preamble.isNotEmpty)
          ReadingChapter(label: null, title: title, paragraphs: preamble),
        ...filled,
      ];
    }
  }

  final paragraphs = chapters != null
      ? [for (final c in chapters) ...c.paragraphs]
      : [for (final b in blocks) b.text];
  final body = paragraphs.join('\n\n');
  return ParsedBook(
    title: title,
    author: author,
    paragraphs: paragraphs,
    body: body,
    chapters: chapters,
    format: LibraryWording.formatWebPage,
    byteSize: bytes.length,
    estimatedPages: estimateBookPagesFromText(
      ReadingText(
        id: '${personalBookPrefix}preview',
        title: title,
        author: author,
        body: body,
        generated: false,
        chapters: chapters,
      ),
      language,
    ),
  );
}
