import { defineConfig, devices } from '@playwright/test';

const url = process.env.WEBUI_URL;
if (!url) {
  throw new Error('Set WEBUI_URL to a drivechaind that runs with --web-dir, such as http://127.0.0.1:30400');
}

const chromium = process.env.PW_CHROMIUM ? { executablePath: process.env.PW_CHROMIUM } : {};
const webkit = process.env.PW_WEBKIT ? { executablePath: process.env.PW_WEBKIT } : {};
const phonePaths = /(login|wallet-setup|multisig|utxos|cpfp|overview|settings|sidechains|sidechain-admin|explorer|console|hd-wallet|psbt-signer|consolidate|mining|address-book|message-signer|checks|notes|deniability|timestamps|network|bitdrive|wallet-backup|tools|conf|learn|faucet|wallet-create|password-toggles|receive|core-network|phone-shell|notifications|truthcoin|truthcoin-voting|phone-overflow|more-network|speed)\.spec\.ts/;

export default defineConfig({
  testDir: 'e2e',
  workers: 1,
  reporter: 'list',
  use: { baseURL: url, trace: 'off' },
  projects: [
    { name: 'desktop', use: { launchOptions: chromium } },
    { name: 'iPhone 15', testMatch: phonePaths, use: { ...devices['iPhone 15'], launchOptions: webkit } },
    { name: 'Pixel 7', testMatch: phonePaths, use: { ...devices['Pixel 7'], launchOptions: chromium } },
  ],
});
