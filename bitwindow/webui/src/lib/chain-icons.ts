import type { ModernIconName } from '@/components/modern/icon-paths';
import { chainOfSlot } from '@/lib/sidechains';

const chainIcons: Record<string, ModernIconName> = {
  thunder: 'zap',
  bitnames: 'atSign',
  bitassets: 'gem',
  truthcoin: 'scale',
  zside: 'shield',
  photon: 'snowflake',
  coinshift: 'shuffle',
  sidepot: 'spade',
};

/** The Modern icon of a sidechain binary, by its name. */
export function chainIconName(name: string): ModernIconName {
  return chainIcons[name] ?? 'layers';
}

/** The Modern icon of the sidechain in a slot. */
export function slotIconName(slot: number): ModernIconName {
  return chainIconName(chainOfSlot(slot));
}

const chainTints: Record<string, string> = {
  thunder: 'text-tint-thunder!',
  bitnames: 'text-[#ba9131]!',
  bitassets: 'text-tint-bitassets!',
  truthcoin: 'text-[#6d7d8c]!',
  zside: 'text-[#3dbcaf]!',
  photon: 'text-[#64c6f1]!',
  coinshift: 'text-[#e11d48]!',
  sidepot: 'text-[#16a34a]!',
};

/** The class that colours the icon of a sidechain binary in an IconCircle, or "" for a chain with no colour. */
export function chainTint(name: string): string {
  return chainTints[name] ?? '';
}

/** The chainTint of the sidechain in a slot. */
export function slotTint(slot: number): string {
  return chainTint(chainOfSlot(slot));
}
