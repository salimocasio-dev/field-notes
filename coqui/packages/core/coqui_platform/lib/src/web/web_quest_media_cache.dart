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

/// The [QuestMediaCache] of the web: one IndexedDB database with two object stores, `clips` (key =
/// clip id, value = the bytes) and `meta` (key = clip id, value = `{ext, bytes, used}`). Every put is
/// one transaction over both stores, so it is all or nothing; the in-memory index changes only when the
/// transaction completes. When IndexedDB is missing, throws or cannot be opened (Safari Private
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
  ClipLruIndex? _index;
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
      }
      if (!done.isCompleted) done.completeError(StateError('$e'));
    }
    return done.future;
  }

  JSAny _metaValue(ClipEntry e) => <String, Object>{
    'ext': e.extension,
    'bytes': e.length,
    'used': e.used,
  }.jsify()!;

  /// The index from the `meta` store; null when IndexedDB cannot be used (the instance then keeps its
  /// clips in RAM). Inside [_lock] only.
  Future<ClipLruIndex?> _ready() async {
    if (_fallback != null) return null;
    final have = _index;
    if (have != null) return have;
    try {
      JSAny? keys;
      JSAny? values;
      await _run<void>(
        stores: [_metaStore],
        mode: 'readonly',
        action: (tx) {
          final store = tx.objectStore(_metaStore);
          final k = store.getAllKeys();
          k.onsuccess = ((web.Event _) => keys = k.result).toJS;
          final v = store.getAll();
          v.onsuccess = ((web.Event _) => values = v.result).toJS;
        },
        result: () {},
      );
      final index = ClipLruIndex(maxBytes);
      final ks = keys;
      final vs = values;
      if (ks != null && vs != null && ks.isA<JSArray>() && vs.isA<JSArray>()) {
        final kl = (ks as JSArray<JSAny?>).toDart;
        final vl = (vs as JSArray<JSAny?>).toDart;
        for (var i = 0; i < kl.length && i < vl.length; i++) {
          final key = kl[i];
          final val = vl[i];
          if (key == null || !key.isA<JSString>() || val == null) continue;
          if (!val.isA<JSObject>()) continue;
          final id = (key as JSString).toDart;
          final obj = val as JSObject;
          final ext = obj.getProperty<JSAny?>('ext'.toJS);
          final bytes = obj.getProperty<JSAny?>('bytes'.toJS);
          final used = obj.getProperty<JSAny?>('used'.toJS);
          if (ext == null || !ext.isA<JSString>()) continue;
          if (bytes == null || !bytes.isA<JSNumber>()) continue;
          if (used == null || !used.isA<JSNumber>()) continue;
          final extension = (ext as JSString).toDart;
          if (!isValidClipId(id) ||
              !dynamicClipExtensions.contains(extension)) {
            continue;
          }
          index.load(
            ClipEntry(
              id: id,
              extension: extension,
              length: (bytes as JSNumber).toDartInt,
              used: (used as JSNumber).toDartInt,
            ),
          );
        }
      }
      // a lowered budget: evict the least recently used until it fits, and persist
      final over = index.trimToFit();
      if (over.isNotEmpty) {
        try {
          await _run<void>(
            stores: [_clipsStore, _metaStore],
            mode: 'readwrite',
            action: (tx) {
              for (final e in over) {
                tx.objectStore(_clipsStore).delete(e.id.toJS);
                tx.objectStore(_metaStore).delete(e.id.toJS);
              }
            },
            result: () {},
          );
        } catch (_) {}
      }
      return _index = index;
    } catch (_) {
      _fallback = MemoryQuestMediaCache(
        maxBytes: math.min(maxBytes, questMediaMemoryMaxBytes),
      );
      return null;
    }
  }

  @override
  Future<bool> putClips(List<DynamicClipBytes> clips) async {
    checkClipBatch(clips);
    return _lock.run(() async {
      if (clips.isEmpty) return true;
      final index = await _ready();
      if (index == null) return _fallback!.putClips(clips);
      final evict = index.plan(clips);
      if (evict == null) return false;
      try {
        final next = index.copy();
        for (final id in evict) {
          next.remove(id);
        }
        final puts = <ClipEntry>[
          for (final c in clips)
            next.put(c.clipId, c.extension, c.bytes.length),
        ];
        await _run<void>(
          stores: [_clipsStore, _metaStore],
          mode: 'readwrite',
          action: (tx) {
            final clipStore = tx.objectStore(_clipsStore);
            final metaStore = tx.objectStore(_metaStore);
            for (final id in evict) {
              clipStore.delete(id.toJS);
              metaStore.delete(id.toJS);
            }
            for (var i = 0; i < clips.length; i++) {
              clipStore.put(
                Uint8List.fromList(clips[i].bytes).toJS,
                clips[i].clipId.toJS,
              );
              metaStore.put(_metaValue(puts[i]), clips[i].clipId.toJS);
            }
            debugOnWrite?.call(tx);
          },
          result: () => _index = next,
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

  /// Writes one clip's `meta` after a use; a failure is ignored.
  void _persistUse(ClipEntry e) {
    unawaited(
      _lock.run(() async {
        try {
          await _run<void>(
            stores: [_metaStore],
            mode: 'readwrite',
            action: (tx) {
              tx.objectStore(_metaStore).put(_metaValue(e), e.id.toJS);
            },
            result: () {},
          );
        } catch (_) {}
      }),
    );
  }

  @override
  Future<StoredClip?> find(String clipId) => _lock.run(() async {
    if (!isValidClipId(clipId)) return null;
    final index = await _ready();
    if (index == null) return _fallback!.find(clipId);
    final e = index.touch(clipId);
    if (e == null) return null;
    _persistUse(e);
    return StoredClip(clipId: e.id, extension: e.extension, length: e.length);
  });

  @override
  Future<Uint8List?> readBytes(String clipId) => _lock.run(() async {
    if (!isValidClipId(clipId)) return null;
    final index = await _ready();
    if (index == null) return _fallback!.readBytes(clipId);
    final e = index.touch(clipId);
    if (e == null) return null;
    _persistUse(e);
    try {
      JSAny? value;
      await _run<void>(
        stores: [_clipsStore],
        mode: 'readonly',
        action: (tx) {
          final get = tx.objectStore(_clipsStore).get(clipId.toJS);
          get.onsuccess = ((web.Event _) => value = get.result).toJS;
        },
        result: () {},
      );
      final v = value;
      if (v == null || !v.isA<JSUint8Array>()) return null;
      return Uint8List.fromList((v as JSUint8Array).toDart);
    } catch (_) {
      return null;
    }
  });

  @override
  Future<void> remove(String clipId) => _lock.run(() async {
    if (!isValidClipId(clipId)) return;
    final index = await _ready();
    if (index == null) return _fallback!.remove(clipId);
    if (index.get(clipId) == null) return;
    try {
      await _run<void>(
        stores: [_clipsStore, _metaStore],
        mode: 'readwrite',
        action: (tx) {
          tx.objectStore(_clipsStore).delete(clipId.toJS);
          tx.objectStore(_metaStore).delete(clipId.toJS);
        },
        result: () => index.remove(clipId),
      );
    } catch (_) {}
  });

  @override
  Future<List<String>> clipIds() => _lock.run(() async {
    final index = await _ready();
    if (index == null) return _fallback!.clipIds();
    return index.idsLruFirst;
  });

  @override
  Future<int> usedBytes() => _lock.run(() async {
    final index = await _ready();
    if (index == null) return _fallback!.usedBytes();
    return index.usedBytes;
  });

  @override
  Future<void> clear() => _lock.run(() async {
    final index = await _ready();
    if (index == null) return _fallback!.clear();
    try {
      await _run<void>(
        stores: [_clipsStore, _metaStore],
        mode: 'readwrite',
        action: (tx) {
          tx.objectStore(_clipsStore).clear();
          tx.objectStore(_metaStore).clear();
        },
        result: index.clear,
      );
    } catch (_) {}
  });
}
