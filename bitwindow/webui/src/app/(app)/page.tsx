'use client';

import { useSearchParams } from 'next/navigation';
import { Suspense } from 'react';
import { CoinNewsPage } from '@/components/coin-news';
import { Home } from '@/components/homepage';

function HomeOrNews() {
  return useSearchParams().get('view') === 'news' ? <CoinNewsPage /> : <Home />;
}

export default function HomePage() {
  return (
    <Suspense>
      <HomeOrNews />
    </Suspense>
  );
}
