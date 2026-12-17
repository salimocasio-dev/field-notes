import { SPANISH_DICTIONARY_NOTICE_PATH, SPANISH_DICTIONARY_PATH, type ReadText } from '@coqui/content';
import type { DictionaryExportSource } from '@coqui/feature-profile';

/**
 * The dictionary and its notice for the Me tab's export, byte for byte: `readExact` must give a
 * file's text as it is (a leading BOM and line endings kept), which `fetchingReadExactText` does.
 */
export function createDictionaryExport(readExact: ReadText): DictionaryExportSource {
  return {
    readTsv: () => readExact(SPANISH_DICTIONARY_PATH),
    readNotice: () => readExact(SPANISH_DICTIONARY_NOTICE_PATH),
  };
}
