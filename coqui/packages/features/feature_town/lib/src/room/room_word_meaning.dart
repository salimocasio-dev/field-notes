import 'dart:async';
import 'dart:ui' show Rect;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/room/room_audio_channel.dart';
import 'package:feature_town/src/room/room_screen_host.dart';
import 'package:feature_town/src/room/room_session.dart';
import 'package:feature_town/src/town_word_lookup.dart';
import 'package:feature_town/src/wording.dart';
import 'package:flutter/foundation.dart';

export 'package:feature_town/src/town_word_lookup.dart' show RoomWordSelection;

/// The meaning shown for a word the learner tapped.
final class RoomWordMeaning {
  RoomWordMeaning(this.host, this.session, {this.onOpened, this.onClosed});

  final RoomScreenHost host;
  final RoomSession session;

  /// Runs when a meaning goes on screen after none was.
  final VoidCallback? onOpened;

  /// Runs when the meaning on screen goes away.
  final VoidCallback? onClosed;

  String? _selectedWordMeaning;
  RoomWordSelection? _selection;

  /// The word the bubble is over, if one is open.
  RoomWordSelection? get selection => _selection;

  /// The meaning on screen, if any.
  String? get selectedWordMeaning => _selectedWordMeaning;

  /// The same, for what listens to it. The screen disposes it.
  final ValueNotifier<String?> selectedWordMeaningNotifier =
      ValueNotifier<String?>(null);

  /// Raised to drop the result of an older lookup.
  int wordLookupGeneration = 0;

  RoomAudioChannel get _audio => host.audio;

  void clearSelectedWordMeaning() {
    wordLookupGeneration++;
    final wasOpen = _selectedWordMeaning != null;
    _selectedWordMeaning = null;
    _selection = null;
    selectedWordMeaningNotifier.value = null;
    if (wasOpen) onClosed?.call();
  }

  /// Plays the clip of the word the bubble is over again.
  void replaySelectedWord() {
    final selection = _selection;
    final pack = host.services.townPack;
    if (selection == null || pack == null || session.capturing) return;
    unawaited(
      _audio.sayWordGlossWithFallback(
        selection.clipId,
        fallbackText: selection.word,
        locale: pack.language.recognitionLocale,
      ),
    );
  }

  String? toggleSelectedWordMeaning(
    String gloss, {
    RoomWordSelection? selection,
  }) {
    final sameWord =
        selection == null ||
        _selection == null ||
        _selection!.index == selection.index;
    final nextGloss = (_selectedWordMeaning == gloss && sameWord)
        ? null
        : gloss;
    final wasOpen = _selectedWordMeaning != null;
    host.update(() {
      _selectedWordMeaning = nextGloss;
      _selection = nextGloss == null ? null : selection;
      selectedWordMeaningNotifier.value = nextGloss;
    });
    if (nextGloss != null && !wasOpen) onOpened?.call();
    if (nextGloss == null && wasOpen) onClosed?.call();
    return nextGloss;
  }

  void _syncGlossAudio(String? nextGloss, String? clipId) {
    if (nextGloss != null && clipId != null && clipId.isNotEmpty) {
      unawaited(_audio.sayWordGloss(clipId));
    } else if (nextGloss == null) {
      _audio.stopWordGloss();
    }
  }

  void _showSelection({
    required String gloss,
    required String word,
    required String meaning,
    required int? wordIndex,
    required Rect? anchor,
    required String? clipId,
    required String? captionText,
    String? fallbackTtsLocale,
  }) {
    final nextGloss = toggleSelectedWordMeaning(
      gloss,
      selection: RoomWordSelection(
        word: word,
        meaning: meaning,
        index: wordIndex,
        anchor: anchor,
        clipId: clipId,
        captionText: captionText,
      ),
    );
    if (session.capturing) return;
    if (fallbackTtsLocale != null) {
      if (nextGloss != null) {
        unawaited(
          _audio.sayWordGlossWithFallback(
            clipId,
            fallbackText: word,
            locale: fallbackTtsLocale,
          ),
        );
      } else {
        _audio.stopWordGloss();
      }
      return;
    }
    _syncGlossAudio(nextGloss, clipId);
  }

  String? _activeCaptionText() =>
      session.speechFeedbackText ??
      host.effectiveActivePrompt?.text ??
      session.dialogueText ??
      (session.companionWarmActive ? session.companionPokeText : null) ??
      session.freeTapLabel ??
      session.lockedInteractionHint;

  void handleTapSubtitleWord(
    String rawWord, {
    String? fullSubtitle,
    int? wordIndex,
    Rect? anchor,
  }) {
    final pack = host.services.townPack;
    if (pack == null) return;
    final gen = ++wordLookupGeneration;
    final captionText = fullSubtitle ?? _activeCaptionText();
    final speakerId =
        host.effectiveActivePrompt?.speakerId ??
        (session.companionWarmActive ? host.activeCompanionId : null) ??
        session.lastDialogueSpeakerId ??
        session.activeScript?.companionId;
    final resolved = TownWordLookup.resolvePackWordGloss(
      pack: pack,
      rawWord: rawWord,
      fullSubtitle: captionText,
      wordIndex: wordIndex,
      roomId:
          host.currentVisualBundle?.layout.id ?? host.snapshot?.currentRoomId,
      speakerId: speakerId,
    );
    if (resolved?.gloss != null && resolved?.meaning != null) {
      _showSelection(
        gloss: resolved!.gloss!,
        word: resolved.word,
        meaning: resolved.meaning!,
        wordIndex: wordIndex,
        anchor: anchor,
        clipId: resolved.clipId,
        captionText: captionText,
      );
      return;
    }

    final displayWord = TownWordLookup.normalizedDisplayWord(rawWord);
    if (displayWord.isEmpty) {
      host.update(clearSelectedWordMeaning);
      return;
    }
    final dict = TownWordLookup.dictionaryForPack(
      pack,
      host.services.dictionary,
    );
    if (dict == null) {
      _showSelection(
        gloss: TownWording.wordNotInDictionaryGloss(displayWord),
        word: displayWord,
        meaning: TownWording.wordNotInDictionary,
        wordIndex: wordIndex,
        anchor: anchor,
        clipId: null,
        captionText: captionText,
      );
      return;
    }

    unawaited(
      _resolveWordFromDictionary(
        gen: gen,
        dict: dict,
        pack: pack,
        displayWord: displayWord,
        wordIndex: wordIndex,
        anchor: anchor,
        captionText: captionText,
        packClipId: resolved?.clipId,
      ),
    );
  }

  Future<void> _resolveWordFromDictionary({
    required int gen,
    required WordDictionary dict,
    required TownPack pack,
    required String displayWord,
    required int? wordIndex,
    required Rect? anchor,
    required String? captionText,
    required String? packClipId,
  }) async {
    List<DictionaryMeaning> meanings;
    try {
      meanings = await dict.lookup(displayWord);
    } on Object {
      meanings = const <DictionaryMeaning>[];
    }
    if (!host.mounted || wordLookupGeneration != gen) return;

    final foundGloss = TownWordLookup.formatDictionaryGloss(meanings);
    _showSelection(
      gloss: foundGloss ?? TownWording.wordNotInDictionaryGloss(displayWord),
      word: displayWord,
      meaning: foundGloss ?? TownWording.wordNotInDictionary,
      wordIndex: wordIndex,
      anchor: anchor,
      clipId: foundGloss != null ? packClipId : null,
      captionText: captionText,
      fallbackTtsLocale: foundGloss != null
          ? pack.language.recognitionLocale
          : null,
    );
  }
}
