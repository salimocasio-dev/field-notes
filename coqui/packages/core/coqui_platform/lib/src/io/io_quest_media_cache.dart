import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:coqui_platform/src/media/clip_lru_index.dart';
import 'package:coqui_platform/src/media/quest_media_cache.dart';
import 'package:coqui_platform/src/media/serial_lock.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path_provider/path_provider.dart';

/// The folder of the dynamic clips in a phone build: `coqui_quest_media` inside the app's private
/// application support folder, from path_provider (never the temporary folder, which the system may
/// empty at any time).
Future<Directory> defaultQuestMediaDirectory({
  @visibleForTesting
  Future<Directory> Function() supportDirectory =
      getApplicationSupportDirectory,
}) async {
  final support = await supportDirectory();
  return Directory('${support.path}/coqui_quest_media');
}

// errno: no such file or directory.
const int _enoent = 2;
const String _indexName = 'index.json';
final RegExp _clipFileName = RegExp(r'^[0-9a-f]+-[0-9]+\.[a-z0-9]+$');

/// The [QuestMediaCache] of a phone build: one app-private file per clip in one folder, and an
/// `index.json` that says which files are kept and how recently each was used. A clip file is
/// `<hex(id)>-<generation>.<ext>`, so a new write never overwrites a file the index still points to.
/// The index's atomic rename is the commit point of every change; files nobody points to are removed
/// the next time the folder is opened. The folder is looked up at the first use and a failed lookup
/// or open is tried again at the next call; while it fails `find` and `readBytes` give null and
/// `putClips` gives false.
class IoQuestMediaCache implements QuestMediaCache {
  /// A store over the folder [root], known now.
  IoQuestMediaCache(Directory root, {int maxBytes = questMediaCacheMaxBytes})
    : this.resolving(() async => root, maxBytes: maxBytes);

  /// A store whose folder is looked up at the first use.
  IoQuestMediaCache.resolving(
    Future<Directory> Function() resolve, {
    this.maxBytes = questMediaCacheMaxBytes,
  }) : _resolve = resolve;

  @override
  final int maxBytes;

  final Future<Directory> Function() _resolve;
  final SerialLock _lock = SerialLock();
  Directory? _root;
  ClipLruIndex? _index;
  int _seq = 0;
  bool _persistQueued = false;

  String _unique() => '${DateTime.now().microsecondsSinceEpoch}-${_seq++}';

  /// The index, opening the folder the first time (inside [_lock] only). Null when it cannot be opened.
  Future<ClipLruIndex?> _open() async {
    final have = _index;
    if (have != null) return have;
    try {
      final root = await _resolve();
      await root.create(recursive: true);
      final index = await _load(root);
      _root = root;
      return _index = index;
    } catch (_) {
      return null;
    }
  }

  Future<ClipLruIndex> _load(Directory root) async {
    final files = <File>[];
    await for (final e in root.list(followLinks: false)) {
      if (e is File) files.add(e);
    }
    String nameOf(File f) => f.path.split(Platform.pathSeparator).last;

    final parsed = await _readIndex(root);
    if (parsed == null) {
      // missing index: empty; unreadable index: empty too, and every file in the folder is junk
      for (final f in files) {
        await _deleteQuietly(f);
      }
      return ClipLruIndex(maxBytes);
    }
    final index = parsed;
    var changed = false;
    final referenced = <String>{};
    for (final e in index.entriesLruFirst) {
      final name = e.file;
      var ok = false;
      if (name != null) {
        final f = File('${root.path}/$name');
        try {
          ok = await f.exists() && await f.length() == e.length;
        } catch (_) {}
      }
      if (ok) {
        referenced.add(e.file!);
      } else {
        index.remove(e.id);
        changed = true;
      }
    }
    for (final f in files) {
      final name = nameOf(f);
      if (name == _indexName || referenced.contains(name)) continue;
      await _deleteQuietly(f);
    }
    for (final e in index.trimToFit()) {
      referenced.remove(e.file);
      await _deleteQuietly(File('${root.path}/${e.file}'));
      changed = true;
    }
    if (changed) {
      try {
        await _writeIndex(root, index);
      } catch (_) {}
    }
    return index;
  }

  /// The saved index; an empty one when there is no index file; null when it is verified corrupt (not
  /// text, not JSON, or the wrong shape). Any other failure to read the file throws: the open fails and
  /// nothing is deleted.
  Future<ClipLruIndex?> _readIndex(Directory root) async {
    final f = File('${root.path}/$_indexName');
    final List<int> raw;
    try {
      raw = await f.readAsBytes();
    } on FileSystemException catch (e) {
      if (e.osError?.errorCode == _enoent) return ClipLruIndex(maxBytes);
      rethrow;
    }
    final String text;
    try {
      text = utf8.decode(raw);
    } on FormatException {
      return null;
    }
    try {
      final json = jsonDecode(text);
      if (json is! Map || json['v'] != 1) return null;
      final tick = json['tick'];
      final clips = json['clips'];
      if (tick is! int || tick < 0 || clips is! List) return null;
      final index = ClipLruIndex(maxBytes)..raiseTick(tick);
      for (final c in clips) {
        if (c is! Map) return null;
        final id = c['id'];
        final file = c['file'];
        final ext = c['ext'];
        final bytes = c['bytes'];
        final used = c['used'];
        final ver = c['ver'];
        if (id is! String ||
            file is! String ||
            ext is! String ||
            bytes is! int ||
            used is! int) {
          return null;
        }
        if (!isValidClipId(id) ||
            !dynamicClipExtensions.contains(ext) ||
            bytes <= 0 ||
            used < 0 ||
            !_clipFileName.hasMatch(file) ||
            !file.endsWith('.$ext') ||
            index.get(id) != null) {
          return null;
        }
        index.load(
          ClipEntry(
            id: id,
            extension: ext,
            length: bytes,
            used: used,
            version: ver is int && ver >= 0 ? ver : used,
            file: file,
          ),
        );
      }
      return index;
    } catch (_) {
      return null;
    }
  }

  /// Writes [index] to `index.json` through a temporary file and a rename.
  Future<void> _writeIndex(Directory root, ClipLruIndex index) async {
    final json = jsonEncode({
      'v': 1,
      'tick': index.tick,
      'clips': [
        for (final e in index.entriesLruFirst)
          {
            'id': e.id,
            'file': e.file,
            'ext': e.extension,
            'bytes': e.length,
            'used': e.used,
            'ver': e.version,
          },
      ],
    });
    final tmp = File('${root.path}/$_indexName.${_unique()}.tmp');
    try {
      await tmp.writeAsString(json, flush: true);
      await tmp.rename('${root.path}/$_indexName');
    } catch (_) {
      await _deleteQuietly(tmp);
      rethrow;
    }
  }

  Future<void> _deleteQuietly(File f) async {
    try {
      await f.delete();
    } catch (_) {}
  }

  /// Queues one write of the index (several uses before it runs share one write); a failure is ignored.
  void _persistLater() {
    if (_persistQueued) return;
    _persistQueued = true;
    unawaited(
      _lock.run(() async {
        _persistQueued = false;
        final root = _root;
        final index = _index;
        if (root == null || index == null) return;
        try {
          await _writeIndex(root, index);
        } catch (_) {}
      }),
    );
  }

  @override
  Future<bool> putClips(List<DynamicClipBytes> clips) async {
    checkClipBatch(clips);
    return _lock.run(() async {
      if (clips.isEmpty) return true;
      final index = await _open();
      if (index == null) return false;
      final evict = index.plan(clips);
      if (evict == null) return false;
      final root = _root!;
      final created = <File>[];
      try {
        await root.create(recursive: true);
        final next = index.copy();
        final oldFiles = <String>[];
        for (final id in evict) {
          final old = next.remove(id)?.file;
          if (old != null) oldFiles.add(old);
        }
        for (final c in clips) {
          final old = next.get(c.clipId)?.file;
          if (old != null) oldFiles.add(old);
          final name =
              '${clipHexName(c.clipId)}-${next.nextTick}.${c.extension}';
          final tmp = File('${root.path}/$name.${_unique()}.tmp');
          created.add(tmp);
          await tmp.writeAsBytes(c.bytes, flush: true);
          final done = await tmp.rename('${root.path}/$name');
          created
            ..remove(tmp)
            ..add(done);
          next.put(c.clipId, c.extension, c.bytes.length, file: name);
        }
        await _writeIndex(root, next);
        _index = next;
        for (final name in oldFiles) {
          await _deleteQuietly(File('${root.path}/$name'));
        }
        return true;
      } catch (_) {
        for (final f in created) {
          await _deleteQuietly(f);
        }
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

  /// The entry of [clipId] counted as a use, its file checked; null (and the entry dropped) when the
  /// file has gone.
  Future<ClipEntry?> _use(String clipId) async {
    if (!isValidClipId(clipId)) return null;
    final index = await _open();
    final entry = index?.touch(clipId);
    if (index == null || entry == null) return null;
    final f = File('${_root!.path}/${entry.file}');
    var exists = false;
    try {
      exists = await f.exists();
    } catch (_) {}
    if (!exists) {
      index.remove(clipId);
    }
    _persistLater();
    return exists ? entry : null;
  }

  StoredClip _stored(ClipEntry e) => StoredClip(
    clipId: e.id,
    extension: e.extension,
    length: e.length,
    version: e.version,
    path: '${_root!.path}/${e.file}',
  );

  @override
  Future<StoredClip?> find(String clipId) => _lock.run(() async {
    final e = await _use(clipId);
    return e == null ? null : _stored(e);
  });

  @override
  Future<Uint8List?> readBytes(String clipId) async =>
      (await readClip(clipId))?.bytes;

  @override
  Future<DynamicClipData?> readClip(String clipId) => _lock.run(() async {
    final e = await _use(clipId);
    if (e == null) return null;
    try {
      final bytes = await File('${_root!.path}/${e.file}').readAsBytes();
      return DynamicClipData(_stored(e), bytes);
    } catch (_) {
      return null;
    }
  });

  @override
  Future<void> remove(String clipId) => _lock.run(() async {
    if (!isValidClipId(clipId)) return;
    final index = await _open();
    final old = index?.get(clipId);
    if (index == null || old == null) return;
    try {
      final next = index.copy()..remove(clipId);
      await _writeIndex(_root!, next);
      _index = next;
      await _deleteQuietly(File('${_root!.path}/${old.file}'));
    } catch (_) {}
  });

  @override
  Future<List<String>> clipIds() => _lock.run(() async {
    final index = await _open();
    return index == null ? <String>[] : index.idsLruFirst;
  });

  @override
  Future<int> usedBytes() => _lock.run(() async {
    final index = await _open();
    return index?.usedBytes ?? 0;
  });

  @override
  Future<void> clear() => _lock.run(() async {
    final index = await _open();
    if (index == null) return;
    try {
      final next = ClipLruIndex(maxBytes)..raiseTick(index.tick);
      await _writeIndex(_root!, next);
      final old = index.entriesLruFirst;
      _index = next;
      for (final e in old) {
        await _deleteQuietly(File('${_root!.path}/${e.file}'));
      }
    } catch (_) {}
  });
}
