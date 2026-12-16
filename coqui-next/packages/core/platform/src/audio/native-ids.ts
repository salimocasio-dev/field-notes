// Session and utterance ids never repeat for one native plugin object while the process lives: a
// coordinator made after another was disposed goes on numbering, so a late event of the old one
// matches nothing of the new one.
const nextIds = new WeakMap<object, number>();

/** The next id for `plugin`; its first one is `first`. */
export function takeNativeId(plugin: object, first: number): number {
  const id = nextIds.get(plugin) ?? first;
  nextIds.set(plugin, id + 1);
  return id;
}
