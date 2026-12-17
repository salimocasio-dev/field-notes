// Audio, speech and the microphone. The raw players are not exported: callers reach them through
// createAudioCoordinator(), the single owner.
export type { AudioGraph } from './audio-graph';
export type { AudioActivityKind, AudioLease, AudioState, EndReason } from './audio-slot';
export type { ClipLookup, FetchBytes } from './clip-player';
export * from './coordinator';
export * from './elevenlabs-assets';
export * from './gate-c';
export { MIC_CONSTRAINTS, type CaptureError, type MediaDevicesLike } from './mic-capture';
export * from './mic-origin';
export type {
  AudioSessionMode,
  NativeAudioSessionPlugin,
  NativeSpeechPlugin,
  NativeVoice,
  NativeVoicePlugin,
} from './native-audio-plugins';
export * from './speech-errors';
export type { BrowserRecognition, BrowserRecognitionClass } from './web-recognizer';
