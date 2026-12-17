import type { CallCatalog } from './catalog.ts';
import type { RelayConfig } from './config.ts';
import type { RelayContext } from './context.ts';
import type { CallSocket, RelayDeps } from './ports.ts';
import { createQuota } from './quota.ts';
import { openCallSocket } from './socket-session.ts';
import { redactPath } from './tickets.ts';
import { handleCallTokenRequest } from './token-handler.ts';
import { SOCKET_PATH, TOKEN_PATH, errorResponse } from './wire.ts';

export interface CallRelay {
  handleHttp(request: Request): Promise<Response>;
  openCallSocket(url: string, socket: CallSocket): void;
}

export function createCallRelay(options: {
  readonly config: RelayConfig;
  readonly catalog: CallCatalog;
  readonly deps: RelayDeps;
}): CallRelay {
  const { config, catalog, deps } = options;
  const ctx: RelayContext = {
    config,
    catalog,
    deps,
    quota: createQuota(deps.store, config.limits, deps.random, deps.clock),
  };
  return {
    async handleHttp(request) {
      const path = redactPath(request.url);
      if (path === TOKEN_PATH) return handleCallTokenRequest(request, ctx);
      let response: Response;
      if (path === SOCKET_PATH && request.method === 'GET') {
        response = errorResponse(426, 'upgrade_required', 'A WebSocket upgrade is required.', {}, { Upgrade: 'websocket' });
      } else {
        response = errorResponse(404, 'not_found', 'Not found.');
      }
      deps.logger.event({ event: 'call_http', path, status: response.status });
      return response;
    },
    openCallSocket(url, socket) {
      openCallSocket(url, socket, ctx);
    },
  };
}
