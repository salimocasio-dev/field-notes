import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import vm from 'node:vm';
import { describe, expect, it } from 'vitest';
import {
  PCM_CAPTURE_WORKLET_ASSET,
  PCM_CAPTURE_WORKLET_GIT_BLOB,
  pcmCaptureWorkletPath,
} from '../src/index';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const file = join(root, PCM_CAPTURE_WORKLET_ASSET);

interface Posted {
  message: { pcm?: ArrayBuffer; level?: number; error?: string; ready?: boolean };
  transfer: unknown[] | undefined;
}

interface Processor {
  process(inputs: Float32Array[][]): boolean;
}

interface Lib {
  create: (...args: unknown[]) => Promise<{ full: (input: Float32Array) => Float32Array }>;
  ConverterType: { SRC_SINC_FASTEST: number };
}

function load(options: { sampleRate: number; lib?: Lib | undefined }) {
  const posted: Posted[] = [];
  const ready: Posted[] = [];
  const registered: { name: string; ctor: new (options: unknown) => Processor }[] = [];
  class AudioWorkletProcessor {
    port = {
      postMessage: (message: Posted['message'], transfer?: unknown[]) => {
        (message.ready === true ? ready : posted).push({ message, transfer });
      },
    };
  }
  const sandbox: Record<string, unknown> = {
    registerProcessor: (name: string, ctor: new (options: unknown) => Processor) => {
      registered.push({ name, ctor });
    },
    AudioWorkletProcessor,
    sampleRate: options.sampleRate,
    Promise,
    Math,
    Float32Array,
    Int16Array,
  };
  if (options.lib !== undefined) sandbox['LibSampleRate'] = options.lib;
  vm.runInNewContext(readFileSync(file, 'utf8'), sandbox);
  const entry = registered[0];
  if (entry === undefined) throw new Error('nothing registered');
  const processor = new entry.ctor({ processorOptions: { targetSampleRate: 16000, chunkSamples: 320 } });
  return { name: entry.name, processor, posted, ready };
}

const block = (value: number, length = 128): Float32Array[][] => [[new Float32Array(length).fill(value)]];
const pcmOf = (posted: Posted): number[] => [...new Int16Array(posted.message.pcm as ArrayBuffer)];
const flush = () => new Promise<void>((resolve) => setTimeout(resolve, 0));

function fakeLib(ratio: number) {
  const created: unknown[][] = [];
  const fulls: number[] = [];
  const lib: Lib = {
    ConverterType: { SRC_SINC_FASTEST: 2 },
    create: (...args) => {
      created.push(args);
      return Promise.resolve({
        full: (input) => {
          fulls.push(input.length);
          return new Float32Array(Math.round(input.length * ratio)).fill(input[0] ?? 0);
        },
      });
    },
  };
  return { lib, created, fulls };
}

describe('the capture worklet', () => {
  it('registers coqui-pcm-capture', () => {
    const { name } = load({ sampleRate: 16000 });
    expect(name).toBe('coqui-pcm-capture');
  });

  it('passes 16 kHz through in 320 sample chunks, buffers transferred', () => {
    const { processor, posted } = load({ sampleRate: 16000 });
    // 128 * 5 = 640 samples = two chunks
    for (let i = 0; i < 5; i++) expect(processor.process(block(0.5))).toBe(true);
    expect(posted).toHaveLength(2);
    for (const entry of posted) {
      expect(entry.message.pcm?.byteLength).toBe(640);
      expect(entry.transfer).toEqual([entry.message.pcm]);
      expect(entry.message.level).toBeCloseTo(0.5, 5);
    }
    expect(pcmOf(posted[0] as Posted)[0]).toBe(Math.trunc(0.5 * 0x7fff));
  });

  it('says ready once at construction when it runs at 16 kHz', () => {
    const { processor, ready } = load({ sampleRate: 16000 });
    expect(ready.map((r) => r.message)).toEqual([{ ready: true }]);
    for (let i = 0; i < 5; i++) processor.process(block(0.5));
    expect(ready).toHaveLength(1);
  });

  it('keeps the remainder for the next chunk', () => {
    const { processor, posted } = load({ sampleRate: 16000 });
    for (let i = 0; i < 2; i++) processor.process(block(0.1));
    expect(posted).toHaveLength(0);
    processor.process(block(0.1));
    expect(posted).toHaveLength(1);
  });

  it('clamps to Int16 and averages channels', () => {
    const { processor, posted } = load({ sampleRate: 16000 });
    const loud = new Float32Array(320).fill(3);
    processor.process([[loud]]);
    processor.process([[new Float32Array(320).fill(-3)]]);
    // two channels: 1 and -1 average to 0
    processor.process([[new Float32Array(320).fill(1), new Float32Array(320).fill(-1)]]);
    expect(pcmOf(posted[0] as Posted).every((s) => s === 0x7fff)).toBe(true);
    expect(pcmOf(posted[1] as Posted).every((s) => s === -0x8000)).toBe(true);
    expect(pcmOf(posted[2] as Posted).every((s) => s === 0)).toBe(true);
    expect(posted[0]?.message.level).toBe(1);
    expect(posted[2]?.message.level).toBe(0);
  });

  it('turns 48 kHz into 16 kHz with the libsamplerate converter and its full()', async () => {
    const { lib, created, fulls } = fakeLib(1 / 3);
    const { processor, posted, ready } = load({ sampleRate: 48000, lib });
    expect(created).toEqual([[1, 48000, 16000, { converterType: 2 }]]);
    expect(ready).toHaveLength(0);
    // input is dropped until the converter resolves
    processor.process(block(0.5, 960));
    expect(fulls).toEqual([]);
    await flush();
    expect(ready.map((r) => r.message)).toEqual([{ ready: true }]);
    // 960 samples at 48 kHz are 320 at 16 kHz: exactly one chunk
    processor.process(block(0.5, 960));
    expect(fulls).toEqual([960]);
    expect(posted).toHaveLength(1);
    expect(posted[0]?.message.pcm?.byteLength).toBe(640);
    expect(posted[0]?.message.error).toBeUndefined();
  });

  it.each([
    ['LibSampleRate is missing', undefined],
    [
      'create rejects',
      {
        ConverterType: { SRC_SINC_FASTEST: 2 },
        create: () => Promise.reject(new Error('no wasm')),
      },
    ],
  ])('posts no-resampler once and drops audio when %s', async (_why, lib) => {
    const { processor, posted, ready } = load({ sampleRate: 48000, lib });
    await flush();
    for (let i = 0; i < 20; i++) processor.process(block(0.5, 960));
    expect(posted.map((p) => p.message)).toEqual([{ error: 'no-resampler' }]);
    expect(ready).toHaveLength(0);
  });
});

describe('the pinned file', () => {
  it('its git blob hash is PCM_CAPTURE_WORKLET_GIT_BLOB', () => {
    const bytes = readFileSync(file);
    const hash = createHash('sha1')
      .update(`blob ${String(bytes.length)}\0`)
      .update(bytes)
      .digest('hex');
    expect(PCM_CAPTURE_WORKLET_GIT_BLOB).toBe(hash);
  });

  it('is served under the app base, on the app origin only', () => {
    expect(pcmCaptureWorkletPath('https://app.test/coqui')).toBe(
      'https://app.test/coqui/assets/call/pcm-capture.worklet.js',
    );
  });
});
