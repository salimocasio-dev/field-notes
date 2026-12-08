import 'package:coqui_contracts/coqui_contracts.dart';

/// Where the strings are kept: the browser's localStorage on the web, shared_preferences in a phone
/// build. Reads are synchronous (the phone's is loaded once, when the storage is opened).
abstract interface class StringBackend {
  String? read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);

  /// Every raw key the backend holds, as a new collection (a snapshot). Throws
  /// when it cannot list; a failed listing is never reported as empty.
  Iterable<String> keys();
}

/// The app's storage, one [KeyValueStore] per space. A space is a key prefix:
///
/// - [progress], the shared progress store's space, has no prefix: the store writes its own key,
///   `coqui.palabras.v1`, and that is the key in storage, where the old app left it.
/// - [space] `name` is the prefix `coqui.<name>.`. So the old app's own keys are simply there:
///   `coqui.juego.ult` is key `ult` in space `juego`, `coqui.juego.mem` is key `mem` in space `juego`,
///   `coqui.leer.tam` is key `tam` in space `leer`.
///
/// Keys are only removed when [SpaceStore.delete] is explicitly called.
class CoquiStorage {
  CoquiStorage(this.backend);

  final StringBackend backend;

  /// The shared progress store's space (`PalabrasStore` writes `coqui.palabras.v1` into it).
  late final SpaceStore progress = SpaceStore(backend, '');

  final Map<String, SpaceStore> _spaces = {};

  /// A feature's own space: keys under `coqui.<name>.`. [name] is letters, digits, `_` or `-`.
  SpaceStore space(String name) {
    if (!RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(name)) {
      throw ArgumentError.value(
        name,
        'name',
        'a space is letters, digits, _ or -',
      );
    }
    return _spaces[name] ??= SpaceStore(backend, 'coqui.$name.');
  }
}

/// One space: every key read, written, and deleted under [prefix].
class SpaceStore
    implements KeyValueStore, DeletableKeyValueStore, ListableKeyValueStore {
  SpaceStore(this.backend, this.prefix);

  final StringBackend backend;
  final String prefix;

  @override
  String? read(String key) => backend.read('$prefix$key');

  @override
  Future<void> write(String key, String value) =>
      backend.write('$prefix$key', value);

  @override
  Future<void> delete(String key) => backend.delete('$prefix$key');

  /// The keys of this space, [prefix] stripped, as a new list. Only keys that
  /// start with `coqui.` ([kBackupKeyPrefix]) are listed, so a key another
  /// library wrote (`flutter.x`) never is. The [CoquiStorage.progress] space
  /// has no prefix, so it lists every `coqui.*` key, including
  /// `coqui.palabras.v1` and `coqui.hablaprueba.run`: leaving those out is the
  /// caller's job (`isBackupKey`). Throws when the backend cannot list.
  @override
  List<String> keys() => [
    for (final k in backend.keys())
      if (k.startsWith(kBackupKeyPrefix) && k.startsWith(prefix))
        k.substring(prefix.length),
  ];
}
