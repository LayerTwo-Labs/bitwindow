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
