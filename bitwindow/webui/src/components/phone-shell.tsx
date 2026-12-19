'use client';

import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { type RefObject, useEffect, useRef } from 'react';
import { CaretLeftIcon, DotsIcon, HouseIcon, StackIcon, WalletIcon } from '@/components/icons';
import { menuEntries } from '@/components/more';
import { cx } from '@/components/ui';
import { backPath, type PhoneTab, phoneTabs } from '@/lib/phone-shell';

const tabIcons: Record<PhoneTab, typeof HouseIcon> = {
  overview: HouseIcon,
  wallet: WalletIcon,
  sidechains: StackIcon,
  more: DotsIcon,
};

const pageTitles: Record<string, string> = {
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

/** The floating tab bar of a phone. */
export function PhoneTabBar({ tab }: { tab: PhoneTab }) {
  return (
    <nav
      aria-label="Tabs"
      className="mx-5 mb-2 flex shrink-0 justify-between rounded-full border border-line bg-surface p-1 shadow-[0_4px_16px_rgba(0,0,0,0.08)]"
    >
      {phoneTabs.map((t) => {
        const Icon = tabIcons[t.id];
        const active = t.id === tab;
        return (
          <Link
            key={t.id}
            href={t.href}
            aria-current={active ? 'page' : undefined}
            className={cx(
              'flex h-[52px] max-w-[80px] min-w-0 flex-1 flex-col items-center justify-center gap-0.5 rounded-[26px] text-[11px]',
              active ? 'bg-canvas font-semibold text-ink' : 'font-medium text-ink-2',
            )}
          >
            <Icon size={22} />
            {t.label}
          </Link>
        );
      })}
    </nav>
  );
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
  return (
    <header className="relative flex h-14 shrink-0 items-center justify-center px-14">
      <button
        type="button"
        aria-label="Back"
        className="absolute left-3 flex h-10 w-10 items-center justify-center rounded-full border border-line bg-surface text-ink"
        onClick={() => {
          if (depth.current > 0) {
            router.back();
          } else {
            router.replace(backPath(path));
          }
        }}
      >
        <CaretLeftIcon size={18} />
      </button>
      <span className="truncate text-[16px] font-semibold">{title}</span>
    </header>
  );
}
