'use client';

import { useQuery, useQueryClient } from '@tanstack/react-query';
import type { ReactNode } from 'react';
import { AllChainsCard } from '@/components/all-chains';
import { useChainHistory } from '@/components/chain-history';
import { ReceivePanel, SendPanel } from '@/components/chain-transfer';
import { errorText } from '@/components/l1-overview';
import { MaturingDepositCard } from '@/components/maturing-deposit';
import { Hero } from '@/components/modern/hero';
import { Action, ActionRow } from '@/components/modern/parts';
import { MovePanel } from '@/components/sidechain-move';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { useChainApi } from '@/lib/chain-api';
import type { ChainEntry } from '@/lib/chain-home';
import { depositEntry, maturingDeposits } from '@/lib/deposit-maturity';
import { useL1BlockSeconds, usePrice } from '@/lib/overview-queries';
import { usdValue } from '@/lib/price';
import { keys, useBinaries } from '@/lib/queries';
import { useClient } from '@/lib/rpc';
import { binaryTypeOf, chainTitle } from '@/lib/sidechains';
import { useMoney } from '@/lib/unit';
import type { WalletBalance } from '@/lib/wallet/types';
import { useDepositOutputs, useReceiveAddress, useWalletBalance, useWalletSend } from '@/lib/wallet-hooks';

/** A panel that the Hero actions open. */
export type HeroOpen = { kind: 'send' } | { kind: 'receive' } | { kind: 'move' };

/** A balance read that replaces the node balance of the chain. */
export interface HeroBalance {
  data?: WalletBalance;
  isPending: boolean;
  error: Error | null;
}

/** The balance Hero of a sidechain Home with Send, Receive and Peg, the maturing deposit cards, and the panels of these actions. */
export function useChainHero(
  name: string,
  open: { kind: string } | null,
  setOpen: (open: HeroOpen) => void,
  close: () => void,
  own: HeroBalance | undefined,
  onOpenDeposit: (entry: ChainEntry) => void,
) {
  const { ticker, coin } = useMoney();
  const binaries = useBinaries();
  const binary = binaries.data?.find((b) => b.name === name);
  const title = binary ? chainTitle(binary) : name;
  const slot = binary && binary.slot > 0 ? binary.slot : null;
  const api = useChainApi(name);
  const thunder = name === 'thunder';
  const type = binaryTypeOf(name);
  const orchestrator = useClient(OrchestratorService);
  const nodeBalance = useQuery({
    queryKey: [...keys.chain(name), 'balance'],
    queryFn: () => orchestrator.getSidechainBalance({ sidechain: type ?? undefined }),
    enabled: type !== null && !thunder && own === undefined,
  });
  const history = useChainHistory(name);
  const price = usePrice();
  const walletBalance = useWalletBalance('thunder');
  const queryClient = useQueryClient();
  const walletSend = useWalletSend('thunder');
  const walletAddress = useReceiveAddress('thunder');
  const depositOutputs = useDepositOutputs(name === 'bitnames' ? 'bitnames' : 'thunder');

  const balance = own ?? (thunder ? walletBalance : nodeBalance);
  const confirmed = balance.data?.confirmedSats ?? null;
  const pending = balance.data?.pendingSats ?? 0n;
  const maturing = own ? (own.data?.maturingSats ?? 0n) : thunder ? (walletBalance.data?.maturingSats ?? 0n) : 0n;
  const blockSeconds = useL1BlockSeconds();
  const cards = (thunder || name === 'bitnames') && depositOutputs ? maturingDeposits(depositOutputs.outputs, depositOutputs.l1Tip) : [];
  const arriving = history.entries.reduce((sum, e) => (e.arriving ? sum + e.sats : sum), 0n);
  const missing = binaries.data !== undefined && !binary;

  const addressQuery = useQuery({
    queryKey: [...keys.chain(name), 'receiveAddress'],
    queryFn: async () => (api ? api.newAddress() : null),
    enabled: !thunder && api !== null && open?.kind === 'receive',
    staleTime: Infinity,
  });
  const receive = thunder ? walletAddress : addressQuery;

  const transfer = api?.transfer;
  const onSend = thunder
    ? (to: string, amountSats: bigint) => walletSend.mutateAsync({ to, amountSats })
    : transfer
      ? async (to: string, amountSats: bigint) => {
          const txid = await transfer({ address: to, amountSats });
          await queryClient.invalidateQueries({ queryKey: keys.chain(name) });
          return txid;
        }
      : null;

  let panel: ReactNode = null;
  if (open?.kind === 'send' && api && onSend) {
    panel = <SendPanel title={title} available={confirmed} maturing={maturing} fee={api.withdrawFee} ticker={ticker} onSend={onSend} onClose={close} />;
  } else if (open?.kind === 'receive') {
    panel = (
      <ReceivePanel
        title={title}
        address={receive.data ?? null}
        error={receive.error ? errorText(receive.error) : null}
        loading={receive.isFetching}
        onNew={() => void receive.refetch()}
        onClose={close}
      />
    );
  } else if (open?.kind === 'move' && slot !== null) {
    panel = <MovePanel slot={slot} withdraw onClose={close} />;
  }

  const hero = (more: ReactNode[] = []) => (
    <Hero
      balance={confirmed === null ? null : coin(confirmed)}
      loading={balance.isPending && !balance.error}
      loadingText={`Waiting for ${title}`}
      error={balance.error ? errorText(balance.error) : null}
      usd={confirmed === null ? null : usdValue(confirmed, price.price)}
      notes={[
        ...(pending > 0n ? [`${coin(pending)} pending`] : []),
        ...(maturing > 0n && cards.length === 0 ? [`${coin(maturing)} maturing`] : []),
        ...(confirmed !== null && arriving > 0n ? [`${coin(arriving)} on the way in`] : []),
      ]}
      actions={
        <ActionRow>
          <Action icon="arrowUp" label="Send" onClick={api && onSend ? () => setOpen({ kind: 'send' }) : null} />
          <Action icon="arrowDown" label="Receive" onClick={api ? () => setOpen({ kind: 'receive' }) : null} />
          <Action icon="arrowRightLeft" label="Peg" onClick={slot !== null ? () => setOpen({ kind: 'move' }) : null} />
          {more}
        </ActionRow>
      }
      footer={
        <div className="flex flex-col gap-4">
          {cards.map((card, i) => (
            <MaturingDepositCard
              key={`${card.output.txid}:${i}`}
              amount={coin(card.output.valueSats)}
              blocks={card.blocks}
              blockSeconds={blockSeconds}
              onOpen={() => onOpenDeposit(depositEntry(history.entries, card.output))}
            />
          ))}
          <AllChainsCard />
        </div>
      }
    />
  );

  return { title, ticker, missing, history, arriving, panel, hero };
}
