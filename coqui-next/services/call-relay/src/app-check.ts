import type { AppKind, RelayConfig } from './config.ts';
import { UpstreamError } from './errors.ts';
import type { AppCheckVerifier } from './ports.ts';

export type AppCheckOutcome =
  | { readonly kind: 'ok'; readonly appId: string }
  | { readonly kind: 'missing' }
  | { readonly kind: 'failed' }
  | { readonly kind: 'origin_mismatch' };

export async function checkAppCheck(
  token: string | null,
  app: AppKind | null,
  deps: { readonly appCheck: AppCheckVerifier },
  config: RelayConfig,
): Promise<AppCheckOutcome> {
  if (token === null || token === '') return { kind: 'missing' };
  let result;
  try {
    result = await deps.appCheck.verifyToken(token, { consume: true });
  } catch {
    throw new UpstreamError();
  }
  if (result.kind !== 'ok' || result.alreadyConsumed) return { kind: 'failed' };
  const kinds: readonly AppKind[] = ['ios', 'android', 'web'];
  const kind = kinds.find((k) => config.appIds[k] === result.appId);
  if (kind === undefined) return { kind: 'failed' };
  if (app !== null && kind !== app) return { kind: 'origin_mismatch' };
  return { kind: 'ok', appId: result.appId };
}
