import { networks, type Network } from 'bitcoinjs-lib';

/** The networks a browser wallet can run on. */
export type WalletNetworkName = 'ecash' | 'mainnet' | 'signet' | 'testnet' | 'regtest';

/** The address encoding, key path and BIP300 rules of one network. */
export type WalletNetwork = {
  name: WalletNetworkName;
  params: Network;
  /** The BIP44 coin type, hardened in the path. */
  coinType: 0 | 1;
  /** The opcode the enforcer reads as OP_DRIVECHAIN. */
  opDrivechain: number;
  /** The nLockTime that keeps a send off other chains. Null when the network takes none. */
  replayLockTime: number | null;
};

export type WalletNetworkOptions = {
  /** The replay locktime of the eCash catalog entry; see catalogReplayLockTime. Necessary for 'ecash'. */
  replayLockTime?: number;
  /** True when the L1 node is the eCash build, which reads OP_NOP8 as OP_DRIVECHAIN also on regtest. */
  ecashNode?: boolean;
};

const opNop5 = 0xb4;
const opNop8 = 0xb7;
const defaultReplayLockTime = 499999999;

/** The replay locktime of an eCash entry of the drivechain.dev network catalog. */
export function catalogReplayLockTime(entry: { replay_lock_time?: number }): number {
  return entry.replay_lock_time || defaultReplayLockTime;
}

/** The rules of a network. eCash runs on the mainnet parameters. */
export function walletNetwork(name: WalletNetworkName, options: WalletNetworkOptions = {}): WalletNetwork {
  const opDrivechain = (options.ecashNode ?? name === 'ecash') ? opNop8 : opNop5;
  switch (name) {
    case 'ecash':
      if (options.replayLockTime === undefined) {
        throw new Error('an eCash wallet needs the replay locktime of the network catalog');
      }
      return { name, params: networks.bitcoin, coinType: 0, opDrivechain, replayLockTime: options.replayLockTime };
    case 'mainnet':
      return { name, params: networks.bitcoin, coinType: 0, opDrivechain, replayLockTime: null };
    case 'signet':
    case 'testnet':
      return { name, params: networks.testnet, coinType: 1, opDrivechain, replayLockTime: null };
    case 'regtest':
      return { name, params: networks.regtest, coinType: 1, opDrivechain, replayLockTime: null };
  }
}
