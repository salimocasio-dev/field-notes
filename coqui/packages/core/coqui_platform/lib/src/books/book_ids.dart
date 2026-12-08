import 'dart:convert';

/// The longest book id, in UTF-8 bytes. Its hex name is then at most 200
/// characters, far below the 255-byte file name limit even with a temp suffix.
const int maxBookIdBytes = 100;

/// Throws [ArgumentError] when [id] cannot name a book: it is empty, or it is
/// longer than [maxBookIdBytes] in UTF-8. The web and phone stores share this.
void checkBookId(String id) {
  if (id.isEmpty) {
    throw ArgumentError.value(id, 'id', 'a book id must not be empty');
  }
  if (utf8.encode(id).length > maxBookIdBytes) {
    throw ArgumentError.value(
      id,
      'id',
      'longer than $maxBookIdBytes bytes in UTF-8',
    );
  }
}

/// The file name of the book [id] in an app-private folder.
///
/// The name is the lower-case hex of the id's UTF-8 bytes plus `.book`, so it
/// only has `0-9 a-f`: no `/`, `\`, `.` or `..` can reach a path, two ids never
/// share a name (the mapping is injective), and names stay distinct on
/// case-insensitive file systems. Throws [ArgumentError] as [checkBookId] does.
String bookFileName(String id) {
  checkBookId(id);
  final hex = utf8
      .encode(id)
      .map((b) => b.toRadixString(16).padLeft(2, '0'))
      .join();
  return '$hex.book';
}

/// The book id whose [bookFileName] is [name], or null when [name] is not
/// exactly such a name: temporary files (`<hex>.book.<n>.tmp`), upper-case hex,
/// an odd length, no hex, bytes that are not UTF-8, an id the rules refuse, and
/// foreign files all give null.
String? bookIdFromFileName(String name) {
  const ext = '.book';
  if (!name.endsWith(ext)) return null;
  final hex = name.substring(0, name.length - ext.length);
  if (hex.isEmpty ||
      hex.length.isOdd ||
      !RegExp(r'^[0-9a-f]+$').hasMatch(hex)) {
    return null;
  }
  final bytes = [
    for (var i = 0; i < hex.length; i += 2)
      int.parse(hex.substring(i, i + 2), radix: 16),
  ];
  final String id;
  try {
    id = utf8.decode(bytes);
  } on FormatException {
    return null;
  }
  try {
    return bookFileName(id) == name ? id : null;
  } on ArgumentError {
    return null;
  }
}
