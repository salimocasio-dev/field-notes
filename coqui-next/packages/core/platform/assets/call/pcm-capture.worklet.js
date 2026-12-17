// Coqui call capture worklet (AudioWorklet module, ES2020, no imports, no eval).
//
// Registers the processor 'coqui-pcm-capture'. It averages the input channels to mono, brings the
// audio to processorOptions.targetSampleRate (16000) and posts it in chunks of
// processorOptions.chunkSamples (320 = 20 ms) as { pcm, level }:
//   pcm   an ArrayBuffer of Int16 little-endian samples (transferred, not copied)
//   level the chunk's RMS, 0..1
// When the context does not run at the target rate the resampler of libsamplerate.worklet.js is
// needed (it sets globalThis.LibSampleRate, so that file is loaded into the context first). Without
// it, or if it fails, the processor posts { error: 'no-resampler' } once and drops all audio.
// Once it can take audio (at once at the target rate, otherwise when the resampler is made) it
// posts { ready: true } once.
// The outputs stay silent.
// The worklet scope's globals are read through globalThis.
const SAMPLE_RATE = globalThis.sampleRate;
class CoquiPcmCapture extends globalThis.AudioWorkletProcessor {
  constructor(options) {
    super();
    const given = (options && options.processorOptions) || {};
    this.target = given.targetSampleRate || 16000;
    this.chunk = given.chunkSamples || 320;
    this.acc = new Float32Array(this.chunk * 16);
    this.filled = 0;
    this.failed = false;
    this.converter = null;
    this.pending = false;
    if (SAMPLE_RATE === this.target) this.port.postMessage({ ready: true });
    else this.startResampler();
  }

  startResampler() {
    const lib = globalThis.LibSampleRate;
    if (!lib || typeof lib.create !== 'function' || !lib.ConverterType) {
      this.fail();
      return;
    }
    this.pending = true;
    let made;
    try {
      made = lib.create(1, SAMPLE_RATE, this.target, {
        converterType: lib.ConverterType.SRC_SINC_FASTEST,
      });
    } catch {
      this.fail();
      return;
    }
    Promise.resolve(made).then(
      (converter) => {
        this.pending = false;
        if (this.failed) return;
        this.converter = converter;
        this.port.postMessage({ ready: true });
      },
      () => {
        this.fail();
      },
    );
  }

  fail() {
    this.pending = false;
    if (this.failed) return;
    this.failed = true;
    this.port.postMessage({ error: 'no-resampler' });
  }

  push(samples) {
    const need = this.filled + samples.length;
    if (need > this.acc.length) {
      const bigger = new Float32Array(Math.max(need, this.acc.length * 2));
      bigger.set(this.acc.subarray(0, this.filled));
      this.acc = bigger;
    }
    this.acc.set(samples, this.filled);
    this.filled = need;
    while (this.filled >= this.chunk) {
      this.post(this.acc.subarray(0, this.chunk));
      this.acc.copyWithin(0, this.chunk, this.filled);
      this.filled -= this.chunk;
    }
  }

  post(floats) {
    const pcm = new Int16Array(floats.length);
    let sum = 0;
    for (let i = 0; i < floats.length; i++) {
      let s = floats[i];
      if (!(s === s)) s = 0;
      s = s > 1 ? 1 : s < -1 ? -1 : s;
      sum += s * s;
      pcm[i] = s < 0 ? s * 0x8000 : s * 0x7fff;
    }
    const level = Math.sqrt(sum / floats.length);
    const buffer = pcm.buffer;
    this.port.postMessage({ pcm: buffer, level }, [buffer]);
  }

  process(inputs) {
    if (this.failed) return true;
    const input = inputs[0];
    if (!input || input.length === 0) return true;
    const frames = input[0].length;
    const mono = new Float32Array(frames);
    for (let c = 0; c < input.length; c++) {
      const channel = input[c];
      for (let i = 0; i < frames; i++) mono[i] += channel[i];
    }
    if (input.length > 1) {
      for (let i = 0; i < frames; i++) mono[i] /= input.length;
    }
    if (SAMPLE_RATE === this.target) {
      this.push(mono);
      return true;
    }
    if (this.converter === null) return true;
    let out;
    try {
      out = this.converter.full(mono);
    } catch {
      this.fail();
      return true;
    }
    if (out && out.length > 0) this.push(out);
    return true;
  }
}

globalThis.registerProcessor('coqui-pcm-capture', CoquiPcmCapture);
