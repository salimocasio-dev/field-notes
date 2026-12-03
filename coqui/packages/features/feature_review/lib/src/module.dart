import 'package:coqui_contracts/coqui_contracts.dart';
import 'package:coqui_wiring/coqui_wiring.dart';
import 'package:feature_review/src/logic/phone_voice.dart';
import 'package:feature_review/src/logic/word_picture.dart';
import 'package:feature_review/src/ui/book_image.dart';
import 'package:feature_review/src/ui/level_check_screen.dart';
import 'package:feature_review/src/ui/repaso_screen.dart';
import 'package:feature_review/src/ui/repaso_unavailable.dart';
import 'package:material_ui/material_ui.dart';

/// feature_review's module: Repaso and the level check. Both are full-screen lessons: no tab.
///
/// Repaso is the games of page 15 (docs/proyecto/15-repaso-juegos.md) when the course has read
/// `datos/repaso.json` (a catalog that is a `RepasoCatalog` with its data).
///
/// `ReviewRoute.practice` is not read: like the old page (cual.js: cualLista), the screen decides by itself,
/// from the store, whether anything is due and so whether this is a practice session.
///
/// A book page's picture (¿Dónde?, and the moment a sentence was first heard) is a file of the site. Nothing in
/// `Services` says where from, so [imageUrl] turns its `img` (`img/<file>`) into an address (default: the old
/// site's relative path with its `?v=39`) and [imageProvider] loads it (default: over the network), as
/// `LibraryModule` has them.
///
/// A word the learner added that the course does not know has no recording: [speakText], [stopSpeaking] and
/// [canSpeakText] are the phone's voice that says it (phone_voice.dart). Left out, such a word is asked only for its
/// written meaning.
class ReviewModule implements FeatureModule {
  const ReviewModule({
    this.imageUrl = defaultBookImageUrl,
    this.imageProvider = networkBookImage,
    this.speakText,
    this.stopSpeaking,
    this.canSpeakText,
  });

  final String Function(String path) imageUrl;
  final ImageProvider Function(String url) imageProvider;
  final SpeakText? speakText;
  final StopSpeaking? stopSpeaking;
  final CanSpeakText? canSpeakText;

  @override
  String get id => 'review';

  @override
  FeatureTab? tab(Services s) => null;

  @override
  Widget? screenFor(AppRoute route, Services s) => switch (route) {
    ReviewRoute() => switch (_repaso(s.course)) {
      final RepasoData data => RepasoScreen(
        services: s,
        data: data,
        wordAssets: {
          for (final entry in s.course.wordPictureIndex.entries)
            if (entry.picturePath case final path?)
              entry.word: WordPictureAsset(word: entry.word, yesAsset: path),
        },
        imageUrl: imageUrl,
        imageProvider: imageProvider,
        speakText: speakText,
        stopSpeaking: stopSpeaking,
        canSpeakText: canSpeakText,
      ),
      null => RepasoUnavailable(services: s),
    },
    LevelCheckRoute() => LevelCheckScreen(services: s),
    _ => null,
  };

  // the games' data of a course, when it has read it
  static RepasoData? _repaso(CourseCatalog c) =>
      c is RepasoCatalog ? (c as RepasoCatalog).repaso : null;
}
