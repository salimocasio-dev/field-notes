/// The phone's own voice: says a text the course has no recording for, such as
/// a word the learner added.
///
/// An optional capability: `Services.phoneVoice` is null when the shell
/// provides none. It runs on the device, works offline and costs nothing; an
/// implementation never uses a network or paid voice.
///
/// No member throws, and no returned future fails.
abstract interface class PhoneVoice {
  /// Whether the phone has an offline voice for [locale], a course's
  /// `Language.recognitionLocale` (`es-US`).
  ///
  /// Answers at once, so a screen can hide its speaker button. False while the
  /// phone's voices are not known yet: ask again when the button is drawn,
  /// do not keep the answer.
  bool canSpeak(String locale);

  /// Says [text] in [locale], one text at a time: a text still being said is
  /// stopped first, and its future completes false.
  ///
  /// Completes true when [text] was said to its end, and false when it was
  /// stopped, replaced by another, or could not be said. It always completes.
  ///
  /// It does not know `ClipPlayer.muted`: a caller that is muted does not call it.
  Future<bool> speak(String text, {required String locale});

  /// Stops the text being said, whose [speak] then completes false. Does
  /// nothing when the voice is silent. It always completes.
  Future<void> stop();
}
