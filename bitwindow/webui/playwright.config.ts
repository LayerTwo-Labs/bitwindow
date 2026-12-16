import { defineConfig } from '@playwright/test';

const url = process.env.WEBUI_URL;
if (!url) {
  throw new Error('Set WEBUI_URL to a drivechaind that runs with --web-dir, such as http://127.0.0.1:30400');
}

export default defineConfig({
  testDir: 'e2e',
  workers: 1,
  reporter: 'list',
  use: {
    baseURL: url,
    trace: 'off',
    launchOptions: process.env.PW_CHROMIUM ? { executablePath: process.env.PW_CHROMIUM } : {},
  },
});
