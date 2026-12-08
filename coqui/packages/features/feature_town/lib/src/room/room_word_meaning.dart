import 'dart:async';

import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:feature_town/src/room/room_audio_channel.dart';
import 'package:feature_town/src/room/room_screen_host.dart';
import 'package:feature_town/src/room/room_session.dart';
import 'package:feature_town/src/town_a1_layer.dart';
import 'package:feature_town/src/town_word_lookup.dart';
import 'package:feature_town/src/wording.dart';
import 'package:flutter/foundation.dart';

/// The meaning shown for a word the learner tapped.
final class RoomWordMeaning {
  RoomWordMeaning(this.host, this.session);

  final RoomScreenHost host;
  final RoomSession session;

  String? _selectedWordMeaning;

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
    _selectedWordMeaning = null;
    selectedWordMeaningNotifier.value = null;
  }

  String? toggleSelectedWordMeaning(String gloss) {
    final nextGloss = (_selectedWordMeaning == gloss) ? null : gloss;
    host.update(() {
      _selectedWordMeaning = nextGloss;
      selectedWordMeaningNotifier.value = nextGloss;
    });
    return nextGloss;
  }

  void handleTapSubtitleWord(
    String rawWord, {
    String? fullSubtitle,
    int? wordIndex,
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
      if (clipId != null && clipId.isNotEmpty) {
        unawaited(_audio.sayWordGloss(clipId));
      }
      toggleSelectedWordMeaning(
        TownWording.wordMeaningGloss(item.lemma, packMeaning),
      );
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
      if (clipId != null && clipId.isNotEmpty) {
        unawaited(_audio.sayWordGloss(clipId));
      }
      toggleSelectedWordMeaning(
        TownWording.wordNotInDictionaryGloss(displayWord),
      );
      return;
    }

    unawaited(
      _resolveWordFromDictionary(
        gen: gen,
        dict: dict,
        pack: pack,
        displayWord: displayWord,
        clipId: clipId,
      ),
    );
  }

  Future<void> _resolveWordFromDictionary({
    required int gen,
    required WordDictionary dict,
    required TownPack pack,
    required String displayWord,
    required String? clipId,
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
      final nextGloss = toggleSelectedWordMeaning(foundGloss);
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

    if (clipId != null && clipId.isNotEmpty) {
      unawaited(_audio.sayWordGloss(clipId));
    }
    toggleSelectedWordMeaning(
      TownWording.wordNotInDictionaryGloss(displayWord),
    );
  }
}
