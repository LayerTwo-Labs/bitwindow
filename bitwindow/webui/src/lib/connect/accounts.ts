import { createClient, type Transport } from '@connectrpc/connect';
import { DrivechainService } from '@/gen/drivechain/v1/drivechain_pb';
import { sidechainsByName } from '@/lib/connect/active';

/** The numbered payment accounts of a seed. */
export const accountLimit = 256;

/** The most consecutive unused addresses of an account on one chain. */
export const addressGap = 5;

/** The name of payment account `index`, which the wallet core takes as the origin of payment keys. */
export function paymentAccount(index: number): string {
  if (!Number.isInteger(index) || index < 0 || index >= accountLimit) {
    throw new RangeError(`payment account ${index} is not in 0..${accountLimit - 1}`);
  }
  return `urn:bitwindow:payment:${index}`;
}

const paymentSidechains = ['thunder', 'bitnames', 'truthcoin'] as const;

/** A sidechain that can hold payment accounts. */
export type PaymentSidechain = (typeof paymentSidechains)[number];

/** The payment sidechain of a `ConnectSite.sidechain` value. */
export function paymentSidechain(value: string): PaymentSidechain {
  const sidechain = paymentSidechains.find((s) => s === value);
  if (sidechain === undefined) {
    throw new Error(`"${value}" is not a payment sidechain`);
  }
  return sidechain;
}

/** The slot of each active payment sidechain. It omits a sidechain with more than one slot or a bad slot. */
export async function activePaymentSlots(transport: Transport): Promise<Map<PaymentSidechain, number>> {
  const { sidechains } = await createClient(DrivechainService, transport).listSidechains({});
  const active = sidechainsByName(sidechains);
  return new Map(
    paymentSidechains.flatMap((name): [PaymentSidechain, number][] => {
      const found = active.get(name);
      return found === undefined ? [] : [[name, found.slot]];
    }),
  );
}
