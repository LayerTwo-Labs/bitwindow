import { create } from '@bufbuild/protobuf';
import { createRouterTransport } from '@connectrpc/connect';
import { cleanup, render } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { WalletAvatar } from '@/components/settings-wallet';
import { WalletMetadataSchema, WalletType } from '@/gen/walletmanager/v1/walletmanager_pb';
import { RpcProvider } from '@/lib/rpc';

vi.mock('@/lib/navigation', () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn(), back: vi.fn() }),
  usePathname: () => '/',
  useSearchParams: () => new URLSearchParams(),
}));

afterEach(cleanup);

const none = createRouterTransport(() => {});

function backgroundOf(init: Parameters<typeof create<typeof WalletMetadataSchema>>[1]): string {
  const { container, unmount } = render(
    <RpcProvider transport={none} bitwindowdTransport={none}>
      <WalletAvatar wallet={create(WalletMetadataSchema, init)} size={40} />
    </RpcProvider>,
  );
  const background = (container.querySelector('span') as HTMLElement).style.backgroundImage;
  unmount();
  return background;
}

describe('WalletAvatar', () => {
  it('draws a gradient from the wallet id for each wallet type with no saved gradient, the same on each render', () => {
    const kinds = [
      { type: WalletType.ELECTRUM },
      { type: WalletType.BITCOIN_CORE },
      { type: WalletType.ENFORCER, watchOnly: true },
      { type: WalletType.BITCOIN_CORE, multisig: {} },
      { type: WalletType.UNSPECIFIED },
    ];
    for (const [i, kind] of kinds.entries()) {
      const wallet = { id: `wallet-${i}`, walletType: kind.type, watchOnly: kind.watchOnly ?? false, gradientJson: '' };
      const first = backgroundOf({ ...wallet, ...(kind.multisig ? { multisig: kind.multisig } : {}) });
      expect(first).toMatch(/^radial-gradient\(/);
      expect(backgroundOf({ ...wallet, gradientJson: '{"colors":[]}' })).toBe(first);
      expect(backgroundOf(wallet)).toBe(first);
    }
  });
});
