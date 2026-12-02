/// The playlists Coquí knows, and the one way to read them.
///
/// REMOVING A PLAYLIST (no code change elsewhere):
/// - one playlist: set its `enabled:` line to `false`, or delete its entry.
/// - every playlist still waiting on a creator's permission: set
///   [kEnablePendingPermissionPlaylists] to `false`. CC BY and licensed
///   playlists stay, and so do videos a learner pastes in.
library;

import 'package:material_ui/material_ui.dart';

/// Why Coquí may show a playlist.
enum LicenseStatus {
  /// The creator publishes it under a Creative Commons licence that allows this use.
  ccBy,

  /// Personal-use embedding through YouTube's own player only; written
  /// permission has been asked for and has not arrived yet.
  personalUsePendingPermission,

  /// The creator agreed in writing.
  licensed,
}

/// One video of a [Playlist].
@immutable
class VideoItem {
  const VideoItem({
    required this.videoId,
    required this.title,
    required this.minutes,
    this.transcriptAsset,
    this.cefrLevel,
  });

  final String videoId;
  final String title;
  final int minutes;

  /// Asset path of a transcript Coquí may use; null: none.
  final String? transcriptAsset;

  /// Overrides the playlist's level for this video; null: the playlist's.
  final String? cefrLevel;
}

/// A fixed-order list of videos from one creator.
@immutable
class Playlist {
  const Playlist({
    required this.id,
    required this.title,
    required this.creator,
    required this.language,
    required this.cefrLevel,
    required this.accent,
    required this.licenseStatus,
    required this.creatorContact,
    required this.attribution,
    required this.enabled,
    this.youTubePlaylistId,
    this.items = const [],
  });

  final String id;
  final String title;
  final String creator;

  /// Language code of the speech, e.g. `es`.
  final String language;
  final String cefrLevel;
  final String accent;
  final LicenseStatus licenseStatus;

  /// Where to ask for permission (an email or a contact page).
  final String creatorContact;

  /// The credit line shown with the playlist.
  final String attribution;

  /// One word removes the playlist: `false`.
  final bool enabled;

  /// YouTube's own `list=` id, when one was verified.
  final String? youTubePlaylistId;

  /// Verified videos, in order. Empty: nothing to queue yet.
  final List<VideoItem> items;

  /// Index of [videoId] in [items], or -1.
  int indexOf(String videoId) => items.indexWhere((v) => v.videoId == videoId);
}

/// The master switch. `false` drops every
/// [LicenseStatus.personalUsePendingPermission] playlist at once.
const bool kEnablePendingPermissionPlaylists = true;

/// Every playlist. Each has `enabled:` on its own line.
// Sources: docs/proyecto/29-youtube-playlists-transcripts.md (the ledger) and
// Salim's report "Beginner Spanish Channels for Coquí" (Drive
// 1X9lvVQCVdvKxJrAZ01xYF4KR_9ZGG4HuDexdEn73oJc, read 2026-12-01). The report
// marks most YouTube list= and video ids "Not confirmed", so those stay null
// and `items` stays empty until a verified id is added.
const List<Playlist> kPlaylists = [
  Playlist(
    id: 'videoele-a1',
    title: 'VideoEle A1',
    creator: 'VideoEle (Agustín Iruela)',
    language: 'es',
    cefrLevel: 'A1',
    accent: 'Spain',
    licenseStatus: LicenseStatus.personalUsePendingPermission,
    // Report: web form only, email not published. Licence CC BY-NC-ND 4.0.
    creatorContact: 'https://videoele.com/Contacto.html',
    attribution: 'VideoEle, videoele.com (CC BY-NC-ND 4.0)',
    enabled: true,
    // Report: exact YouTube list= URLs "Not confirmed".
  ),
  Playlist(
    id: 'spanish-playground-buena-gente',
    title: 'Buena Gente, season 1',
    creator: 'Spanish Playground',
    language: 'es',
    // Doc: beginner, no CEFR label.
    cefrLevel: 'A1',
    accent: 'Mexico (Guanajuato)',
    licenseStatus: LicenseStatus.personalUsePendingPermission,
    creatorContact: 'https://spanishplayground.net/contact',
    attribution: 'Spanish Playground, spanishplayground.net',
    enabled: true,
    // Report: season 1 playlist link (list= id as printed in the report).
    youTubePlaylistId: 'PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U',
    // Videos: youtube.com/playlist?list=PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U, read 2026-12-01, in YouTube's
    // order. Minutes are YouTube's lengths, rounded (at least 1).
    items: [
      VideoItem(
        videoId: 'LtCorVH5ukU',
        title: 'Learn Spanish Video Series Buena Gente S1 E1',
        minutes: 6,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/LtCorVH5ukU.vtt',
      ),
      VideoItem(
        videoId: 'lTDFYd8OhS8',
        title: 'Learn Spanish Video Series Buena Gente S1 E2',
        minutes: 7,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/lTDFYd8OhS8.vtt',
      ),
      VideoItem(
        videoId: '4UZ0FYAxn0s',
        title: 'Learn Spanish Video Series Buena Gente S1 E3',
        minutes: 4,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/4UZ0FYAxn0s.vtt',
      ),
      VideoItem(
        videoId: 'Jj0YuP3oxaw',
        title: 'Learn Spanish Video Series Buena Gente S1 E4',
        minutes: 7,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/Jj0YuP3oxaw.vtt',
      ),
      VideoItem(
        videoId: 'vM-DcZbd2Vc',
        title: 'Learn Spanish Video Series Buena Gente S1 E5',
        minutes: 5,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/vM-DcZbd2Vc.vtt',
      ),
      VideoItem(
        videoId: '6tMetbapGPM',
        title: 'Learn Spanish Video Series Buena Gente S1 E6',
        minutes: 10,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/6tMetbapGPM.vtt',
      ),
      VideoItem(
        videoId: 'FO2VKAnR9yw',
        title: 'Spanish Vocabulary Words | Buena Gente Season 1 | Learn Spanish Video Series',
        minutes: 2,
      ),
      VideoItem(
        videoId: 't93pRR2LxM0',
        title: 'Buena Gente Theme Song Lyrics',
        minutes: 2,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/t93pRR2LxM0.vtt',
      ),
      VideoItem(
        videoId: 'DZxWr_rV2Wo',
        title: 'Trailer Buena Gente Season 2',
        minutes: 1,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/DZxWr_rV2Wo.vtt',
      ),
    ],
  ),
  Playlist(
    id: 'fabulaudit-spanish-course',
    title: 'Spanish from nothing',
    creator: 'Fabulaudit',
    language: 'es',
    cefrLevel: 'A1',
    accent: 'Argentina',
    licenseStatus: LicenseStatus.personalUsePendingPermission,
    // Doc: the contact address is in the video descriptions.
    creatorContact: 'https://www.youtube.com/@Fabulaudit',
    attribution: 'Fabulaudit on YouTube',
    enabled: true,
    // Report: exact list= URL "Not confirmed".
  ),
  Playlist(
    id: 'easy-spanish-a1',
    title: 'Spanish A1 for absolute beginners',
    creator: 'Easy Spanish',
    language: 'es',
    cefrLevel: 'A1',
    accent: 'Spain, Mexico, Colombia',
    licenseStatus: LicenseStatus.personalUsePendingPermission,
    creatorContact: 'info@easy-spanish.org',
    attribution: 'Easy Spanish on YouTube',
    enabled: true,
    // Report: this list= URL "Not confirmed".
  ),
  Playlist(
    id: 'easy-spanish-a2',
    title: 'Spanish A2 for beginners',
    creator: 'Easy Spanish',
    language: 'es',
    cefrLevel: 'A2',
    accent: 'Spain, Mexico, Colombia',
    licenseStatus: LicenseStatus.personalUsePendingPermission,
    creatorContact: 'info@easy-spanish.org',
    attribution: 'Easy Spanish on YouTube',
    enabled: true,
    // Report: this list= URL "Not confirmed".
  ),
  Playlist(
    id: 'spanish-with-kerry-boricua',
    title: 'Learn Spanish a lo Boricua',
    creator: 'Spanish with Kerry',
    language: 'es',
    // Doc: mixed-level podcast, no CEFR label.
    cefrLevel: 'A2',
    accent: 'Puerto Rico',
    licenseStatus: LicenseStatus.personalUsePendingPermission,
    creatorContact: 'https://courses.spanishwithkerry.com/contact',
    attribution: 'Spanish with Kerry on YouTube',
    enabled: true,
    youTubePlaylistId: 'PLROaD0qlVIRJh40X3uf5SFROMGWXJGmlO',
    // Videos: youtube.com/playlist?list=PLROaD0qlVIRJh40X3uf5SFROMGWXJGmlO, read 2026-12-01, in YouTube's
    // order. Minutes are YouTube's lengths, rounded (at least 1).
    items: [
      VideoItem(
        videoId: 'vAqMBNWYvW0',
        title: 'Christmas in PUERTO RICO | Ep 1- La Parranda',
        minutes: 19,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/vAqMBNWYvW0.vtt',
      ),
      VideoItem(
        videoId: 'Pnj033X6dAA',
        title: 'Have you heard a Puerto Rican “arrastrar la R”?',
        minutes: 1,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/Pnj033X6dAA.vtt',
      ),
      VideoItem(
        videoId: 'MxRoGHjhrLg',
        title: 'CLASS- Christmas in PUERTO RICO | Ep 2. Clase- La Parranda',
        minutes: 42,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/MxRoGHjhrLg.vtt',
      ),
      VideoItem(
        videoId: 'LxQYZbPfXyg',
        title: 'Ep 3. Conversación- Los apodos & El Carnaval Ponceño',
        minutes: 23,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/LxQYZbPfXyg.vtt',
      ),
      VideoItem(
        videoId: 'S7qR99Vf1qM',
        title: 'Ep 4. Clase- Los Apodos & El Carnaval',
        minutes: 33,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/S7qR99Vf1qM.vtt',
      ),
      VideoItem(
        videoId: 'ZDa-rUwqRd4',
        title: 'Ep 5. Conversación- Mujeres Ilustres de Puerto Rico',
        minutes: 21,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/ZDa-rUwqRd4.vtt',
      ),
      VideoItem(
        videoId: 'RjH0JR0T1x4',
        title: 'Ep 6.  Clase "Las Mujeres Ilustres de PR"',
        minutes: 48,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/RjH0JR0T1x4.vtt',
      ),
      VideoItem(
        videoId: '19ve8JTaJKw',
        title: 'Ep 7. Conversación- La comida típica de Puero Rico',
        minutes: 20,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/19ve8JTaJKw.vtt',
      ),
      VideoItem(
        videoId: 'IblQsprbgSQ',
        title: 'Ep 8. Clase- La comida típica de Puerto Rico',
        minutes: 41,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/IblQsprbgSQ.vtt',
      ),
      VideoItem(
        videoId: 'ZjZG178j4MU',
        title: 'Ep 10. Clase- El cine y la nostaliga de Super Mario Bros',
        minutes: 44,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/ZjZG178j4MU.vtt',
      ),
      VideoItem(
        videoId: 'y_4kdt31Ps0',
        title: 'Ep 11. Conversación- Tu personalidad en Español y el WWE',
        minutes: 21,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/y_4kdt31Ps0.vtt',
      ),
      VideoItem(
        videoId: 'f1NmzGK6epQ',
        title: 'Ep 12. Clase- Tu personalidad en Español y el WWE',
        minutes: 37,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/f1NmzGK6epQ.vtt',
      ),
      VideoItem(
        videoId: '4Ghb8eVmPzo',
        title:
            'Ep 14. Clase- Choque cultural para Alfredo en Carolina del Norte',
        minutes: 31,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/4Ghb8eVmPzo.vtt',
      ),
      VideoItem(
        videoId: 'oysekdajTLc',
        title:
            'Ep 15. Conversación- Mi maestra original del Español a lo Boricua',
        minutes: 28,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/oysekdajTLc.vtt',
      ),
      VideoItem(
        videoId: '7WKg2HPQey0',
        title: 'Ep 16. Clase- Mi maestra original del Español a lo Boricua',
        minutes: 52,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/7WKg2HPQey0.vtt',
      ),
      VideoItem(
        videoId: 'qH3faxeSr1o',
        title: 'Never miss a WORD again! 🇵🇷',
        minutes: 1,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/qH3faxeSr1o.vtt',
      ),
      VideoItem(
        videoId: 'cEEIZSBwQnY',
        title: 'Ep 17. Conversación- Ningún día de independencia',
        minutes: 20,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/cEEIZSBwQnY.vtt',
      ),
      VideoItem(
        videoId: 'Dwu3modc_VA',
        title: 'Ep 18. Clase- Ningún Día de Independencia',
        minutes: 29,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/Dwu3modc_VA.vtt',
      ),
      VideoItem(
        videoId: 'TZOEENhUwHk',
        title: 'Ep 20. Clase- Día de playa & La serie "Quarterback"',
        minutes: 39,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/TZOEENhUwHk.vtt',
      ),
      VideoItem(
        videoId: 'jLMMekMm0zs',
        title: 'Ep 21. Conversación- "El que quiere, puede" con Dean Huertas',
        minutes: 31,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/jLMMekMm0zs.vtt',
      ),
      VideoItem(
        videoId: 'GYirEfnncuc',
        title: 'Ep. 22 Clase- "El que quiere, puede" con Dean Huertas',
        minutes: 27,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/GYirEfnncuc.vtt',
      ),
      VideoItem(
        videoId: 'kl9MB-Dk6qQ',
        title: 'Ep 23. Conversación- El gym & Ser consistentes',
        minutes: 18,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/kl9MB-Dk6qQ.vtt',
      ),
      VideoItem(
        videoId: 'y5lsEuAQATk',
        title: 'Ep. 24 Clase- El Gym & Ser consistentes',
        minutes: 38,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/y5lsEuAQATk.vtt',
      ),
      VideoItem(
        videoId: 'dXjSKuvhtLc',
        title: 'Ep 25 Conversación- El primer tatuaje de Alfredo',
        minutes: 19,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/dXjSKuvhtLc.vtt',
      ),
      VideoItem(
        videoId: 'v6C5E1cs1nM',
        title: 'Ep 26 Clase- El primer tatuaje de Alfredo',
        minutes: 33,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/v6C5E1cs1nM.vtt',
      ),
      VideoItem(
        videoId: 'cwJj4zzaUlI',
        title: 'Ep 27. Conversación- Jugando trivia en Español',
        minutes: 15,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/cwJj4zzaUlI.vtt',
      ),
      VideoItem(
        videoId: 'UP8txZIuK8A',
        title: 'Ep 28 Clase- Jugando Trivia en Español',
        minutes: 24,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/UP8txZIuK8A.vtt',
      ),
      VideoItem(
        videoId: 'rGFtv5Jb2JM',
        title: '3 years later, Puerto Rico still challenges me',
        minutes: 15,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/rGFtv5Jb2JM.vtt',
      ),
      VideoItem(
        videoId: 'PB-1CFwGJLk',
        title: 'When my Puerto Rican boyfriend laughs at me 😭',
        minutes: 25,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/PB-1CFwGJLk.vtt',
      ),
      VideoItem(
        videoId: '0ZuE_4HOJpI',
        title: 'Allow Bad Bunny (and me) to Teach You Spanish',
        minutes: 13,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/0ZuE_4HOJpI.vtt',
      ),
      VideoItem(
        videoId: 'YMvS5sXyUEg',
        title: 'PART 2- Allow Bad Bunny (and me) to Teach You Spanish',
        minutes: 11,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/YMvS5sXyUEg.vtt',
      ),
      VideoItem(
        videoId: 'dkfa-vGAqn0',
        title: 'Allow Bad Bunny (and me) to Teach You Spanish- PART 3',
        minutes: 21,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/dkfa-vGAqn0.vtt',
      ),
      VideoItem(
        videoId: '2jux8QeRLUQ',
        title: 'Allow Bad Bunny (and me) to Teach You Spanish- PART 4',
        minutes: 16,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/2jux8QeRLUQ.vtt',
      ),
      VideoItem(
        videoId: 'dAZkTYmja1E',
        title: 'Allow Bad Bunny (and me) to Teach You Spanish- PART 5',
        minutes: 32,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/dAZkTYmja1E.vtt',
      ),
      VideoItem(
        videoId: 'SqJPg-ePKAQ',
        title: 'Ep 36- PRACTICE RESPONDING IN SPANISH! Basic Trivia questions',
        minutes: 7,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/SqJPg-ePKAQ.vtt',
      ),
      VideoItem(
        videoId: 'BgoTmakyxi0',
        title: 'Ep 37 CLASS- Basic Trivia',
        minutes: 21,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/BgoTmakyxi0.vtt',
      ),
      VideoItem(
        videoId: 'KpdSNVAoWqk',
        title: 'Ep 38. Learn Parranda Songs 🎵',
        minutes: 20,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/KpdSNVAoWqk.vtt',
      ),
      VideoItem(
        videoId: 'ghbeDtzs22I',
        title: 'Ep 39. CLASS- Learn Parranda Songs 🎵',
        minutes: 32,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/ghbeDtzs22I.vtt',
      ),
      VideoItem(
        videoId: 'gYiBNPlv3lw',
        title: 'Ep 40- What we REALLY think about La SanSe',
        minutes: 21,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/gYiBNPlv3lw.vtt',
      ),
      VideoItem(
        videoId: 'R_iIQwuikfw',
        title: 'Ep 41. CLASE- What we REALLY think about La SanSe',
        minutes: 10,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/R_iIQwuikfw.vtt',
      ),
      VideoItem(
        videoId: 'Fdhlxej4kk0',
        title: 'Ep 42 Ordering in a restaurant A LO BORICUA',
        minutes: 26,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/Fdhlxej4kk0.vtt',
      ),
      VideoItem(
        videoId: 'w6OEEraEeu0',
        title: 'Ep 43. CLASS- Ordering in a restaurant A LO BORICUA',
        minutes: 29,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/w6OEEraEeu0.vtt',
      ),
      VideoItem(
        videoId: 'vnk94Rhl-0I',
        title: 'Ep 44. Shopping A LO BORICUA- Grocery store, pharmacy, mall',
        minutes: 12,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/vnk94Rhl-0I.vtt',
      ),
      VideoItem(
        videoId: '2y-ou2vTNDE',
        title: '"Before I had friends, I had cashiers" 😂 | Ep 45. CLASS- Shopping a lo Boricua',
        minutes: 20,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/2y-ou2vTNDE.vtt',
      ),
      VideoItem(
        videoId: 'RMG48CoBrBs',
        title: 'SAVE THE DATE | Ep 46',
        minutes: 3,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/RMG48CoBrBs.vtt',
      ),
      VideoItem(
        videoId: 'dO21F4U3YEk',
        title: 'Getting Gas in PR | Ep. 48',
        minutes: 6,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/dO21F4U3YEk.vtt',
      ),
      VideoItem(
        videoId: '1ZIgHMug_Sw',
        title: 'The ONLY METHOD You Need to Learn Spanish- "The Slight Edge"',
        minutes: 12,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/1ZIgHMug_Sw.vtt',
      ),
      VideoItem(
        videoId: '1i17fIGrJu4',
        title: '9 Actitudes de Mindfulness | Ep 51',
        minutes: 22,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/1i17fIGrJu4.vtt',
      ),
      VideoItem(
        videoId: 's1MdR_DIhuo',
        title: 'PUERTO RICAN SPANISH- Short Convos | Ep 52',
        minutes: 9,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/s1MdR_DIhuo.vtt',
      ),
      VideoItem(
        videoId: '3QciIlWfYR0',
        title: 'PUERTO RICAN SPANISH- How was your morning? | Ep 53',
        minutes: 10,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/3QciIlWfYR0.vtt',
      ),
      VideoItem(
        videoId: '8fx359V_C4w',
        title: 'PUERTO RICAN SPANISH- La Bomba 💃 | Ep 54',
        minutes: 7,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/8fx359V_C4w.vtt',
      ),
      VideoItem(
        videoId: 'ZjOcr7EUgPs',
        title: 'Puerto Rico Spanish- Halloween | Ep 55',
        minutes: 8,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/ZjOcr7EUgPs.vtt',
      ),
      VideoItem(
        videoId: 'InikUYhfY1E',
        title: 'Historic elections in Puerto Rico | Ep 56',
        minutes: 10,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/InikUYhfY1E.vtt',
      ),
      VideoItem(
        videoId: 'IdKd5HLBOxQ',
        title: 'Bad Bunny\'s New Album! | Ep 57',
        minutes: 12,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/IdKd5HLBOxQ.vtt',
      ),
      VideoItem(
        videoId: '1s7T789QsWk',
        title: 'Our 1st PR Spanish Immersion Retreat | Ep 58',
        minutes: 20,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/1s7T789QsWk.vtt',
      ),
      VideoItem(
        videoId: 'wBq2VpzWDN8',
        title: 'APPLICATIONS OPEN- 2026 Spanish Immersion Retreat in Ponce, Puerto Rico',
        minutes: 18,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/wBq2VpzWDN8.vtt',
      ),
      VideoItem(
        videoId: '3ZwQjkUCwNQ',
        title: 'Puerto Rican Spanish for Beginners 1 Course | Ep 60',
        minutes: 13,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/3ZwQjkUCwNQ.vtt',
      ),
      VideoItem(
        videoId: 'QkJvG6b4mBI',
        title: 'APPLICATIONS OPEN- 2027 Spanish Immersion Retreat in Ponce, Puerto Rico',
        minutes: 14,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/QkJvG6b4mBI.vtt',
      ),
      VideoItem(
        videoId: 'x0sKUpwWkgE',
        title: 'Ep 9. Conversación- El cine & la nostalgia de Super Mario Bros',
        minutes: 22,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/x0sKUpwWkgE.vtt',
      ),
      VideoItem(
        videoId: '-gvEkdowykk',
        title: 'Ep 13. Conversation - Cultural shock for Alfredo in North Carolina',
        minutes: 24,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/-gvEkdowykk.vtt',
      ),
      VideoItem(
        videoId: 'BOTC7eZM5I8',
        title: 'Ep 19. Conversation - Beach Day & The "Quarterback" series',
        minutes: 23,
        transcriptAsset:
            'packages/feature_video/assets/transcripts/BOTC7eZM5I8.vtt',
      ),
    ],
  ),
  Playlist(
    id: 'slow-dominican-spanish',
    title: 'Slow Dominican Spanish',
    creator: 'Slow Dominican Spanish',
    language: 'es',
    // Doc: slow learner Spanish, no CEFR label.
    cefrLevel: 'A2',
    accent: 'Dominican Republic',
    licenseStatus: LicenseStatus.personalUsePendingPermission,
    creatorContact: 'https://www.patreon.com/cw/SlowDominicanSpanish',
    attribution: 'Slow Dominican Spanish on YouTube',
    enabled: true,
    // Doc: exact list= URL "Not confirmed".
  ),
];

/// The playlists to show. The only way anything reads [kPlaylists].
List<Playlist> enabledPlaylists({
  List<Playlist> all = kPlaylists,
  bool enablePending = kEnablePendingPermissionPlaylists,
}) => [
  for (final p in all)
    if (p.enabled &&
        (enablePending ||
            p.licenseStatus != LicenseStatus.personalUsePendingPermission))
      p,
];

/// The playlist [id] when it is enabled; null when missing or removed.
Playlist? playlistById(
  String id, {
  List<Playlist> all = kPlaylists,
  bool enablePending = kEnablePendingPermissionPlaylists,
}) {
  for (final p in enabledPlaylists(all: all, enablePending: enablePending)) {
    if (p.id == id) return p;
  }
  return null;
}

/// The enabled playlist whose registry id or YouTube `list=` id is
/// [idOrListId]; null when missing or removed.
Playlist? playlistFor(
  String idOrListId, {
  List<Playlist> all = kPlaylists,
  bool enablePending = kEnablePendingPermissionPlaylists,
}) {
  for (final p in enabledPlaylists(all: all, enablePending: enablePending)) {
    if (p.id == idOrListId || p.youTubePlaylistId == idOrListId) return p;
  }
  return null;
}

/// The enabled registry video whose [VideoItem.videoId] is [videoId];
/// null when missing or its playlist is disabled/removed.
VideoItem? videoFor(
  String videoId, {
  List<Playlist> all = kPlaylists,
  bool enablePending = kEnablePendingPermissionPlaylists,
}) {
  for (final p in enabledPlaylists(all: all, enablePending: enablePending)) {
    for (final v in p.items) {
      if (v.videoId == videoId) return v;
    }
  }
  return null;
}
