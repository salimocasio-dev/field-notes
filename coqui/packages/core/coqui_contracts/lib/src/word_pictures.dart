import 'package:collection/collection.dart';
import 'package:coqui_contracts/src/course.dart';

/// Path under `historia/` for the Repaso word picture index
/// (`libros/word_assets/index.json`).
///
/// Individual pictures live at `libros/word_assets/<slug>.png`; each
/// [WordPictureEntry.image] carries the `word_assets/<slug>.png` prefix
/// relative to `libros/`, which `ReviewModule.imageUrl`
/// (`defaultBookImageUrl` -> `libros/<path>`) resolves directly.
const String wordPictureIndexPath = 'libros/word_assets/index.json';

/// One entry in the Repaso word picture index (`libros/word_assets/index.json`).
final class WordPictureEntry {
  const WordPictureEntry({
    required this.word,
    required this.place,
    required this.picturable,
    this.image,
    this.espera,
  });

  /// Required relative path prefix under `libros/` for dedicated word pictures.
  static const String assetPrefix = 'word_assets/';

  /// Sentinel value for [espera] when a picturable word is awaiting a pose.
  static const String waitingPose = 'pose';

  static final RegExp _assetPathPattern = RegExp(
    r'^word_assets/[a-z0-9_-]+\.png$',
  );

  /// Validates that [path] is a safe relative dedicated word-asset path
  /// (`word_assets/<slug>.png`, lowercase ASCII slug with `.png` extension).
  ///
  /// Rejects nested paths, uppercase/non-slug characters, query/fragment
  /// suffixes (`?`, `#`), path traversal (including percent-encoded `%2e%2e`),
  /// backslashes, and story-book paths (`img/...`, `libros/...`).
  static bool isValidAssetPath(String path) =>
      _assetPathPattern.hasMatch(path.trim());

  /// Parses one entry from `libros/word_assets/index.json`.
  ///
  /// A non-null `img` string with an invalid path is intentionally preserved
  /// during JSON parsing and fails closed via [hasPicture] (`false`) and
  /// [picturePath] (`null`), so a single bad path never causes the entire
  /// index to fail to load while still blocking non-dedicated assets.
  factory WordPictureEntry.fromJson(Map<String, dynamic> j) {
    final word = j['w'];
    if (word is! String || word.trim().isEmpty) {
      throw FormatException('word picture entry: invalid "w": $word');
    }
    final place = j['lugar'];
    if (place is! String || place.trim().isEmpty) {
      throw FormatException(
        'word picture entry ($word): invalid "lugar": $place',
      );
    }
    final picturable = j['picturable'];
    if (picturable is! bool) {
      throw FormatException(
        'word picture entry ($word): invalid "picturable": $picturable',
      );
    }
    final image = j['img'];
    if (image is! String?) {
      throw FormatException(
        'word picture entry ($word): invalid "img": $image',
      );
    }
    final Object? rawEspera = j['espera'];
    final String? espera;
    if (rawEspera == null) {
      espera = null;
    } else if (rawEspera is String && rawEspera.trim().isNotEmpty) {
      espera = rawEspera;
    } else {
      throw FormatException(
        'word picture entry ($word): invalid "espera": $rawEspera',
      );
    }
    return WordPictureEntry(
      word: word,
      place: place,
      picturable: picturable,
      image: image,
      espera: espera,
    );
  }

  /// Tracked word (`w`), exact spelling with accents/punctuation.
  final String word;

  /// Place id (`lugar`).
  final String place;

  /// Whether this word can be drawn as a concrete picture (`picturable`).
  final bool picturable;

  /// Relative path under `libros/` (`img`), e.g. `word_assets/casa.png`.
  final String? image;

  /// Optional wait reason (`espera`), e.g. `'pose'`.
  final String? espera;

  /// Whether this entry has a valid dedicated word picture to display.
  bool get hasPicture =>
      picturable && image != null && isValidAssetPath(image!);

  /// Trimmed relative path when [hasPicture] is `true`, otherwise `null`.
  String? get picturePath => hasPicture ? image!.trim() : null;

  /// Whether this entry is waiting on a character pose (`espera == 'pose'`).
  bool get isWaitingForPose => espera == waitingPose;

  /// Serializes this entry matching `content/word_assets/draw.js` output.
  Map<String, dynamic> toJson() => {
    'w': word,
    'lugar': place,
    'picturable': picturable,
    'img': image,
    'espera': ?espera,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is WordPictureEntry &&
          word == other.word &&
          place == other.place &&
          picturable == other.picturable &&
          image == other.image &&
          espera == other.espera;

  @override
  int get hashCode => Object.hash(word, place, picturable, image, espera);

  @override
  String toString() =>
      'WordPictureEntry(word: $word, place: $place, picturable: $picturable, '
      'image: $image, espera: $espera)';
}

/// Parsed index from `libros/word_assets/index.json`.
final class WordPictureIndex {
  /// Builds an unmodifiable [WordPictureIndex], rejecting duplicate [entries].
  WordPictureIndex({required List<WordPictureEntry> entries})
    : entries = List<WordPictureEntry>.unmodifiable(entries),
      byWord = _buildByWord(entries);

  /// Expected schema version (`v`).
  static const int version = 1;

  /// Empty [WordPictureIndex].
  static final WordPictureIndex empty = WordPictureIndex(entries: const []);

  static Map<String, WordPictureEntry> _buildByWord(
    List<WordPictureEntry> entries,
  ) {
    final map = <String, WordPictureEntry>{};
    for (final entry in entries) {
      if (map.containsKey(entry.word)) {
        throw ArgumentError.value(
          entry.word,
          'entries',
          'Duplicate word picture entry for "${entry.word}"',
        );
      }
      map[entry.word] = entry;
    }
    return Map<String, WordPictureEntry>.unmodifiable(map);
  }

  /// Parses `libros/word_assets/index.json` into a [WordPictureIndex].
  factory WordPictureIndex.fromJson(Map<String, dynamic> j) {
    if (j['v'] != version) {
      throw FormatException(
        'word_assets/index.json: version ${j['v']}, not $version',
      );
    }
    final rawEntries = j['palabras'];
    if (rawEntries is! List) {
      throw const FormatException(
        'word_assets/index.json: expected list for "palabras"',
      );
    }
    final parsed = <WordPictureEntry>[];
    final seen = <String>{};
    for (final item in rawEntries) {
      if (item is! Map) {
        throw const FormatException(
          'word_assets/index.json: entry must be a JSON object',
        );
      }
      final entry = WordPictureEntry.fromJson(Map<String, dynamic>.from(item));
      if (!seen.add(entry.word)) {
        throw FormatException(
          'word_assets/index.json: duplicate word "${entry.word}"',
        );
      }
      parsed.add(entry);
    }
    return WordPictureIndex(entries: parsed);
  }

  /// Entries in index / repaso order (unmodifiable).
  final List<WordPictureEntry> entries;

  /// Entries keyed by exact [WordPictureEntry.word] (unmodifiable).
  ///
  /// Lookup uses exact UTF-16 string equality with no Unicode normalization;
  /// callers and index producers (`repaso.json` / `draw.js`) must use
  /// canonical NFC strings, keeping accented pairs like `bebé` and `bebe`
  /// distinct.
  final Map<String, WordPictureEntry> byWord;

  /// Returns the entry for [word], or `null` if absent.
  ///
  /// Lookup uses exact UTF-16 string equality with no Unicode normalization;
  /// callers and index producers (`repaso.json` / `draw.js`) must use
  /// canonical NFC strings, keeping accented pairs like `bebé` and `bebe`
  /// distinct.
  WordPictureEntry? entryFor(String word) => byWord[word];

  /// Whether there are no entries.
  bool get isEmpty => entries.isEmpty;

  /// Whether there is at least one entry.
  bool get isNotEmpty => entries.isNotEmpty;

  /// Number of indexed entries.
  int get length => entries.length;

  /// Serializes this index back to the `libros/word_assets/index.json` format.
  Map<String, dynamic> toJson() => {
    'v': version,
    'palabras': [for (final e in entries) e.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is WordPictureIndex &&
          const ListEquality<WordPictureEntry>().equals(entries, other.entries);

  @override
  int get hashCode => const ListEquality<WordPictureEntry>().hash(entries);

  @override
  String toString() => 'WordPictureIndex(length: ${entries.length})';
}

/// Optional interface for a [CourseCatalog] that supplies the Repaso word
/// picture index (`libros/word_assets/index.json`).
///
/// Kept separate from [CourseCatalog] (same pattern as [WordTableCatalog],
/// [CallsCatalog], and [MinAppCatalog]): adding an abstract member directly to
/// [CourseCatalog] would break every catalog implemented in other packages.
/// Catalogs that do not implement this fall back to [WordPictureIndex.empty]
/// via [CourseWordPictures].
abstract interface class WordPictureCatalog {
  WordPictureIndex get wordPictureIndex;
}

/// Repaso word picture index helpers on [CourseCatalog], delegating to
/// [WordPictureCatalog] when implemented.
extension CourseWordPictures on CourseCatalog {
  /// [WordPictureCatalog.wordPictureIndex], or [WordPictureIndex.empty] when
  /// the catalog does not implement [WordPictureCatalog].
  WordPictureIndex get wordPictureIndex {
    final c = this;
    return c is WordPictureCatalog
        ? (c as WordPictureCatalog).wordPictureIndex
        : WordPictureIndex.empty;
  }

  /// All indexed word picture entries keyed by exact word.
  Map<String, WordPictureEntry> get wordPictures => wordPictureIndex.byWord;

  /// The [WordPictureEntry] for [word] by exact match, or `null` if absent.
  WordPictureEntry? wordPicture(String word) => wordPictureIndex.entryFor(word);

  /// The validated relative picture path (`word_assets/<slug>.png`) for
  /// [word], or `null` if absent, unpicturable, awaiting a pose, or invalid.
  String? wordPicturePath(String word) => wordPicture(word)?.picturePath;
}
