import 'dart:convert';

/// The longest base64url part of a book file name. Keeps the whole name
/// (`<part>.book`, plus a temp suffix) far below the 255-byte file name limit.
const int _maxEncodedIdLength = 200;

/// Throws [ArgumentError] when [id] cannot name a book (it is empty).
void checkBookId(String id) {
  if (id.isEmpty) {
    throw ArgumentError.value(id, 'id', 'a book id must not be empty');
  }
}

/// The file name of the book [id] in an app-private folder.
///
/// The id is base64url-encoded (no padding), so the name only has `A-Z a-z 0-9
/// - _`: no `/`, `\`, `.` or `..` can reach a path, and two ids never share a
/// name (the mapping is injective). Throws [ArgumentError] for an empty id or
/// one whose name would be too long.
String bookFileName(String id) {
  checkBookId(id);
  final encoded = base64Url.encode(utf8.encode(id)).replaceAll('=', '');
  if (encoded.length > _maxEncodedIdLength) {
    throw ArgumentError.value(id, 'id', 'too long for a file name');
  }
  return '$encoded.book';
}
