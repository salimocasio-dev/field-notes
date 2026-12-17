import { PERSONAL_USE_TRANSCRIPTS } from '../transcripts/auto-transcript.ts';

export const LICENSE_STATUSES = [
  'ccBy',
  'personalUsePendingPermission',
  'licensed',
] as const;

export type LicenseStatus = (typeof LICENSE_STATUSES)[number];

/** One video of a `Playlist`. */
export interface VideoItem {
  readonly videoId: string;
  readonly title: string;
  readonly minutes: number;
  /** Asset path of a transcript Coquí may use; null when none. */
  readonly transcriptAsset?: string | null | undefined;
  /** Overrides the playlist's level for this video; null uses the playlist's. */
  readonly cefrLevel?: string | null | undefined;
}

/** A fixed-order list of videos from one creator. */
export interface Playlist {
  readonly id: string;
  readonly title: string;
  readonly creator: string;
  /** Language code of the speech, e.g. `es`. */
  readonly language: string;
  readonly cefrLevel: string;
  readonly accent: string;
  readonly licenseStatus: LicenseStatus;
  /** Where to ask for permission (an email or a contact page). */
  readonly creatorContact: string;
  /** The credit line shown with the playlist. */
  readonly attribution: string;
  /** One word removes the playlist: `false`. */
  readonly enabled: boolean;
  /** YouTube's own `list=` id, when one was verified. */
  readonly youTubePlaylistId?: string | null | undefined;
  /** Verified videos, in order. Empty: nothing to queue yet. */
  readonly items: readonly VideoItem[];
}

export function playlistIndexOf(playlist: Playlist, videoId: string): number {
  return playlist.items.findIndex((item) => item.videoId === videoId);
}

/**
 * The master switch. `false` drops every `personalUsePendingPermission`
 * playlist at once.
 */
export const ENABLE_PENDING_PERMISSION_PLAYLISTS = true;

const ASSET_PREFIX = 'packages/feature_video/assets/transcripts';

function item(
  videoId: string,
  title: string,
  minutes: number,
  hasTranscript = false,
): VideoItem {
  return hasTranscript
    ? { videoId, title, minutes, transcriptAsset: `${ASSET_PREFIX}/${videoId}.vtt` }
    : { videoId, title, minutes };
}

/** Every playlist. Each has `enabled:` on its own line. */
export const PLAYLISTS: readonly Playlist[] = [
  {
    id: 'videoele-spanish-a1',
    title: 'VideoEle A1',
    creator: 'VideoEle (Agustín Iruela)',
    language: 'es',
    cefrLevel: 'A1',
    accent: 'Spain',
    licenseStatus: 'personalUsePendingPermission',
    creatorContact: 'https://videoele.com/Contacto.html',
    attribution: 'VideoEle, videoele.com (CC BY-NC-ND 4.0)',
    enabled: true,
    items: [],
  },
  {
    id: 'spanish-playground-buena-gente',
    title: 'Buena Gente, season 1',
    creator: 'Spanish Playground',
    language: 'es',
    cefrLevel: 'A1',
    accent: 'Mexico (Guanajuato)',
    licenseStatus: 'personalUsePendingPermission',
    creatorContact: 'https://spanishplayground.net/contact',
    attribution: 'Spanish Playground, spanishplayground.net',
    enabled: true,
    youTubePlaylistId: 'PLHWAe4rFdBzy69XpSbjA5BuDwfE64Y_8U',
    items: [
      item('LtCorVH5ukU', 'Learn Spanish Video Series Buena Gente S1 E1', 6, true),
      item('lTDFYd8OhS8', 'Learn Spanish Video Series Buena Gente S1 E2', 7, true),
      item('4UZ0FYAxn0s', 'Learn Spanish Video Series Buena Gente S1 E3', 4, true),
      item('Jj0YuP3oxaw', 'Learn Spanish Video Series Buena Gente S1 E4', 7, true),
      item('vM-DcZbd2Vc', 'Learn Spanish Video Series Buena Gente S1 E5', 5, true),
      item('6tMetbapGPM', 'Learn Spanish Video Series Buena Gente S1 E6', 10, true),
      item('FO2VKAnR9yw', 'Spanish Vocabulary Words | Buena Gente Season 1 | Learn Spanish Video Series', 2),
      item('t93pRR2LxM0', 'Buena Gente Theme Song Lyrics', 2, true),
      item('DZxWr_rV2Wo', 'Trailer Buena Gente Season 2', 1, true),
    ],
  },
  {
    id: 'fabulaudit-spanish-course',
    title: 'Spanish from nothing',
    creator: 'Fabulaudit',
    language: 'es',
    cefrLevel: 'A1',
    accent: 'Argentina',
    licenseStatus: 'personalUsePendingPermission',
    creatorContact: 'https://www.youtube.com/@Fabulaudit',
    attribution: 'Fabulaudit on YouTube',
    enabled: true,
    items: [],
  },
  {
    id: 'easy-spanish-a1',
    title: 'Spanish A1 for absolute beginners',
    creator: 'Easy Spanish',
    language: 'es',
    cefrLevel: 'A1',
    accent: 'Spain, Mexico, Colombia',
    licenseStatus: 'personalUsePendingPermission',
    creatorContact: 'info@easy-spanish.org',
    attribution: 'Easy Spanish on YouTube',
    enabled: true,
    items: [],
  },
  {
    id: 'easy-spanish-a2',
    title: 'Spanish A2 for beginners',
    creator: 'Easy Spanish',
    language: 'es',
    cefrLevel: 'A2',
    accent: 'Spain, Mexico, Colombia',
    licenseStatus: 'personalUsePendingPermission',
    creatorContact: 'info@easy-spanish.org',
    attribution: 'Easy Spanish on YouTube',
    enabled: true,
    items: [],
  },
  {
    id: 'spanish-with-kerry-boricua',
    title: 'Learn Spanish a lo Boricua',
    creator: 'Spanish with Kerry',
    language: 'es',
    cefrLevel: 'A2',
    accent: 'Puerto Rico',
    licenseStatus: 'personalUsePendingPermission',
    creatorContact: 'https://courses.spanishwithkerry.com/contact',
    attribution: 'Spanish with Kerry on YouTube',
    enabled: true,
    youTubePlaylistId: 'PLROaD0qlVIRJh40X3uf5SFROMGWXJGmlO',
    items: [
      item('vAqMBNWYvW0', 'Christmas in PUERTO RICO | Ep 1- La Parranda', 19, true),
      item('Pnj033X6dAA', 'Have you heard a Puerto Rican “arrastrar la R”?', 1, true),
      item('MxRoGHjhrLg', 'CLASS- Christmas in PUERTO RICO | Ep 2. Clase- La Parranda', 42),
      item('LxQYZbPfXyg', 'Ep 3. Conversación- Los apodos & El Carnaval Ponceño', 23, true),
      item('S7qR99Vf1qM', 'Ep 4. Clase- Los Apodos & El Carnaval', 33),
      item('ZDa-rUwqRd4', 'Ep 5. Conversación- Mujeres Ilustres de Puerto Rico', 21, true),
      item('RjH0JR0T1x4', 'Ep 6.  Clase "Las Mujeres Ilustres de PR"', 48),
      item('19ve8JTaJKw', 'Ep 7. Conversación- La comida típica de Puero Rico', 20),
      item('IblQsprbgSQ', 'Ep 8. Clase- La comida típica de Puerto Rico', 41),
      item('ZjZG178j4MU', 'Ep 10. Clase- El cine y la nostaliga de Super Mario Bros', 44),
      item('y_4kdt31Ps0', 'Ep 11. Conversación- Tu personalidad en Español y el WWE', 21),
      item('f1NmzGK6epQ', 'Ep 12. Clase- Tu personalidad en Español y el WWE', 37),
      item('4Ghb8eVmPzo', 'Ep 14. Clase- Choque cultural para Alfredo en Carolina del Norte', 31),
      item('oysekdajTLc', 'Ep 15. Conversación- Mi maestra original del Español a lo Boricua', 28),
      item('7WKg2HPQey0', 'Ep 16. Clase- Mi maestra original del Español a lo Boricua', 52),
      item('qH3faxeSr1o', 'Never miss a WORD again! 🇵🇷', 1),
      item('cEEIZSBwQnY', 'Ep 17. Conversación- Ningún día de independencia', 20),
      item('Dwu3modc_VA', 'Ep 18. Clase- Ningún Día de Independencia', 29),
      item('TZOEENhUwHk', 'Ep 20. Clase- Día de playa & La serie "Quarterback"', 39),
      item('jLMMekMm0zs', 'Ep 21. Conversación- "El que quiere, puede" con Dean Huertas', 31),
      item('GYirEfnncuc', 'Ep. 22 Clase- "El que quiere, puede" con Dean Huertas', 27),
      item('kl9MB-Dk6qQ', 'Ep 23. Conversación- El gym & Ser consistentes', 18),
      item('y5lsEuAQATk', 'Ep. 24 Clase- El Gym & Ser consistentes', 38),
      item('dXjSKuvhtLc', 'Ep 25 Conversación- El primer tatuaje de Alfredo', 19),
      item('v6C5E1cs1nM', 'Ep 26 Clase- El primer tatuaje de Alfredo', 33),
      item('cwJj4zzaUlI', 'Ep 27. Conversación- Jugando trivia en Español', 15),
      item('UP8txZIuK8A', 'Ep 28 Clase- Jugando Trivia en Español', 24),
      item('rGFtv5Jb2JM', '3 years later, Puerto Rico still challenges me', 15),
      item('PB-1CFwGJLk', 'When my Puerto Rican boyfriend laughs at me 😭', 25),
      item('0ZuE_4HOJpI', 'Allow Bad Bunny (and me) to Teach You Spanish', 13),
      item('YMvS5sXyUEg', 'PART 2- Allow Bad Bunny (and me) to Teach You Spanish', 11),
      item('dkfa-vGAqn0', 'Allow Bad Bunny (and me) to Teach You Spanish- PART 3', 21),
      item('2jux8QeRLUQ', 'Allow Bad Bunny (and me) to Teach You Spanish- PART 4', 16),
      item('dAZkTYmja1E', 'Allow Bad Bunny (and me) to Teach You Spanish- PART 5', 32),
      item('SqJPg-ePKAQ', 'Ep 36- PRACTICE RESPONDING IN SPANISH! Basic Trivia questions', 7),
      item('BgoTmakyxi0', 'Ep 37 CLASS- Basic Trivia', 21),
      item('KpdSNVAoWqk', 'Ep 38. Learn Parranda Songs 🎵', 20),
      item('ghbeDtzs22I', 'Ep 39. CLASS- Learn Parranda Songs 🎵', 32),
      item('gYiBNPlv3lw', 'Ep 40- What we REALLY think about La SanSe', 21),
      item('R_iIQwuikfw', 'Ep 41. CLASE- What we REALLY think about La SanSe', 10),
      item('Fdhlxej4kk0', 'Ep 42 Ordering in a restaurant A LO BORICUA', 26),
      item('w6OEEraEeu0', 'Ep 43. CLASS- Ordering in a restaurant A LO BORICUA', 29),
      item('vnk94Rhl-0I', 'Ep 44. Shopping A LO BORICUA- Grocery store, pharmacy, mall', 12),
      item('2y-ou2vTNDE', '"Before I had friends, I had cashiers" 😂 | Ep 45. CLASS- Shopping a lo Boricua', 20),
      item('RMG48CoBrBs', 'SAVE THE DATE | Ep 46', 3),
      item('dO21F4U3YEk', 'Getting Gas in PR | Ep. 48', 6),
      item('1ZIgHMug_Sw', 'The ONLY METHOD You Need to Learn Spanish- "The Slight Edge"', 12),
      item('1i17fIGrJu4', '9 Actitudes de Mindfulness | Ep 51', 22),
      item('s1MdR_DIhuo', 'PUERTO RICAN SPANISH- Short Convos | Ep 52', 9),
      item('3QciIlWfYR0', 'PUERTO RICAN SPANISH- How was your morning? | Ep 53', 10),
      item('8fx359V_C4w', 'PUERTO RICAN SPANISH- La Bomba 💃 | Ep 54', 7),
      item('ZjOcr7EUgPs', 'Puerto Rico Spanish- Halloween | Ep 55', 8),
      item('InikUYhfY1E', 'Historic elections in Puerto Rico | Ep 56', 10),
      item('IdKd5HLBOxQ', "Bad Bunny's New Album! | Ep 57", 12),
      item('1s7T789QsWk', 'Our 1st PR Spanish Immersion Retreat | Ep 58', 20),
      item('wBq2VpzWDN8', 'APPLICATIONS OPEN- 2026 Spanish Immersion Retreat in Ponce, Puerto Rico', 18),
      item('3ZwQjkUCwNQ', 'Puerto Rican Spanish for Beginners 1 Course | Ep 60', 13),
      item('QkJvG6b4mBI', 'APPLICATIONS OPEN- 2027 Spanish Immersion Retreat in Ponce, Puerto Rico', 14),
      item('x0sKUpwWkgE', 'Ep 9. Conversación- El cine & la nostalgia de Super Mario Bros', 22),
      item('-gvEkdowykk', 'Ep 13. Conversation - Cultural shock for Alfredo in North Carolina', 24),
      item('BOTC7eZM5I8', 'Ep 19. Conversation - Beach Day & The "Quarterback" series', 23),
    ],
  },
  {
    id: 'slow-dominican-spanish',
    title: 'Slow Dominican Spanish',
    creator: 'Slow Dominican Spanish',
    language: 'es',
    cefrLevel: 'A2',
    accent: 'Dominican Republic',
    licenseStatus: 'personalUsePendingPermission',
    creatorContact: 'https://www.patreon.com/cw/SlowDominicanSpanish',
    attribution: 'Slow Dominican Spanish on YouTube',
    enabled: true,
    items: [],
  },
];

export interface RegistryFilterOptions {
  readonly all?: readonly Playlist[] | undefined;
  readonly enablePending?: boolean | undefined;
}

/** The playlists to show. The only way anything reads `PLAYLISTS`. */
export function enabledPlaylists(options?: RegistryFilterOptions): readonly Playlist[] {
  const all = options?.all ?? PLAYLISTS;
  const enablePending = options?.enablePending ?? ENABLE_PENDING_PERMISSION_PLAYLISTS;
  return all.filter(
    (playlist) =>
      playlist.enabled &&
      (enablePending || playlist.licenseStatus !== 'personalUsePendingPermission'),
  );
}

const LEGACY_PLAYLIST_IDS: Readonly<Record<string, string>> = {
  'videoele-a1': 'videoele-spanish-a1',
};

/** The playlist `id` when it is enabled; null when missing or removed. */
export function playlistById(id: string, options?: RegistryFilterOptions): Playlist | null {
  const target = LEGACY_PLAYLIST_IDS[id] ?? id;
  return enabledPlaylists(options).find((playlist) => playlist.id === target) ?? null;
}

/**
 * The enabled playlist whose registry id or YouTube `list=` id is
 * `idOrListId`; null when missing or removed.
 */
export function playlistFor(
  idOrListId: string,
  options?: RegistryFilterOptions,
): Playlist | null {
  const target = LEGACY_PLAYLIST_IDS[idOrListId] ?? idOrListId;
  return (
    enabledPlaylists(options).find(
      (playlist) => playlist.id === target || playlist.youTubePlaylistId === idOrListId,
    ) ?? null
  );
}

/**
 * The enabled registry video whose `videoId` is `videoId`;
 * null when missing or its playlist is disabled/removed.
 */
export function videoFor(videoId: string, options?: RegistryFilterOptions): VideoItem | null {
  for (const playlist of enabledPlaylists(options)) {
    const found = playlist.items.find((entry) => entry.videoId === videoId);
    if (found !== undefined) return found;
  }
  return null;
}

/**
 * Whether bundled transcripts for `playlist` may be loaded in this build.
 * `ccBy` and `licensed` playlists are always allowed; `personalUsePendingPermission`
 * playlists require `personalUseTranscripts`.
 */
export function allowBundledTranscriptFor(
  playlist: Playlist,
  personalUseTranscripts = PERSONAL_USE_TRANSCRIPTS,
): boolean {
  return personalUseTranscripts || playlist.licenseStatus !== 'personalUsePendingPermission';
}

/**
 * The bundled transcript asset for `video` in `playlist` when allowed by
 * `personalUseTranscripts`, otherwise `null`.
 */
export function bundledTranscriptAssetFor(
  playlist: Playlist,
  video: VideoItem,
  personalUseTranscripts = PERSONAL_USE_TRANSCRIPTS,
): string | null {
  return allowBundledTranscriptFor(playlist, personalUseTranscripts)
    ? (video.transcriptAsset ?? null)
    : null;
}

/**
 * The bundled transcript asset for an enabled registry video matching `videoId`,
 * respecting `enablePending` and `personalUseTranscripts`.
 */
export function transcriptAssetForVideo(
  videoId: string,
  options?: RegistryFilterOptions & { readonly personalUseTranscripts?: boolean | undefined },
): string | null {
  const personalUse = options?.personalUseTranscripts ?? PERSONAL_USE_TRANSCRIPTS;
  for (const playlist of enabledPlaylists(options)) {
    for (const entry of playlist.items) {
      if (entry.videoId === videoId) {
        const asset = bundledTranscriptAssetFor(playlist, entry, personalUse);
        if (asset !== null) return asset;
      }
    }
  }
  return null;
}
