'use client';

import { useEffect, useRef, useState } from 'react';
import { MiningStat, MiningStrip, PasswordActionDialog } from '@/components/mining-parts';
import { useMiningStore } from '@/components/mining-store';
import { Button, Card, InlineError, TextInput } from '@/components/ui';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { parseInterval } from '@/lib/mining';
import { useClient } from '@/lib/rpc';

const intervalPauseMs = 800;

/** Regtest mining: the user is the only miner. */
export function RegtestMiningTab() {
  const { miner, state, ready, requestBlock } = useMiningStore();
  const wallet = useClient(WalletManagerService);
  const [interval, setIntervalText] = useState(`${state.intervalSeconds}`);
  const [asking, setAsking] = useState(false);
  const pause = useRef<ReturnType<typeof setTimeout> | null>(null);

  useEffect(
    () => () => {
      if (pause.current) {
        clearTimeout(pause.current);
      }
    },
    [],
  );

  const apply = (text: string) => {
    if (pause.current) {
      clearTimeout(pause.current);
      pause.current = null;
    }
    const seconds = parseInterval(text);
    if (seconds !== null) {
      miner.setIntervalSeconds(seconds);
    }
  };

  // Waits for typing to pause, so a half-typed "120" never runs a 1 s timer.
  const onIntervalChange = (text: string) => {
    const digits = text.replace(/\D/g, '');
    setIntervalText(digits);
    if (pause.current) {
      clearTimeout(pause.current);
    }
    pause.current = setTimeout(() => apply(digits), intervalPauseMs);
  };

  return (
    <>
      <MiningStrip
        title="Regtest"
        subtitle="You are in regtest mode, so you are the only miner."
        stats={<MiningStat label="Blocks found" value={`${state.blocksFound}`} />}
        actions={
          <Button disabled={!ready || state.mining} onClick={requestBlock}>
            {state.mining ? 'Mining' : 'Find next block'}
          </Button>
        }
      />
      <Card className="flex shrink-0 flex-col gap-2 px-4 py-3">
        <div className="flex flex-wrap items-center gap-2 text-[13px]">
          <label htmlFor="auto-mine" className="flex cursor-pointer items-center gap-2">
            <input
              id="auto-mine"
              type="checkbox"
              checked={state.autoMine}
              onChange={(e) => {
                apply(interval);
                if (e.target.checked) {
                  setAsking(true);
                } else {
                  miner.stopAutoMine();
                }
              }}
              className="h-4 w-4 shrink-0 accent-accent"
            />
            Automatically find a new block every
          </label>
          <TextInput
            aria-label="Seconds between blocks"
            inputMode="numeric"
            placeholder="60"
            value={interval}
            onChange={(e) => onIntervalChange(e.target.value)}
            onBlur={() => {
              apply(interval);
              setIntervalText(`${parseInterval(interval) ?? state.intervalSeconds}`);
            }}
            onKeyDown={(e) => {
              if (e.key === 'Enter') {
                apply(interval);
                setIntervalText(`${parseInterval(interval) ?? state.intervalSeconds}`);
              }
            }}
            className="h-8 w-[72px]"
          />
          <span>seconds</span>
        </div>
        {!ready && <p className="text-[12px] text-ink-2">Waiting for the enforcer</p>}
        <InlineError>{state.error}</InlineError>
      </Card>
      {asking && (
        <PasswordActionDialog
          id="auto-mine-password"
          title={`Automatically find a new block every ${state.intervalSeconds} seconds`}
          action="Start"
          failure="Could not start mining"
          onRun={async (options, password) => {
            await wallet.checkWalletPassword({ password }, options);
            miner.startAutoMine(options);
          }}
          onClose={() => setAsking(false)}
        />
      )}
    </>
  );
}

/** Mines one block to the wallet on regtest. */
export function NewBlockButton() {
  const { regtest, ready, state, requestBlock } = useMiningStore();
  if (!regtest) {
    return null;
  }
  return (
    <div className="flex min-w-0 shrink items-center gap-2">
      <button
        type="button"
        disabled={!ready || state.mining}
        title={state.error ?? (ready ? 'Mine one block to your wallet' : 'Waiting for the enforcer')}
        onClick={requestBlock}
        className="h-6 shrink-0 rounded-control bg-sunken px-2 text-[12px] font-semibold text-ink enabled:hover:bg-sunken/80 disabled:text-ink-2"
      >
        {state.mining ? 'Mining' : 'New Block'}
      </button>
      {state.error && <span className="hidden max-w-[240px] truncate text-negative sm:inline">{state.error}</span>}
      <span className="text-ink-2">·</span>
    </div>
  );
}
