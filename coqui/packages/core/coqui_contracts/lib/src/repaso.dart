/// Repaso as games (docs/proyecto/15-repaso-juegos.md, "The data"): what the app reads from
/// `historia/datos/repaso.json`, the file `coqui/tool/make_repaso.py --app` writes.
///
/// A sentence is kept once in [RepasoData.sentences]; a word names its sentences by their place there. Every
/// sentence names the story it was recorded in ([RepasoSentence.story]): the app offers it only once he has
/// finished that story.
library;

import 'package:coqui_contracts/src/added_words.dart';
import 'package:coqui_contracts/src/course.dart';
import 'package:coqui_contracts/src/json.dart';
import 'package:coqui_contracts/src/language.dart';
import 'package:coqui_contracts/src/progress.dart';

/// The individual Repaso game modes that can be offered for a word.
enum RepasoGame {
  /// ¿Cuál? — pick the matching picture.
  cual,

  /// ¿Qué significa? — pick the English meaning.
  meaning,

  /// ¿Qué oyes? — pick the spoken word tile.
  hear,

  /// ¿Dónde? / match — pair words or pictures.
  match,

  /// Dilo — speak the line.
  say,

  /// Arma la frase — build the sentence from tiles.
  build;

  /// Whether this game requires a non-empty English meaning.
  bool get needsMeaning => this == RepasoGame.meaning;

  /// Whether this game scores [Skill.ear] in Repaso.
  bool get isScored =>
      this == RepasoGame.cual ||
      this == RepasoGame.meaning ||
      this == RepasoGame.hear;
}

/// How a word's Ear is scored (`puntua`): by ¿Cuál? and ¿Qué oyes?, by ¿Qué oyes? only, or by no game.
/// A word with a picture pair is `cual` in the file; it gets ¿Qué oyes? too when it has sentences for it.
enum RepasoScoring { cual, queOyes, none }

RepasoScoring _scoring(Object? v) => switch (v) {
  'cual' => RepasoScoring.cual,
  'que_oyes' => RepasoScoring.queOyes,
  _ => RepasoScoring.none,
};

/// A recorded sentence ("frases" of the file). [tokens]: its words, lower case, no punctuation, the speaker tag
/// left out. [forbidden] (`prohibidas`): the tracked words that are in it (accents folded, a plural counted), never
/// a wrong written tile beside it. [picture] (`img`): its book picture (`img/<file>`, as a book page names it)
/// when the readers judged that the picture shows it, else null. [forHearing] (`oyes`): usable for ¿Qué oyes?;
/// [forBuilding] (`arma`): usable for Arma la frase.
class RepasoSentence {
  RepasoSentence({
    required this.clip,
    required this.story,
    required this.text,
    required this.tokens,
    required this.forbidden,
    this.picture,
    required this.forHearing,
    required this.forBuilding,
  });

  factory RepasoSentence.fromJson(Map<String, dynamic> j) => RepasoSentence(
    clip: j['clip'] as String,
    story: j['cuento'] as String,
    text: j['text'] as String,
    tokens: jsonStrings(j['tokens']),
    forbidden: jsonStrings(j['prohibidas']),
    picture: j['img'] as String?,
    forHearing: j['oyes'] == true,
    forBuilding: j['arma'] == true,
  );

  final String clip;
  final String story;
  final String text;
  final List<String> tokens;
  final List<String> forbidden;
  final String? picture;
  final bool forHearing;
  final bool forBuilding;
}

/// One sentence of a word's ¿Cuál? (`cual`): the word's picture pair with this sentence. [story] is null for the
/// pair's own sentence (always there, as today's Repaso has it).
class RepasoPairLine {
  RepasoPairLine({required this.clip, required this.text, this.story});

  factory RepasoPairLine.fromJson(Map<String, dynamic> j) => RepasoPairLine(
    clip: j['clip'] as String,
    text: j['text'] as String,
    story: j['cuento'] as String?,
  );

  final String clip;
  final String text;
  final String? story;
}

/// A ¿Dónde? item (`donde`): the sentence (by its place in [RepasoData.sentences]; its [RepasoSentence.picture]
/// is the right picture) and the fair wrong pictures of the same story ([others], `otras`), farthest first.
class RepasoWhere {
  RepasoWhere({required this.sentence, required this.others});

  factory RepasoWhere.fromJson(Map<String, dynamic> j) => RepasoWhere(
    sentence: jsonInt(j['frase']),
    others: jsonStrings(j['otras']),
  );

  final int sentence;
  final List<String> others;
}

/// A Dilo line (`dilo`): the line he says ([clip], [text], recorded in [story]), the forms that count as heard
/// right ([forms], `formas`), the clip that comes just before it in its story ([before], `antes`: what he hears),
/// and the line's book picture when the readers judged it to show it ([picture]).
class RepasoSay {
  RepasoSay({
    required this.clip,
    required this.story,
    required this.text,
    required this.forms,
    required this.before,
    this.picture,
  });

  factory RepasoSay.fromJson(Map<String, dynamic> j) => RepasoSay(
    clip: j['clip'] as String,
    story: j['cuento'] as String,
    text: j['text'] as String,
    forms: jsonStrings(j['formas']),
    before: j['antes'] as String,
    picture: j['img'] as String?,
  );

  final String clip;
  final String story;
  final String text;
  final List<String> forms;
  final String before;
  final String? picture;
}

/// One tracked word (`palabras`): [word] (`w`), its [place] (`lugar`, a place id), how it is scored ([scoring],
/// `puntua`), the clip of the word said alone when there is one ([solo]), its English meaning when the file has one
/// ([meaning], `en`), the other words never shown beside it ([apart], `no_juntas`), the other words never offered
/// beside it as a meaning choice ([meaningApart], `no_juntas_en`), its ¿Cuál? sentences ([pairLines], `cual`), its
/// sentences for ¿Qué oyes? and Arma la frase in their fixed order ([sentences], `frases`: places in
/// [RepasoData.sentences]), its ¿Dónde? items ([where], `donde`) and its Dilo lines ([say], `dilo`).
class RepasoWord {
  RepasoWord({
    required this.word,
    required this.place,
    required this.scoring,
    this.solo,
    this.meaning,
    this.apart = const [],
    this.meaningApart = const [],
    this.pairLines = const [],
    this.sentences = const [],
    this.where = const [],
    this.say = const [],
  });

  factory RepasoWord.fromJson(Map<String, dynamic> j) => RepasoWord(
    word: j['w'] as String,
    place: j['lugar'] as String,
    scoring: _scoring(j['puntua']),
    solo: j['solo'] as String?,
    meaning: j['en'] as String?,
    apart: jsonStrings(j['no_juntas']),
    meaningApart: jsonStrings(j['no_juntas_en']),
    pairLines: [
      for (final x in (j['cual'] as List?) ?? const [])
        RepasoPairLine.fromJson(jsonMap(x)),
    ],
    sentences: [for (final x in (j['frases'] as List?) ?? const []) jsonInt(x)],
    where: [
      for (final x in (j['donde'] as List?) ?? const [])
        RepasoWhere.fromJson(jsonMap(x)),
    ],
    say: [
      for (final x in (j['dilo'] as List?) ?? const [])
        RepasoSay.fromJson(jsonMap(x)),
    ],
  );

  final String word;
  final String place;
  final RepasoScoring scoring;
  final String? solo;
  final String? meaning;
  final List<String> apart;
  final List<String> meaningApart;
  final List<RepasoPairLine> pairLines;
  final List<int> sentences;
  final List<RepasoWhere> where;
  final List<RepasoSay> say;
}

/// The whole file. [fromJson] throws a [FormatException] on a file it cannot read as this (a wrong version, a
/// word naming a sentence that is not there).
class RepasoData {
  RepasoData({required this.sentences, required this.words});

  /// The version of the file this reads (`v`).
  static const int version = 1;

  factory RepasoData.fromJson(Map<String, dynamic> j) {
    if (j['v'] != version) {
      throw FormatException('repaso.json: version ${j['v']}, not $version');
    }
    final sentences = [
      for (final x in j['frases'] as List) RepasoSentence.fromJson(jsonMap(x)),
    ];
    final words = [
      for (final x in j['palabras'] as List) RepasoWord.fromJson(jsonMap(x)),
    ];
    for (final w in words) {
      final refs = [...w.sentences, for (final d in w.where) d.sentence];
      for (final k in refs) {
        if (k < 0 || k >= sentences.length) {
          throw FormatException(
            'repaso.json: ${w.word} names sentence $k of ${sentences.length}',
          );
        }
      }
    }
    return RepasoData(sentences: sentences, words: words);
  }

  final List<RepasoSentence> sentences;
  final List<RepasoWord> words;

  late final Map<String, RepasoWord> _byWord = {
    for (final w in words) w.word: w,
  };

  /// The word's entry, by its exact text; null when the file has none.
  RepasoWord? word(String w) => _byWord[w];
}

/// What a course catalog that has read `datos/repaso.json` also gives.
///
/// Not a member of `CourseCatalog` (order 27 asked for one): a new member there would break every catalog that
/// implements `CourseCatalog` outside the packages that order may change (feature_library's and feature_story's
/// test catalogs). A catalog that reads the file implements this as well; Repaso asks `course is RepasoCatalog`.
abstract interface class RepasoCatalog {
  /// The file, read by `load()`; null when it is missing or cannot be read (Repaso then plays today's ¿Cuál?).
  RepasoData? get repaso;
}

// ---- which words Repaso can serve (one rule, for the session and for every count shown outside it)

/// Whether he has finished the story [id]: played it to its end (a story the level check only presumed does not
/// count until he plays it), or, a picture story, heard it to its end.
bool repasoStoryFinished(ProgressStore p, String id) {
  final r = p.story(id);
  if (r != null) {
    final presumed = r.presunto != null && r.presunto != 0 ? 1 : 0;
    if (r.n > presumed) return true;
  }
  final oidos = p.raw['oidos'];
  if (oidos is Map) {
    final v = oidos[id];
    if (v is num && v > 0) return true;
  }
  return false;
}

/// The words of [s], lower case, accents and signs gone (`(language ?? Language.spanish).normalize`, split).
List<String> repasoTokens(String s, {Language? language}) => [
  for (final t in (language ?? Language.spanish).normalize(s).trim().split(' '))
    if (t.isNotEmpty) t,
];

/// What Repaso may ask of one learner now (page 15, "The session"): the sentences of the stories he has finished,
/// the words he has met, the course's picture pairs. The session's plan and the counts the Palabras tab and the map
/// show ("N words today") all ask this one place, so they cannot drift: a word can be served when ¿Cuál? has a
/// sentence of his for it (its picture pair and a finished story), ¿Qué oyes? has one with two fair wrong tiles, or
/// ¿Qué significa? can score it (solo clip, non-cognate English meaning, and a mutually fair pair of wrong choices
/// among met words).
///
/// It reads the progress once as it is when asked for its first answer; make a new one for a new moment.
class RepasoServing {
  RepasoServing({
    required this.data,
    required this.progress,
    required Iterable<ReviewPair> pairs,
    Language? language,
  }) : language = language ?? Language.spanish,
       _pairWords = {for (final p in pairs) p.word};

  final RepasoData data;
  final ProgressStore progress;
  final Language language;
  final Set<String> _pairWords;

  final Map<String, bool> _finished = {};

  late final Map<String, RepasoWord> _courseByKey = () {
    final map = <String, RepasoWord>{};
    for (final w in data.words) {
      map.putIfAbsent(addedWordKey(w.word), () => w);
    }
    return map;
  }();

  /// Learner-added words deduplicated by [addedWordKey].
  late final List<AddedWord> addedWords = deduplicateAddedWords(
    progress.addedWords,
  );

  late final Map<String, AddedWord> _addedByKey = {
    for (final w in addedWords) w.key: w,
  };

  /// Whether the story is finished (null: a sentence of the pair itself, always his).
  bool finished(String? story) =>
      story == null ||
      (_finished[story] ??= repasoStoryFinished(progress, story));

  /// The words he has met (or added) that the data knows, in the data's (course) order.
  late final List<RepasoWord> met = [
    for (final w in data.words)
      if (progress.word(w.word) != null ||
          _addedByKey.containsKey(addedWordKey(w.word)))
        w,
  ];

  /// Looks up a course word by exact [text] or by `addedWordKey(text)`.
  RepasoWord? courseWord(String text) =>
      data.word(text) ?? _courseByKey[addedWordKey(text)];

  /// Looks up a learner-added word by `addedWordKey(text)`.
  AddedWord? addedWord(String text) => _addedByKey[addedWordKey(text)];

  /// Whether [text] is in [addedWords] (matched by [addedWordKey]).
  bool isAddedWord(String text) => addedWord(text) != null;

  /// Whether [text] resolves to a course word in [data].
  bool isCourseWord(String text) => courseWord(text) != null;

  final Map<String, List<String>> _folded = {};
  List<String> _tokensOf(String s) =>
      _folded[s] ??= repasoTokens(s, language: language);

  final Map<RepasoSentence, Set<String>> _inSentence = {};
  Set<String> _wordsIn(RepasoSentence s) =>
      _inSentence[s] ??= {..._tokensOf(s.text), ...s.tokens.expand(_tokensOf)};

  /// Whether the course has a picture pair for the word.
  bool hasPair(RepasoWord w) => _pairWords.contains(w.word);

  /// The word's ¿Cuál? sentences he may get: its pair's own, and the others whose story he has finished. None when
  /// the course has no pair for it.
  List<RepasoPairLine> cualLines(RepasoWord w) => !hasPair(w)
      ? const []
      : [
          for (final l in w.pairLines)
            if (finished(l.story)) l,
        ];

  bool _hearable(RepasoWord w, RepasoSentence s) =>
      s.forHearing && finished(s.story) && wrongTileChoices(w, s).length >= 2;

  /// The word's ¿Qué oyes? sentences he may get, in the fixed order: from finished stories, with two fair wrong
  /// tiles among the words he has met.
  List<RepasoSentence> hearSentences(RepasoWord w) => [
    for (final k in w.sentences)
      if (_hearable(w, data.sentences[k])) data.sentences[k],
  ];

  String? _meaningKey(RepasoWord w) {
    final m = w.meaning?.trim().toLowerCase();
    return m == null || m.isEmpty ? null : m;
  }

  bool _meaningFairPair(RepasoWord a, RepasoWord b) {
    if (a.word == b.word) return false;
    if (a.apart.contains(b.word) || b.apart.contains(a.word)) return false;
    if (a.meaningApart.contains(b.word) || b.meaningApart.contains(a.word)) {
      return false;
    }
    final ma = _meaningKey(a);
    final mb = _meaningKey(b);
    if (ma == null || mb == null || ma == mb) return false;
    return true;
  }

  /// Met words other than [target] that may stand as a wrong English meaning choice in ¿Qué significa?, in course
  /// order: non-empty meaning, distinct trimmed lowercase meaning from [target], and not in each other's `apart` or
  /// `meaningApart`.
  List<RepasoWord> meaningWrongChoices(RepasoWord target) {
    if (_meaningKey(target) == null) return const [];
    return [
      for (final m in met)
        if (_meaningFairPair(target, m)) m,
    ];
  }

  bool _hasMutuallyFairPair(List<RepasoWord> choices) {
    for (var i = 0; i < choices.length; i++) {
      for (var j = i + 1; j < choices.length; j++) {
        if (_meaningFairPair(choices[i], choices[j])) return true;
      }
    }
    return false;
  }

  /// Whether ¿Qué significa? can score [w]: it has a non-empty solo clip, a non-empty non-cognate English meaning,
  /// and at least one mutually fair pair among [meaningWrongChoices].
  bool canServeMeaning(RepasoWord w) {
    final solo = w.solo?.trim();
    if (solo == null || solo.isEmpty) return false;
    final key = _meaningKey(w);
    if (key == null || w.word.trim().toLowerCase() == key) return false;
    return _hasMutuallyFairPair(meaningWrongChoices(w));
  }

  bool _canServeCourseMeaningWithFallback(RepasoWord w) {
    final solo = w.solo?.trim();
    if (solo == null || solo.isEmpty) return false;
    final key = _meaningKey(w);
    if (key == null || w.word.trim().toLowerCase() == key) return false;
    if (_hasMutuallyFairPair(meaningWrongChoices(w))) return true;
    final allChoices = [
      for (final m in data.words)
        if (_meaningFairPair(w, m)) m,
    ];
    return _hasMutuallyFairPair(allChoices);
  }

  /// Whether some game can score the word now.
  bool servable(RepasoWord w) =>
      cualLines(w).isNotEmpty ||
      w.sentences.any((k) => _hearable(w, data.sentences[k])) ||
      canServeMeaning(w) ||
      (_addedByKey.containsKey(addedWordKey(w.word)) &&
          _canServeCourseMeaningWithFallback(w));

  /// The Repaso games available for [text] now.
  List<RepasoGame> gamesFor(String text) {
    final cw = courseWord(text);
    if (cw != null) {
      final games = <RepasoGame>[];
      if (cualLines(cw).isNotEmpty) {
        games.add(RepasoGame.cual);
      }
      if (canServeMeaning(cw) ||
          (_addedByKey.containsKey(addedWordKey(cw.word)) &&
              _canServeCourseMeaningWithFallback(cw))) {
        games.add(RepasoGame.meaning);
      }
      if (hearSentences(cw).isNotEmpty) {
        games.add(RepasoGame.hear);
      }
      if (cw.sentences.any(
        (k) =>
            data.sentences[k].forHearing && finished(data.sentences[k].story),
      )) {
        games.add(RepasoGame.match);
      }
      if (cw.say.any((l) => finished(l.story))) {
        games.add(RepasoGame.say);
      }
      if (cw.sentences.any(
        (k) =>
            data.sentences[k].forBuilding && finished(data.sentences[k].story),
      )) {
        games.add(RepasoGame.build);
      }
      return List.unmodifiable(games);
    }

    final aw = addedWord(text);
    if (aw == null) return const [];

    final games = <RepasoGame>[];
    if (aw.hasMeaning &&
        aw.word.trim().toLowerCase() != aw.meaning!.trim().toLowerCase()) {
      games.add(RepasoGame.meaning);
    }
    games.add(RepasoGame.hear);
    games.add(RepasoGame.match);
    games.add(RepasoGame.say);
    if (aw.hasSentence && _tokensOf(aw.sentence!).length >= 2) {
      games.add(RepasoGame.build);
    }
    return List.unmodifiable(games);
  }

  /// Whether [game] can be served for [text] now.
  bool canServeGame(String text, RepasoGame game) =>
      gamesFor(text).contains(game);

  /// Whether Repaso can serve the word [text] now: either a course word that is [servable] or an added word with
  /// at least one scored game.
  bool canServe(String text) {
    final cw = courseWord(text);
    if (cw != null) return servable(cw);
    final aw = addedWord(text);
    if (aw == null) return false;
    return gamesFor(text).any((g) => g.isScored);
  }

  /// Course words that may stand as wrong English meaning choices for an [AddedWord] target.
  ///
  /// Prefers met words with non-empty distinct trimmed lowercase meanings (and a mutually fair pair); falls back to
  /// all remaining course words in [data.words] satisfying the same filter when met words have no mutually fair pair.
  List<RepasoWord> meaningWrongChoicesForAdded(AddedWord target) {
    if (!target.hasMeaning) return const [];
    final targetMeaning = target.meaning!.trim().toLowerCase();
    final targetKey = target.key;
    bool eligible(RepasoWord m) {
      if (addedWordKey(m.word) == targetKey) return false;
      final mk = _meaningKey(m);
      return mk != null && mk != targetMeaning;
    }

    final fromMet = [
      for (final m in met)
        if (eligible(m)) m,
    ];
    if (_hasMutuallyFairPair(fromMet)) return fromMet;
    final seen = fromMet.toSet();
    return [
      ...fromMet,
      for (final m in data.words)
        if (!seen.contains(m) && eligible(m)) m,
    ];
  }

  bool _sameLocalDate(num aMs, num bMs) {
    if (!aMs.isFinite || !bMs.isFinite) return false;
    final a = DateTime.fromMillisecondsSinceEpoch(aMs.truncate());
    final b = DateTime.fromMillisecondsSinceEpoch(bMs.truncate());
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }

  bool _isEarDueLaterToday(SkillRecord ear, int nowMs) =>
      ear.etapa > 0 &&
      ear.due != 0 &&
      ear.due.isFinite &&
      !(ear.aparcada > nowMs) &&
      ear.due > nowMs &&
      _sameLocalDate(ear.due, nowMs);

  /// Servable words due today on [Skill.ear] (already due per `progress.due` plus, when [atMs] is given, unparked
  /// words due later on the same local calendar day sorted by `due` ascending then store order), deduplicated by
  /// [addedWordKey].
  List<String> dueToday({int? atMs}) {
    final seen = <String>{};
    final out = <String>[];
    for (final w in progress.due(Skill.ear, at: atMs)) {
      final key = addedWordKey(w);
      if (seen.add(key) && canServe(w)) {
        out.add(w);
      }
    }
    if (atMs != null) {
      final laterToday = <({WordRecord record, int index})>[];
      var index = 0;
      for (final r in progress.words) {
        final key = addedWordKey(r.w);
        if (!seen.contains(key) &&
            _isEarDueLaterToday(r.ear, atMs) &&
            canServe(r.w)) {
          laterToday.add((record: r, index: index));
        }
        index++;
      }
      laterToday.sort((a, b) {
        final cmp = a.record.ear.due.compareTo(b.record.ear.due);
        return cmp != 0 ? cmp : a.index.compareTo(b.index);
      });
      for (final item in laterToday) {
        final key = addedWordKey(item.record.w);
        if (seen.add(key)) {
          out.add(item.record.w);
        }
      }
    }
    return out;
  }

  /// Number of servable words due today (`dueToday(atMs: atMs).length`).
  int dueTodayCount({int? atMs}) => dueToday(atMs: atMs).length;

  /// Whether [word] is servable and due today on [Skill.ear].
  bool isDueToday(String word, {int? atMs}) {
    if (!canServe(word)) return false;
    final targetKey = addedWordKey(word);
    for (final w in progress.due(Skill.ear, at: atMs)) {
      if (addedWordKey(w) == targetKey) return true;
    }
    if (atMs != null) {
      for (final r in progress.words) {
        if (addedWordKey(r.w) == targetKey &&
            _isEarDueLaterToday(r.ear, atMs)) {
          return true;
        }
      }
    }
    return false;
  }

  /// The words other than [target] that may stand as a wrong written tile beside [s], in the data's order: words he
  /// has met, not in the sentence (none of their words is a word of it), not in its forbidden list, not in the
  /// `no_juntas` of the target or of any tracked word in the sentence.
  List<RepasoWord> wrongTileChoices(
    RepasoWord target,
    RepasoSentence s, {
    bool singleWords = false,
  }) {
    final inSentence = _wordsIn(s);
    final banned = <String>{
      target.word,
      ...target.apart,
      ...s.forbidden,
      for (final x in s.forbidden) ...?data.word(x)?.apart,
    };
    return [
      for (final m in met)
        if (!banned.contains(m.word) &&
            !m.apart.contains(target.word) &&
            !_tokensOf(m.word).any(inSentence.contains) &&
            (!singleWords || _tokensOf(m.word).length == 1))
          m,
    ];
  }
}

/// What Repaso may serve this learner now, or null when the course has not read `datos/repaso.json` (then Repaso is
/// today's ¿Cuál?, which asks the words that have a picture pair, and the counts say the same).
RepasoServing? repasoServing(CourseCatalog course, ProgressStore progress) {
  final c = course;
  if (c is! RepasoCatalog) return null;
  final d = (c as RepasoCatalog).repaso;
  if (d == null) return null;
  return RepasoServing(
    data: d,
    progress: progress,
    pairs: course.pairs,
    language: course.language,
  );
}
