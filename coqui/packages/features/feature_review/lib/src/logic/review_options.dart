/// cual.js: CAP, SIX: the most words in a session; the silence (ms) after a sentence before it plays again, and
/// again before the answer is shown.
const int reviewCap = 10;
const int reviewSilence = 6000;

/// The old page's address switches (cual.js: `?n=`, `?solo=`, `?todo=`), which the machine checks use.
class ReviewOptions {
  const ReviewOptions({this.cap = reviewCap, this.only, this.all = false});

  /// `?n=`: the most words asked.
  final int cap;

  /// `?solo=`: only these words.
  final List<String>? only;

  /// `?todo=`: with nothing due, every pair is a word to ask (not only the words he has heard).
  final bool all;
}

/// How a picture's frame shows the answer (cual.html: `.opt.ok`, `.bad`, `.sel`).
enum OptionRing { none, ok, bad, sel }
