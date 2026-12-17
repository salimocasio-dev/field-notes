import { afterEach, describe, expect, it } from 'vitest';

import { createInputBackupFilePicker, createInputFilePicker } from '../src/start/file-pickers.ts';

afterEach(() => {
  document.body.replaceChildren();
});

const pending = (): HTMLInputElement => {
  const input = document.querySelector('input[type="file"]');
  if (!(input instanceof HTMLInputElement)) throw new Error('no file input is open');
  return input;
};

const choose = (input: HTMLInputElement, file: File): void => {
  Object.defineProperty(input, 'files', { value: { item: () => file, length: 1 } });
  input.dispatchEvent(new Event('change'));
};

describe('the book picker', () => {
  it('asks for the extensions it was given, and gives the chosen file’s bytes', async () => {
    const picked = createInputFilePicker().pick({ allowedExtensions: ['txt', 'epub'] });
    const input = pending();
    expect(input.accept).toBe('.txt,.epub');
    choose(input, new File([new Uint8Array([1, 2, 3])], 'book.txt'));
    const file = await picked;
    expect(file?.name).toBe('book.txt');
    expect([...(file?.bytes ?? [])]).toEqual([1, 2, 3]);
    expect(document.querySelector('input')).toBeNull();
  });

  it('gives null when the learner closes the picker', async () => {
    const picked = createInputFilePicker().pick({ allowedExtensions: ['txt'] });
    pending().dispatchEvent(new Event('cancel'));
    await expect(picked).resolves.toBeNull();
    expect(document.querySelector('input')).toBeNull();
  });

  it('gives null when a change comes with no file', async () => {
    const picked = createInputFilePicker().pick({ allowedExtensions: ['txt'] });
    const input = pending();
    Object.defineProperty(input, 'files', { value: { item: () => null, length: 0 } });
    input.dispatchEvent(new Event('change'));
    await expect(picked).resolves.toBeNull();
  });
});

describe('the backup picker', () => {
  it('asks for a JSON file, and gives its text', async () => {
    const picked = createInputBackupFilePicker().pickJson();
    const input = pending();
    expect(input.accept).toBe('.json,application/json');
    choose(input, new File(['{"a":1}'], 'backup.json'));
    await expect(picked).resolves.toEqual({ name: 'backup.json', text: '{"a":1}' });
  });

  it('gives null when cancelled, and answers once only', async () => {
    const picked = createInputBackupFilePicker().pickJson();
    const input = pending();
    input.dispatchEvent(new Event('cancel'));
    input.dispatchEvent(new Event('change'));
    await expect(picked).resolves.toBeNull();
  });
});
