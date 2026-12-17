import type { InkWorld } from './world';

export interface TagProblem {
  readonly symbol: string;
  readonly message: string;
}

export function checkInkTag(world: InkWorld, tag: string): TagProblem[] {
  const colon = tag.indexOf(':');
  const key = (colon < 0 ? tag : tag.slice(0, colon)).trim();
  const value = colon < 0 ? '' : tag.slice(colon + 1).trim();
  const symbol = `tag.${key || '(empty)'}`;
  switch (key) {
    case 'speaker':
      return world.ids.npcs.safeParse(value).success
        ? []
        : [{ symbol, message: `Expected an NPC ID, got ${JSON.stringify(value)}.` }];
    case 'audio':
      return world.ids.audioClips.safeParse(value).success
        ? []
        : [{ symbol, message: `Expected an audio clip ID, got ${JSON.stringify(value)}.` }];
    case 'vocab':
      return value.split(',').flatMap((part, index) => {
        const id = part.trim();
        return world.ids.vocab.safeParse(id).success
          ? []
          : [{ symbol: `${symbol}[${String(index)}]`, message: `Expected a vocab ID, got ${JSON.stringify(id)}.` }];
      });
    default:
      return [{ symbol, message: 'Expected a speaker, audio or vocab tag.' }];
  }
}
