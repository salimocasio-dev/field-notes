import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_speaking/src/call_plan.dart';
import 'package:feature_speaking/src/call_text.dart';

/// Freeze what was due when the conversation started. A word can be due in
/// both skills. Only an actual transcript can earn credit in either one.
class CallReview {
  CallReview(this.progress, this.language, this.plan);
  final ProgressStore progress;
  final Language language;
  final CallPlan plan;
  final _graded = <String>{};
  final helped = <String>{};
  final _pending = <String>{};

  void prompt(String line) {
    final text = language.normalize(line);
    _pending
      ..clear()
      ..addAll(
        plan.ear.where(
          (word) =>
              !_graded.contains(word) && dice(text, word, language: language),
        ),
      );
  }

  void answer({required bool help}) {
    for (final word in _pending) {
      if (!_graded.add(word)) continue;
      if (help) helped.add(word);
      progress.answer(word, Skill.ear, ok: !help);
    }
    _pending.clear();
  }
}

/// Send only canonical course text to the partner, never arbitrary strings
/// from imported progress. Include due words from other places in Repaso.
({List<String> open, List<String> heard}) callVocabulary(
  CourseCatalog course,
  CallPlan plan,
  List<String> placeWords,
) {
  final catalog = course is RepasoCatalog
      ? (course as RepasoCatalog).repaso
      : null;
  bool canonical(String w) =>
      placeWords.contains(w) || catalog?.word(w) != null;
  final heard = plan.ear
      .where((w) => !plan.mouth.contains(w) && canonical(w))
      .toSet();
  final open = <String>{
    ...plan.mouth.where(canonical),
    ...placeWords.where((w) => plan.speaking.contains(w) && !heard.contains(w)),
  };
  // A level check can place someone without any individual word records.
  if (open.isEmpty && heard.isEmpty) open.addAll(placeWords);
  return (open: open.take(80).toList(), heard: heard.take(80).toList());
}

/// The published single-call house data still carries the self-introduction
/// task. Keep its authored greeting and agent until the short calls ship.
CallBrief conversationBrief(CallBrief source, Language language, int? minutes) {
  final greeting =
      language.code == Language.spanish.code &&
      source.placeId == 'casa' &&
      source.isMain;
  final task = greeting
      ? 'Greet your partner, ask how they are and offer a drink.'
      : source.job;
  return CallBrief(
    id: source.id,
    placeId: source.placeId,
    agentId: source.agentId,
    title: source.title,
    jobEn: source.jobEn,
    photo: source.photo,
    isMain: source.isMain,
    minutes: minutes ?? source.minutes,
    opening: source.opening,
    job:
        '$task Start with the first review words. Use listening words in questions. '
        'Repeat slowly after silence. Continue until the learner says goodbye or the end signal arrives.',
  );
}
