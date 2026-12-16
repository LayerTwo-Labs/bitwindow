import type { Metadata, Viewport } from 'next';
import localFont from 'next/font/local';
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

export const metadata: Metadata = {
  title: 'BitWindow',
  referrer: 'no-referrer',
  robots: { index: false, follow: false },
};

export const viewport: Viewport = { colorScheme: 'light', themeColor: '#f7f7f7' };

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="en" className={specialGothic.variable}>
      <body>
        <RpcProvider>{children}</RpcProvider>
      </body>
    </html>
  );
}
