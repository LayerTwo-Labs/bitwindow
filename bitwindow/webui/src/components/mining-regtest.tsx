'use client';

import { useEffect, useRef, useState } from 'react';
import { useMiningStore } from '@/components/mining-store';
import { Field } from '@/components/modern/field';
import { Panel, ToolPage } from '@/components/modern/page';
import { Amount, BigValue, Button, Card, Empty, FormError, Note, Row, SwitchRow } from '@/components/modern/parts';
import { groupThousands } from '@/lib/format';
import { parseInterval } from '@/lib/mining';

const intervalPauseMs = 800;

/** The Mining page on regtest, where the user is the only miner. */
export function RegtestMiningTab() {
  const { state, ready, requestBlock } = useMiningStore();
  const [autoMine, setAutoMine] = useState(false);
  const seconds = state.intervalSeconds;
  return (
    <ToolPage title="Mining" panel={autoMine ? <AutoMinePanel onClose={() => setAutoMine(false)} /> : undefined}>
      <Card title="Regtest Mining">
        <BigValue value={groupThousands(state.blocksFound)} detail="Blocks Found" />
        <Note>You are in regtest mode, so you are the only miner.</Note>
        <Row
          icon="refreshCw"
          title="Find a Block Automatically"
          subtitle={`Every ${seconds} ${seconds === 1 ? 'second' : 'seconds'}`}
          trailing={<Amount value={state.autoMine ? 'On' : 'Off'} />}
          chevron
          onClick={() => setAutoMine(!autoMine)}
        />
        {!ready && <Empty>Waiting for the enforcer</Empty>}
        <FormError error={state.error} />
        <div className="pt-2">
          <Button label="Find Next Block" loading={state.mining} onClick={ready ? requestBlock : null} />
        </div>
      </Card>
    </ToolPage>
  );
}

/** The switch and the interval of the automatic blocks. */
function AutoMinePanel({ onClose }: { onClose: () => void }) {
  const { miner, state } = useMiningStore();
  const [text, setText] = useState(`${state.intervalSeconds}`);
  const [shown, setShown] = useState(state.intervalSeconds);
  const pause = useRef<ReturnType<typeof setTimeout> | null>(null);
  const waiting = useRef<string | null>(null);

  if (state.intervalSeconds !== shown) {
    setShown(state.intervalSeconds);
    setText(`${state.intervalSeconds}`);
  }

  const apply = (value: string) => {
    if (pause.current) {
      clearTimeout(pause.current);
      pause.current = null;
    }
    waiting.current = null;
    const seconds = parseInterval(value);
    if (seconds !== null) {
      miner.setIntervalSeconds(seconds);
    }
  };

  useEffect(
    () => () => {
      if (pause.current) {
        clearTimeout(pause.current);
      }
      const seconds = waiting.current === null ? null : parseInterval(waiting.current);
      if (seconds !== null) {
        miner.setIntervalSeconds(seconds);
      }
    },
    [miner],
  );

  return (
    <Panel title="Automatic Blocks" onClose={onClose}>
      <SwitchRow
        icon="refreshCw"
        title="Find a Block Automatically"
        value={state.autoMine}
        onChange={(on) => {
          apply(text);
          if (on) {
            miner.startAutoMine();
          } else {
            miner.stopAutoMine();
          }
        }}
      />
      <div className="pt-2">
        <Field
          label="Seconds Between Two Blocks"
          placeholder="60"
          inputMode="numeric"
          value={text}
          onChange={(value) => {
            const digits = value.replace(/\D/g, '');
            setText(digits);
            waiting.current = digits;
            if (pause.current) {
              clearTimeout(pause.current);
            }
            pause.current = setTimeout(() => apply(digits), intervalPauseMs);
          }}
          onSubmit={() => {
            apply(text);
            setText(`${parseInterval(text) ?? state.intervalSeconds}`);
          }}
        />
      </div>
    </Panel>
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
