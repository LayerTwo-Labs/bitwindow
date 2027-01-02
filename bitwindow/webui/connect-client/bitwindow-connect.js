// BitWindow Connect client, version 1. Copy this file into the site build. It has no dependencies.

const channel = 'bitwindow-connect/1';
const closedPollMs = 500;

/** An error that the wallet sent, or 4900 when the popup closed. */
export class BitWindowConnectError extends Error {
  constructor(code, message) {
    super(message);
    this.name = 'BitWindowConnectError';
    this.code = code;
  }
}

const closed = () => new BitWindowConnectError(4900, 'the wallet popup closed');

function connect(win, popup, walletOrigin) {
  const pending = new Map();
  const handlers = new Map();
  let queue = Promise.resolve();
  let next = 0;
  let done = false;

  const end = () => {
    if (done) {
      return;
    }
    done = true;
    win.removeEventListener('message', onMessage);
    win.clearInterval(poll);
    for (const { reject } of pending.values()) {
      reject(closed());
    }
    pending.clear();
  };

  function onMessage(event) {
    const data = event.data;
    if (event.source !== popup || event.origin !== walletOrigin || typeof data !== 'object' || data === null || data.channel !== channel) {
      return;
    }
    if (data.type === 'response') {
      const call = pending.get(data.id);
      if (call === undefined) {
        return;
      }
      pending.delete(data.id);
      if (data.error) {
        call.reject(new BitWindowConnectError(data.error.code, data.error.message));
      } else {
        call.resolve(data.result);
      }
    } else if (data.type === 'event') {
      for (const handler of handlers.get(data.name) ?? []) {
        handler(data.data);
      }
    }
  }

  const poll = win.setInterval(() => popup.closed && end(), closedPollMs);
  win.addEventListener('message', onMessage);

  const send = ({ method, params }) =>
    new Promise((resolve, reject) => {
      if (done) {
        reject(closed());
        return;
      }
      next += 1;
      const id = String(next);
      pending.set(id, { resolve, reject });
      popup.postMessage({ channel, type: 'request', id, method, params }, walletOrigin);
    });

  return {
    /** Sends one request. The client sends them one at a time, in order. */
    request(call) {
      const result = queue.then(() => send(call));
      queue = result.catch(() => {});
      return result;
    },
    /** Calls handler for each event of name. Returns the unsubscribe function. */
    on(name, handler) {
      const list = handlers.get(name) ?? new Set();
      list.add(handler);
      handlers.set(name, list);
      return () => list.delete(handler);
    },
    /** True after the popup closed. */
    get closed() {
      return done;
    },
    /** Closes the popup. Each open request fails with 4900. */
    close() {
      end();
      popup.close();
    },
  };
}

export const BitWindowConnect = {
  /** Opens the wallet popup. Call it in the handler of a user click. */
  open({ walletOrigin, window: win = globalThis.window }) {
    const origin = new URL(walletOrigin).origin;
    const popup = win.open(`${origin}/connect`, 'bitwindow-connect', 'popup,width=420,height=680');
    if (popup === null) {
      return Promise.reject(new BitWindowConnectError(4900, 'the browser blocked the wallet popup'));
    }
    return new Promise((resolve, reject) => {
      const onReady = (event) => {
        const data = event.data;
        if (event.source !== popup || event.origin !== origin || typeof data !== 'object' || data === null || data.channel !== channel || data.type !== 'ready') {
          return;
        }
        stop();
        popup.postMessage({ channel, type: 'hello' }, origin);
        resolve(connect(win, popup, origin));
      };
      const poll = win.setInterval(() => {
        if (popup.closed) {
          stop();
          reject(closed());
        }
      }, closedPollMs);
      const stop = () => {
        win.removeEventListener('message', onReady);
        win.clearInterval(poll);
      };
      win.addEventListener('message', onReady);
    });
  },
};

/** The Wallet Standard chain of Solana on eCash. */
export const solanaChain = 'solana:ecash';

const solanaFeatures = ['solana:signTransaction', 'solana:signAndSendTransaction', 'solana:signMessage'];

const icon = 'data:image/png;base64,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';

const base58Alphabet = '123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz';

function fromBase58(text) {
  let value = 0n;
  for (const char of text) {
    const digit = base58Alphabet.indexOf(char);
    if (digit < 0) {
      throw new BitWindowConnectError(-32603, 'the wallet sent text that is not base58');
    }
    value = value * 58n + BigInt(digit);
  }
  const bytes = [];
  for (; value > 0n; value >>= 8n) {
    bytes.unshift(Number(value & 0xffn));
  }
  const zeros = text.length - text.replace(/^1+/, '').length;
  return Uint8Array.from([...new Array(zeros).fill(0), ...bytes]);
}

function toBase64(bytes) {
  let text = '';
  for (const b of bytes) {
    text += String.fromCharCode(b);
  }
  return btoa(text);
}

function fromBase64(text) {
  return Uint8Array.from(atob(text), (c) => c.charCodeAt(0));
}

/** Registers BitWindow as a Wallet Standard wallet for Solana. It opens the popup on connect and on each request. */
export function registerBitWindowSolana({ walletOrigin, window: win = globalThis.window }) {
  const listeners = new Set();
  let accounts = [];
  let opened;
  let current;

  const setAccounts = (next) => {
    accounts = next;
    for (const listener of listeners) {
      listener({ accounts });
    }
  };

  const refresh = async (wallet) => {
    const { address } = await wallet.request({ method: 'getSolanaAccount', params: {} });
    if (accounts[0]?.address !== address) {
      setAccounts([Object.freeze({ address, publicKey: fromBase58(address), chains: [solanaChain], features: solanaFeatures })]);
    }
  };

  const session = () => {
    if (current?.closed) {
      opened = undefined;
      current = undefined;
    }
    opened ??= BitWindowConnect.open({ walletOrigin, window: win }).then(async (wallet) => {
      wallet.on('grantChanged', (data) => {
        if (!data?.chains.includes('solana')) {
          setAccounts([]);
        }
      });
      wallet.on('walletChanged', () => setAccounts([]));
      const { chains } = await wallet.request({ method: 'connect', params: { chains: ['solana'] } });
      if (!chains.includes('solana')) {
        throw new BitWindowConnectError(4901, 'the wallet has no Solana grant for this site');
      }
      await refresh(wallet);
      current = wallet;
      return wallet;
    });
    opened.catch(() => {
      opened = undefined;
    });
    return opened;
  };

  /** Sends call for account, which must be the account of the wallet in the popup. */
  const request = async (call, account) => {
    const wallet = await session();
    if (account !== undefined && account.address !== accounts[0]?.address) {
      throw new BitWindowConnectError(4100, 'the account is not the Solana account of the open wallet');
    }
    try {
      return await wallet.request(call);
    } catch (error) {
      if (error instanceof BitWindowConnectError && error.code === 4900) {
        opened = undefined;
      }
      throw error;
    }
  };

  const connect = async () => {
    const wallet = await session();
    if (accounts.length === 0) {
      await refresh(wallet);
    }
    return { accounts };
  };

  const sign = (method) => async (...inputs) => {
    const outputs = [];
    for (const { account, transaction } of inputs) {
      outputs.push(await request({ method, params: { transaction: toBase64(transaction) } }, account));
    }
    return outputs;
  };

  const wallet = Object.freeze({
    version: '1.0.0',
    name: 'BitWindow',
    icon,
    chains: [solanaChain],
    get accounts() {
      return accounts;
    },
    features: {
      'standard:connect': { version: '1.0.0', connect },
      'standard:events': {
        version: '1.0.0',
        on(event, listener) {
          if (event !== 'change') {
            return () => {};
          }
          listeners.add(listener);
          return () => listeners.delete(listener);
        },
      },
      'solana:signTransaction': {
        version: '1.0.0',
        supportedTransactionVersions: ['legacy', 0],
        signTransaction: async (...inputs) =>
          (await sign('signSolanaTransaction')(...inputs)).map(({ transaction }) => ({ signedTransaction: fromBase64(transaction) })),
      },
      'solana:signAndSendTransaction': {
        version: '1.0.0',
        supportedTransactionVersions: ['legacy', 0],
        signAndSendTransaction: async (...inputs) =>
          (await sign('signAndSendSolanaTransaction')(...inputs)).map(({ signature }) => ({ signature: fromBase58(signature) })),
      },
      'solana:signMessage': {
        version: '1.0.0',
        signMessage: async (...inputs) => {
          const outputs = [];
          for (const { account, message } of inputs) {
            const { signature } = await request({ method: 'signSolanaMessage', params: { message: toBase64(message) } }, account);
            outputs.push({ signedMessage: message, signature: fromBase64(signature) });
          }
          return outputs;
        },
      },
    },
  });

  const register = ({ register: add }) => add(wallet);
  win.addEventListener('wallet-standard:app-ready', ({ detail }) => register(detail));
  win.dispatchEvent(new RegisterWalletEvent(register));
  return wallet;
}

class RegisterWalletEvent extends Event {
  #detail;

  get detail() {
    return this.#detail;
  }

  constructor(callback) {
    super('wallet-standard:register-wallet', { bubbles: false, cancelable: false, composed: false });
    this.#detail = callback;
  }
}
