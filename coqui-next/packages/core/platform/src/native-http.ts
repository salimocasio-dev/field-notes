// The HTTP function @coqui/caption-proxy takes (request 1598). The shapes are re-declared
// so this package does not depend on that service.
import { CapacitorHttp } from '@capacitor/core';

export interface NativeHttpRequest {
  readonly url: string;
  readonly headers: Readonly<Record<string, string>>;
  readonly connectTimeout: number;
  readonly readTimeout: number;
  readonly responseType: 'text';
}

export interface NativeHttpResponse {
  readonly status: number;
  readonly headers: Readonly<Record<string, string>>;
  readonly data: unknown;
}

export type NativeHttpGet = (request: NativeHttpRequest) => Promise<NativeHttpResponse>;

/** The one `CapacitorHttp` method used. */
export interface NativeHttpClient {
  get(options: {
    url: string;
    headers: Record<string, string>;
    connectTimeout: number;
    readTimeout: number;
    responseType: 'text';
  }): Promise<NativeHttpResponse>;
}

const DROPPED_HEADERS: ReadonlySet<string> = new Set(['origin', 'cookie']);

export function createNativeHttpGet(http: NativeHttpClient = CapacitorHttp): NativeHttpGet {
  return async (request) => {
    const headers = Object.fromEntries(
      Object.entries(request.headers).filter(([name]) => !DROPPED_HEADERS.has(name.toLowerCase())),
    );
    const response = await http.get({
      url: request.url,
      headers,
      connectTimeout: request.connectTimeout,
      readTimeout: request.readTimeout,
      responseType: 'text',
    });
    return { status: response.status, headers: response.headers, data: response.data };
  };
}
