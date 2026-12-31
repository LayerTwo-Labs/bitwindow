import type { Metadata, Viewport } from 'next';
import localFont from 'next/font/local';
import { WalletCorePreload } from '@/components/wallet-core-preload';
import { appearanceBootScript } from '@/lib/appearance';
import { RpcProvider } from '@/lib/rpc';
import './globals.css';

const specialGothic = localFont({
  src: [
    { path: '../fonts/SpecialGothic-Regular.ttf', weight: '400' },
    { path: '../fonts/SpecialGothic-Medium.ttf', weight: '500' },
    { path: '../fonts/SpecialGothic-SemiBold.ttf', weight: '600' },
  ],
  variable: '--font-special-gothic',
  display: 'block',
});

const ibmPlexMono = localFont({
  src: [
    { path: '../fonts/IBMPlexMono-Regular.ttf', weight: '400' },
    { path: '../fonts/IBMPlexMono-Medium.ttf', weight: '500' },
    { path: '../fonts/IBMPlexMono-Bold.ttf', weight: '600' },
  ],
  variable: '--font-ibm-plex-mono',
  display: 'block',
  preload: false,
});

export const metadata: Metadata = {
  title: 'BitWindow',
  referrer: 'no-referrer',
  robots: { index: false, follow: false },
};

export const viewport: Viewport = {
  colorScheme: 'light dark',
  themeColor: [
    { media: '(prefers-color-scheme: light)', color: '#f7f7f7' },
    { media: '(prefers-color-scheme: dark)', color: '#111111' },
  ],
};

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="en" className={`${specialGothic.variable} ${ibmPlexMono.variable}`} suppressHydrationWarning>
      <head>
        {/* biome-ignore lint/security/noDangerouslySetInnerHtml: a constant script that sets the theme before paint */}
        <script dangerouslySetInnerHTML={{ __html: appearanceBootScript }} />
      </head>
      <body>
        <WalletCorePreload />
        <RpcProvider>{children}</RpcProvider>
      </body>
    </html>
  );
}
