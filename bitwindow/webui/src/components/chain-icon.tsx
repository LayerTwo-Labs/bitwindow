import type { ComponentType } from 'react';
import {
  AtIcon,
  BitcoinIcon,
  DiamondIcon,
  ECashIcon,
  LightningIcon,
  ScalesIcon,
  ShieldIcon,
  ShuffleIcon,
  SnowflakeIcon,
  SpadeIcon,
  StackIcon,
} from '@/components/icons';
import { cx } from '@/components/ui';
import { chainColor } from '@/lib/sidechains';

const chainIcons: Record<string, ComponentType<{ size?: number; className?: string }>> = {
  thunder: LightningIcon,
  bitnames: AtIcon,
  bitassets: DiamondIcon,
  truthcoin: ScalesIcon,
  zside: ShieldIcon,
  photon: SnowflakeIcon,
  coinshift: ShuffleIcon,
  sidepot: SpadeIcon,
};

/** The icon of a sidechain binary, in the colour of the chain. */
export function ChainIcon({ name, size = 18, className }: { name: string; size?: number; className?: string }) {
  const Icon = chainIcons[name] ?? StackIcon;
  return <Icon size={size} className={cx(chainColor(name).icon, className)} />;
}

/** A square with the icon of a sidechain, tinted in the colour of the chain. */
export function ChainBadge({ name }: { name: string }) {
  const Icon = chainIcons[name] ?? StackIcon;
  return (
    <span
      data-chain={name || 'unknown'}
      className={cx('flex h-6 w-6 shrink-0 items-center justify-center rounded-control', chainColor(name).badge)}
    >
      <Icon size={14} />
    </span>
  );
}

/** The logo of the L1 coin: Bitcoin for BTC, else eCash. */
export function L1Icon({ symbol, size = 20 }: { symbol: string; size?: number }) {
  return symbol === 'BTC' ? (
    <BitcoinIcon size={size} className="text-accent" />
  ) : (
    <ECashIcon size={size} className="text-ecash" />
  );
}
