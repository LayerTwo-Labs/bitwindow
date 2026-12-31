'use client';

import { useSearchParams } from 'next/navigation';
import { createContext, type ReactNode, useContext, useState, useSyncExternalStore } from 'react';
import type { ModernIconName } from '@/components/modern/icon';
import { StepLayer } from '@/components/modern/layer';
import { Columns, Panel } from '@/components/modern/page';
import { Card, Row } from '@/components/modern/parts';
import { SettingsAbout } from '@/components/settings-about';
import { SettingsAdvanced } from '@/components/settings-advanced';
import { SettingsAppearance, useAppearance } from '@/components/settings-appearance';
import { NetworkSwapFromQuery, SettingsNetwork } from '@/components/settings-network';
import { SettingsNodeMode } from '@/components/settings-node-mode';
import { SettingsPasskeys, usePasskeys } from '@/components/settings-passkeys';
import { SettingsReset } from '@/components/settings-reset';
import { SettingsSoftForks, useSoftForkStatuses } from '@/components/settings-soft-forks';
import { SettingsPanelTitle } from '@/components/settings-ui';
import { SettingsWallet } from '@/components/settings-wallet';
import { RestorePage } from '@/components/wallet-restore';
import { NodeMode } from '@/gen/walletmanager/v1/walletmanager_pb';
import { useAppRouter } from '@/lib/app-router';
import type { ThemeMode } from '@/lib/appearance';
import { historyDepth } from '@/lib/history-depth';
import { publicMode } from '@/lib/mode';
import { softForks } from '@/lib/overview';
import { usePhone } from '@/lib/phone';
import { useNetwork, useNodeMode } from '@/lib/queries';
import { passkeyCountText, type SettingsSectionId, sectionFromQuery, sectionsInMode, settingsPath } from '@/lib/settings';

type PageControl = { open: (page: ReactNode) => void; close: () => void };

const PageContext = createContext<PageControl | null>(null);

/** Opens a full page, such as the network switch, over the whole window. */
export function useSettingsPage(): PageControl {
  const control = useContext(PageContext);
  if (!control) {
    throw new Error('useSettingsPage needs the Settings page');
  }
  return control;
}

type AskControl = { ask: (panel: ReactNode) => void; close: () => void };

const AskContext = createContext<AskControl | null>(null);

/** Shows a panel, such as a confirmation, over the open section. close goes back to the section. */
export function useSettingsAsk(): AskControl {
  const control = useContext(AskContext);
  if (!control) {
    throw new Error('useSettingsAsk needs the Settings page');
  }
  return control;
}

const icons: Record<SettingsSectionId, ModernIconName> = {
  'node-mode': 'iconConnectionStatus',
  network: 'iconDeposit',
  'soft-forks': 'badgeCheck',
  wallet: 'wallet',
  passkeys: 'key',
  appearance: 'darkMode',
  advanced: 'settings',
  reset: 'refreshCw',
  about: 'info',
};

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
    case 'passkeys':
      return <SettingsPasskeys />;
    case 'appearance':
      return <SettingsAppearance />;
    case 'advanced':
      return <SettingsAdvanced />;
    case 'reset':
      return <SettingsReset />;
    case 'about':
      return <SettingsAbout />;
  }
}

const darkQuery = '(prefers-color-scheme: dark)';

function subscribeDark(change: () => void): () => void {
  const media = window.matchMedia(darkQuery);
  media.addEventListener('change', change);
  return () => media.removeEventListener('change', change);
}

/** The mode that shows now: the mode of the system where the theme follows it. */
function useShownMode(theme: ThemeMode): 'Light' | 'Dark' {
  const systemDark = useSyncExternalStore(
    subscribeDark,
    () => window.matchMedia(darkQuery).matches,
    () => false,
  );
  const dark = theme === 'dark' || (theme === 'system' && systemDark);
  return dark ? 'Dark' : 'Light';
}

function usePublicPasskeyCount(): string {
  const passkeys = usePasskeys();
  return passkeys.data ? passkeyCountText(passkeys.data.length) : '';
}

/** "2 passkeys" in public mode. Node mode has no passkeys. */
const usePasskeyCount: () => string = publicMode ? usePublicPasskeyCount : () => '';

/** The grey line under each section row. */
function useSummaries(): Record<SettingsSectionId, string> {
  const nodeMode = useNodeMode();
  const network = useNetwork();
  const { status } = useSoftForkStatuses();
  const appearance = useAppearance();
  const mode = useShownMode(appearance.theme);
  const passkeys = usePasskeyCount();
  const enforced = softForks.filter((fork) => status(fork).label === 'Enforcing').length;
  return {
    'node-mode': nodeMode.data ? (nodeMode.data.mode === NodeMode.FULL ? 'Full node' : 'Light') : '',
    network: network.name,
    'soft-forks': `${enforced} enforced`,
    wallet: 'Wallets, encryption and backup',
    passkeys,
    appearance: `Modern · ${mode}`,
    advanced: 'Developer options',
    reset: 'Choose what to delete',
    about: 'BitWindow',
  };
}

/** The settings: a row for each section, which opens the section in the right column. */
export function Settings() {
  const phone = usePhone();
  const router = useAppRouter();
  const params = useSearchParams();
  const fromQuery = sectionFromQuery(params.get('section'));
  const swapTo = params.get('page') === 'network' ? params.get('to') : null;
  const [page, setPage] = useState<ReactNode>(() =>
    params.get('page') === 'restore' ? <RestorePage /> : swapTo ? <NetworkSwapFromQuery to={swapTo} /> : null,
  );
  const [closed, setClosed] = useState(false);
  const [entered, setEntered] = useState(fromQuery);
  const [asked, setAsked] = useState<ReactNode>(null);
  const summaries = useSummaries();
  const pageControl: PageControl = {
    open: (next) => {
      setAsked(null);
      setPage(next);
    },
    close: swapTo ? () => router.back() : () => setPage(null),
  };
  const askControl: AskControl = { ask: setAsked, close: () => setAsked(null) };
  const sections = sectionsInMode();
  const open = closed ? null : (fromQuery ?? (phone ? null : sections[0].id));
  const section = sections.find((s) => s.id === open);
  const select = (id: SettingsSectionId) => {
    setAsked(null);
    setClosed(open === id);
    setEntered(null);
    router.replace(settingsPath(id));
  };

  const panel =
    asked ??
    (section && (
      <Panel
        title={section.label}
        onClose={() => {
          if (section.id === entered && historyDepth() > 0) {
            router.back();
            return;
          }
          setClosed(true);
          router.replace('/settings');
        }}
      >
        <SettingsPanelTitle.Provider value={section.label}>
          <SectionBody id={section.id} />
        </SettingsPanelTitle.Provider>
      </Panel>
    ));

  return (
    <PageContext.Provider value={pageControl}>
      <AskContext.Provider value={askControl}>
        {page ? (
          <StepLayer>{page}</StepLayer>
        ) : (
          <Columns panel={panel} phonePage={section !== undefined}>
            <Card>
              <h1 className="pb-2 text-[28px] leading-[1.25]">Settings</h1>
              <nav aria-label="Settings sections" className="flex flex-col">
                {sections.map((s) => (
                  <div key={s.id} aria-current={s.id === open ? 'page' : undefined}>
                    <Row
                      icon={icons[s.id]}
                      title={s.label}
                      subtitle={summaries[s.id]}
                      label={s.label}
                      onClick={() => select(s.id)}
                    />
                  </div>
                ))}
              </nav>
            </Card>
          </Columns>
        )}
      </AskContext.Provider>
    </PageContext.Provider>
  );
}
