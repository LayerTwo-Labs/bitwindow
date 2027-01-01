import {
  BitWindowConnect,
  BitWindowConnectError,
  type ConnectChain,
  type ConnectedWallet,
  type ConnectResultOf,
} from './bitwindow-connect.js';

export interface SiteOptions {
  button: Pick<HTMLButtonElement, 'addEventListener' | 'disabled'>;
  /** A constant of your site. Never read it from the URL or from user input. */
  walletOrigin: string;
  network: ConnectResultOf<'connect'>['network'];
  chains: string[];
  /** Gets the granted chains. The list is empty after a disconnect. */
  onChains(chains: string[]): void;
  onError(text: string): void;
  window?: Window;
}

const errorTexts: Record<number, string> = {
  4001: 'You refused the request.',
  4100: 'Connect this chain first.',
  4900: 'The wallet is closed or signed out. Connect again.',
  4901: 'The wallet does not support this chain, or the chain is not active.',
  [-32005]: 'Too many unpaid addresses. Wait until a payment confirms.',
};

export function errorText(err: unknown): string {
  return (err instanceof BitWindowConnectError && errorTexts[err.code]) || 'The wallet could not do the request.';
}

export function connectSite(site: SiteOptions) {
  let wallet: ConnectedWallet | undefined;
  let granted: string[] = [];

  const setGranted = (chains: string[]) => {
    granted = chains;
    site.onChains(chains);
  };

  const disconnect = () => {
    wallet?.close();
    wallet = undefined;
    setGranted([]);
  };

  const connect = async () => {
    disconnect();
    site.button.disabled = true;
    try {
      // No await before open: the browser blocks a popup that does not come from the click.
      const opened = await BitWindowConnect.open({ walletOrigin: site.walletOrigin, window: site.window });
      wallet = opened;
      opened.on('grantChanged', (grant) => wallet === opened && setGranted(grant?.chains ?? []));
      opened.on('walletChanged', () => wallet === opened && disconnect());
      const result = await opened.request({ method: 'connect', params: { chains: site.chains } });
      if (wallet !== opened) {
        return;
      }
      if (result.network !== site.network) {
        disconnect();
        site.onError(`Change the wallet to ${site.network}.`);
        return;
      }
      setGranted(result.chains);
    } catch (err) {
      disconnect();
      site.onError(errorText(err));
    } finally {
      site.button.disabled = false;
    }
  };

  site.button.addEventListener('click', connect);

  return {
    disconnect,
    /** Gets a new address for one payment to the user. Undefined after an error. */
    async newAddress(chain: ConnectChain): Promise<string | undefined> {
      if (wallet === undefined || !granted.includes(chain)) {
        site.onError('Connect this chain first.');
        return undefined;
      }
      try {
        return (await wallet.request({ method: 'getAddress', params: { chain } })).address;
      } catch (err) {
        if (err instanceof BitWindowConnectError && err.code === 4900) {
          disconnect();
        }
        site.onError(errorText(err));
        return undefined;
      }
    },
  };
}
