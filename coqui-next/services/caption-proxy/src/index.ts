export {
  DEFAULT_LANG,
  LANG_RE,
  PARAM_LANG,
  PARAM_VIDEO_ID,
  VIDEO_ID_RE,
  VTT_CONTENT_TYPE,
  isValidVideoId,
  normalizeLang,
} from './wire.ts';
export { decideOrigin, parseAllowedOrigins } from './worker/origin-policy.ts';
export type { OriginDecision } from './worker/origin-policy.ts';
export { createCaptionWorker, handleCaptionRequest } from './worker/worker.ts';
export type {
  CaptionCache,
  CaptionWorker,
  CaptionWorkerDeps,
  CaptionWorkerEnv,
  UpstreamFetch,
  WaitUntil,
} from './worker/worker.ts';
export { json3ToWebVtt } from './worker/vtt.ts';
export type {
  NativeHttpGet,
  NativeHttpRequest,
  NativeHttpResponse,
} from './native/native-http.ts';
export { createNativeCaptionClient } from './native/caption-client.ts';
export type {
  CaptionFetchResult,
  NativeCaptionClient,
  NativeCaptionClientConfig,
} from './native/caption-client.ts';
