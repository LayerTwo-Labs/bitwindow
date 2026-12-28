import { secp256k1 } from '@noble/curves/secp256k1.js';
import { hexToBytes } from '@noble/hashes/utils.js';
import { Psbt, Transaction } from 'bitcoinjs-lib';
import type { Coin } from '@/lib/wallet/coins';
import type { Bip84Account } from '@/lib/wallet/keys';

/** BIP125 replaceable, below final so a replay locktime takes effect. */
export const inputSequence = 0xfffffffd;

export type TxOutput = { script: Uint8Array; valueSats: bigint };

/**
 * Signs a transaction of wallet coins. prevTxHex gives the raw transaction of each input, so a wrong value from
 * the server cannot change the fee.
 */
export function signTransaction({
  account,
  inputs,
  outputs,
  locktime,
  prevTxHex,
}: {
  account: Bip84Account;
  inputs: Coin[];
  outputs: TxOutput[];
  locktime: number;
  prevTxHex: Map<string, string>;
}): Transaction {
  const psbt = new Psbt({ network: account.network.params });
  psbt.setVersion(2);
  psbt.setLocktime(locktime);
  const keys = inputs.map((coin) => {
    const owner = account.find(coin.address);
    if (!owner) {
      throw new Error(`the coin ${coin.txid}:${coin.vout} is not at a wallet address`);
    }
    const hex = prevTxHex.get(coin.txid);
    if (!hex) {
      throw new Error(`no raw transaction for ${coin.txid}`);
    }
    const prev = Transaction.fromHex(hex);
    if (prev.getId() !== coin.txid) {
      throw new Error(`the raw transaction of ${coin.txid} has the id ${prev.getId()}`);
    }
    const out = prev.outs[coin.vout];
    if (!out || out.value !== coin.valueSats || !sameBytes(out.script, owner.script)) {
      throw new Error(`the coin ${coin.txid}:${coin.vout} differs from its raw transaction`);
    }
    psbt.addInput({
      hash: coin.txid,
      index: coin.vout,
      sequence: inputSequence,
      witnessUtxo: { script: owner.script, value: coin.valueSats },
      nonWitnessUtxo: hexToBytes(hex),
    });
    return { owner, privateKey: account.privateKey(owner.chain, owner.index) };
  });
  for (const output of outputs) {
    psbt.addOutput({ script: output.script, value: output.valueSats });
  }
  keys.forEach(({ owner, privateKey }, i) => {
    psbt.signInput(i, {
      publicKey: owner.publicKey,
      sign: (hash: Uint8Array) => secp256k1.sign(hash, privateKey, { prehash: false }),
    });
  });
  const valid = psbt.validateSignaturesOfAllInputs((pubkey, hash, signature) =>
    secp256k1.verify(signature, hash, pubkey, { prehash: false }),
  );
  if (!valid) {
    throw new Error('a signature of the transaction is not valid');
  }
  psbt.finalizeAllInputs();
  return psbt.extractTransaction();
}

function sameBytes(a: Uint8Array, b: Uint8Array): boolean {
  return a.length === b.length && a.every((v, i) => v === b[i]);
}
