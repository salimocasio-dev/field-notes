import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coqui_platform/src/media/clip_lru_index.dart';
import 'package:coqui_platform/src/media/memory_quest_media_cache.dart';
import 'package:coqui_platform/src/media/quest_media_cache.dart';
import 'package:coqui_platform/src/media/serial_lock.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:web/web.dart' as web;

const String _clipsStore = 'clips';
const String _metaStore = 'meta';

/// The `meta` key of the highest tick ever handed out, so a version never goes back after clips are
/// removed. Not a clip id.
const String _tickKey = '\u0000tick';

/// The [QuestMediaCache] of the web: one IndexedDB database with two object stores, `clips` (key =
/// clip id, value = the bytes) and `meta` (key = clip id, value = `{ext, bytes, used}`). IndexedDB is
/// the only source of truth: every operation is one transaction that first reads the whole `meta` store
/// (a fresh LRU index) and then does its work in that same transaction, so a put is all or nothing and
/// two tabs on one database share one budget. When IndexedDB is missing, throws or cannot be opened (Safari Private
/// Browsing), the instance keeps its clips in RAM for its whole life ([MemoryQuestMediaCache],
/// capped at [questMediaMemoryMaxBytes]) and never throws for it.
class WebQuestMediaCache implements QuestMediaCache {
  WebQuestMediaCache({
    this.databaseName = 'coqui_quest_media',
    this.maxBytes = questMediaCacheMaxBytes,
    @visibleForTesting this.debugOnWrite,
    @visibleForTesting this.debugFailOpen = false,
  });

  /// The IndexedDB database's name.
  final String databaseName;

  @override
  final int maxBytes;

  /// Called right after a put's requests are made, with its transaction. For tests that abort it.
  final void Function(web.IDBTransaction transaction)? debugOnWrite;

  /// Makes the open fail, as a browser without IndexedDB does. For tests.
  final bool debugFailOpen;

  final SerialLock _lock = SerialLock();
  MemoryQuestMediaCache? _fallback;
  Future<web.IDBDatabase>? _db;
  web.IDBDatabase? _opened;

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

  Future<web.IDBDatabase> _openDb() {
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
      if (debugFailOpen) throw StateError('open refused for a test');
      final request = web.window.indexedDB.open(databaseName, 1);
      request.onupgradeneeded = ((web.Event _) {
        final db = request.result as web.IDBDatabase;
        if (!db.objectStoreNames.contains(_clipsStore)) {
          db.createObjectStore(_clipsStore);
        }
        if (!db.objectStoreNames.contains(_metaStore)) {
          db.createObjectStore(_metaStore);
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

  /// Runs [action] in a [mode] transaction over [stores]. Completes with [result] on the
  /// transaction's `complete` event; throws a [StateError] on its `error` or `abort`, or a synchronous
  /// throw.
  Future<T> _run<T>({
    required List<String> stores,
    required String mode,
    required void Function(web.IDBTransaction tx) action,
    required T Function() result,
  }) async {
    final db = await _openDb();
    final done = Completer<T>();
    web.IDBTransaction? tx;

    void fail() {
      if (done.isCompleted) return;
      final err = tx?.error;
      done.completeError(
        StateError(
          'IndexedDB transaction failed: ${err?.name}: ${err?.message}',
        ),
      );
    }

    try {
      final t = db.transaction([for (final s in stores) s.toJS].toJS, mode);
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
      action(t);
    } catch (e) {
      if (tx == null) {
        _db = null;
        _opened = null;
      } else {
        // nothing already enqueued may commit
        try {
          tx.abort();
        } catch (_) {}
      }
      if (!done.isCompleted) done.completeError(StateError('$e'));
    }
    return done.future;
  }

  JSAny _metaValue(ClipEntry e) => <String, Object>{
    'ext': e.extension,
    'bytes': e.length,
    'used': e.used,
    'ver': e.version,
  }.jsify()!;

  /// The LRU index of the `meta` records [keys] / [values] (the results of `getAllKeys` and `getAll`);
  /// a record that is not well formed is left out.
  ClipLruIndex _parse(JSAny? keys, JSAny? values) {
    final index = ClipLruIndex(maxBytes);
    if (keys == null ||
        values == null ||
        !keys.isA<JSArray>() ||
        !values.isA<JSArray>()) {
      return index;
    }
    final kl = (keys as JSArray<JSAny?>).toDart;
    final vl = (values as JSArray<JSAny?>).toDart;
    for (var i = 0; i < kl.length && i < vl.length; i++) {
      final key = kl[i];
      final val = vl[i];
      if (key == null || !key.isA<JSString>() || val == null) continue;
      if ((key as JSString).toDart == _tickKey) {
        if (val.isA<JSNumber>()) index.raiseTick((val as JSNumber).toDartInt);
        continue;
      }
      if (!val.isA<JSObject>()) continue;
      final id = (key).toDart;
      final obj = val as JSObject;
      final ext = obj.getProperty<JSAny?>('ext'.toJS);
      final bytes = obj.getProperty<JSAny?>('bytes'.toJS);
      final used = obj.getProperty<JSAny?>('used'.toJS);
      final ver = obj.getProperty<JSAny?>('ver'.toJS);
      if (ext == null || !ext.isA<JSString>()) continue;
      if (bytes == null || !bytes.isA<JSNumber>()) continue;
      if (used == null || !used.isA<JSNumber>()) continue;
      final extension = (ext as JSString).toDart;
      if (!isValidClipId(id) || !dynamicClipExtensions.contains(extension)) {
        continue;
      }
      index.load(
        ClipEntry(
          id: id,
          extension: extension,
          length: (bytes as JSNumber).toDartInt,
          used: (used as JSNumber).toDartInt,
          version: ver != null && ver.isA<JSNumber>()
              ? (ver as JSNumber).toDartInt
              : 0,
        ),
      );
    }
    return index;
  }

  /// Runs one transaction over [stores] (which include `meta`): it reads the whole `meta` store into a
  /// fresh [ClipLruIndex], then [work] issues its further requests from that read's callback, in the
  /// same transaction. A throw in [work] aborts the transaction.
  Future<T> _withIndex<T>({
    required List<String> stores,
    required String mode,
    required void Function(web.IDBTransaction tx, ClipLruIndex index) work,
    required T Function() result,
  }) => _run<T>(
    stores: stores,
    mode: mode,
    action: (tx) {
      final meta = tx.objectStore(_metaStore);
      JSAny? keys;
      final k = meta.getAllKeys();
      k.onsuccess = ((web.Event _) => keys = k.result).toJS;
      final v = meta.getAll();
      v.onsuccess = ((web.Event _) {
        try {
          work(tx, _parse(keys, v.result));
        } catch (_) {
          try {
            tx.abort();
          } catch (_) {}
        }
      }).toJS;
    },
    result: result,
  );

  /// True when IndexedDB can be opened; false (for good) when this instance keeps its clips in RAM.
  Future<bool> _idb() async {
    if (_fallback != null) return false;
    try {
      await _openDb();
      return true;
    } catch (_) {
      _fallback = MemoryQuestMediaCache(
        maxBytes: math.min(maxBytes, questMediaMemoryMaxBytes),
      );
      return false;
    }
  }

  @override
  Future<bool> putClips(List<DynamicClipBytes> clips) async {
    checkClipBatch(clips);
    return _lock.run(() async {
      if (clips.isEmpty) return true;
      if (!await _idb()) return _fallback!.putClips(clips);
      try {
        await _withIndex<void>(
          stores: [_clipsStore, _metaStore],
          mode: 'readwrite',
          work: (tx, index) {
            final clipStore = tx.objectStore(_clipsStore);
            final metaStore = tx.objectStore(_metaStore);
            // a lowered budget: the least recently used go first
            for (final e in index.trimToFit()) {
              clipStore.delete(e.id.toJS);
              metaStore.delete(e.id.toJS);
            }
            final evict = index.plan(clips);
            if (evict == null) {
              tx.abort();
              return;
            }
            for (final id in evict) {
              index.remove(id);
              clipStore.delete(id.toJS);
              metaStore.delete(id.toJS);
            }
            for (final c in clips) {
              final e = index.put(c.clipId, c.extension, c.bytes.length);
              clipStore.put(Uint8List.fromList(c.bytes).toJS, c.clipId.toJS);
              metaStore.put(_metaValue(e), c.clipId.toJS);
            }
            metaStore.put(index.tick.toJS, _tickKey.toJS);
            debugOnWrite?.call(tx);
          },
          result: () {},
        );
        return true;
      } catch (_) {
        return false;
      }
    });
  }

  @override
  Future<bool> putClip(
    String clipId,
    Uint8List bytes, {
    String extension = 'mp3',
  }) => putClips([DynamicClipBytes(clipId, bytes, extension: extension)]);

  /// The entry of [clipId] counted as a use, written back in the same transaction; with [withBytes]
  /// its bytes are read there too. Null when it is not stored.
  Future<(ClipEntry, Uint8List?)?> _use(
    String clipId, {
    required bool withBytes,
  }) async {
    ClipEntry? entry;
    JSAny? value;
    try {
      await _withIndex<void>(
        stores: withBytes ? [_clipsStore, _metaStore] : [_metaStore],
        mode: 'readwrite',
        work: (tx, index) {
          final e = index.touch(clipId);
          if (e == null) return;
          entry = e;
          tx.objectStore(_metaStore).put(_metaValue(e), clipId.toJS);
          if (withBytes) {
            final get = tx.objectStore(_clipsStore).get(clipId.toJS);
            get.onsuccess = ((web.Event _) => value = get.result).toJS;
          }
        },
        result: () {},
      );
    } catch (_) {
      return null;
    }
    final e = entry;
    if (e == null) return null;
    if (!withBytes) return (e, null);
    final v = value;
    if (v == null || !v.isA<JSUint8Array>()) return null;
    return (e, Uint8List.fromList((v as JSUint8Array).toDart));
  }

  @override
  Future<StoredClip?> find(String clipId) => _lock.run(() async {
    if (!isValidClipId(clipId)) return null;
    if (!await _idb()) return _fallback!.find(clipId);
    final r = await _use(clipId, withBytes: false);
    if (r == null) return null;
    final e = r.$1;
    return StoredClip(
      clipId: e.id,
      extension: e.extension,
      length: e.length,
      version: e.version,
    );
  });

  @override
  Future<Uint8List?> readBytes(String clipId) async =>
      (await readClip(clipId))?.bytes;

  @override
  Future<DynamicClipData?> readClip(String clipId) => _lock.run(() async {
    if (!isValidClipId(clipId)) return null;
    if (!await _idb()) return _fallback!.readClip(clipId);
    final r = await _use(clipId, withBytes: true);
    final bytes = r?.$2;
    if (r == null || bytes == null) return null;
    final e = r.$1;
    return DynamicClipData(
      StoredClip(
        clipId: e.id,
        extension: e.extension,
        length: e.length,
        version: e.version,
      ),
      bytes,
    );
  });

  @override
  Future<void> remove(String clipId) => _lock.run(() async {
    if (!isValidClipId(clipId)) return;
    if (!await _idb()) return _fallback!.remove(clipId);
    try {
      await _withIndex<void>(
        stores: [_clipsStore, _metaStore],
        mode: 'readwrite',
        work: (tx, index) {
          tx.objectStore(_clipsStore).delete(clipId.toJS);
          final meta = tx.objectStore(_metaStore);
          meta.delete(clipId.toJS);
          meta.put(index.tick.toJS, _tickKey.toJS);
        },
        result: () {},
      );
    } catch (_) {}
  });

  Future<ClipLruIndex?> _read() async {
    ClipLruIndex? got;
    try {
      await _withIndex<void>(
        stores: [_metaStore],
        mode: 'readonly',
        work: (tx, index) => got = index,
        result: () {},
      );
    } catch (_) {
      return null;
    }
    return got;
  }

  @override
  Future<List<String>> clipIds() => _lock.run(() async {
    if (!await _idb()) return _fallback!.clipIds();
    return (await _read())?.idsLruFirst ?? <String>[];
  });

  @override
  Future<int> usedBytes() => _lock.run(() async {
    if (!await _idb()) return _fallback!.usedBytes();
    return (await _read())?.usedBytes ?? 0;
  });

  @override
  Future<void> clear() => _lock.run(() async {
    if (!await _idb()) return _fallback!.clear();
    try {
      await _withIndex<void>(
        stores: [_clipsStore, _metaStore],
        mode: 'readwrite',
        work: (tx, index) {
          tx.objectStore(_clipsStore).clear();
          final meta = tx.objectStore(_metaStore);
          meta.clear();
          meta.put(index.tick.toJS, _tickKey.toJS);
        },
        result: () {},
      );
    } catch (_) {}
  });
}
