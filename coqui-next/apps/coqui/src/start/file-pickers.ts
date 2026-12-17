import type { ImportFilePicker, PickedImportFile } from '@coqui/contracts';
import type { BackupFilePicker, PickedTextFile } from '@coqui/feature-profile';

// A page's file pickers: a hidden `<input type="file">` the learner's tap opens. A picker that is
// closed without a choice gives null.

/** Resolves with the chosen file, or null when the learner closes the picker. */
function chooseFile(accept: string, doc: Document): Promise<File | null> {
  return new Promise((resolve) => {
    const input = doc.createElement('input');
    input.type = 'file';
    input.accept = accept;
    input.style.display = 'none';
    let settled = false;
    const finish = (file: File | null): void => {
      if (settled) return;
      settled = true;
      input.remove();
      resolve(file);
    };
    input.addEventListener('change', () => {
      finish(input.files?.item(0) ?? null);
    });
    input.addEventListener('cancel', () => {
      finish(null);
    });
    doc.body.append(input);
    input.click();
  });
}

export function createInputFilePicker(doc: Document = document): ImportFilePicker {
  return {
    async pick({ allowedExtensions }): Promise<PickedImportFile | null> {
      const file = await chooseFile(allowedExtensions.map((ext) => `.${ext}`).join(','), doc);
      if (file === null) return null;
      return { name: file.name, bytes: new Uint8Array(await file.arrayBuffer()) };
    },
  };
}

export function createInputBackupFilePicker(doc: Document = document): BackupFilePicker {
  return {
    async pickJson(): Promise<PickedTextFile | null> {
      const file = await chooseFile('.json,application/json', doc);
      if (file === null) return null;
      return { name: file.name, text: await file.text() };
    },
  };
}
