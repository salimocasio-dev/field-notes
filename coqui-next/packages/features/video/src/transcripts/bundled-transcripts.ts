type RawTranscriptLoader = () => Promise<{ readonly default: string }>;

const BUNDLED_TRANSCRIPT_LOADERS: Readonly<Record<string, RawTranscriptLoader>> = {
  'assets/transcripts/4UZ0FYAxn0s.vtt': () => import('../../assets/transcripts/4UZ0FYAxn0s.vtt?raw'),
  'assets/transcripts/6tMetbapGPM.vtt': () => import('../../assets/transcripts/6tMetbapGPM.vtt?raw'),
  'assets/transcripts/DZxWr_rV2Wo.vtt': () => import('../../assets/transcripts/DZxWr_rV2Wo.vtt?raw'),
  'assets/transcripts/Jj0YuP3oxaw.vtt': () => import('../../assets/transcripts/Jj0YuP3oxaw.vtt?raw'),
  'assets/transcripts/LtCorVH5ukU.vtt': () => import('../../assets/transcripts/LtCorVH5ukU.vtt?raw'),
  'assets/transcripts/LxQYZbPfXyg.vtt': () => import('../../assets/transcripts/LxQYZbPfXyg.vtt?raw'),
  'assets/transcripts/Pnj033X6dAA.vtt': () => import('../../assets/transcripts/Pnj033X6dAA.vtt?raw'),
  'assets/transcripts/ZDa-rUwqRd4.vtt': () => import('../../assets/transcripts/ZDa-rUwqRd4.vtt?raw'),
  'assets/transcripts/lTDFYd8OhS8.vtt': () => import('../../assets/transcripts/lTDFYd8OhS8.vtt?raw'),
  'assets/transcripts/t93pRR2LxM0.vtt': () => import('../../assets/transcripts/t93pRR2LxM0.vtt?raw'),
  'assets/transcripts/vAqMBNWYvW0.vtt': () => import('../../assets/transcripts/vAqMBNWYvW0.vtt?raw'),
  'assets/transcripts/vM-DcZbd2Vc.vtt': () => import('../../assets/transcripts/vM-DcZbd2Vc.vtt?raw'),
};

const PACKAGE_ASSET_PREFIX = 'packages/feature_video/';

export const BUNDLED_TRANSCRIPT_PATHS: readonly string[] = Object.freeze(
  Object.keys(BUNDLED_TRANSCRIPT_LOADERS).map((key) => `${PACKAGE_ASSET_PREFIX}${key}`),
);

/**
 * Reads a bundled transcript asset shipped inside `@coqui/feature-video`;
 * returns `null` when missing or unreadable. Accepts both
 * `'packages/feature_video/assets/transcripts/<id>.vtt'` and
 * `'assets/transcripts/<id>.vtt'`.
 */
export async function loadBundledTranscript(assetPath: string): Promise<string | null> {
  const normalized = assetPath.startsWith(PACKAGE_ASSET_PREFIX)
    ? assetPath.slice(PACKAGE_ASSET_PREFIX.length)
    : assetPath;
  const loader = BUNDLED_TRANSCRIPT_LOADERS[normalized];
  if (loader === undefined) return null;
  try {
    const mod = await loader();
    return mod.default;
  } catch {
    return null;
  }
}
