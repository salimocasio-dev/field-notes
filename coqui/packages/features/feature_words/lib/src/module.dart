import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_ui/coqui_ui.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_words/src/add_box.dart';
import 'package:feature_words/src/word_parts.dart'
    show WordImageProvider, WordImageUrl, defaultWordImageUrl, networkWordImage;
import 'package:feature_words/src/words_tab.dart';
import 'package:material_ui/material_ui.dart';

/// feature_words's module: the Words tab (id `words`).
class WordsModule implements FeatureModule {
  const WordsModule({
    this.imageUrl = defaultWordImageUrl,
    this.imageProvider = networkWordImage,
  });

  final WordImageUrl imageUrl;
  final WordImageProvider imageProvider;

  @override
  String get id => 'words';

  @override
  FeatureTab? tab(Services s) => FeatureTab(
    id: 'words',
    label: s.course.language.tabNames['words'] ?? CoquiLabels.words,
    icon: Icons.style,
    builder: (_) =>
        WordsTab(services: s, imageUrl: imageUrl, imageProvider: imageProvider),
  );

  /// Answers its own tab and, when [Services.progress] supports added words,
  /// [AddWordRoute]; returns null for everything else (including [AddWordRoute]
  /// when `s.progress.supportsAddedWords` is false).
  @override
  Widget? screenFor(AppRoute route, Services s) => switch (route) {
    TabRoute(tab: 'words') => WordsTab(
      services: s,
      imageUrl: imageUrl,
      imageProvider: imageProvider,
    ),
    AddWordRoute() =>
      s.progress.supportsAddedWords
          ? AddWordSheet(
              services: s,
              imageUrl: imageUrl,
              imageProvider: imageProvider,
            )
          : null,
    _ => null,
  };
}
