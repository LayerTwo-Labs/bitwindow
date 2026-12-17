import { Code, ConnectError, createClient, createRouterTransport } from '@connectrpc/connect';
import { describe, expect, it } from 'vitest';
import { NodeMode, WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { shuffledKeys, entropyKeyboardChars } from '@/components/entropy-keyboard';
import {
  createWalletFromSeed,
  firstWrongWord,
  isWrongPassword,
  nextWalletName,
  reenterMatches,
  resizeFields,
  spreadImport,
  spreadReentered,
  wordCountList,
} from '@/lib/wallet-setup';

const twelve = 'abandon ability able about above absent absorb abstract absurd abuse access accident';

describe('nextWalletName', () => {
  it('skips the names in use, case-folded and trimmed', () => {
    expect(nextWalletName([])).toBe('wallet1');
    expect(nextWalletName(['wallet1'])).toBe('wallet2');
    expect(nextWalletName([' Wallet1 ', 'WALLET2', 'savings'])).toBe('wallet3');
  });
});

describe('spreadImport', () => {
  it('keeps one typed word in its box', () => {
    expect(spreadImport(['', '', ''], 1, 'abc')).toEqual({ fields: ['', 'abc', ''], error: null });
  });

  it('fills a whole phrase from the first box and resizes the grid', () => {
    const res = spreadImport(Array(24).fill(''), 5, twelve.toUpperCase());
    expect(res.error).toBeNull();
    expect(res.fields).toEqual(twelve.split(' '));
  });

  it('fills a short paste forward from the box', () => {
    const res = spreadImport(Array(12).fill(''), 2, 'one two three');
    expect(res.fields.slice(0, 6)).toEqual(['', '', 'one', 'two', 'three', '']);
  });

  it('refuses a paste that does not fit, and empties the box', () => {
    const res = spreadImport(Array(12).fill(''), 10, 'one two three');
    expect(res.error).toBe(`You pasted 3 words. A seed phrase has ${wordCountList()} words.`);
    expect(res.fields.every((f) => f === '')).toBe(true);
    expect(wordCountList()).toBe('12, 15, 18, 21 or 24');
  });

  it('keeps the typed words when the grid resizes', () => {
    expect(resizeFields(['a', 'b', 'c'], 2)).toEqual(['a', 'b']);
    expect(resizeFields(['a'], 3)).toEqual(['a', '', '']);
  });
});

describe('re-enter checks', () => {
  const words = twelve.split(' ');

  it('fills the whole phrase from the first box', () => {
    expect(spreadReentered(Array(12).fill(''), 7, twelve)).toEqual(words);
  });

  it('finds the first wrong word only when every box holds a word', () => {
    const typed = words.slice();
    typed[11] = '';
    expect(firstWrongWord(typed, words)).toBeNull();
    typed[11] = 'zoo';
    typed[3] = 'zoo';
    expect(firstWrongWord(typed, words)).toBe(4);
    expect(reenterMatches(typed, words)).toBe(false);
    expect(reenterMatches(words.map((w) => ` ${w.toUpperCase()} `), words)).toBe(true);
  });
});

describe('isWrongPassword', () => {
  it('matches only the refusal of the gate', () => {
    expect(isWrongPassword(new ConnectError('wrong wallet password', Code.PermissionDenied))).toBe(true);
    expect(isWrongPassword(new ConnectError('enter the wallet password', Code.PermissionDenied))).toBe(false);
    expect(isWrongPassword(new Error('wrong wallet password'))).toBe(false);
  });
});

describe('createWalletFromSeed', () => {
  function setup() {
    const calls: { method: string; name: string; mnemonic: string; passphrase: string; scriptType: string; header: string | null }[] = [];
    const transport = createRouterTransport(({ service }) => {
      service(WalletManagerService, {
        generateWallet(req, ctx) {
          calls.push({ method: 'core', name: req.name, mnemonic: req.customMnemonic, passphrase: req.passphrase, scriptType: req.scriptType, header: ctx.requestHeader.get('X-Wallet-Password') });
          return { walletId: 'w' };
        },
        createElectrumWallet(req, ctx) {
          calls.push({ method: 'electrum', name: req.name, mnemonic: req.customMnemonic, passphrase: req.passphrase, scriptType: req.scriptType, header: ctx.requestHeader.get('X-Wallet-Password') });
          return { walletId: 'w' };
        },
      });
    });
    return { calls, client: createClient(WalletManagerService, transport) };
  }

  it('puts a light node seed in Electrum and other modes in Core', async () => {
    const { calls, client } = setup();
    const seed = { mnemonic: twelve, passphrase: 'p' };
    await createWalletFromSeed(client, seed, { mode: NodeMode.LIGHT, taken: ['wallet1'], callOptions: {} });
    await createWalletFromSeed(client, seed, {
      mode: NodeMode.FULL,
      taken: [],
      callOptions: { headers: { 'X-Wallet-Password': 'cGFzcw==' } },
    });
    await createWalletFromSeed(client, seed, { mode: NodeMode.UNSPECIFIED, taken: [], callOptions: {} });
    expect(calls).toEqual([
      { method: 'electrum', name: 'wallet2', mnemonic: twelve, passphrase: 'p', scriptType: 'native-segwit', header: null },
      { method: 'core', name: 'wallet1', mnemonic: twelve, passphrase: 'p', scriptType: 'native-segwit', header: 'cGFzcw==' },
      { method: 'core', name: 'wallet1', mnemonic: twelve, passphrase: 'p', scriptType: 'native-segwit', header: null },
    ]);
  });
});

describe('shuffledKeys', () => {
  it('deals each key one time', () => {
    const keys = shuffledKeys();
    expect(keys).toHaveLength(90);
    expect(keys.slice().sort()).toEqual(Array.from(entropyKeyboardChars).sort());
  });
});
