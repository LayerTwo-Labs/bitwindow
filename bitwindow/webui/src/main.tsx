import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';
import { WalletCorePreload } from '@/components/wallet-core-preload';
import { appRouter } from '@/lib/router';
import { RpcProvider } from '@/lib/rpc';
import './app/globals.css';

const root = document.getElementById('root');
if (!root) {
  throw new Error('index.html has no #root');
}
const { Router } = appRouter;
appRouter.ready().then(() =>
  createRoot(root).render(
    <StrictMode>
      <WalletCorePreload />
      <RpcProvider>
        <Router />
      </RpcProvider>
    </StrictMode>,
  ),
);
