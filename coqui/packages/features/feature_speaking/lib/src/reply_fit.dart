import 'package:coqui_contracts/coqui_contracts.dart';

/// Narrow, offline comprehension checks for beginner Spanish. Only accept
/// complete answer forms to a recognized question. Missing evidence means
/// no grade, never a failed attempt. The transcript cannot add vocabulary.
class ReplyFit {
  ReplyFit(CourseCatalog course, Iterable<String> placeWords)
    : _language = course.language {
    final data = course is RepasoCatalog
        ? (course as RepasoCatalog).repaso
        : null;
    // Dilo supplies whole spoken examples. Its isolated recognition
    // keywords alone cannot establish that the reply makes sense.
    if (data != null) {
      for (final word in data.words) {
        for (final example in word.say) {
          final line = _norm(example.text);
          if (line.startsWith('quiero ')) _requests.add(line);
        }
      }
    }
    _known = {
      for (final w in placeWords) _norm(w),
      if (data != null)
        for (final w in data.words) _norm(w.word),
    };
  }

  final _requests = <String>{};
  final Language _language;
  late final Set<String> _known;
  String _norm(String text) => _language.normalize(text).trim();

  // Return just the answered question, excluding any preceding remarks.
  String? answeredQuestion(String line, String reply) {
    if (_language.code != Language.spanish.code) return null;
    final prompt = line.trim();
    if (!prompt.endsWith('?') ||
        RegExp(
          r'[^a-záéíóúüñ .,¡!…\s]',
          caseSensitive: false,
        ).hasMatch(reply)) {
      return null;
    }
    final q = _norm(prompt.split(RegExp('[¿.!]')).last);
    final a = _norm(reply);
    if (q.isEmpty || a.isEmpty || q == a) return null;
    if (q == 'que quieres') return _requests.contains(a) ? q : null;
    if (q == 'como estas' || q == 'que tal') {
      if (!_known.contains('bien')) return null;
      return RegExp(r'^(?:estoy )?(?:muy )?(?:bien|mal)(?: gracias)?$')
              .hasMatch(a)
          ? q
          : null;
    }

    // An alternative question needs a selection. Yes/no is enough only
    // for a single offer. A noun alone is an echo except when it chooses
    // between two distinct alternatives.
    final offer = RegExp(r'^(quieres|prefieres) (.+)$').firstMatch(q);
    if (offer == null) return null;
    final options = offer[2]!.split(' o ');
    if (options.length > 2 || options.toSet().length != options.length) {
      return null;
    }
    if (!options.every(_known.contains)) return null;
    final single = options.length == 1;
    if (single &&
        offer[1] == 'quieres' &&
        const {
          'si',
          'si gracias',
          'si por favor',
          'no',
          'no gracias',
          'no quiero',
        }.contains(a)) {
      return q;
    }
    for (final item in options) {
      if (!single && a == item) return q;
      if (a == '$item por favor' || a == '$item gracias') return q;
      for (final form in ['quiero', 'prefiero']) {
        if (a == '$form $item' ||
            a == '$form $item por favor' ||
            a == '$form $item gracias') {
          return q;
        }
      }
    }
    return null;
  }
}
