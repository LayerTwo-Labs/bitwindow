import { create } from '@bufbuild/protobuf';
import { type ConnectSite, ConnectSiteSchema, type UserDataItem, UserDataItemSchema } from '@/gen/web/v1/user_data_pb';
import { paymentSidechain } from '@/lib/connect/accounts';
import type { SiteRecord, SiteUpdate, SiteWriter } from '@/lib/wallet/types';

/** The vault user data that the site address store reads and writes. */
export interface SiteUserData {
  userData(walletId: string): { id: string; item: UserDataItem }[];
  /** Writes a row, then reads all rows again. Returns the row id. */
  putUserData(item: UserDataItem, options: { id?: string; walletId: string }): Promise<string>;
  /** Deletes a row, then reads all rows again. */
  deleteUserData(id: string): Promise<void>;
  refresh(): Promise<void>;
}

/** The longest wait after a lost claim. It is random, so that two devices do not try again at the same time. */
const maxClaimWaitMs = 500;

type SidechainAddresses = Pick<SiteRecord, 'sidechain' | 'sidechainSlot' | 'sidechainAddresses' | 'sidechainCount'>;

interface SiteRows {
  site: SiteRecord;
  /** By sidechain and slot. */
  slots: Map<string, SidechainAddresses>;
}

/**
 * The sites of wallet `walletId`, each with the sum of its rows. Each payment account of a site has one record for each
 * sidechain and slot, and all of them hold its L1 data.
 */
export function siteRecords(vault: Pick<SiteUserData, 'userData'>, walletId: string): SiteRecord[] {
  const sites = new Map<string, SiteRows>();
  for (const { item } of vault.userData(walletId)) {
    if (item.item.case !== 'connectSite') {
      continue;
    }
    const row = item.item.value;
    const key = `${row.accountNumber} ${row.origin}`;
    const rows: SiteRows = sites.get(key) ?? {
      site: {
        origin: row.origin,
        accountNumber: row.accountNumber,
        l1Account: '',
        l1Count: 0,
        sidechainAddresses: [],
        sidechainCount: 0,
      },
      slots: new Map(),
    };
    sites.set(key, rows);
    const { site, slots } = rows;
    // A row with no account key is a claim that does not hold yet. It only reserves the number.
    if (row.l1Account === '') {
      continue;
    }
    site.l1Account ||= row.l1Account;
    site.l1Count = Math.max(site.l1Count, row.l1Count);
    site.l1Given = [...(site.l1Given ?? []), ...(row.l1Count > 0 ? [row.l1Count - 1] : [])];
    if (row.sidechainSlot !== undefined) {
      const sidechain = paymentSidechain(row.sidechain);
      const slotKey = `${sidechain} ${row.sidechainSlot}`;
      const held = slots.get(slotKey);
      slots.set(slotKey, {
        sidechain,
        sidechainSlot: row.sidechainSlot,
        sidechainAddresses:
          held && held.sidechainAddresses.length >= row.sidechainAddresses.length ? held.sidechainAddresses : row.sidechainAddresses,
        sidechainCount: Math.max(held?.sidechainCount ?? 0, row.sidechainCount),
      });
    }
  }
  return [...sites.values()].flatMap(({ site, slots }) => (slots.size === 0 ? [site] : [...slots.values()].map((t) => ({ ...site, ...t }))));
}

/** The public data of each site, in the encrypted vault user data of one wallet. */
export interface SiteStore extends SiteWriter {
  /** Reads the newest rows, then runs `work` while no other popup or tab of this browser runs its own. */
  locked<T>(work: () => Promise<T>): Promise<T>;
}

/** The storage key whose change tells the other tabs of the wallet origin to read the sites again. */
export const siteAllocationKey = 'bitwindow.connectSites';

export function vaultSiteAddresses(vault: SiteUserData, walletId: string): SiteStore {
  // Each update is a new row, so that two devices cannot overwrite each other.
  const put = async (origin: string, update: SiteUpdate, id?: string): Promise<string> => {
    const item = create(UserDataItemSchema, {
      item: { case: 'connectSite', value: create(ConnectSiteSchema, { origin, ...update }) },
    });
    const rowId = await vault.putUserData(item, { id, walletId });
    globalThis.localStorage?.setItem(siteAllocationKey, `${Date.now()}`);
    return rowId;
  };
  // Each device writes its claim before it reads the others, so of two rivals at least one sees the other and yields.
  const claim = async (origin: string, reserve: SiteUpdate, held: SiteUpdate, isRival: (row: ConnectSite) => boolean) => {
    const id = await put(origin, reserve);
    const lost = vault
      .userData(walletId)
      .some(({ id: other, item: { item } }) => other !== id && item.case === 'connectSite' && isRival(item.value));
    if (!lost) {
      await put(origin, held, id);
      return true;
    }
    await vault.deleteUserData(id);
    await new Promise((resolve) => setTimeout(resolve, Math.random() * maxClaimWaitMs));
    await vault.refresh();
    return false;
  };
  return {
    add: async (origin, update) => {
      await put(origin, update);
    },
    locked: (work) =>
      navigator.locks.request(`bitwindow-connect-sites:${walletId}`, async () => {
        await vault.refresh();
        return work();
      }),
    claimAccount: (origin, keys) =>
      claim(origin, { accountNumber: keys.accountNumber }, keys, (row) => row.accountNumber === keys.accountNumber && row.origin !== origin),
    claimAddress: (origin, { l1Account, ...update }) =>
      claim(
        origin,
        update,
        { ...update, l1Account },
        (row) =>
          row.origin === origin &&
          row.accountNumber === update.accountNumber &&
          ((update.l1Count !== undefined && row.l1Count === update.l1Count) ||
            (update.sidechainCount !== undefined &&
              row.sidechain === update.sidechain &&
              row.sidechainSlot === update.sidechainSlot &&
              row.sidechainCount === update.sidechainCount)),
      ),
  };
}
