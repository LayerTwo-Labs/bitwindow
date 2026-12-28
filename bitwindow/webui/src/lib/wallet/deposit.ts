import { sha256 } from '@noble/hashes/sha2.js';
import { bytesToHex } from '@noble/hashes/utils.js';

/** The longest deposit destination in bytes, the standard OP_RETURN data limit. */
export const maxDepositDestinationLength = 80;

const opReturn = 0x6a;
const opPushData1 = 0x4c;
const opTrue = 0x51;

/** The BIP300 treasury scriptPubKey: OP_DRIVECHAIN, a push of the slot byte, OP_TRUE. */
export function treasuryScript(opDrivechain: number, slot: number): Uint8Array {
  return Uint8Array.of(opDrivechain, 0x01, slot, opTrue);
}

/** An OP_RETURN script with one data push, as btcd AddFullData writes it for non-number data. */
export function opReturnScript(data: Uint8Array): Uint8Array {
  if (data.length > 0xff) {
    throw new Error(`OP_RETURN data is ${data.length} bytes`);
  }
  const head = data.length < opPushData1 ? [opReturn, data.length] : [opReturn, opPushData1, data.length];
  return Uint8Array.from([...head, ...data]);
}

function checkDestination(destination: string): void {
  if (destination === '') {
    throw new Error('deposit address is empty');
  }
  if (destination.length > maxDepositDestinationLength) {
    throw new Error(
      `deposit address is ${destination.length} bytes, the limit is ${maxDepositDestinationLength}`,
    );
  }
  for (let i = 0; i < destination.length; i++) {
    if (!/[A-Za-z0-9_]/.test(destination[i])) {
      throw new Error(
        `deposit address holds ${JSON.stringify(destination[i])} at position ${i}, only letters, digits and '_' are allowed`,
      );
    }
  }
}

/** The bare sidechain address of a destination: an address, s<slot>_<address>, or s<slot>_<address>_<checksum>. */
export function depositDestination(slot: number, destination: string): string {
  checkDestination(destination);
  if (!destination.includes('_')) {
    return destination;
  }
  const parts = destination.split('_');
  if (parts.length > 3 || !parts[0].startsWith('s')) {
    throw new Error('destination must be an address, s<slot>_<address>, or s<slot>_<address>_<checksum>');
  }
  const slotText = parts[0].slice(1);
  const prefixSlot = Number(slotText);
  if (!/^\d+$/.test(slotText) || prefixSlot > 255) {
    throw new Error('destination slot must be a number 0-255');
  }
  if (prefixSlot !== slot) {
    throw new Error(`destination is for slot ${prefixSlot}, the request is for slot ${slot}`);
  }
  const address = parts[1];
  if (address === '') {
    throw new Error('destination holds no address');
  }
  if (parts.length === 3) {
    const want = bytesToHex(sha256(new TextEncoder().encode(`s${slot}_${address}_`)).slice(0, 3));
    if (parts[2].toLowerCase() !== want) {
      throw new Error(`destination checksum mismatch: got ${parts[2]}, want ${want}`);
    }
  }
  return address;
}
