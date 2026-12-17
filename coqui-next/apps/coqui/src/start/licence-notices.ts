import type { ReadText } from '@coqui/content';
import type { LicenseNoticeEntry, LicenseNoticeFile } from '@coqui/feature-profile';

// The notices the asset pipeline writes into a build (`notices/README.md`, `software.md`,
// `native-software.md`), shown in About > Licences besides the notices the Me tab carries. Each is
// shown with the licence texts it links to.

const INDEXES = [
  { file: 'README.md', id: 'asset-notices', name: 'Asset notices' },
  { file: 'software.md', id: 'software-notices', name: 'Software notices' },
  { file: 'native-software.md', id: 'native-software-notices', name: 'Native software notices' },
] as const;

const INDEX_FILES: ReadonlySet<string> = new Set(INDEXES.map(({ file }) => file));
/** A relative link to a text file of the notices folder. */
const LINK = /\]\(([\w.-]+\.(?:txt|md))\)/gu;

async function readOrWarn(read: ReadText, file: string): Promise<string | null> {
  try {
    return await read(`notices/${file}`);
  } catch (error) {
    console.warn(`the notice file ${file} could not be read`, error);
    return null;
  }
}

/**
 * The pipeline's notices of this build. A file that cannot be read is left out, with a warning; it
 * never fails the rest.
 */
export async function readPipelineNotices(read: ReadText): Promise<readonly LicenseNoticeEntry[]> {
  const entries: LicenseNoticeEntry[] = [];
  for (const index of INDEXES) {
    const text = await readOrWarn(read, index.file);
    if (text === null) continue;
    const files: LicenseNoticeFile[] = [{ fileName: index.file, text }];
    const linked = new Set<string>();
    for (const match of text.matchAll(LINK)) {
      const file = match[1];
      if (file !== undefined && !INDEX_FILES.has(file)) linked.add(file);
    }
    for (const file of linked) {
      const body = await readOrWarn(read, file);
      if (body !== null) files.push({ fileName: file, text: body });
    }
    entries.push({
      id: index.id,
      spdxId: 'NOASSERTION',
      name: index.name,
      license: 'See the notice files',
      scope: 'This build',
      noticeFiles: files,
    });
  }
  return entries;
}
