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
