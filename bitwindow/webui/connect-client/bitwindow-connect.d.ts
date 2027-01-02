/** The chains with addresses and payments. */
export type ConnectChain = 'l1' | 'thunder' | 'bitnames' | 'truthcoin';

export type ConnectCall =
  | { method: 'connect'; params: { chains: string[] } }
  | { method: 'getAddress'; params: { chain: ConnectChain } }
  | { method: 'sendTransfer'; params: { chain: ConnectChain; to: string; amount: string } }
  | { method: 'signIn'; params: { statement: string; nonce: string } }
  | { method: 'signAddressMessage'; params: { chain: 'l1'; address: string; message: string } }
  | { method: 'getSolanaAccount'; params: Record<string, never> }
  | { method: 'signSolanaTransaction'; params: { transaction: string } }
  | { method: 'signAndSendSolanaTransaction'; params: { transaction: string } }
  | { method: 'signSolanaMessage'; params: { message: string } };

export type ConnectResultOf<M extends ConnectCall['method']> = {
  /** `chains` holds "l1" and the lowercase titles of active sidechains. */
  connect: { network: 'ecash' | 'signet'; chains: string[]; identityKey: string };
  getAddress: { address: string };
  sendTransfer: { txid: string };
  signIn: { text: string; signature: string };
  signAddressMessage: { signature: string };
  getSolanaAccount: { address: string };
  /** The signed transaction in base64. */
  signSolanaTransaction: { transaction: string };
  /** The base58 signature of the sent transaction. */
  signAndSendSolanaTransaction: { signature: string };
  /** The base64 ed25519 signature. */
  signSolanaMessage: { signature: string };
}[M];

export declare class BitWindowConnectError extends Error {
  readonly code: number;
  constructor(code: number, message: string);
}

export interface ConnectedWallet {
  request<C extends ConnectCall>(call: C): Promise<ConnectResultOf<C['method']>>;
  on(name: 'grantChanged', handler: (data: { chains: string[] } | null) => void): () => void;
  on(name: 'walletChanged', handler: (data: null) => void): () => void;
  /** True after the popup closed. */
  readonly closed: boolean;
  close(): void;
}

export declare const BitWindowConnect: {
  open(options: { walletOrigin: string; window?: Window }): Promise<ConnectedWallet>;
};

/** The Wallet Standard chain of Solana on eCash. */
export declare const solanaChain: 'solana:ecash';

/** A Wallet Standard wallet, as `@wallet-standard/base` defines it. */
export interface BitWindowSolanaWallet {
  readonly version: '1.0.0';
  readonly name: 'BitWindow';
  readonly icon: `data:image/png;base64,${string}`;
  readonly chains: readonly ['solana:ecash'];
  readonly accounts: readonly {
    readonly address: string;
    readonly publicKey: Uint8Array;
    readonly chains: readonly ['solana:ecash'];
    readonly features: readonly string[];
  }[];
  readonly features: Readonly<Record<string, unknown>>;
}

/** Registers BitWindow as a Wallet Standard wallet for Solana. It opens the popup on connect and on each request. */
export declare function registerBitWindowSolana(options: { walletOrigin: string; window?: Window }): BitWindowSolanaWallet;
