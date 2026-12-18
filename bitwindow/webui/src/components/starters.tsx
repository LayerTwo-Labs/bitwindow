'use client';

import { useState } from 'react';
import { Dialog } from '@/components/dialog';
import { errorText } from '@/components/l1-overview';
import { Button, Card, CloseButton, InlineError, RowMenu, cx, copyText } from '@/components/ui';
import { useWalletPassword } from '@/components/wallet-password';
import { type WalletMetadata, WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { usePhone } from '@/lib/phone';
import { useBinaries, useNetwork, useWallets } from '@/lib/queries';
import { useClient } from '@/lib/rpc';
import { type Starter, starterMnemonicText, startersOf } from '@/lib/sidechain-admin';
import { sidechainsOnNetwork } from '@/lib/sidechains';

type Action = 'Reveal' | 'Copy';

/** The starters of the wallet: Master, then Layer 1, then Layer 2. */
export function Starters() {
  const wallets = useWallets();
  const binaries = useBinaries();
  const network = useNetwork();
  const phone = usePhone();
  const [loaded, setLoaded] = useState<WalletMetadata | null>(null);
  const [revealed, setRevealed] = useState<Set<string>>(new Set());
  const [selected, setSelected] = useState<string | null>(null);
  const [ask, setAsk] = useState<{ name: string; action: Action } | null>(null);
  const [copied, setCopied] = useState<string | null>(null);
  const list = wallets.data?.wallets ?? [];
  const starterWallet = list.find((w) => w.isStarter) ?? list[0];
  const starters = startersOf(loaded ?? undefined, binaries.data ?? [], sidechainsOnNetwork(network.id));
  const text = (s: Starter) => (loaded ? starterMnemonicText(s, revealed.has(s.name)) : '••••••••••••');
  const has = (s: Starter) => !loaded || s.mnemonic !== null;
  const panel = selected === null ? undefined : starters.find((s) => s.name === selected && has(s));

  const toggle = (name: string, reveal: boolean) => {
    if (reveal) {
      setAsk({ name, action: 'Reveal' });
      return;
    }
    const next = new Set(revealed);
    next.delete(name);
    setRevealed(next);
  };
  const menu = (s: Starter, withReveal: boolean) => [
    ...(withReveal ? [{ label: revealed.has(s.name) ? 'Hide' : 'Reveal', onSelect: () => toggle(s.name, !revealed.has(s.name)) }] : []),
    { label: 'Copy', onSelect: () => setAsk({ name: s.name, action: 'Copy' }) },
  ];
  const groups: { label: string | null; rows: Starter[] }[] = [
    { label: null, rows: starters.filter((s) => s.name === 'Master') },
    { label: 'Layer 1', rows: starters.filter((s) => s.layer === 1) },
    { label: 'Layer 2', rows: starters.filter((s) => s.layer === 2) },
  ];
  const columns = 'grid grid-cols-[minmax(100px,1fr)_minmax(0,2fr)_30px] items-center gap-x-3';

  return (
    <div className="flex min-h-0 flex-1 flex-col gap-3 md:flex-row">
      <Card className="flex min-h-0 min-w-0 flex-1 flex-col overflow-hidden">
        <div className="px-4 pt-[14px] pb-[10px]">
          <h2 className="text-[16px] font-semibold">Starters</h2>
          {starterWallet && <p className="text-[13px] text-ink-2">Wallet: {starterWallet.name || starterWallet.id}</p>}
        </div>
        <InlineError>{wallets.error ? errorText(wallets.error) : null}</InlineError>
        <div role="table" aria-label="Starters" className="flex min-h-0 flex-1 flex-col overflow-y-auto px-2 pb-2">
          <div role="row" className={cx(columns, 'sticky top-0 z-10 h-[30px] shrink-0 border-b border-sunken bg-surface px-[10px] text-[12px] text-ink-2')}>
            <span>Starter</span>
            <span>Mnemonic</span>
            <span />
          </div>
          {groups.map(
            (group) =>
              group.rows.length > 0 && (
                <div key={group.label ?? 'master'} className="flex flex-col">
                  {group.label && (
                    <div className="flex h-9 shrink-0 items-end px-[10px] pb-2 text-[12px] font-semibold text-ink-2">{group.label}</div>
                  )}
                  {group.rows.map((s) => (
                    <div
                      key={s.name}
                      role="row"
                      aria-selected={s.name === panel?.name}
                      tabIndex={has(s) ? 0 : undefined}
                      onClick={() => setSelected(has(s) && s.name !== selected ? s.name : null)}
                      onKeyDown={(e) => {
                        if (e.key === 'Enter' || e.key === ' ') {
                          e.preventDefault();
                          setSelected(has(s) && s.name !== selected ? s.name : null);
                        }
                      }}
                      className={cx(
                        columns,
                        'min-h-[40px] shrink-0 border-b border-sunken px-[10px] py-1 text-[13px] outline-none',
                        has(s) && 'cursor-pointer',
                        s.name === panel?.name ? 'bg-sunken' : 'hover:bg-canvas focus-visible:bg-canvas',
                      )}
                    >
                      <span className="truncate">{s.name}</span>
                      <span className={cx('min-w-0 break-words', !has(s) && 'text-ink-2')}>
                        {copied === s.name ? `${s.name} seed phrase copied to clipboard` : text(s)}
                      </span>
                      {has(s) ? <RowMenu label={`${s.name} menu`} items={menu(s, true)} /> : <span />}
                    </div>
                  ))}
                </div>
              ),
          )}
        </div>
      </Card>
      {panel && !phone && (
        <StarterPanel
          starter={panel}
          text={text(panel)}
          walletName={starterWallet ? starterWallet.name || starterWallet.id : null}
          revealed={revealed.has(panel.name)}
          passphrase={loaded !== null && panel.hasPassphrase}
          menu={menu(panel, false)}
          onToggle={() => toggle(panel.name, !revealed.has(panel.name))}
          onClose={() => setSelected(null)}
        />
      )}
      {ask && (
        <RevealSeedWarningDialog
          starterName={ask.name}
          action={ask.action}
          needPassword={loaded === null}
          onLoaded={setLoaded}
          onCancel={() => setAsk(null)}
          onConfirm={async (wallet) => {
            const starter = startersOf(wallet, binaries.data ?? [], sidechainsOnNetwork(network.id)).find(
              (s) => s.name === ask.name,
            );
            if (ask.action === 'Reveal') {
              setRevealed(new Set(revealed).add(ask.name));
            } else if (starter?.mnemonic) {
              await copyText(starter.mnemonic);
              setCopied(ask.name);
              setTimeout(() => setCopied(null), 3000);
            }
            setAsk(null);
          }}
          wallet={loaded}
        />
      )}
    </div>
  );
}

function StarterPanel({
  starter,
  text,
  walletName,
  revealed,
  passphrase,
  menu,
  onToggle,
  onClose,
}: {
  starter: Starter;
  text: string;
  walletName: string | null;
  revealed: boolean;
  passphrase: boolean;
  menu: { label: string; onSelect: () => void }[];
  onToggle: () => void;
  onClose: () => void;
}) {
  const subtitle = [starter.layer !== null ? `Layer ${starter.layer}` : null, walletName ? `Wallet: ${walletName}` : null]
    .filter(Boolean)
    .join(' · ');
  return (
    <Card className="flex w-full shrink-0 flex-col overflow-hidden md:w-[380px]">
      <div className="flex items-center gap-2 px-4 pt-4 pb-3">
        <h2 className="min-w-0 flex-1 truncate text-[16px] font-semibold">{starter.name}</h2>
        <RowMenu label={`${starter.name} panel menu`} items={menu} />
        <CloseButton onClick={onClose} />
      </div>
      <div className="flex flex-col gap-3 px-4 pb-4">
        {subtitle && <p className="text-[12px] text-ink-2">{subtitle}</p>}
        <div className="rounded-control bg-sunken p-3 text-[13px] break-words">{text}</div>
        {passphrase && (
          <p className="text-[12px]">
            This seed uses a passphrase. Keep the passphrase with these words. The words alone restore a different wallet.
          </p>
        )}
        <Button onClick={onToggle}>{revealed ? 'Hide' : 'Reveal'}</Button>
      </div>
    </Card>
  );
}

/** Reads the starter wallet from WatchWalletData with the wallet password. */
async function readStarterWallet(
  wallet: ReturnType<typeof useClient<typeof WalletManagerService>>,
  options: { headers?: Record<string, string> },
): Promise<WalletMetadata> {
  const abort = new AbortController();
  try {
    for await (const message of wallet.watchWalletData({}, { ...options, signal: abort.signal })) {
      const found = message.wallets.find((w) => w.isStarter) ?? message.wallets[0];
      if (!found) {
        throw new Error('No wallet');
      }
      return found;
    }
    throw new Error('The wallet stream ended with no data');
  } finally {
    abort.abort();
  }
}

/** The warning before the words of a starter show or go to the clipboard. */
function RevealSeedWarningDialog({
  starterName,
  action,
  needPassword,
  wallet,
  onLoaded,
  onCancel,
  onConfirm,
}: {
  starterName: string;
  action: Action;
  needPassword: boolean;
  wallet: WalletMetadata | null;
  onLoaded: (wallet: WalletMetadata) => void;
  onCancel: () => void;
  onConfirm: (wallet: WalletMetadata) => Promise<void>;
}) {
  const client = useClient(WalletManagerService);
  const walletPassword = useWalletPassword('starter-password');
  const [understood, setUnderstood] = useState(false);
  const [verified, setVerified] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const canReveal = understood && verified;

  const submit = async () => {
    if (!canReveal) {
      return;
    }
    setBusy(true);
    setError(null);
    try {
      let read = wallet;
      if (read === null) {
        read = await readStarterWallet(client, walletPassword.take());
        onLoaded(read);
      }
      await onConfirm(read);
    } catch (err) {
      setError(action === 'Copy' ? `Could not copy the seed phrase: ${errorText(err)}` : errorText(err));
      setBusy(false);
    }
  };

  const check = (id: string, value: boolean, set: (v: boolean) => void, label: string) => (
    <label htmlFor={id} className="flex cursor-pointer items-start gap-2 text-[13px] text-ink-2">
      <input id={id} type="checkbox" checked={value} onChange={(e) => set(e.target.checked)} className="mt-0.5 h-4 w-4 shrink-0 accent-accent" />
      {label}
    </label>
  );

  return (
    <Dialog
      title={`${action} Seed Phrase`}
      subtitle="Security Warning"
      onClose={onCancel}
      onSubmit={() => void submit()}
      closable={!busy}
      className="w-[520px]"
    >
      <div className="flex flex-col gap-2 rounded-control border border-accent bg-accent/10 p-3">
        <div className="text-[15px] font-semibold text-accent">CRITICAL SECURITY WARNING</div>
        <p className="text-[13px] text-ink-2">
          You are about to {action.toLowerCase()} the seed phrase for {starterName}. Please read and understand the following:
        </p>
      </div>
      <ul className="flex list-disc flex-col gap-2 rounded-control border border-line bg-canvas p-3 pl-7 text-[13px]">
        <li>Anyone with this seed phrase can steal ALL your funds</li>
        <li>Never share this seed phrase with anyone, ever</li>
        <li>Make sure no cameras, phones, or observers can see your screen</li>
        <li>Disable screen recording and screenshot tools</li>
        <li>Be in a secure, private location before proceeding</li>
      </ul>
      {check('starter-understood', understood, setUnderstood, 'I understand that anyone with this seed phrase can steal my funds')}
      {check('starter-verified', verified, setVerified, 'I have verified this is a secure, private environment')}
      {needPassword && walletPassword.field}
      <InlineError>{error}</InlineError>
      <div className="flex justify-end gap-2">
        <Button variant="secondary" onClick={onCancel} disabled={busy}>
          Cancel
        </Button>
        <Button type="submit" busy={busy} disabled={!canReveal}>
          {action} Seed Phrase
        </Button>
      </div>
    </Dialog>
  );
}
