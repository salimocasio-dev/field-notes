import 'package:coqui_contracts/coqui_contracts.dart';

/// Only the active call's verified vocabulary and its authored Dilo forms
/// can earn credit. Language.normalize pads whole words on both sides.
class ReplyFit {
  ReplyFit(CourseCatalog course, Iterable<String> targets)
    : _language = course.language {
    final data = course is RepasoCatalog
        ? (course as RepasoCatalog).repaso
        : null;
    for (final word in targets) {
      final entry = data?.word(word);
      _forms[word] = {
        _language.normalize(word),
        if (entry != null)
          for (final line in entry.say)
            for (final form in line.forms) _language.normalize(form),
      }..removeWhere((form) => form.trim().isEmpty);
    }
  }

  final Language _language;
  final _forms = <String, Set<String>>{};
  static final _questionMark = RegExp('[?¿؟？]');
  static final _questionEnd = RegExp(r'[?؟？]$');

  Iterable<String> heard(String text) {
    final normalized = _language.normalize(text);
    return _forms.keys.where((word) => _forms[word]!.any(normalized.contains));
  }

  /// A copied stretch of the prompt, including a bare echo, supplies no
  /// independent evidence. Limit credit to the final question and the
  /// part of it the learner actually used in their own response.
  Iterable<String> answeredWords(String line, String reply) {
    final prompt = line.trim();
    if (!_questionEnd.hasMatch(prompt) || _questionMark.hasMatch(reply)) {
      return const [];
    }
    final answer = _language.normalize(reply);
    if (answer.trim().isEmpty || _language.normalize(line).contains(answer)) {
      return const [];
    }
    final question = prompt
        .substring(0, prompt.length - 1)
        .split(RegExp('[¿.!?؟。！？]'))
        .last;
    return heard(question).where((word) => _forms[word]!.any(answer.contains));
  }
}
