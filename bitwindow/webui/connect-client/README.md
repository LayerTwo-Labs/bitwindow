# BitWindow Connect

Connect lets your site ask a BitWindow wallet for an address, a payment or a signature. The user approves each payment and signature in a wallet popup. Your site never gets a seed or a private key.

## Add it to your site

1. Copy `bitwindow-connect.js` and `bitwindow-connect.d.ts` into your site. They have no dependencies.
2. Serve your site on `https`, or on `http://localhost` for development.
3. Connect [`example.ts`](example.ts) to your buttons.

```ts
import { connectSite } from './example';

const button = document.querySelector('#connect') as HTMLButtonElement;
const payout = document.querySelector('#payout') as HTMLButtonElement;
const status = document.querySelector('#status') as HTMLElement;

const site = connectSite({
  button,
  walletOrigin: 'https://wallet.example', // the wallet that you trust
  network: 'signet', // 'ecash' is mainnet, with real money
  chains: ['l1', 'bitnames'],
  onChains: (chains) => {
    payout.disabled = !chains.includes('l1');
    status.textContent = chains.join(', ') || 'Not connected';
  },
  onError: (text) => {
    status.textContent = text;
  },
});

payout.addEventListener('click', async () => {
  const address = await site.newAddress('l1');
  if (address !== undefined) {
    status.textContent = address;
  }
});
```

- Write `walletOrigin` as a constant. Do not read it from the URL or from user input.
- Call `BitWindowConnect.open` directly in the click handler. If not, the browser blocks the popup.
- Keep the popup open while you send requests. Call `disconnect()` when you are done.
- If your site sends `Cross-Origin-Opener-Policy`, use `same-origin-allow-popups`. `same-origin` cuts the link to the popup.

## Chains

Request `l1` or the lowercase title of an active sidechain. The wallet gets the active sidechains and their slots from the enforcer through `ListSidechains`. Your site never sends a slot.

The wallet can grant fewer chains than you asked for. Read `chains` in the result of `connect` before you use a chain.

| Chain | `getAddress`, `sendTransfer` | `signAddressMessage` (BIP322) |
|---|---|---|
| `l1` | yes | yes |
| `thunder`, `bitnames`, `truthcoin` | yes, while the chain is active | no |
| all others, such as `sidepot` | no | no |

## Requests

| Method | Params | Result |
|---|---|---|
| `connect` | `chains` | `network`, `chains`, `identityKey` |
| `getAddress` | `chain` | `address` |
| `sendTransfer` | `chain`, `to`, `amount` | `txid` |
| `signIn` | `statement`, `nonce` | `text`, `signature` |
| `signAddressMessage` | `chain: 'l1'`, `address`, `message` | `signature` |
| `getSolanaAccount` | none | `address` |
| `signSolanaTransaction` | `transaction` (base64) | `transaction` (base64) |
| `signAndSendSolanaTransaction` | `transaction` (base64) | `signature` (base58) |
| `signSolanaMessage` | `message` (base64 of UTF-8 text) | `signature` (base64) |

- `getAddress` gives a new address for each call. Save the address with its order. Reuse that address for the same order. After five consecutive addresses with no confirmed payment, the wallet answers `-32005`.
- `amount` is a string of whole sats, such as `'50000'`. Send a payment request only after the user clicks a pay button. Check the payment on the chain before you deliver.
- `nonce` is 8 to 64 letters and digits. Make a new one on your server for each sign-in.
- `signAddressMessage` accepts only an address that `getAddress` gave to your site.

## Events

- `grantChanged`: replace your chain list with `data.chains`. `null` means that the site has no grant.
- `walletChanged`: delete the addresses and the identity key that the page shows, then connect again.

## Errors

Each failed request rejects with a `BitWindowConnectError`. Use its `code`.

| Code | Meaning |
|---|---|
| `4001` | The user refused. Do not ask again without a click. |
| `4100` | The site has no grant for this chain, or the wallet did not give it this address. |
| `4200` | The wallet does not support this method. |
| `4900` | The popup is closed or blocked, or the wallet is signed out. |
| `4901` | The wallet does not support the chain, or the chain is not active. |
| `-32005` | The wallet reached the limit of five unused addresses or 256 payment accounts. |
| `-32600` | A request is already open. |
| `-32602` | A param is not valid. |
| `-32603` | The wallet could not do the request. |

## Solana

On eCash, BitWindow is also a [Wallet Standard](https://github.com/anza-xyz/wallet-standard) wallet for the Solana sidechain.

```ts
import { registerBitWindowSolana } from './bitwindow-connect.js';

registerBitWindowSolana({ walletOrigin: 'https://wallet.example' });
```

- The wallet is named `BitWindow`. Its chain is `solana:ecash`.
- It has `standard:connect`, `standard:events`, `solana:signTransaction`, `solana:signAndSendTransaction` and `solana:signMessage`.
- `standard:connect` asks for the `solana` chain. The account is the key at `m/44'/501'/0'/0'` of the wallet seed.
- The wallet simulates each transaction and shows the change of the Solana balance. It refuses to sign when the simulation fails, also for a blockhash of another Solana network.
- Each sign request must name the account of the open wallet. Another account gets `4100`.
- `solana:signAndSendTransaction` sends through the wallet server to the Solana RPC of eCash.
- `solana:signMessage` accepts UTF-8 text of 1 to 1024 bytes only.
- Call each feature in the handler of a user click. If the popup is closed, the wallet opens it again.

## Sidepot

A game site can request `['l1', 'sidepot']` on eCash. Check that the grant includes `sidepot`. The site can use `signIn` to authenticate a player with the site key.

Connect does not yet support deposits or game moves. The [Sidepot draft](https://szats.world/sidepot) specifies two operations.

- A BIP 300 deposit funds the game account at `spot:<player x-only key>`.
- A move uses a separate `Sidepot/entry` signature and an L1 transaction with a Sidepot `OP_RETURN` output.

Do not use `sendTransfer`, `signIn` or `signAddressMessage` for a game move. None of these methods creates a signed Sidepot entry.
