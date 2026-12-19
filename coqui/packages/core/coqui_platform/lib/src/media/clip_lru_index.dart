import 'package:coqui_platform/src/media/quest_media_cache.dart';

/// One clip in a [ClipLruIndex].
class ClipEntry {
  ClipEntry({
    required this.id,
    required this.extension,
    required this.length,
    required this.used,
    required this.version,
    this.file,
  });

  final String id;
  final String extension;
  final int length;

  /// The file name in a phone store's folder; null elsewhere.
  final String? file;

  /// The tick of the put that stored this clip; never changes by a use.
  final int version;

  /// The tick of the clip's last use: a higher tick is more recent.
  int used;

  ClipEntry copy() => ClipEntry(
    id: id,
    extension: extension,
    length: length,
    used: used,
    version: version,
    file: file,
  );
}

/// The bookkeeping of a byte-budgeted LRU store: which clips are kept, their sizes and how recently
/// each was used. Pure Dart; the memory, phone and web stores share it. Recency is a counter ([tick]),
/// never the wall clock.
class ClipLruIndex {
  ClipLruIndex(this.maxBytes);

  final int maxBytes;
  final Map<String, ClipEntry> _entries = {};
  int _tick = 0;

  /// The last tick handed out.
  int get tick => _tick;

  /// The tick the next use or put gets.
  int get nextTick => _tick + 1;

  int get usedBytes => _entries.values.fold(0, (a, e) => a + e.length);

  int get count => _entries.length;

  ClipEntry? get(String id) => _entries[id];

  /// The entries, least recently used first.
  List<ClipEntry> get entriesLruFirst =>
      _entries.values.toList()..sort((a, b) => a.used.compareTo(b.used));

  /// The ids, least recently used first.
  List<String> get idsLruFirst => [for (final e in entriesLruFirst) e.id];

  /// A copy to change and then keep (or drop) as a whole.
  ClipLruIndex copy() {
    final c = ClipLruIndex(maxBytes).._tick = _tick;
    for (final e in _entries.values) {
      c._entries[e.id] = e.copy();
    }
    return c;
  }

  /// Sets the tick to at least [value] (used when loading a saved index).
  void raiseTick(int value) {
    if (value > _tick) _tick = value;
  }

  /// Adds an entry as it was saved, with its own [ClipEntry.used].
  void load(ClipEntry e) {
    _entries[e.id] = e;
    if (e.used > _tick) _tick = e.used;
    if (e.version > _tick) _tick = e.version;
  }

  /// Stores or replaces [id] as the most recently used clip.
  ClipEntry put(String id, String extension, int length, {String? file}) {
    final tick = ++_tick;
    final e = ClipEntry(
      id: id,
      extension: extension,
      length: length,
      used: tick,
      version: tick,
      file: file,
    );
    _entries[id] = e;
    return e;
  }

  /// Counts a use of [id]: it becomes the most recently used. Null when it is not kept.
  ClipEntry? touch(String id) {
    final e = _entries[id];
    if (e != null) e.used = ++_tick;
    return e;
  }

  ClipEntry? remove(String id) => _entries.remove(id);

  void clear() => _entries.clear();

  /// The ids to evict (least recently used first, never one in [batch]) so that [batch] fits, or null
  /// when [batch] alone is larger than [maxBytes]. A clip of [batch] already kept frees its old size.
  /// Changes nothing.
  List<String>? plan(List<DynamicClipBytes> batch) {
    var incoming = 0;
    var freed = 0;
    final inBatch = <String>{};
    for (final c in batch) {
      incoming += c.bytes.length;
      inBatch.add(c.clipId);
      freed += _entries[c.clipId]?.length ?? 0;
    }
    if (incoming > maxBytes) return null;
    var total = usedBytes - freed + incoming;
    final evict = <String>[];
    if (total <= maxBytes) return evict;
    for (final e in entriesLruFirst) {
      if (inBatch.contains(e.id)) continue;
      evict.add(e.id);
      total -= e.length;
      if (total <= maxBytes) break;
    }
    return evict;
  }

  /// Removes least recently used entries until the total fits [maxBytes]; gives the entries removed.
  List<ClipEntry> trimToFit() {
    final out = <ClipEntry>[];
    var total = usedBytes;
    for (final e in entriesLruFirst) {
      if (total <= maxBytes) break;
      _entries.remove(e.id);
      total -= e.length;
      out.add(e);
    }
    return out;
  }
}
