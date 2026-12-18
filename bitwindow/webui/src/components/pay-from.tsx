'use client';

import { useQueryClient } from '@tanstack/react-query';
import { useId, useState } from 'react';
import { Dialog } from '@/components/dialog';
import { CaretDownIcon, CheckIcon, SearchIcon } from '@/components/icons';
import { errorText } from '@/components/l1-overview';
import { Button, cx, InlineError, Menu } from '@/components/ui';
import { useWalletPassword } from '@/components/wallet-password';
import { type CoinSelectionStrategy, WalletService } from '@/gen/wallet/v1/wallet_pb';
import type { UnspentOutput } from '@/gen/walletmanager/v1/walletmanager_pb';
import { coinPickText, strategies, strategyKey, strategyOf } from '@/lib/coin-selection';
import { useBitwindowdClient } from '@/lib/rpc';
import { utxoKey } from '@/lib/utxos';

/** The coins a send may spend and the coin selection strategy. A new strategy asks for the wallet password. */
export function PayFromDialog({
  coins,
  selected,
  strategy,
  unit,
  onSelect,
  onClose,
}: {
  coins: UnspentOutput[];
  selected: UnspentOutput[];
  strategy: CoinSelectionStrategy;
  unit: string;
  onSelect: (keys: string[]) => void;
  onClose: () => void;
}) {
  const wallet = useBitwindowdClient(WalletService);
  const queryClient = useQueryClient();
  const walletPassword = useWalletPassword(useId());
  const [picking, setPicking] = useState(false);
  const [search, setSearch] = useState('');
  const [choice, setChoice] = useState(strategy);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const chosen = strategyOf(choice);
  const changed = choice !== strategy;
  const picked = new Set(selected.map(utxoKey));
  const needle = search.trim().toLowerCase();
  const listed = coins.filter((u) => !needle || coinPickText(u, unit).toLowerCase().includes(needle));

  const toggle = (key: string) => {
    const next = picked.has(key) ? [...picked].filter((k) => k !== key) : [...picked, key];
    onSelect(next);
  };

  const save = async () => {
    const options = walletPassword.take();
    setBusy(true);
    setError(null);
    try {
      await wallet.setCoinSelectionStrategy({ strategy: choice }, options);
      await queryClient.invalidateQueries({ queryKey: strategyKey });
    } catch (err) {
      setError(errorText(err));
    } finally {
      setBusy(false);
    }
  };

  return (
    <Dialog title="Pay from" onClose={onClose} onSubmit={() => changed && void save()} closable={!busy}>
      <div className="flex flex-col gap-2">
        <div className="flex items-start gap-2 rounded-control bg-sunken py-[10px] pr-2 pl-4">
          <div
            className={cx(
              'min-w-0 flex-1 text-[14px] break-words whitespace-pre-line',
              selected.length === 0 && 'text-ink-2',
            )}
          >
            {selected.length === 0 ? 'Any UTXO' : selected.map((u) => coinPickText(u, unit, false)).join('\n')}
          </div>
          <Button
            variant="ghost"
            className="h-8 shrink-0 px-3"
            onClick={() => setPicking(!picking)}
            aria-expanded={picking}
          >
            Select UTXO(s)
          </Button>
        </div>
        {picking && (
          <div className="flex flex-col gap-1 rounded-control border border-line p-2">
            <label className="flex h-8 items-center gap-2 rounded-control bg-sunken px-[10px] text-ink-2">
              <SearchIcon size={14} />
              <input
                aria-label="Search UTXOs"
                value={search}
                onChange={(e) => setSearch(e.target.value)}
                placeholder="Search UTXOs"
                spellCheck={false}
                className="min-w-0 flex-1 bg-transparent text-[16px] text-ink outline-none sm:text-[13px]"
              />
            </label>
            <div
              role="listbox"
              aria-multiselectable="true"
              aria-label="UTXOs"
              className="flex max-h-[240px] flex-col overflow-y-auto"
            >
              {listed.map((u) => {
                const key = utxoKey(u);
                const on = picked.has(key);
                return (
                  <button
                    key={key}
                    type="button"
                    role="option"
                    aria-selected={on}
                    onClick={() => toggle(key)}
                    className="flex min-h-10 shrink-0 items-center gap-2 rounded-control px-2 py-1 text-left text-[13px] hover:bg-canvas"
                  >
                    <span
                      className={cx(
                        'flex h-5 w-5 shrink-0 items-center justify-center rounded-small border',
                        on ? 'border-accent bg-accent text-surface' : 'border-line bg-surface',
                      )}
                    >
                      {on && <CheckIcon size={12} />}
                    </span>
                    <span className="min-w-0 flex-1 font-mono break-words">{coinPickText(u, unit)}</span>
                  </button>
                );
              })}
            </div>
          </div>
        )}
      </div>
      <div className="flex flex-wrap items-center gap-x-3 gap-y-2">
        <span className="text-[13px] text-ink-2">Coin selection</span>
        <Menu
          align="left"
          items={strategies.map((s) => ({
            label: s.name,
            checked: s.value === choice,
            onSelect: () => setChoice(s.value),
          }))}
          trigger={(open) => (
            <button
              type="button"
              aria-label="Coin selection"
              onClick={open}
              className="flex h-8 items-center gap-1.5 rounded-control bg-sunken px-[10px] text-[13px] font-semibold"
            >
              {chosen.name}
              <CaretDownIcon size={12} className="text-ink-2" />
            </button>
          )}
        />
        <span className="min-w-0 flex-1 basis-40 text-[12px] text-ink-2">{chosen.description}</span>
      </div>
      {changed && (
        <>
          {walletPassword.field}
          <InlineError>{error}</InlineError>
          <Button type="submit" busy={busy} className="w-full">
            Save
          </Button>
        </>
      )}
    </Dialog>
  );
}
