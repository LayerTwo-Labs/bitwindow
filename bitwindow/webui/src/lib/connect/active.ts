/** An active sidechain of the enforcer. */
export interface Sidechain {
  title: string;
  slot: number;
}

/** The access name of the main chain. No sidechain can have it. */
export const l1Name = 'l1';

/** The access name of a chain title: lowercase, with no space around it. */
export function chainName(title: string): string {
  return title.trim().toLowerCase();
}

const validSlot = (slot: number) => Number.isInteger(slot) && slot >= 0 && slot <= 255;

/** The sidechains by access name. It omits a name that is empty, "l1" or not unique, and one with a bad slot. */
export function sidechainsByName(list: readonly Sidechain[]): Map<string, Sidechain> {
  const names = list.map((s) => chainName(s.title));
  return new Map(
    list.flatMap(({ title, slot }, i): [string, Sidechain][] => {
      const name = names[i];
      const unique = names.indexOf(name) === names.lastIndexOf(name);
      return unique && name !== '' && name !== l1Name && validSlot(slot) ? [[name, { title: title.trim(), slot }]] : [];
    }),
  );
}

/** The sidechain with access name `name`, or undefined when it is not active. Throws when the list is ambiguous. */
export function findSidechain(list: readonly Sidechain[], name: string): Sidechain | undefined {
  const found = sidechainsByName(list).get(name);
  if (found === undefined && list.some((s) => chainName(s.title) === name)) {
    throw new Error(`the enforcer gives no single valid slot for "${name}"`);
  }
  return found;
}
