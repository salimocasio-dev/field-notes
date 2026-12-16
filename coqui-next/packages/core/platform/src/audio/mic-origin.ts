// Who may use the microphone from a page in the WebView: only the app's own page. The rule is in
// three places (this file, MicOriginPolicy.swift and MicOriginPolicy.kt) with shared vectors in
// test/fixtures/mic-origins.json. The native ones are the ones that decide on a phone.

export const ANDROID_AUDIO_CAPTURE = 'android.webkit.resource.AUDIO_CAPTURE';

export interface IosCaptureRequest {
  readonly isMainFrame: boolean;
  readonly scheme: string;
  readonly host: string;
  /** `microphone`, `camera` or `cameraAndMicrophone`. */
  readonly type: string;
}

/** iOS: the app's own main frame at `capacitor://localhost`, asking for the microphone only. */
export function iosAllowsMicCapture(request: IosCaptureRequest): boolean {
  return (
    request.isMainFrame &&
    request.scheme === 'capacitor' &&
    request.host === 'localhost' &&
    request.type === 'microphone'
  );
}

const DEFAULT_PORTS: Readonly<Record<string, string>> = { 'http:': '80', 'https:': '443' };

function originParts(url: string | null): string | null {
  if (url === null) return null;
  let parsed: URL;
  try {
    parsed = new URL(url);
  } catch {
    return null;
  }
  if (parsed.hostname === '' || parsed.username !== '' || parsed.password !== '') return null;
  const port = parsed.port !== '' ? parsed.port : (DEFAULT_PORTS[parsed.protocol] ?? '');
  return `${parsed.protocol}//${parsed.hostname.toLowerCase()}:${port}`;
}

/**
 * Android: audio capture and nothing else, from an origin whose scheme, host and effective port are
 * the app URL's. `allowNavigation` hosts are not the app.
 */
export function androidAllowsMicCapture(
  resources: readonly string[],
  origin: string | null,
  appUrl: string | null,
): boolean {
  if (resources.length !== 1 || resources[0] !== ANDROID_AUDIO_CAPTURE) return false;
  const asking = originParts(origin);
  return asking !== null && asking === originParts(appUrl);
}
