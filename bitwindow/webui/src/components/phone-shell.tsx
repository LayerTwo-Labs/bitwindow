'use client';

import { useRouter } from 'next/navigation';
import { type RefObject, useEffect, useRef } from 'react';
import { CaretLeftIcon } from '@/components/icons';
import { menuEntries } from '@/components/more';
import { backPath } from '@/lib/nav';
import { usePhoneBackTop } from '@/lib/phone-back';

const pageTitles: Record<string, string> = {
  '/send': 'Send',
  '/receive': 'Receive',
  '/settings/conf': 'Conf Configurator',
  '/wallet/create': 'Create new wallet',
  '/wallet/generate': 'Generate wallet',
  '/wallet/paste-seed': 'Paste seed phrase',
};

/** The title of a page that is not a tab. */
export function pageTitle(path: string): string {
  const entry = menuEntries.find((e) => !e.external && e.href?.split('?')[0] === path);
  return entry?.label ?? pageTitles[path] ?? '';
}

/** Counts the in-app history entries before the current page. */
export function useHistoryDepth(path: string): RefObject<number> {
  const entries = useRef([path]);
  const position = useRef(0);
  const popped = useRef(false);
  useEffect(() => {
    const onPop = () => {
      popped.current = true;
    };
    window.addEventListener('popstate', onPop);
    return () => window.removeEventListener('popstate', onPop);
  }, []);
  useEffect(() => {
    const i = position.current;
    if (path === entries.current[i]) {
      return;
    }
    const pop = popped.current;
    popped.current = false;
    if (pop && entries.current[i - 1] === path) {
      position.current = i - 1;
    } else if (pop && entries.current[i + 1] === path) {
      position.current = i + 1;
    } else {
      entries.current = [...entries.current.slice(0, i + 1), path];
      position.current = i + 1;
    }
  }, [path]);
  return position;
}

/** The top bar of a phone page that is not a tab: a back button and the page title. */
export function BackBar({ path, title, depth }: { path: string; title: string; depth: RefObject<number> }) {
  const router = useRouter();
  const top = usePhoneBackTop();
  return (
    <header className="relative flex h-[60px] shrink-0 items-center justify-center px-16 pt-[env(safe-area-inset-top)]">
      <button
        type="button"
        aria-label="Back"
        disabled={top?.disabled}
        className="absolute left-4 flex h-11 w-11 items-center justify-center rounded-full bg-surface text-ink disabled:text-ink-2"
        onClick={() => {
          if (top?.back) {
            top.back();
          } else if (depth.current > 0) {
            router.back();
          } else {
            router.replace(backPath(path));
          }
        }}
      >
        <CaretLeftIcon size={18} />
      </button>
      <span className="truncate text-[18px] font-semibold">{top?.title ?? title}</span>
    </header>
  );
}
