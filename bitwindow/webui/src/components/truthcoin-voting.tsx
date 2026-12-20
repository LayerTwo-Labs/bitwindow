'use client';

import { useQueryClient } from '@tanstack/react-query';
import { useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { Select } from '@/components/settings-ui';
import { ConfirmDialog, ListMessage, PageHead, SentNote, StatusPill } from '@/components/truthcoin-parts';
import { Button, Card, FieldLabel, InlineError, MaxButton, TextInput } from '@/components/ui';
import { shortAddress } from '@/lib/format';
import { useNow } from '@/lib/network-queries';
import { closesInText, formatCount, parseCount, reputationText, type VotecoinHolder } from '@/lib/truthcoin';
import {
  truthcoinKey,
  usePeriod,
  useSlotStatus,
  useTruthcoin,
  useTruthcoinTip,
  useVotecoinHolders,
  useVoter,
  useVoterAddress,
} from '@/lib/truthcoin-queries';

/** The voting head: the period, your vote weight and the period turnout. And the Votecoin send. */
export function Voting() {
  const queryClient = useQueryClient();
  const holders = useVotecoinHolders();
  const address = useVoterAddress(holders.data?.[0]?.address, holders.isSuccess || holders.isError);
  const voter = useVoter(address.data);
  const slot = useSlotStatus();
  const period = usePeriod(slot.data?.currentPeriod);
  const tip = useTruthcoinTip();
  const now = useNow(60_000);
  const refresh = () => void queryClient.invalidateQueries({ queryKey: truthcoinKey() });

  if (slot.isPending || (period.isPending && slot.data !== undefined)) {
    return <ListMessage message="Voting data loads" />;
  }
  const v = voter.data ?? null;
  const p = period.data ?? null;
  const closes = p ? closesInText(p, slot.data?.isTestingMode === true, tip, now) : null;
  const error = slot.error ?? period.error ?? voter.error ?? address.error;
  return (
    <>
      <PageHead
        title="Oracle voting"
        subtitle="Votecoin holders answer the decisions of each period. Answers that match the consensus earn Votecoin."
        extra={
          p && (
            <div className="flex flex-wrap items-center gap-2 pt-1">
              <StatusPill label={`Period ${p.periodId} · ${p.status}`} tone={p.status.toLowerCase() === 'active' ? 'success' : 'neutral'} />
              {closes && <span className="text-[12px] text-ink-2">{slot.data?.isTestingMode ? `${closes} · test node` : closes}</span>}
            </div>
          )
        }
        stats={[
          {
            label: 'Your Votecoin',
            value: v ? formatCount(v.votecoin) : '0',
            caption: v && v.votecoin > 0 ? 'registered voter' : 'not a registered voter',
          },
          { label: 'Reputation', value: v ? reputationText(v.votecoin) : '0%', caption: 'your share of all vote weight' },
          {
            label: 'Answers counted',
            value: `${v?.totalVotes ?? 0}`,
            caption: `in ${v?.periodsActive ?? 0} period${v?.periodsActive === 1 ? '' : 's'}`,
          },
          {
            label: 'Period turnout',
            value: p ? `${(p.participationRate * 100).toFixed(1)}%` : '0%',
            caption: p ? `${p.activeVoters} of ${p.totalVoters} voters` : 'no period data',
          },
        ]}
        menu={[{ label: 'Refresh', onSelect: refresh }]}
      />
      <InlineError>{error ? errorText(error) : null}</InlineError>
      <div className="w-full lg:ml-auto lg:w-[360px]">
        {holders.error ? (
          <Card className="flex flex-col gap-2 p-4">
            <h2 className="text-[15px] font-semibold">Send Votecoin</h2>
            <InlineError>{errorText(holders.error)}</InlineError>
          </Card>
        ) : (
          <SendVotecoinCard holders={holders.data ?? []} />
        )}
      </div>
    </>
  );
}

/** Sends Votecoin from one wallet address to another holder. */
export function SendVotecoinCard({ holders }: { holders: VotecoinHolder[] }) {
  const client = useTruthcoin();
  const queryClient = useQueryClient();
  const [picked, setPicked] = useState<string | null>(null);
  const [dest, setDest] = useState('');
  const [amount, setAmount] = useState('');
  const [confirming, setConfirming] = useState(false);
  const [txid, setTxid] = useState<string | null>(null);
  const sender = holders.find((h) => h.address === picked) ?? holders[0];
  const sendable = sender?.votecoin ?? 0;
  const total = holders.reduce((sum, h) => sum + h.votecoin, 0);
  const units = parseCount(amount);
  const to = dest.trim();
  const canSend = to !== '' && units > 0 && units <= sendable;

  if (holders.length === 0) {
    return (
      <Card className="flex flex-col gap-2 p-4">
        <h2 className="text-[15px] font-semibold">Send Votecoin</h2>
        <p className="text-[13px] text-ink-2">This wallet holds no Votecoin.</p>
      </Card>
    );
  }
  return (
    <Card className="flex flex-col gap-3 p-4">
      <div className="flex flex-col gap-0.5">
        <h2 className="text-[15px] font-semibold">Send Votecoin</h2>
        <p className="text-[12px] text-ink-2">Sending Votecoin gives away that share of your vote weight.</p>
      </div>
      {holders.length > 1 && (
        <div className="flex flex-col gap-1">
          <span className="text-[12px] text-ink-2">From</span>
          <Select
            label="From"
            value={sender.address}
            options={holders.map((h) => ({ value: h.address, label: `${shortAddress(h.address, 8, 4)} · ${formatCount(h.votecoin)}` }))}
            onChange={setPicked}
          />
        </div>
      )}
      <div>
        <FieldLabel htmlFor="votecoin-dest">To address</FieldLabel>
        <TextInput id="votecoin-dest" placeholder="Truthcoin address" autoComplete="off" value={dest} onChange={(e) => setDest(e.target.value)} />
      </div>
      <div>
        <FieldLabel htmlFor="votecoin-amount">Amount (Votecoin)</FieldLabel>
        <TextInput
          id="votecoin-amount"
          inputMode="numeric"
          placeholder="5000"
          value={amount}
          onChange={(e) => setAmount(e.target.value)}
          trailing={<MaxButton onClick={() => setAmount(`${sendable}`)} />}
        />
      </div>
      <InlineError>{units > sendable ? `The address holds ${formatCount(sendable)} Votecoin.` : null}</InlineError>
      <Button className="w-full" disabled={!canSend} onClick={() => setConfirming(true)}>
        Send Votecoin
      </Button>
      <SentNote text="Votecoin sent." txid={txid} />
      {confirming && (
        <ConfirmDialog
          title="Send Votecoin"
          action="Send"
          rows={[
            ['Amount', `${formatCount(units)} Votecoin`],
            ['To', to],
            ...(holders.length > 1 ? [['From', shortAddress(sender.address, 8, 4)] as [string, string]] : []),
            ['Vote weight you keep', `${formatCount(total - units)} Votecoin`],
          ]}
          onClose={() => setConfirming(false)}
          run={async (options) => {
            const response = await client.transferVotecoin(
              { dest: to, votecoinUnits: BigInt(units), sender: holders.length > 1 ? sender.address : undefined },
              options,
            );
            setTxid(response.txid);
            setDest('');
            setAmount('');
            await queryClient.invalidateQueries({ queryKey: truthcoinKey() });
          }}
        />
      )}
    </Card>
  );
}
