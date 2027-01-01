/** The chains with addresses and payments. */
export type ConnectChain = 'l1' | 'thunder' | 'bitnames' | 'truthcoin';

export type ConnectCall =
  | { method: 'connect'; params: { chains: string[] } }
  | { method: 'getAddress'; params: { chain: ConnectChain } }
  | { method: 'sendTransfer'; params: { chain: ConnectChain; to: string; amount: string } }
  | { method: 'signIn'; params: { statement: string; nonce: string } }
  | { method: 'signAddressMessage'; params: { chain: 'l1'; address: string; message: string } };

export type ConnectResultOf<M extends ConnectCall['method']> = {
  /** `chains` holds "l1" and the lowercase titles of active sidechains. */
  connect: { network: 'ecash' | 'signet'; chains: string[]; identityKey: string };
  getAddress: { address: string };
  sendTransfer: { txid: string };
  signIn: { text: string; signature: string };
  signAddressMessage: { signature: string };
}[M];

export declare class BitWindowConnectError extends Error {
  readonly code: number;
  constructor(code: number, message: string);
}

export interface ConnectedWallet {
  request<C extends ConnectCall>(call: C): Promise<ConnectResultOf<C['method']>>;
  on(name: 'grantChanged', handler: (data: { chains: string[] } | null) => void): () => void;
  on(name: 'walletChanged', handler: (data: null) => void): () => void;
  close(): void;
}

export declare const BitWindowConnect: {
  open(options: { walletOrigin: string; window?: Window }): Promise<ConnectedWallet>;
};
