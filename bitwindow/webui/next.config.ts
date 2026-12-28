import { execSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import path from 'node:path';
import type { NextConfig } from 'next';

const git = (args: string) => execSync(`git ${args}`, { encoding: 'utf8' }).trim();
const pubspec = readFileSync(path.join(process.cwd(), '..', 'pubspec.yaml'), 'utf8');
const version = /^version: (.+)$/m.exec(pubspec)?.[1].trim() ?? '';

const config: NextConfig = {
  output: 'export',
  trailingSlash: false,
  poweredByHeader: false,
  productionBrowserSourceMaps: false,
  images: { unoptimized: true },
  env: {
    NEXT_PUBLIC_APP_NAME: 'bitwindow',
    NEXT_PUBLIC_APP_VERSION: `v${version} (${git('rev-parse --short HEAD')})`,
    NEXT_PUBLIC_BUILD_DATE: new Date().toISOString().replace(/\.\d{3}Z$/, 'Z'),
    NEXT_PUBLIC_COMMIT: git('rev-parse HEAD'),
  },
};

export default config;
