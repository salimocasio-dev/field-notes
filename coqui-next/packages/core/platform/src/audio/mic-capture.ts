// Duplex microphone capture in the WebView. Every track is stopped when its holder stops it, and
// the module counts the live ones for the Gate C torture test. The coordinator owns when a capture
// ends (superseded, interrupted); nothing else should call this.

export const MIC_CONSTRAINTS: MediaStreamConstraints = {
  audio: { echoCancellation: true, noiseSuppression: true, autoGainControl: true },
};

export interface MediaDevicesLike {
  getUserMedia(constraints: MediaStreamConstraints): Promise<MediaStream>;
}

export interface OpenMic {
  readonly stream: MediaStream;
  /** Stops every track of the stream. Safe to call again. */
  stop(): void;
}

export interface MicCaptureSource {
  /** Rejects with the browser's error (`NotAllowedError`, ...). */
  open(): Promise<OpenMic>;
  /** Tracks opened and not yet stopped or ended. */
  liveMicTracks(): number;
}

export function createMicCaptureSource(mediaDevices?: MediaDevicesLike): MicCaptureSource {
  const tracks = new Set<MediaStreamTrack>();
  return {
    async open() {
      const devices =
        mediaDevices ??
        (globalThis.navigator as { mediaDevices?: MediaDevicesLike }).mediaDevices;
      if (devices === undefined) throw new Error('no mediaDevices');
      const stream = await devices.getUserMedia(MIC_CONSTRAINTS);
      const mine = stream.getTracks();
      for (const track of mine) tracks.add(track);
      return {
        stream,
        stop() {
          for (const track of mine) {
            track.stop();
            tracks.delete(track);
          }
        },
      };
    },
    liveMicTracks() {
      return [...tracks].filter((track) => track.readyState !== 'ended').length;
    },
  };
}

export type CaptureError = 'not-allowed' | 'audio-capture' | 'aborted';

/** The Web Speech name of a getUserMedia failure. */
export function captureError(error: unknown): CaptureError {
  const name: unknown =
    typeof error === 'object' && error !== null ? Reflect.get(error, 'name') : null;
  if (name === 'NotAllowedError' || name === 'SecurityError') return 'not-allowed';
  if (name === 'AbortError') return 'aborted';
  return 'audio-capture';
}
