/** Structural, CapacitorHttp-compatible request/response shapes (no @capacitor import). */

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
