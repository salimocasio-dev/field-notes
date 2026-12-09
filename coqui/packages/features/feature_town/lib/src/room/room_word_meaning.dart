import 'dart:async';
import 'dart:ui' show Rect;

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/room/room_audio_channel.dart';
import 'package:feature_town/src/room/room_screen_host.dart';
import 'package:feature_town/src/room/room_session.dart';
import 'package:feature_town/src/town_a1_layer.dart';
import 'package:feature_town/src/town_word_lookup.dart';
import 'package:feature_town/src/wording.dart';
import 'package:flutter/foundation.dart';

/// The word the learner tapped in the caption, for the bubble over it.
@immutable
final class RoomWordSelection {
  const RoomWordSelection({
    required this.word,
    required this.meaning,
    required this.index,
    this.anchor,
    this.clipId,
  });

  final String word;
  final String meaning;

  /// The word's place in the caption line.
  final int? index;

  /// The word's box in the room's own coordinates; null when the tap came
  /// from somewhere that has none.
  final Rect? anchor;

  /// The clip the bubble's replay button plays.
  final String? clipId;
}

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
    if (selection == null || pack == null) return;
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

  void handleTapSubtitleWord(
    String rawWord, {
    String? fullSubtitle,
    int? wordIndex,
    Rect? anchor,
  }) {
    final pack = host.services.townPack;
    if (pack == null) return;
    final gen = ++wordLookupGeneration;
    final item = TownWordLookup.forPack(pack)
        .lookup(rawWord, fullSubtitle: fullSubtitle, wordIndex: wordIndex);
    final packMeaning = item != null
        ? TownA1Layer.meaningForItem(item)?.trim()
        : null;
    final clipId = item?.forms['clipId']?.trim();

    if (item != null && packMeaning != null && packMeaning.isNotEmpty) {
      final nextGloss = toggleSelectedWordMeaning(
        TownWording.wordMeaningGloss(item.lemma, packMeaning),
        selection: RoomWordSelection(
          word: item.lemma,
          meaning: packMeaning,
          index: wordIndex,
          anchor: anchor,
          clipId: clipId,
        ),
      );
      _syncGlossAudio(nextGloss, clipId);
      return;
    }

    final stripped = TownWordLookup.stripSurroundingPunctuation(rawWord);
    final displayWord = stripped.isNotEmpty ? stripped : rawWord.trim();
    if (displayWord.isEmpty) {
      host.update(clearSelectedWordMeaning);
      return;
    }

    final dict = TownWordLookup.dictionaryForPack(
      pack,
      host.services.dictionary,
    );
    if (dict == null) {
      final nextGloss = toggleSelectedWordMeaning(
        TownWording.wordNotInDictionaryGloss(displayWord),
        selection: RoomWordSelection(
          word: displayWord,
          meaning: TownWording.wordNotInDictionary,
          index: wordIndex,
          anchor: anchor,
          clipId: clipId,
        ),
      );
      _syncGlossAudio(nextGloss, clipId);
      return;
    }

    unawaited(
      _resolveWordFromDictionary(
        gen: gen,
        dict: dict,
        pack: pack,
        displayWord: displayWord,
        clipId: clipId,
        wordIndex: wordIndex,
        anchor: anchor,
      ),
    );
  }

  Future<void> _resolveWordFromDictionary({
    required int gen,
    required WordDictionary dict,
    required TownPack pack,
    required String displayWord,
    required String? clipId,
    required int? wordIndex,
    required Rect? anchor,
  }) async {
    List<DictionaryMeaning> meanings;
    try {
      meanings = await dict.lookup(displayWord);
    } on Object {
      meanings = const <DictionaryMeaning>[];
    }
    if (!host.mounted || wordLookupGeneration != gen) return;

    final foundGloss = TownWordLookup.formatDictionaryGloss(meanings);
    if (foundGloss != null) {
      final nextGloss = toggleSelectedWordMeaning(
        foundGloss,
        selection: RoomWordSelection(
          word: displayWord,
          meaning: foundGloss,
          index: wordIndex,
          anchor: anchor,
          clipId: clipId,
        ),
      );
      if (nextGloss != null) {
        unawaited(
          _audio.sayWordGlossWithFallback(
            clipId,
            fallbackText: displayWord,
            locale: pack.language.recognitionLocale,
          ),
        );
      } else {
        _audio.stopWordGloss();
      }
      return;
    }

    final nextGloss = toggleSelectedWordMeaning(
      TownWording.wordNotInDictionaryGloss(displayWord),
      selection: RoomWordSelection(
        word: displayWord,
        meaning: TownWording.wordNotInDictionary,
        index: wordIndex,
        anchor: anchor,
        clipId: clipId,
      ),
    );
    _syncGlossAudio(nextGloss, clipId);
  }
}
