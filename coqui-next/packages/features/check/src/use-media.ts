import type { ClipPlayer, SpeechListener } from '@coqui/contracts';
import { useLayoutEffect, useRef } from 'react';
import { MediaTurn } from './media.ts';

export interface MediaServices {
  readonly clipPlayer: ClipPlayer;
  readonly speechListener: SpeechListener;
}

/** Replace or cancel a turn synchronously at step transitions and on unmount. */
export function useMedia(services: MediaServices) {
  const current = useRef<MediaTurn | null>(null);
  function stop() {
    current.current?.cancel();
    current.current = null;
  }
  useLayoutEffect(() => stop, []);
  function begin(live: () => boolean) {
    stop();
    const turn = new MediaTurn(services.clipPlayer, services.speechListener, live);
    current.current = turn;
    return turn;
  }
  return { begin, stop };
}
