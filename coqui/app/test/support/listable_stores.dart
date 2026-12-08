// Stores that can list what they hold, for the backup file's tests: a string store and a book store with counted writes
// and deletes and failures a test can switch on.
import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_testing/coqui_testing.dart';

/// A [FakeKeyValueStore] that lists its keys, counts deletes, and can fail or ignore writes of chosen keys.
class ListableFakeKeyValueStore extends FakeKeyValueStore
    implements ListableKeyValueStore {
  ListableFakeKeyValueStore([super.values]);

  /// Every delete, in order.
  final List<String> deletes = [];

  /// Writes of these keys throw.
  final Set<String> failWriteOf = {};

  /// The next write of each of these keys stores the wrong text (the value and a `!`), once: a write that did not
  /// stick, as a read-back sees it.
  final Set<String> garbleNextWriteOf = {};

  /// Deletes of these keys throw.
  final Set<String> failDeleteOf = {};

  @override
  Iterable<String> keys() => values.keys.toList();

  @override
  Future<void> write(String key, String value) async {
    if (failWriteOf.contains(key)) throw StateError('write of $key failed');
    await super.write(key, garbleNextWriteOf.remove(key) ? '$value!' : value);
  }

  @override
  Future<void> delete(String key) async {
    if (failDeleteOf.contains(key)) throw StateError('delete of $key failed');
    deletes.add(key);
    await super.delete(key);
  }

  /// Forget the writes and deletes so far.
  void resetCounts() {
    writes.clear();
    deletes.clear();
  }
}

/// A [FakeBookFileStore] that lists its ids, counts writes and deletes, and can fail chosen ids.
class ListableFakeBookFileStore extends FakeBookFileStore
    implements ListableBookFileStore {
  ListableFakeBookFileStore({super.books});

  /// Writes of these ids throw.
  final Set<String> failWriteOf = {};

  /// Deletes of these ids throw.
  final Set<String> failDeleteOf = {};

  /// Every write, in order, as the id.
  final List<String> bookWrites = [];

  /// Every delete, in order, as the id.
  final List<String> bookDeletes = [];

  @override
  Future<List<String>> bookIds() async => books.keys.toList();

  @override
  Future<void> writeBook(String id, String content) async {
    if (failWriteOf.contains(id)) throw StateError('write of book $id failed');
    bookWrites.add(id);
    await super.writeBook(id, content);
  }

  @override
  Future<void> deleteBook(String id) async {
    if (failDeleteOf.contains(id)) {
      throw StateError('delete of book $id failed');
    }
    bookDeletes.add(id);
    await super.deleteBook(id);
  }

  /// Forget the writes and deletes so far.
  void resetCounts() {
    bookWrites.clear();
    bookDeletes.clear();
  }
}
