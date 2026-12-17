// What the call needs from the app and from the browser. The app supplies the credential and the
// App Check token; tests supply fakes.

export interface CallCredentialProvider {
  /** The caller's credential (tester code or Firebase ID token); null when there is none. */
  credential(): Promise<string | null>;
}

export interface AppCheckTokenProvider {
  /** A new limited-use Firebase App Check token each time. */
  limitedUseToken(): Promise<string>;
}

/** The text-frame socket the call talks through. Binary frames never reach the callbacks. */
export interface CallSocketLike {
  send(text: string): void;
  close(code?: number, reason?: string): void;
  onOpen(fn: () => void): void;
  onMessage(fn: (text: string) => void): void;
  onClose(fn: (code: number) => void): void;
  onError(fn: () => void): void;
}

export type OpenCallSocket = (url: string) => CallSocketLike;

export const browserCallSocket: OpenCallSocket = (url) => {
  const socket = new WebSocket(url);
  return {
    send: (text) => {
      socket.send(text);
    },
    close: (code, reason) => {
      if (code === undefined) socket.close();
      else if (reason === undefined) socket.close(code);
      else socket.close(code, reason);
    },
    onOpen: (fn) => {
      socket.addEventListener('open', () => {
        fn();
      });
    },
    onMessage: (fn) => {
      socket.addEventListener('message', (event: MessageEvent<unknown>) => {
        if (typeof event.data === 'string') fn(event.data);
      });
    },
    onClose: (fn) => {
      socket.addEventListener('close', (event) => {
        fn(event.code);
      });
    },
    onError: (fn) => {
      socket.addEventListener('error', () => {
        fn();
      });
    },
  };
};
