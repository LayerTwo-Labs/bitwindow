export { BrowserWallet, type BrowserWalletOptions, gapLimit, thunderAddressText, txidHex, type WalletListener } from '@/lib/wallet/browser-wallet';
export { DecryptError, type DeviceKeyStore, indexedDbDeviceKeys } from '@/lib/wallet/crypto';
export { defaultFeeTarget, minFeeRate } from '@/lib/wallet/fees';
export { type NodeTransports, NodeWallet } from '@/lib/wallet/node-wallet';
export * from '@/lib/wallet/types';
export { type NewWallet, Vault, type VaultDeps, type VaultUserData, type VaultWallet } from '@/lib/wallet/vault';
export { webTransport } from '@/lib/wallet/web-transport';
export { PasskeyCancelled, type Passkeys, PrfUnsupported } from '@/lib/wallet/webauthn';
