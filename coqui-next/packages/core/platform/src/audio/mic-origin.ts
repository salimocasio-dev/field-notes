// Who may use the microphone from a page in the WebView: only the app's own page. The rule is in
// three places (this file, MicOriginPolicy.swift and MicOriginPolicy.kt) with shared vectors in
// test/fixtures/mic-origins.json. The native ones are the ones that decide on a phone.

export const ANDROID_AUDIO_CAPTURE = 'android.webkit.resource.AUDIO_CAPTURE';

/** An origin as WebKit reports it. Its port is 0 (or -1, or none) when the origin names none. */
export interface MicOrigin {
  readonly scheme: string;
  readonly host: string;
  readonly port?: number | null;
}

export interface IosCaptureRequest {
  readonly isMainFrame: boolean;
  /** The app's own origin (`bridge.config.localURL`). */
  readonly app: MicOrigin;
  /** The origin WebKit names as asking. */
  readonly origin: MicOrigin;
  /** The asking frame's security origin. */
  readonly frame: MicOrigin;
  /** `microphone`, `camera` or `cameraAndMicrophone`. */
  readonly type: string;
}

// `capacitor` and other custom schemes have none: only "no port" matches no port.
const DEFAULT_PORTS: Readonly<Record<string, number>> = { http: 80, https: 443 };

/**
 * Scheme, host and effective port as one string; null without a scheme or a host. Only a null port
 * is the scheme's default: 0 is a port of its own.
 */
function originKey(scheme: string, host: string, port: number | null): string | null {
  if (scheme === '' || host === '') return null;
  const name = scheme.toLowerCase();
  const effective = port ?? DEFAULT_PORTS[name];
  return `${name}://${host.toLowerCase()}:${String(effective ?? '')}`;
}

// iOS only: `WKSecurityOrigin.port` is 0 for an origin without a port.
function webKitOriginKey({ scheme, host, port }: MicOrigin): string | null {
  const named = port !== undefined && port !== null && port > 0 ? port : null;
  return originKey(scheme, host, named);
}

/**
 * iOS: the app's own main frame asking for the microphone only, where both the named origin and the
 * frame's origin are exactly the app's (scheme, host and effective port).
 */
export function iosAllowsMicCapture(request: IosCaptureRequest): boolean {
  if (!request.isMainFrame || request.type !== 'microphone') return false;
  const app = webKitOriginKey(request.app);
  return (
    app !== null &&
    webKitOriginKey(request.origin) === app &&
    webKitOriginKey(request.frame) === app
  );
}

function urlOrigin(url: string | null): string | null {
  if (url === null) return null;
  let parsed: URL;
  try {
    parsed = new URL(url);
  } catch {
    return null;
  }
  if (parsed.username !== '' || parsed.password !== '') return null;
  // the URL parser leaves `port` empty for none and for the scheme's default, and keeps `:0`
  return originKey(
    parsed.protocol.slice(0, -1),
    parsed.hostname,
    parsed.port === '' ? null : Number(parsed.port),
  );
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
  const asking = urlOrigin(origin);
  return asking !== null && asking === urlOrigin(appUrl);
}
