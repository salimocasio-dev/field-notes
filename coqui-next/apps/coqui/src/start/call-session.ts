import { UNAVAILABLE_CALL_SESSION, type CallSession } from '@coqui/contracts';
import {
  createCallTokenSource,
  createRelayCallSession,
  createWebCallAudioEngine,
  type AudioCoordinator,
} from '@coqui/platform';

import type { CallSupport, Host } from './host.ts';

/** What a call needs: the server's token address (the build's) and who the learner is. */
export interface CallSetup {
  readonly tokenUrl: string;
  readonly support: CallSupport;
}

/**
 * The one decision whether calls are on: the build names a call server AND this host can say who
 * the learner is and prove it is our app. Without either there are no calls.
 */
export function callSetupOf(host: Pick<Host, 'callTokenUrl' | 'createCallSupport'>): CallSetup | null {
  if (host.callTokenUrl === null) return null;
  const support = host.createCallSupport();
  return support === null ? null : { tokenUrl: host.callTokenUrl, support };
}

/** The call session of a run: live when calls are on, the one that says "not available" when not. */
export function createCallSessionFor(
  setup: CallSetup | null,
  language: string,
  audio: AudioCoordinator,
  base: string,
): CallSession {
  if (setup === null) return UNAVAILABLE_CALL_SESSION;
  const { tokenUrl, support } = setup;
  const tokenSource = createCallTokenSource({
    tokenUrl,
    language,
    credentials: support.credentials,
    appCheck: support.appCheck,
  });
  return createRelayCallSession({
    tokenSource,
    tokenUrl,
    credentials: support.credentials,
    appCheck: support.appCheck,
    audio: audio.call,
    engine: createWebCallAudioEngine({ appBase: base }),
  });
}
