'use client';

import { useRouter, useSearchParams } from 'next/navigation';
import { createContext, type ReactNode, useContext, useState } from 'react';
import { CaretLeftIcon, CaretRightIcon } from '@/components/icons';
import { SettingsAdvanced } from '@/components/settings-advanced';
import { SettingsAppearance } from '@/components/settings-appearance';
import { SettingsNetwork } from '@/components/settings-network';
import { SettingsNodeMode } from '@/components/settings-node-mode';
import { SettingsReset } from '@/components/settings-reset';
import { SettingsSoftForks } from '@/components/settings-soft-forks';
import { SettingsWallet } from '@/components/settings-wallet';
import { cx } from '@/components/ui';
import { RestorePage } from '@/components/wallet-restore';
import { usePhone } from '@/lib/phone';
import {
  type SettingsSectionId,
  sectionFromQuery,
  settingsPath,
  settingsSections,
  settingsSubtitle,
} from '@/lib/settings';

type PageControl = { open: (page: ReactNode) => void; close: () => void };

const PageContext = createContext<PageControl | null>(null);

/** Opens a full page, such as the network switch, in place of the settings. */
export function useSettingsPage(): PageControl {
  const control = useContext(PageContext);
  if (!control) {
    throw new Error('useSettingsPage needs the Settings page');
  }
  return control;
}

function SectionBody({ id }: { id: SettingsSectionId }) {
  switch (id) {
    case 'node-mode':
      return <SettingsNodeMode />;
    case 'network':
      return <SettingsNetwork />;
    case 'soft-forks':
      return <SettingsSoftForks />;
    case 'wallet':
      return <SettingsWallet />;
    case 'appearance':
      return <SettingsAppearance />;
    case 'advanced':
      return <SettingsAdvanced />;
    case 'reset':
      return <SettingsReset />;
  }
}

/** The settings: a side nav and the selected section. A phone shows the sections as a list first. */
export function Settings() {
  const phone = usePhone();
  const router = useRouter();
  const params = useSearchParams();
  const fromQuery = sectionFromQuery(params.get('section'));
  const selected = fromQuery ?? 'node-mode';
  const [page, setPage] = useState<ReactNode>(() => (params.get('page') === 'restore' ? <RestorePage /> : null));
  const control: PageControl = { open: setPage, close: () => setPage(null) };
  const label = settingsSections.find((s) => s.id === selected)?.label ?? '';
  const select = (id: SettingsSectionId) => router.replace(settingsPath(id));

  let content: ReactNode;
  if (page) {
    content = page;
  } else if (phone && fromQuery === null) {
    content = (
      <div className="flex flex-col gap-3 overflow-y-auto">
        <div className="flex flex-col gap-1">
          <h1 className="text-[18px] font-semibold">Settings</h1>
          <p className="text-[13px] text-ink-2">{settingsSubtitle}</p>
        </div>
        <nav aria-label="Settings sections" className="flex flex-col divide-y divide-line rounded-card border border-line bg-surface">
          {settingsSections.map((s) => (
            <button
              key={s.id}
              type="button"
              onClick={() => select(s.id)}
              className="flex h-11 items-center px-4 text-left text-[13px] hover:bg-canvas"
            >
              <span className="flex-1">{s.label}</span>
              <CaretRightIcon size={12} className="text-ink-2" />
            </button>
          ))}
        </nav>
      </div>
    );
  } else if (phone) {
    content = (
      <div className="flex min-h-0 flex-1 flex-col">
        <button
          type="button"
          onClick={() => router.replace('/settings')}
          className="flex h-11 shrink-0 items-center gap-2 text-left text-[15px] font-semibold"
        >
          <CaretLeftIcon size={14} />
          {label}
        </button>
        <div className="min-h-0 flex-1 overflow-y-auto pb-8">
          <SectionBody id={selected} />
        </div>
      </div>
    );
  } else {
    content = (
      <div className="flex min-h-0 flex-1 flex-col gap-3">
        <div className="flex shrink-0 items-baseline gap-3">
          <h1 className="text-[20px] font-semibold">Settings</h1>
          <p className="truncate text-[13px] text-ink-2">{settingsSubtitle}</p>
        </div>
        <div className="flex min-h-0 flex-1 gap-3">
          <nav aria-label="Settings sections" className="flex w-[200px] shrink-0 flex-col gap-0.5">
            {settingsSections.map((s) => (
              <button
                key={s.id}
                type="button"
                aria-current={s.id === selected ? 'page' : undefined}
                onClick={() => select(s.id)}
                className={cx(
                  'flex h-9 items-center rounded-control px-3 text-left text-[13px]',
                  s.id === selected ? 'bg-surface font-semibold text-ink shadow-[inset_0_0_0_1px_var(--color-line)]' : 'text-ink-2 hover:bg-surface hover:text-ink',
                )}
              >
                {s.label}
              </button>
            ))}
          </nav>
          <div className="min-h-0 min-w-0 flex-1 overflow-y-auto pb-8">
            <div className="max-w-[820px]">
              <SectionBody id={selected} />
            </div>
          </div>
        </div>
      </div>
    );
  }
  return <PageContext.Provider value={control}>{content}</PageContext.Provider>;
}
