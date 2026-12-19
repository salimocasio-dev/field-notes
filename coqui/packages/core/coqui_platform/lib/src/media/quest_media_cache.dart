import 'dart:convert';
import 'dart:typed_data';

/// The most bytes a quest media cache keeps: 50 MiB.
const int questMediaCacheMaxBytes = 50 * 1024 * 1024;

/// The most bytes the in-memory fallback keeps (used when the platform store cannot open): 8 MiB.
const int questMediaMemoryMaxBytes = 8 * 1024 * 1024;

/// The most decoded dynamic clips a `GraphClipPlayer` keeps in RAM.
const int defaultMaxDynamicBuffers = 24;

/// The file extensions a dynamic clip may have (lower case, no dot).
const Set<String> dynamicClipExtensions = {'mp3', 'm4a', 'aac', 'wav', 'ogg'};

/// The longest clip id, in UTF-8 bytes. Its hex name is then at most 200 characters.
const int maxClipIdBytes = 100;

/// Throws [ArgumentError] when [id] cannot name a dynamic clip: it is empty, or it is longer than
/// [maxClipIdBytes] in UTF-8.
void checkClipId(String id) {
  if (id.isEmpty) {
    throw ArgumentError.value(id, 'clipId', 'a clip id must not be empty');
  }
  if (id.startsWith('\u0000')) {
    throw ArgumentError.value(id, 'clipId', 'must not start with U+0000');
  }
  if (utf8.encode(id).length > maxClipIdBytes) {
    throw ArgumentError.value(
      id,
      'clipId',
      'longer than $maxClipIdBytes bytes in UTF-8',
    );
  }
}

/// True when [id] passes [checkClipId].
bool isValidClipId(String id) {
  try {
    checkClipId(id);
    return true;
  } on ArgumentError {
    return false;
  }
}

/// The lower-case hex of [id]'s UTF-8 bytes: only `0-9 a-f`, so no `/`, `\`, `.` or `..` can reach a
/// path, and two ids never share a name. Throws [ArgumentError] as [checkClipId] does.
String clipHexName(String id) {
  checkClipId(id);
  return utf8.encode(id).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}

/// One stored dynamic clip (a line made at run time, not in the course catalog).
class StoredClip {
  const StoredClip({
    required this.clipId,
    required this.extension,
    required this.length,
    required this.version,
    this.path,
  });

  final String clipId;

  /// One of [dynamicClipExtensions].
  final String extension;

  /// The clip's size in bytes.
  final int length;

  /// Changes on every put of this id, always to a higher number than any version the id had in this
  /// store: a player that decoded an older version knows it is stale.
  final int version;

  /// A local file that plays it (phone store); null on the web and in memory.
  final String? path;
}

/// A stored clip and its bytes, from one consistent read.
class DynamicClipData {
  const DynamicClipData(this.clip, this.bytes);

  final StoredClip clip;
  final Uint8List bytes;
}

/// One clip to store.
class DynamicClipBytes {
  DynamicClipBytes(this.clipId, this.bytes, {this.extension = 'mp3'});

  final String clipId;
  final Uint8List bytes;

  /// One of [dynamicClipExtensions] (checked by `putClips`).
  final String extension;
}

/// Where a clip player finds clips the course catalog does not know.
abstract interface class DynamicClipSource {
  /// The clip's entry, or null when it is not stored. Counts as a use (LRU).
  Future<StoredClip?> find(String clipId);

  /// The clip's bytes, or null when it is not stored or cannot be read. Counts as a use (LRU).
  Future<Uint8List?> readBytes(String clipId);

  /// The clip's entry (with its version) and its bytes from ONE consistent read, or null when it is
  /// not stored or cannot be read. Counts as a use (LRU).
  Future<DynamicClipData?> readClip(String clipId);
}

/// A byte-budgeted LRU store of dynamic clips.
abstract interface class QuestMediaCache implements DynamicClipSource {
  int get maxBytes;

  /// Stores every clip in [clips] or none. Gives false (and changes nothing) when they cannot all be
  /// kept: together larger than [maxBytes], a full disk / QuotaExceededError, any failed write.
  /// Makes room by evicting least-recently-used clips that are not in [clips]. A clip id already
  /// stored is replaced. The stored clips become the most recently used, in list order.
  /// Throws [ArgumentError] (before changing anything) for a bad id (empty, > 100 UTF-8 bytes),
  /// an extension outside [dynamicClipExtensions], an empty `bytes`, or the same id twice in [clips].
  Future<bool> putClips(List<DynamicClipBytes> clips);

  Future<bool> putClip(
    String clipId,
    Uint8List bytes, {
    String extension = 'mp3',
  });

  Future<void> remove(String clipId);

  /// Stored ids, least recently used first.
  Future<List<String>> clipIds();

  Future<int> usedBytes();

  Future<void> clear();
}

/// Throws [ArgumentError] for the first thing wrong in [clips] (see [QuestMediaCache.putClips]).
void checkClipBatch(List<DynamicClipBytes> clips) {
  final seen = <String>{};
  for (final c in clips) {
    checkClipId(c.clipId);
    if (!dynamicClipExtensions.contains(c.extension)) {
      throw ArgumentError.value(
        c.extension,
        'extension',
        'not one of $dynamicClipExtensions',
      );
    }
    if (c.bytes.isEmpty) {
      throw ArgumentError.value(c.bytes, 'bytes', 'must not be empty');
    }
    if (!seen.add(c.clipId)) {
      throw ArgumentError.value(c.clipId, 'clipId', 'given twice');
    }
  }
}
