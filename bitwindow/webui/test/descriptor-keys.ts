import { base58CheckDecode, base58CheckEncode } from '@/lib/descriptor';

// BIP32 test vector 1: the master key and m/0'.
export const xpubA = 'xpub661MyMwAqRbcFtXgS5sYJABqqG9YLmC4Q1Rdap9gSE8NqtwybGhePY2gZ29ESFjqJoCu1Rupje8YtGqsefD265TMg7usUDFdp6W1EGMcet8';
export const xpubB = 'xpub68Gmy5EdvgibQVfPdqkBBCHxA5htiqg55crXYuXoQRKfDBFA1WEjWgP6LHhwBZeNK1VTsfTFUHCdrfp1bgwQ9xv5ski8PX9rL2dZXvgGDnw';
export const xprvA = 'xprv9s21ZrQH143K3QTDL4LXw2F7HEK3wJUD2nW2nRk4stbPy6cq3jPPqjiChkVvvNKmPGJxWUtg6LnF5kejMRNNU3TGtRBeJgk33yuGBxrMPHi';

export function reversion(key: string, version: number): string {
  const payload = base58CheckDecode(key) as Uint8Array;
  const out = payload.slice();
  new DataView(out.buffer).setUint32(0, version);
  return base58CheckEncode(out);
}

export const tpubA = reversion(xpubA, 0x043587cf);
export const tpubB = reversion(xpubB, 0x043587cf);
export const tpubC = reversion('xpub6ASuArnXKPbfEwhqN6e3mwBcDTgzisQN1wXN9BJcM47sSikHjJf3UFHKkNAWbWMiGj7Wf5uMash7SyYq527Hqck2AxYysAA7xmALppuCkwQ', 0x043587cf);
