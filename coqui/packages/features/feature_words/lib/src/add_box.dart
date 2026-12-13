/// "Add a word" sheet body (boards `Noche-Palabra-Agregar`): a word goes
/// straight into Repaso. Styled with Noche tokens.
library;

import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_words/src/clip_loop.dart';
import 'package:feature_words/src/word_lookup.dart';
import 'package:feature_words/src/word_parts.dart';
import 'package:feature_words/src/word_sheet.dart';
import 'package:feature_words/src/wording.dart';
import 'package:feature_words/src/words_view.dart';
import 'package:material_ui/material_ui.dart';

/// The body of the add sheet. A word is looked up as it is typed
/// ([lookUpWord]); adding it calls [onAdded] with the word as stored and
/// closes the sheet. "See" closes the sheet and calls [onSee].
class AddBoxSheetBody extends StatefulWidget {
  const AddBoxSheetBody({
    super.key,
    required this.services,
    required this.close,
    required this.onAdded,
    required this.onSee,
    this.imageUrl = defaultWordImageUrl,
    this.imageProvider = networkWordImage,
  });

  final Services services;
  final VoidCallback close;

  /// A word went into Repaso: the word as the store holds it.
  final ValueChanged<String> onAdded;

  /// He asked to see a word he already has. Called before [close] so the host
  /// records the word (or swaps inline) without opening a second sheet
  /// underneath.
  final ValueChanged<String> onSee;
  final WordImageUrl imageUrl;
  final WordImageProvider imageProvider;

  @override
  State<AddBoxSheetBody> createState() => _AddBoxSheetBodyState();
}

class _AddBoxSheetBodyState extends State<AddBoxSheetBody> {
  final _word = TextEditingController();
  final _meaning = TextEditingController();
  final _meaningFocus = FocusNode();
  late final ClipLoop _loop = ClipLoop(
    clips: _s.clips,
    haptics: _s.haptics,
    phoneVoice: _s.phoneVoice,
  );
  StreamSubscription<void>? _changes;
  bool _asTyped = false;
  bool _adding = false;
  int _dictRequest = 0;
  String? _lastDictKey;
  bool _meaningEdited = false;
  bool _meaningFromDict = false;

  Services get _s => widget.services;

  @override
  void initState() {
    super.initState();
    _changes = _s.progress.changes.listen((_) {
      if (!mounted) return;
      _syncDictionary();
      setState(() {});
    });
  }

  @override
  void dispose() {
    unawaited(_changes?.cancel());
    _loop.dispose();
    _word.dispose();
    _meaning.dispose();
    _meaningFocus.dispose();
    super.dispose();
  }

  String _lastWord = '';

  void _wordChanged(String text) {
    if (_loop.isActive) _loop.stopNow();
    // A meaning typed for one word does not slip onto another: it goes when the
    // word is emptied or starts with another letter; fixing a typo keeps it.
    final now = text.trim().toLowerCase();
    final before = _lastWord.trim().toLowerCase();
    if (now.isEmpty || (before.isNotEmpty && now[0] != before[0])) {
      _meaning.clear();
      _meaningEdited = false;
      _meaningFromDict = false;
    } else if (_meaning.text.trim().isEmpty) {
      _meaningEdited = false;
    }
    _lastWord = text;
    _asTyped = false;
    _syncDictionary();
    setState(() {});
  }

  void _meaningChanged(String _) {
    _meaningEdited = true;
    _meaningFromDict = false;
    _dictRequest++;
    setState(() {});
  }

  void _syncDictionary() {
    final lookup = lookUpWord(_s, _word.text, asTyped: _asTyped);
    if (lookup is! LookupUnknown) {
      _dictRequest++;
      _lastDictKey = null;
      if (_meaningFromDict) {
        _meaning.clear();
        _meaningFromDict = false;
      }
      return;
    }
    final key = addedWordKey(lookup.word);
    if (key == _lastDictKey) return;
    _lastDictKey = key;
    _dictRequest++;
    if (_meaningFromDict) {
      _meaning.clear();
      _meaningFromDict = false;
    }
    if (_meaningEdited) return;
    final dict = dictionaryForCourse(_s);
    if (dict == null) return;
    final req = _dictRequest;
    final word = lookup.word;
    unawaited(_fillFromDictionary(dict, word, req));
  }

  Future<void> _fillFromDictionary(
    WordDictionary dict,
    String word,
    int req,
  ) async {
    final List<DictionaryMeaning> results;
    try {
      results = await dict.lookup(word);
    } catch (_) {
      return;
    }
    if (!mounted || _adding || req != _dictRequest || _meaningEdited) return;
    final formatted = formatDictionaryMeanings(word, results);
    if (formatted == null) return;
    _meaning.value = TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
    _meaningFromDict = true;
    setState(() {});
  }

  void _add(WordLookup lookup) {
    if (_adding || !_s.progress.supportsAddedWords) return;
    final String word;
    String? meaning;
    switch (lookup) {
      case LookupKnown():
        word = lookup.word;
      case LookupUnknown():
        word = lookup.word;
        meaning = _meaning.text.trim();
        if (meaning.isEmpty) return;
      case LookupEmpty() || LookupAlready():
        return;
    }
    _adding = true;
    _s.haptics.tick();
    if (_loop.isActive) _loop.stopNow();
    final stored = _s.progress.addAddedWord(
      AddedWord(
        word: word,
        meaning: meaning,
        source: AddedWordSource.typed,
        addedAt: _s.clock.nowMs(),
      ),
    );
    widget.onAdded(stored.word);
    widget.close();
  }

  void _see(String word) {
    _s.haptics.tick();
    if (_loop.isActive) _loop.stopNow();
    widget.onSee(word);
    widget.close();
  }

  void _submitWord(WordLookup lookup) {
    switch (lookup) {
      case LookupKnown():
        _add(lookup);
      case LookupUnknown():
        _meaningFocus.requestFocus();
      case LookupEmpty() || LookupAlready():
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_s.progress.supportsAddedWords) return const SizedBox.shrink();
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsetsDirectional.only(bottom: keyboardInset),
      child: _wordPart(),
    );
  }

  Widget _wordPart() {
    final lang = _s.course.language;
    final lookup = lookUpWord(_s, _word.text, asTyped: _asTyped);
    final suggested = switch (lookup) {
      LookupKnown() => lookup.suggested,
      LookupAlready() => lookup.suggested,
      _ => false,
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FieldLabel(WordsWording.wordFieldLabel(lang.englishName)),
        NocheField(
          key: const Key('add-word-field'),
          semanticLabel: WordsWording.wordFieldLabel(lang.englishName),
          controller: _word,
          textDirection: courseDirection(lang),
          locale: Locale(lang.code),
          script: lang.script,
          onChanged: _wordChanged,
          onSubmitted: (_) =>
              _submitWord(lookUpWord(_s, _word.text, asTyped: _asTyped)),
        ),
        const SizedBox(height: 12),
        ..._result(lookup, lang),
        if (suggested)
          TextAction(
            key: const Key('add-use-typed'),
            label: WordsWording.useTyped(_typedText()),
            onPressed: () {
              _s.haptics.tick();
              if (_loop.isActive) _loop.stopNow();
              _asTyped = true;
              _syncDictionary();
              setState(() {});
            },
          ),
      ],
    );
  }

  String _typedText() => _word.text.trim().replaceAll(RegExp(r'\s+'), ' ');

  List<Widget> _result(WordLookup lookup, Language lang) {
    switch (lookup) {
      case LookupEmpty():
        return [
          const NoteText(WordsWording.addEmptyNote),
          const SizedBox(height: 16),
          const NochePrimaryButton(
            label: WordsWording.addToReview,
            onPressed: null,
          ),
        ];
      case LookupKnown():
        final rawPath = lookup.picturePath?.trim();
        final picturePath =
            rawPath != null && WordPictureEntry.isValidAssetPath(rawPath)
            ? rawPath
            : null;
        final note = WordsWording.courseBrings(
          meaning: lookup.meaning != null,
          picture: picturePath != null,
          sound: lookup.soloClip != null,
        );
        return [
          _card(
            lang: lang,
            word: lookup.word,
            meaning: lookup.meaning,
            picturePath: picturePath,
            soloClip: lookup.soloClip,
            tag: const WordTag(WordsWording.tagInCourse),
          ),
          if (note != null) ...[const SizedBox(height: 12), NoteText(note)],
          const SizedBox(height: 16),
          NochePrimaryButton(
            key: const Key('add-submit'),
            label: WordsWording.addToReview,
            onPressed: () => _add(lookup),
          ),
        ];
      case LookupUnknown():
        final canAdd = _meaning.text.trim().isNotEmpty;
        return [
          NocheCard(
            padding: const EdgeInsetsDirectional.all(12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _wordText(lookup.word, lang),
                          const SizedBox(height: 8),
                          const WordTag(WordsWording.tagNotInCourse),
                        ],
                      ),
                    ),
                    if (_loop.canSpeak(lang.recognitionLocale)) ...[
                      const SizedBox(width: 12),
                      PhoneVoiceSpeaker(
                        word: lookup.word,
                        locale: lang.recognitionLocale,
                        loop: _loop,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 12),
                const FieldLabel(WordsWording.meaningLabel),
                NocheField(
                  key: const Key('add-meaning-field'),
                  semanticLabel: WordsWording.meaningLabel,
                  controller: _meaning,
                  focusNode: _meaningFocus,
                  hint: WordsWording.meaningHint,
                  textDirection: TextDirection.ltr,
                  onChanged: _meaningChanged,
                  onSubmitted: (_) {
                    if (_meaning.text.trim().isNotEmpty) _add(lookup);
                  },
                ),
                const SizedBox(height: 8),
                const NoteText(WordsWording.meaningDictionaryNote),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const NoteText(WordsWording.unknownNote),
          const SizedBox(height: 16),
          NochePrimaryButton(
            key: const Key('add-submit'),
            label: WordsWording.addToReview,
            onPressed: canAdd ? () => _add(lookup) : null,
          ),
          if (!canAdd) ...[
            const SizedBox(height: 8),
            const NoteText(WordsWording.needMeaning),
          ],
        ];
      case LookupAlready():
        return [
          _card(
            lang: lang,
            word: lookup.word,
            meaning: lookup.meaning,
            picturePath: null,
            soloClip: lookup.soloClip,
            tag: const WordTag(WordsWording.tagAlready),
          ),
          if (lookup.back.isNotEmpty) ...[
            const SizedBox(height: 12),
            NoteText(lookup.back, strong: true),
          ],
          const SizedBox(height: 4),
          const NoteText(WordsWording.nothingTwice),
          if (lookup.record != null) ...[
            const SizedBox(height: 16),
            NocheOutlineButton(
              key: const Key('add-see'),
              label: WordsWording.seeWord(lookup.word),
              onPressed: () => _see(lookup.word),
            ),
          ],
        ];
    }
  }

  Widget _wordText(String word, Language lang) => Text(
    word,
    textDirection: courseDirection(lang),
    locale: Locale(lang.code),
    style: NocheType.forScript(
      NocheType.cardTitle,
      lang.script,
    ).copyWith(color: NocheColors.text),
  );

  Widget _card({
    required Language lang,
    required String word,
    required String? meaning,
    required String? picturePath,
    required String? soloClip,
    required Widget tag,
  }) {
    return NocheCard(
      padding: const EdgeInsetsDirectional.all(12),
      child: Row(
        children: [
          if (picturePath != null) ...[
            WordPicture(
              path: picturePath,
              imageUrl: widget.imageUrl,
              imageProvider: widget.imageProvider,
              size: 88,
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _wordText(word, lang),
                if (meaning != null)
                  Text(
                    meaning,
                    style: NocheType.bodyLarge.copyWith(
                      color: NocheColors.text,
                    ),
                  ),
                const SizedBox(height: 8),
                tag,
              ],
            ),
          ),
          if (soloClip != null) ...[
            const SizedBox(width: 12),
            SpeakerButton(clipId: soloClip, loop: _loop),
          ] else if (_loop.canSpeak(lang.recognitionLocale)) ...[
            const SizedBox(width: 12),
            PhoneVoiceSpeaker(
              word: word,
              locale: lang.recognitionLocale,
              loop: _loop,
            ),
          ],
        ],
      ),
    );
  }
}

/// Full-screen overlay for [AddWordRoute]: shows the add sheet already open
/// over a scrim, switches inline to [WordSheet] on "See", and leaves via
/// `services.nav.back()`.
class AddWordSheet extends StatefulWidget {
  const AddWordSheet({
    super.key,
    required this.services,
    this.respectSafeArea = true,
    this.imageUrl = defaultWordImageUrl,
    this.imageProvider = networkWordImage,
  });

  final Services services;
  final bool respectSafeArea;
  final WordImageUrl imageUrl;
  final WordImageProvider imageProvider;

  @override
  State<AddWordSheet> createState() => _AddWordSheetState();
}

class _AddWordSheetState extends State<AddWordSheet> {
  bool _closed = false;
  bool _seeing = false;
  WordSheet? _wordSheet;

  Services get _s => widget.services;

  void _stopAudio() {
    unawaited(_s.clips.stop());
    stopPhoneVoice(_s.phoneVoice);
  }

  void _close() {
    if (_closed) return;
    _closed = true;
    _wordSheet?.closed();
    _stopAudio();
    _s.nav.back();
  }

  void _closeFromBody() {
    if (_seeing) return;
    _close();
  }

  void _see(String word) {
    _seeing = true;
    unawaited(_openWord(word));
  }

  Future<void> _openWord(String w) async {
    final r = _s.progress.word(w);
    if (r == null) {
      _seeing = false;
      _close();
      return;
    }
    _stopAudio();
    final lines = await _s.course.linesWith(w, playedStories(_s));
    if (!mounted || _closed) return;
    setState(() {
      _wordSheet = WordSheet(
        services: _s,
        record: r,
        picturePath: wordPicturePathOf(_s.course, w),
        imageUrl: widget.imageUrl,
        imageProvider: widget.imageProvider,
        lines: lines,
      );
    });
  }

  @override
  void dispose() {
    _wordSheet?.closed();
    _wordSheet?.disposeIfUnbuilt();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final wordSheet = _wordSheet;
    return NocheSheetOverlay(
      key: const Key('add-word-sheet'),
      onScrimTap: _close,
      sheet: wordSheet == null
          ? NocheSheet(
              title: WordsWording.addSheetTitle,
              onClose: _close,
              closeLabel: NocheA11y.label(NocheA11y.closeSheet),
              respectSafeArea: widget.respectSafeArea,
              child: AddBoxSheetBody(
                services: _s,
                close: _closeFromBody,
                onAdded: (_) {},
                onSee: _see,
                imageUrl: widget.imageUrl,
                imageProvider: widget.imageProvider,
              ),
            )
          : NocheSheet(
              key: ValueKey('add-word-route-word:${wordSheet.record.w}'),
              title: wordSheet.record.w,
              onClose: _close,
              closeLabel: NocheA11y.label(NocheA11y.closeSheet),
              respectSafeArea: widget.respectSafeArea,
              child: wordSheet.build(context, _close),
            ),
    );
  }
}
