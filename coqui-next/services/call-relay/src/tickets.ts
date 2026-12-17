import { sha256Hex } from './credentials.ts';
import type { RelayConfig } from './config.ts';
import type { RandomSource } from './ports.ts';
import { SOCKET_PATH } from './wire.ts';

export const TICKET_RE = /^[A-Za-z0-9_-]{43}$/;

export function mintTicket(random: RandomSource): string {
  const bytes = new Uint8Array(32);
  random.fill(bytes);
  let binary = '';
  for (const b of bytes) binary += String.fromCharCode(b);
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

export function hashTicket(ticket: string): Promise<string> {
  return sha256Hex(ticket);
}

export function signedUrl(config: RelayConfig, ticket: string): string {
  return `${config.publicWsBase.replace(/\/+$/, '')}${SOCKET_PATH}?ticket=${ticket}`;
}

export function ticketFromUrl(url: string): string | null {
  let parsed: URL;
  try {
    parsed = new URL(url, 'wss://relay.invalid');
  } catch {
    return null;
  }
  const keys = [...parsed.searchParams.keys()];
  if (keys.length !== 1 || keys[0] !== 'ticket') return null;
  const ticket = parsed.searchParams.get('ticket');
  return ticket !== null && TICKET_RE.test(ticket) ? ticket : null;
}

export function redactPath(url: string): string {
  try {
    return new URL(url, 'https://relay.invalid').pathname;
  } catch {
    return '/';
  }
}
