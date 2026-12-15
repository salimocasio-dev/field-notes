import 'dart:typed_data';

import 'package:coqui_platform/src/media/clip_lru_index.dart';
import 'package:coqui_platform/src/media/quest_media_cache.dart';
import 'package:coqui_platform/src/media/serial_lock.dart';

/// A [QuestMediaCache] in RAM: nothing survives the process. The web store falls back to it when
/// IndexedDB cannot be opened, and tests of other packages use it.
class MemoryQuestMediaCache implements QuestMediaCache {
  MemoryQuestMediaCache({this.maxBytes = questMediaMemoryMaxBytes})
    : _index = ClipLruIndex(maxBytes);

  @override
  final int maxBytes;

  final ClipLruIndex _index;
  final Map<String, Uint8List> _bytes = {};
  final SerialLock _lock = SerialLock();

  @override
  Future<bool> putClips(List<DynamicClipBytes> clips) async {
    checkClipBatch(clips);
    return _lock.run(() async {
      if (clips.isEmpty) return true;
      final evict = _index.plan(clips);
      if (evict == null) return false;
      for (final id in evict) {
        _index.remove(id);
        _bytes.remove(id);
      }
      for (final c in clips) {
        _index.put(c.clipId, c.extension, c.bytes.length);
        _bytes[c.clipId] = Uint8List.fromList(c.bytes);
      }
      return true;
    });
  }

  @override
  Future<bool> putClip(
    String clipId,
    Uint8List bytes, {
    String extension = 'mp3',
  }) => putClips([DynamicClipBytes(clipId, bytes, extension: extension)]);

  @override
  Future<StoredClip?> find(String clipId) => _lock.run(() async {
    final e = _index.touch(clipId);
    if (e == null) return null;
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
    final e = _index.touch(clipId);
    final bytes = _bytes[clipId];
    if (e == null || bytes == null) return null;
    return DynamicClipData(
      StoredClip(
        clipId: e.id,
        extension: e.extension,
        length: e.length,
        version: e.version,
      ),
      Uint8List.fromList(bytes),
    );
  });

  @override
  Future<void> remove(String clipId) => _lock.run(() async {
    _index.remove(clipId);
    _bytes.remove(clipId);
  });

  @override
  Future<List<String>> clipIds() => _lock.run(() async => _index.idsLruFirst);

  @override
  Future<int> usedBytes() => _lock.run(() async => _index.usedBytes);

  @override
  Future<void> clear() => _lock.run(() async {
    _index.clear();
    _bytes.clear();
  });
}
