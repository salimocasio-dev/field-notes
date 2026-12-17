import type { AppKind, RelayConfig } from './config.ts';

export type OriginResult = { readonly kind: 'ok'; readonly app: AppKind } | { readonly kind: 'refused' };

export function checkOrigin(originHeader: string | null, config: RelayConfig): OriginResult {
  if (originHeader === null || originHeader === '') return { kind: 'refused' };
  const app = config.origins.get(originHeader);
  return app === undefined ? { kind: 'refused' } : { kind: 'ok', app };
}
