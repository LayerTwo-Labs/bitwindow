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

/** The icon of a sidechain binary, in the colour of the chain, or in the colour that className gives. */
export function ChainIcon({ name, size = 18, className }: { name: string; size?: number; className?: string }) {
  const Icon = chainIcons[name] ?? StackIcon;
  return <Icon size={size} className={className ?? chainColor(name).icon} />;
}

/** The logo of the L1 coin: Bitcoin for BTC, else eCash. */
export function L1Icon({ symbol, size = 20 }: { symbol: string; size?: number }) {
  return symbol === 'BTC' ? (
    <BitcoinIcon size={size} className="text-accent" />
  ) : (
    <ECashIcon size={size} className="text-ecash" />
  );
}
