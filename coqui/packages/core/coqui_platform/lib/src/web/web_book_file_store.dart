import 'dart:async';
import 'dart:js_interop';

import 'package:coqui_contracts/coqui_contracts.dart'
    show BookFileStore, BookStorageFullException, ListableBookFileStore;
import 'package:coqui_platform/src/books/book_ids.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:web/web.dart' as web;

const String _storeName = 'books';

/// What a failed IndexedDB write of book [id] becomes: a
/// [BookStorageFullException] for the browser's `QuotaExceededError`, a
/// [StateError] for anything else.
Object bookWriteError(String id, String? name, String? message) {
  if (name == 'QuotaExceededError') {
    return BookStorageFullException(id, message);
  }
  return StateError('IndexedDB write of book "$id" failed: $name: $message');
}

/// The [BookFileStore] of the web: one IndexedDB database, one object store
/// (`books`, key = book id, value = the body). IndexedDB transactions are
/// atomic, so a failed or aborted put leaves the earlier body.
class WebBookFileStore implements BookFileStore, ListableBookFileStore {
  WebBookFileStore({
    this.databaseName = 'coqui_books',
    @visibleForTesting this.debugOnWrite,
  });

  /// The IndexedDB database's name.
  final String databaseName;

  /// Called right after the write's `put` request is made, with its
  /// transaction. For tests that abort it.
  final void Function(web.IDBTransaction transaction)? debugOnWrite;

  Future<web.IDBDatabase>? _db;

  web.IDBDatabase? _opened;

  /// Drops the cached connection if it is [db], so the next call reopens.
  void _forget(web.IDBDatabase db) {
    if (identical(_opened, db)) {
      _opened = null;
      _db = null;
    }
  }

  /// Closes the cached connection, as the browser may do. For tests.
  @visibleForTesting
  void debugCloseConnection() {
    final db = _opened;
    if (db == null) return;
    db.close();
    _forget(db);
  }

  Future<web.IDBDatabase> _open() {
    final cached = _db;
    if (cached != null) return cached;
    final future = _openDatabase();
    _db = future;
    future.then<void>(
      (_) {},
      onError: (Object _) {
        if (identical(_db, future)) _db = null;
      },
    );
    return future;
  }

  Future<web.IDBDatabase> _openDatabase() {
    final done = Completer<web.IDBDatabase>();
    void fail(String why) {
      if (!done.isCompleted) {
        done.completeError(
          StateError('IndexedDB "$databaseName" could not be opened: $why'),
        );
      }
    }

    try {
      final request = web.window.indexedDB.open(databaseName, 1);
      request.onupgradeneeded = ((web.Event _) {
        final db = request.result as web.IDBDatabase;
        if (!db.objectStoreNames.contains(_storeName)) {
          db.createObjectStore(_storeName);
        }
      }).toJS;
      request.onsuccess = ((web.Event _) {
        if (done.isCompleted) return;
        final db = request.result as web.IDBDatabase;
        db.onversionchange = ((web.Event _) {
          db.close();
          _forget(db);
        }).toJS;
        db.onclose = ((web.Event _) => _forget(db)).toJS;
        _opened = db;
        done.complete(db);
      }).toJS;
      request.onerror = ((web.Event _) {
        fail('${request.error?.name}: ${request.error?.message}');
      }).toJS;
      request.onblocked = ((web.Event _) => fail('blocked')).toJS;
    } catch (e) {
      fail('$e');
    }
    return done.future;
  }

  /// Runs [action] in a [mode] transaction. Completes with [result] on the
  /// transaction's `complete` event (that is when it is committed). On its
  /// `error` or `abort` event, or a synchronous throw, throws what [onError]
  /// makes of the DOM error's name and message.
  Future<T> _run<T>({
    required String mode,
    required web.IDBRequest Function(
      web.IDBObjectStore store,
      web.IDBTransaction tx,
    )
    action,
    required T Function() result,
    required Object Function(String? name, String? message) onError,
  }) async {
    final db = await _open();
    final done = Completer<T>();
    web.IDBTransaction? tx;
    web.IDBRequest? request;

    void fail() {
      if (done.isCompleted) return;
      final err = tx?.error ?? request?.error;
      done.completeError(onError(err?.name, err?.message));
    }

    try {
      final t = db.transaction(_storeName.toJS, mode);
      tx = t;
      t.oncomplete = ((web.Event _) {
        if (done.isCompleted) return;
        try {
          done.complete(result());
        } catch (e) {
          done.completeError(e);
        }
      }).toJS;
      t.onerror = ((web.Event _) => fail()).toJS;
      t.onabort = ((web.Event _) => fail()).toJS;
      request = action(t.objectStore(_storeName), t);
    } catch (e) {
      if (tx == null) {
        _db = null;
        _opened = null;
      }
      if (!done.isCompleted) done.completeError(onError(null, '$e'));
    }
    return done.future;
  }

  @override
  Future<void> writeBook(String id, String content) async {
    checkBookId(id);
    await _run<void>(
      mode: 'readwrite',
      action: (store, tx) {
        final put = store.put(content.toJS, id.toJS);
        debugOnWrite?.call(tx);
        return put;
      },
      result: () {},
      onError: (name, message) => bookWriteError(id, name, message),
    );
  }

  @override
  Future<String?> readBook(String id) async {
    checkBookId(id);
    JSAny? value;
    return _run<String?>(
      mode: 'readonly',
      action: (store, tx) {
        final get = store.get(id.toJS);
        get.onsuccess = ((web.Event _) => value = get.result).toJS;
        return get;
      },
      result: () {
        final v = value;
        if (v == null || v.isUndefinedOrNull) return null;
        if (v.isA<JSString>()) return (v as JSString).toDart;
        throw StateError('Book "$id" is stored as something that is not text');
      },
      onError: (name, message) =>
          StateError('IndexedDB read of book "$id" failed: $name: $message'),
    );
  }

  @override
  Future<void> deleteBook(String id) async {
    checkBookId(id);
    await _run<void>(
      mode: 'readwrite',
      action: (store, tx) => store.delete(id.toJS),
      result: () {},
      onError: (name, message) =>
          StateError('IndexedDB delete of book "$id" failed: $name: $message'),
    );
  }

  @override
  Future<List<String>> bookIds() {
    JSAny? keys;
    return _run<List<String>>(
      mode: 'readonly',
      action: (store, tx) {
        final get = store.getAllKeys();
        get.onsuccess = ((web.Event _) => keys = get.result).toJS;
        return get;
      },
      result: () {
        final k = keys;
        if (k == null || !k.isA<JSArray>()) {
          throw StateError('IndexedDB did not list the book ids');
        }
        return [
          for (final key in (k as JSArray<JSAny?>).toDart)
            if (key != null && key.isA<JSString>()) (key as JSString).toDart,
        ];
      },
      onError: (name, message) =>
          StateError('IndexedDB listing of books failed: $name: $message'),
    );
  }
}
