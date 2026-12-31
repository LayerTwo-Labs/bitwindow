'use client';

import { CoinNewsPage } from '@/components/coin-news';
import { Home } from '@/components/homepage';
import { useSearchParams } from '@/lib/navigation';

function HomeOrNews() {
  return useSearchParams().get('view') === 'news' ? <CoinNewsPage /> : <Home />;
}

export default function HomePage() {
  return <HomeOrNews />;
}
