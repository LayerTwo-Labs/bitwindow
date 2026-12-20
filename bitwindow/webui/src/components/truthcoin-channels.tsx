'use client';

import { useQuery, useQueryClient } from '@tanstack/react-query';
import { type ReactNode, useState } from 'react';
import { Dialog } from '@/components/dialog';
import { WarningAlert } from '@/components/explorer-parts';
import { errorText } from '@/components/l1-overview';
import { ConfirmDialog, ListMessage, PageHead, Segments, StatusPill } from '@/components/truthcoin-parts';
import { Button, Card, copyText, cx, DetailGroup, DetailLine, FieldLabel, InlineError, TextInput } from '@/components/ui';
import { shortAddress } from '@/lib/format';
import { formatChance, formatCount, type Market, type MarketSummary, parseCount } from '@/lib/truthcoin';
import {
  balanceJson,
  type ChannelBalance,
  type ChannelMessage,
  type ChannelStatus,
  channelFeeRate,
  channelOf,
  channelStatusNames,
  describeBalance,
  encodeMessage,
  messageMap,
  messageState,
  type OpenedChannel,
  type OwnChannel,
  openingRows,
  parseChannels,
  parseState,
  readMessage,
} from '@/lib/truthcoin-channels';
import { truthcoinKey, useMarketDetails, useMarkets, useTruthcoin, useWalletAddresses } from '@/lib/truthcoin-queries';

type CallOptions = { headers?: Record<string, string> };

/** A step that asks the wallet password, then runs its calls with it. */
type Confirm = { title: string; action: string; rows: [string, string][]; warning?: string | null; extra?: ReactNode; run: (options: CallOptions) => Promise<void> };

type Outbox = { text: string; hint: string; rows?: [string, string][] };

function useChannels() {
  const client = useTruthcoin();
  return useQuery({
    queryKey: truthcoinKey('channels'),
    queryFn: async () => parseChannels((await client.channelListMine({})).resultJson),
  });
}

const tone = (status: ChannelStatus): 'success' | 'neutral' | 'error' => (status === 'open' ? 'success' : status === 'ended' ? 'neutral' : 'error');

function Note({ title, children }: { title?: string; children: ReactNode }) {
  return (
    <div className="flex flex-col gap-0.5 rounded-control bg-chip px-3 py-2 text-[13px]">
      {title && <span className="font-semibold">{title}</span>}
      <span>{children}</span>
    </div>
  );
}

function Warning({ title, children }: { title?: string; children: ReactNode }) {
  return (
    <WarningAlert>
      {title && <span className="block font-semibold">{title}</span>}
      {children}
    </WarningAlert>
  );
}

function Heading({ children }: { children: ReactNode }) {
  return <h3 className="pt-1 text-[13px] font-semibold">{children}</h3>;
}

const selectClass = 'h-9 w-full min-w-0 rounded-control border border-line bg-surface px-2 text-[16px] text-ink sm:text-[13px]';

const areaClass =
  'w-full resize-none rounded-control bg-sunken px-4 py-[10px] font-mono text-[16px] break-all text-ink outline-none placeholder:text-ink-2 focus:outline-2 focus:outline-offset-1 focus:outline-accent/60 sm:text-[13px]';

async function pasteText(): Promise<string | null> {
  try {
    return (await navigator.clipboard?.readText())?.trim() ?? null;
  } catch {
    return null;
  }
}

/** Channels: trade the shares of one market with one other party, off chain. */
export function Channels() {
  const client = useTruthcoin();
  const queryClient = useQueryClient();
  const channels = useChannels();
  const addresses = useWalletAddresses();
  const markets = useMarkets();
  const list = channels.data ?? [];
  const { details } = useMarketDetails([...new Set(list.flatMap((c) => (c.marketId ? [c.marketId] : [])))]);
  const [selectedId, setSelectedId] = useState<string | null>(null);
  const [outbox, setOutbox] = useState<Outbox | null>(null);
  const [inbox, setInbox] = useState('');
  const [openings, setOpenings] = useState<Map<string, OpenedChannel>>(new Map());
  const [confirm, setConfirm] = useState<Confirm | null>(null);
  const [opening, setOpening] = useState(false);
  const [restoring, setRestoring] = useState(false);
  const [notice, setNotice] = useState<string | null>(null);
  const [actionError, setActionError] = useState<string | null>(null);

  const selected = list.find((c) => c.channelId === selectedId) ?? list[0] ?? null;
  const refresh = () => queryClient.invalidateQueries({ queryKey: truthcoinKey() });
  const addressError = addresses.error ? `Failed to read the wallet addresses: ${errorText(addresses.error)}` : null;

  const marketName = (id: string) =>
    details.get(id)?.title ?? markets.data?.find((m) => m.marketId === id)?.title ?? `Market ${shortAddress(id, 8, 4)}`;
  const marketTitle = (c: OwnChannel) => (c.marketId ? marketName(c.marketId) : `Channel ${shortAddress(c.channelId, 8, 4)}`);
  const labels = (c: OwnChannel) => {
    const outcomes = (c.marketId ? details.get(c.marketId)?.outcomes : undefined) ?? [];
    return Array.from({ length: c.mine?.shares.length ?? 0 }, (_, i) => outcomes[i]?.label ?? `Outcome ${i + 1}`);
  };
  const describe = (c: OwnChannel, b: ChannelBalance) => describeBalance(b, labels(c));
  const send = (message: ChannelMessage, hint: string, rows?: [string, string][]) => setOutbox({ text: encodeMessage(message), hint, rows });

  const read = readMessage(inbox, {
    channels: list,
    addresses: addresses.data ?? [],
    addressesKnown: addresses.data !== undefined,
    openings,
    labels,
    marketTitle,
    marketName,
    marketLabels: (id) => (details.get(id)?.outcomes ?? []).map((o) => o.label),
  });

  const openCount = list.filter((c) => c.status === 'open').length;
  const closingCount = list.filter((c) => c.status === 'closing').length;
  const mySats = list.filter((c) => c.status === 'open' || c.status === 'closing').reduce((sum, c) => sum + (c.mine?.sats ?? 0), 0);

  const ask = (step: Confirm) => {
    setActionError(null);
    setNotice(null);
    setConfirm({
      ...step,
      run: async (options) => {
        await step.run(options);
        await refresh();
      },
    });
  };

  const acceptMessage = () => {
    if (!read || 'error' in read) {
      return;
    }
    const { message, review } = read;
    ask({
      title: review.title,
      action: review.action,
      rows: review.rows,
      warning: review.warning,
      run: async (options) => {
        let done: string | null = null;
        switch (message.kind) {
          case 'open': {
            const proof = await client.channelSignActor(
              {
                transactionJson: JSON.stringify(messageMap(message, 'transaction')),
                party: String(message.body.party),
                balanceJson: JSON.stringify(messageMap(message, 'balance')),
              },
              options,
            );
            send(
              { kind: 'openSigned', channelId: message.channelId, body: { authorization: JSON.parse(proof.proofJson) } },
              'Opening signed. Send it back so they can open the channel.',
            );
            break;
          }
          case 'openSigned':
            await client.channelSendOpen({ channelId: message.channelId, proofJson: JSON.stringify(message.body.authorization) }, options);
            setOpenings((all) => {
              const next = new Map(all);
              next.delete(message.channelId);
              return next;
            });
            done = 'Channel opening sent';
            break;
          case 'propose': {
            const channel = channelOf(message, list);
            await client.channelStore({ signedStateJson: JSON.stringify(messageMap(message, 'update')) }, options);
            const update = await client.channelSign(
              { stateJson: JSON.stringify(messageState(message, 'update').raw), signer: channel.party },
              options,
            );
            const lockIn = await client.channelSign(
              { stateJson: JSON.stringify(messageState(message, 'lock_in', false).raw), signer: channel.party },
              options,
            );
            send(
              {
                kind: 'accept',
                channelId: message.channelId,
                body: { update: JSON.parse(update.signedJson), lock_in: JSON.parse(lockIn.signedJson) },
              },
              'Trade accepted. Send this back, then paste their last message.',
            );
            break;
          }
          case 'accept': {
            const channel = channelOf(message, list);
            await client.channelStore({ signedStateJson: JSON.stringify(messageMap(message, 'update')) }, options);
            await client.channelStore({ signedStateJson: JSON.stringify(messageMap(message, 'lock_in')) }, options);
            const lockIn = await client.channelSign(
              { stateJson: JSON.stringify(messageState(message, 'lock_in').raw), signer: channel.party },
              options,
            );
            send(
              { kind: 'finish', channelId: message.channelId, body: { lock_in: JSON.parse(lockIn.signedJson) } },
              'Trade done on your side. Send this last message to finish it for them.',
            );
            break;
          }
          case 'finish':
            await client.channelStore({ signedStateJson: JSON.stringify(messageMap(message, 'lock_in')) }, options);
            done = 'Trade final';
            break;
          case 'close': {
            const channel = channelOf(message, list);
            await client.channelClose(
              { channelId: message.channelId, closer: channel.party, stateJson: JSON.stringify(messageMap(message, 'state')) },
              options,
            );
            done = 'Channel closed';
            break;
          }
        }
        setInbox('');
        setNotice(done);
      },
    });
  };

  const backUp = () =>
    ask({
      title: 'Back up records',
      action: 'Copy',
      rows: [],
      extra: <p className="text-[13px] text-ink-2">The wallet copies every channel record as text. Keep it somewhere safe.</p>,
      run: async (options) => {
        const { recordsJson } = await client.channelExport({}, options);
        await copyText(recordsJson);
        const count = Array.isArray(JSON.parse(recordsJson)) ? JSON.parse(recordsJson).length : 0;
        setNotice(`Copied ${count} channel records. Keep them somewhere safe.`);
      },
    });

  const forget = (c: OwnChannel) =>
    ask({
      title: 'Forget this opening',
      action: 'Forget',
      rows: [['Market', marketTitle(c)]],
      run: async (options) => {
        await client.channelForget({ channelId: c.channelId }, options);
      },
    });

  const closeTogether = (c: OwnChannel) =>
    ask({
      title: 'Close together',
      action: 'Sign',
      rows: [
        ['You get', c.mine ? describe(c, c.mine) : '-'],
        ['They get', c.theirs ? describe(c, c.theirs) : '-'],
      ],
      run: async (options) => {
        const close = await client.channelSign({ stateJson: JSON.stringify(c.closeState), signer: c.party }, options);
        send(
          { kind: 'close', channelId: c.channelId, body: { state: JSON.parse(close.signedJson) } },
          'Signed close ready. The channel pays out when they accept it.',
        );
      },
    });

  const closeAlone = (c: OwnChannel) => {
    const state = c.postable;
    if (state === null && c.stateNumber > 1) {
      setActionError('The wallet holds no state the other party signed. Ask them to close together.');
      return;
    }
    ask({
      title: 'Close alone',
      action: 'Close',
      rows: [
        ['You get', c.postableBalances.length === 2 ? describe(c, c.postableBalances[c.myIndex]) : '-'],
        ['They get', c.postableBalances.length === 2 ? describe(c, c.postableBalances[1 - c.myIndex]) : '-'],
        ['Pays out after', `${c.window + 6} blocks`],
      ],
      run: async (options) => {
        await client.channelClose({ channelId: c.channelId, closer: c.party, stateJson: state ? JSON.stringify(state) : undefined }, options);
        setNotice('Close posted');
      },
    });
  };

  const acceptPost = (c: OwnChannel) => {
    const number = c.pendingNumber;
    if (c.pendingBalances.length !== 2 || number === null) {
      setActionError('The node reports no posted state.');
      return;
    }
    ask({
      title: 'Accept their close',
      action: 'Accept',
      rows: [
        ['You get', describe(c, c.pendingBalances[c.myIndex])],
        ['They get', describe(c, c.pendingBalances[1 - c.myIndex])],
        ['Posted state', `${number}`],
        ['Your last state', `${c.stateNumber}`],
      ],
      warning:
        number < c.stateNumber ? 'They posted an old state. Do not accept it. The node answers with your later state while it runs.' : null,
      run: async (options) => {
        await client.channelClose({ channelId: c.channelId, closer: c.party, accept: true }, options);
        setNotice('Channel paid out');
      },
    });
  };

  const propose = (c: OwnChannel, trade: Trade) => {
    const other = c.otherParty;
    if (!other) {
      return;
    }
    const outcome = labels(c)[trade.outcomeIndex] ?? 'shares';
    ask({
      title: 'Propose trade',
      action: 'Propose',
      rows: [
        ['Trade', `${trade.buying ? 'Buy' : 'Sell'} ${formatCount(trade.shares)} ${outcome}`],
        [trade.buying ? 'You pay' : 'You receive', `${formatCount(trade.sats)} sats`],
        ['Price', formatChance(trade.sats / trade.shares)],
        ['Fee', `${formatCount(c.stepFeeSats * 2)} sats, paid by ${trade.feeOnMe ? 'you' : 'them'}`],
      ],
      warning: trade.sats > trade.shares ? 'This pays more than the shares can ever be worth.' : null,
      run: async (options) => {
        const proposal = JSON.parse(
          (
            await client.channelPropose(
              {
                channelId: c.channelId,
                party: c.party,
                tradeJson: JSON.stringify({
                  outcome_index: trade.outcomeIndex,
                  shares: trade.buying ? trade.shares : -trade.shares,
                  sats: trade.buying ? trade.sats : -trade.sats,
                  fee_payer: trade.feeOnMe ? c.party : other,
                }),
              },
              options,
            )
          ).resultJson,
        );
        const update = parseState(proposal.update);
        const signed = await client.channelSign({ stateJson: JSON.stringify(update.raw), signer: c.party }, options);
        send(
          { kind: 'propose', channelId: c.channelId, body: { update: JSON.parse(signed.signedJson), lock_in: proposal.lock_in } },
          'Trade offer ready. Send it, then paste their answer below.',
          [
            ['You then hold', describe(c, update.balances[c.myIndex])],
            ['They then hold', describe(c, update.balances[1 - c.myIndex])],
          ],
        );
        trade.reset();
      },
    });
  };

  const head = (
    <PageHead
      title="Channels"
      subtitle="Trade the shares of one market with one other party. Only the open and the close go on chain."
      extra={
        <div className="pt-1">
          <Button className="h-8 px-3 text-[13px]" onClick={() => setOpening(true)}>
            Open channel
          </Button>
        </div>
      }
      stats={[
        { label: 'Open', value: `${openCount}`, caption: 'channels' },
        { label: 'Your side', value: `${formatCount(mySats)} sats`, caption: 'sats you hold in channels' },
        { label: 'Closing', value: `${closingCount}`, caption: 'wait out their window' },
      ]}
      menu={[
        { label: 'Refresh', onSelect: () => void refresh() },
        { label: 'Back up records', onSelect: backUp },
        { label: 'Restore records', onSelect: () => setRestoring(true) },
      ]}
    />
  );

  let body: ReactNode;
  if (channels.error) {
    body = (
      <Card className="flex flex-col gap-3 p-4">
        <InlineError>{`Failed to load the channels: ${errorText(channels.error)}`}</InlineError>
        <Button variant="secondary" className="self-start" onClick={() => void channels.refetch()}>
          Try again
        </Button>
      </Card>
    );
  } else if (list.length === 0) {
    body = (
      <Card className="flex flex-col">
        {channels.isPending ? (
          <ListMessage message="Channels load" />
        ) : (
          <div className="flex flex-col items-center gap-3 py-8 text-center">
            <p className="text-[15px]">No channel yet</p>
            <p className="text-[13px] text-ink-2">Open one with a trading partner, or paste the message they sent you.</p>
            <Button onClick={() => setOpening(true)}>Open channel</Button>
          </div>
        )}
      </Card>
    );
  } else {
    body = (
      <>
        <Warning title="Keep the app running and back up after each trade">
          Nothing answers a stale close while the node is stopped, and the seed phrase does not hold channel records.
        </Warning>
        {list.map((c) => (
          <ChannelCard
            key={c.channelId}
            channel={c}
            title={marketTitle(c)}
            selected={c.channelId === selected?.channelId}
            describe={(b) => describe(c, b)}
            onSelect={() => {
              setSelectedId(c.channelId);
              setActionError(null);
            }}
          />
        ))}
      </>
    );
  }

  return (
    <div className="flex flex-col gap-3 lg:flex-row lg:items-start">
      <div className="flex min-w-0 flex-1 flex-col gap-3">
        {head}
        {body}
      </div>
      <div className="flex w-full flex-col gap-3 lg:w-[400px] lg:shrink-0">
        <Card className="flex flex-col gap-3 p-4">
          <div className="flex flex-col gap-0.5">
            <h2 className="text-[15px] font-semibold">Messages</h2>
            <p className="text-[12px] text-ink-2">The two of you pass each step as text, over any chat you trust.</p>
          </div>
          {outbox && (
            <div className="flex flex-col gap-2 rounded-control p-3" style={{ background: 'color-mix(in srgb, var(--color-positive) 10%, transparent)' }}>
              <span className="text-[13px] font-semibold">{outbox.hint}</span>
              <span className="line-clamp-2 font-mono text-[12px] break-all text-ink-2">{outbox.text}</span>
              {outbox.rows && (
                <DetailGroup>
                  {outbox.rows.map(([label, value]) => (
                    <DetailLine key={label} label={label} value={value} />
                  ))}
                </DetailGroup>
              )}
              <div className="flex gap-2">
                <Button className="h-8 px-3 text-[13px]" onClick={() => void copyText(outbox.text).then(() => setNotice('Message copied'))}>
                  Copy message
                </Button>
                <Button variant="secondary" className="h-8 px-3 text-[13px]" onClick={() => setOutbox(null)}>
                  Done
                </Button>
              </div>
            </div>
          )}
          <div className="flex flex-col gap-2">
            <textarea
              aria-label="Message from the other party"
              rows={3}
              placeholder="Paste a message from the other party"
              autoComplete="off"
              spellCheck={false}
              value={inbox}
              onChange={(e) => setInbox(e.target.value)}
              className={areaClass}
            />
            <Button
              variant="secondary"
              className="h-8 self-start px-3 text-[13px]"
              onClick={() => void pasteText().then((text) => text !== null && setInbox(text))}
            >
              Paste
            </Button>
          </div>
          <InlineError>{addressError}</InlineError>
          <InlineError>{read && 'error' in read ? read.error : null}</InlineError>
          {read && 'review' in read && (
            <>
              <span className="text-[13px] font-semibold">{read.review.title}</span>
              <DetailGroup>
                {read.review.rows.map(([label, value]) => (
                  <DetailLine key={label} label={label} value={value} />
                ))}
              </DetailGroup>
              {read.review.warning && <Warning>{read.review.warning}</Warning>}
              <Button className="w-full" onClick={acceptMessage}>
                {read.review.action}
              </Button>
            </>
          )}
          {notice && (
            <div role="status" className="text-[13px] text-ink-2">
              {notice}
            </div>
          )}
        </Card>
        {selected && (
          <ChannelPanel
            key={selected.channelId}
            channel={selected}
            title={marketTitle(selected)}
            labels={labels(selected)}
            describe={(b) => describe(selected, b)}
            error={actionError}
            onForget={() => forget(selected)}
            onAcceptPost={() => acceptPost(selected)}
            onPropose={(trade) => propose(selected, trade)}
            onCloseTogether={() => closeTogether(selected)}
            onCloseAlone={() => closeAlone(selected)}
          />
        )}
      </div>
      {confirm && (
        <ConfirmDialog title={confirm.title} action={confirm.action} rows={confirm.rows} run={confirm.run} onClose={() => setConfirm(null)}>
          {confirm.extra}
          {confirm.warning && <Warning>{confirm.warning}</Warning>}
        </ConfirmDialog>
      )}
      {opening && (
        <OpenChannelDialog
          addresses={addresses.data ?? []}
          addressError={addressError}
          markets={(markets.data ?? []).filter((m) => m.state === 'trading')}
          onClose={() => setOpening(false)}
          onOpened={(opened) => {
            if (opened) {
              setOpenings((all) => new Map(all).set(opened.message.channelId, opened));
              send(opened.message, 'The other party puts shares in. Send this for their signature.');
            } else {
              setNotice('Channel opening sent');
            }
          }}
        />
      )}
      {restoring && <RestoreDialog onClose={() => setRestoring(false)} onRestored={(n) => setNotice(`Restored ${n} channel records`)} />}
    </div>
  );
}

function ChannelCard({
  channel,
  title,
  selected,
  describe,
  onSelect,
}: {
  channel: OwnChannel;
  title: string;
  selected: boolean;
  describe: (b: ChannelBalance) => string;
  onSelect: () => void;
}) {
  const other = channel.otherParty;
  return (
    <button
      type="button"
      aria-pressed={selected}
      onClick={onSelect}
      className={cx('flex flex-col gap-2.5 rounded-card border bg-surface p-4 text-left', selected ? 'border-accent' : 'border-line')}
    >
      <div className="flex w-full items-start gap-3">
        <div className="flex min-w-0 flex-1 flex-col gap-1">
          <span className="truncate text-[15px] font-semibold">{title}</span>
          <span className="text-[12px] text-ink-2">
            {other === null ? `channel ${shortAddress(channel.channelId, 8, 4)}` : `with ${shortAddress(other, 8, 4)}`}
          </span>
        </div>
        <StatusPill label={channelStatusNames[channel.status]} tone={tone(channel.status)} />
      </div>
      {channel.mine && channel.theirs && (
        <div className="grid w-full grid-cols-2 gap-3">
          <Side label="You" text={describe(channel.mine)} />
          <Side label="Them" text={describe(channel.theirs)} />
        </div>
      )}
    </button>
  );
}

function Side({ label, text }: { label: string; text: string }) {
  return (
    <div className="flex min-w-0 flex-col gap-0.5">
      <span className="text-[12px] text-ink-2">{label}</span>
      <span className="text-[13px]">{text}</span>
    </div>
  );
}

type Trade = { buying: boolean; outcomeIndex: number; shares: number; sats: number; feeOnMe: boolean; reset: () => void };

function ChannelPanel({
  channel,
  title,
  labels,
  describe,
  error,
  onForget,
  onAcceptPost,
  onPropose,
  onCloseTogether,
  onCloseAlone,
}: {
  channel: OwnChannel;
  title: string;
  labels: string[];
  describe: (b: ChannelBalance) => string;
  error: string | null;
  onForget: () => void;
  onAcceptPost: () => void;
  onPropose: (trade: Trade) => void;
  onCloseTogether: () => void;
  onCloseAlone: () => void;
}) {
  const other = channel.otherParty;
  const status = channel.status;
  return (
    <Card className="flex flex-col gap-3 p-4">
      <div className="flex flex-col gap-0.5">
        <h2 className="text-[15px] font-semibold">{title}</h2>
        {other && <p className="text-[12px] text-ink-2">{`Channel with ${shortAddress(other, 8, 4)}`}</p>}
      </div>
      <InlineError>{error}</InlineError>
      <DetailGroup>
        <DetailLine label="Status" value={channelStatusNames[status]} />
        {channel.mine && <DetailLine label="You hold" value={describe(channel.mine)} />}
        {channel.theirs && <DetailLine label="They hold" value={describe(channel.theirs)} />}
        {channel.marketId !== null && status !== 'opening' && status !== 'unconfirmed' && (
          <>
            <DetailLine label="Trades so far" value={`${Math.floor((channel.stateNumber - 1) / 2)}`} />
            <DetailLine
              label="Reserve each"
              value={`${formatCount(channel.reserveSats)} sats`}
              title="The least each party keeps. A party that cheats loses everything above it."
            />
            <DetailLine label="Fee per trade" value={`${formatCount(channel.stepFeeSats * 2)} sats`} />
            <DetailLine
              label="Close window"
              value={`${channel.window} blocks`}
              title="How long a close by one party waits, so the other can answer it."
            />
          </>
        )}
      </DetailGroup>
      {status === 'opening' && (
        <>
          <Note>The other party puts shares in, so they sign the opening. Send them the message.</Note>
          <Button variant="secondary" className="w-full" onClick={onForget}>
            Forget this opening
          </Button>
        </>
      )}
      {status === 'unconfirmed' && <Note>The opening waits for its block.</Note>}
      {channel.restored && (
        <Note title="Restored record">
          This wallet no longer knows what it signed, so it cannot trade here. Ask the other party for a signed close, or accept their close.
        </Note>
      )}
      {channel.hasEvidence && (
        <Warning title="The other party broke the rules">The wallet holds the proof. The node claims the channel by itself while it runs.</Warning>
      )}
      {status === 'closing' && (
        <>
          <Note title={channel.postedByMe ? 'You closed alone' : 'The other party closed alone'}>
            {channel.windowEnd === null
              ? 'The close waits out its window.'
              : `It pays out from block ${channel.windowEnd}. Keep the app running until then.`}
          </Note>
          {!channel.postedByMe && !channel.hasEvidence && (
            <Button className="w-full" onClick={onAcceptPost}>
              Accept and pay out now
            </Button>
          )}
        </>
      )}
      {channel.canSign && (
        <>
          <TradeForm channel={channel} labels={labels} onPropose={onPropose} />
          <Heading>Close</Heading>
          <Button variant="secondary" className="w-full" onClick={onCloseTogether}>
            Close together
          </Button>
          <Button variant="secondary" className="w-full" onClick={onCloseAlone}>
            Close alone
          </Button>
          <p className="text-[12px] text-ink-2">{`Together pays out at once: you sign, they put it on chain. Alone waits ${channel.window} blocks.`}</p>
        </>
      )}
    </Card>
  );
}

function TradeForm({ channel, labels, onPropose }: { channel: OwnChannel; labels: string[]; onPropose: (trade: Trade) => void }) {
  const [buying, setBuying] = useState(true);
  const [outcomeIndex, setOutcomeIndex] = useState(0);
  const [feeOnMe, setFeeOnMe] = useState(true);
  const [sharesText, setSharesText] = useState('');
  const [satsText, setSatsText] = useState('');
  const shares = parseCount(sharesText);
  const sats = parseCount(satsText);
  const canPropose = shares > 0 && /^\d+$/.test(satsText.trim());
  const index = outcomeIndex < labels.length ? outcomeIndex : 0;
  return (
    <>
      <Heading>Trade</Heading>
      <Segments
        label="Trade side"
        expand
        value={buying ? 'buy' : 'sell'}
        onChange={(v) => setBuying(v === 'buy')}
        items={[
          { value: 'buy', label: 'Buy shares' },
          { value: 'sell', label: 'Sell shares' },
        ]}
      />
      <select aria-label="Outcome" value={index} onChange={(e) => setOutcomeIndex(Number(e.target.value))} className={selectClass}>
        {labels.map((label, i) => (
          <option key={label} value={i}>
            {label}
          </option>
        ))}
      </select>
      <div className="grid grid-cols-2 gap-2">
        <div>
          <FieldLabel htmlFor={`shares-${channel.channelId}`}>Shares</FieldLabel>
          <TextInput id={`shares-${channel.channelId}`} inputMode="numeric" placeholder="100" value={sharesText} onChange={(e) => setSharesText(e.target.value)} />
        </div>
        <div>
          <FieldLabel htmlFor={`sats-${channel.channelId}`}>{buying ? 'You pay (sats)' : 'You receive (sats)'}</FieldLabel>
          <TextInput id={`sats-${channel.channelId}`} inputMode="numeric" placeholder="62" value={satsText} onChange={(e) => setSatsText(e.target.value)} />
        </div>
      </div>
      <Segments
        label="Fee payer"
        expand
        value={feeOnMe ? 'me' : 'them'}
        onChange={(v) => setFeeOnMe(v === 'me')}
        items={[
          { value: 'me', label: 'I pay the fee' },
          { value: 'them', label: 'They pay the fee' },
        ]}
      />
      {canPropose && <p className="text-[12px] text-ink-2">{`A share pays 1 sat if it wins. You price it at ${formatChance(sats / shares)}.`}</p>}
      {canPropose && sats > shares && <Warning>This pays more than the shares can ever be worth.</Warning>}
      <Button
        className="w-full"
        disabled={!canPropose}
        onClick={() =>
          onPropose({
            buying,
            outcomeIndex: index,
            shares,
            sats,
            feeOnMe,
            reset: () => {
              setSharesText('');
              setSatsText('');
            },
          })
        }
      >
        Propose trade
      </Button>
    </>
  );
}

function Amounts({
  id,
  sats,
  onSats,
  shares,
  onShares,
  labels,
}: {
  id: string;
  sats: string;
  onSats: (text: string) => void;
  shares: string[];
  onShares: (index: number, text: string) => void;
  labels: string[];
}) {
  return (
    <div className="flex flex-col gap-2">
      <div>
        <FieldLabel htmlFor={`${id}-sats`}>Sats</FieldLabel>
        <TextInput id={`${id}-sats`} inputMode="numeric" placeholder="0" value={sats} onChange={(e) => onSats(e.target.value)} />
      </div>
      {labels.length === 0 ? (
        <p className="text-[12px] text-ink-2">Pick a market to add shares.</p>
      ) : (
        <div className="flex flex-wrap gap-2">
          {labels.map((label, i) => (
            <div key={label} className="w-[150px]">
              <FieldLabel htmlFor={`${id}-shares-${i}`}>{`${label} shares`}</FieldLabel>
              <TextInput
                id={`${id}-shares-${i}`}
                inputMode="numeric"
                placeholder="0"
                value={shares[i] ?? ''}
                onChange={(e) => onShares(i, e.target.value)}
              />
            </div>
          ))}
        </div>
      )}
    </div>
  );
}

/** Builds the opening of a channel, paid by this wallet. */
function OpenChannelDialog({
  addresses,
  addressError,
  markets,
  onClose,
  onOpened,
}: {
  addresses: string[];
  addressError: string | null;
  markets: MarketSummary[];
  onClose: () => void;
  onOpened: (opened: OpenedChannel | null) => void;
}) {
  const client = useTruthcoin();
  const queryClient = useQueryClient();
  const [marketId, setMarketId] = useState('');
  const [party, setParty] = useState<string | null>(null);
  const [other, setOther] = useState('');
  const [mySats, setMySats] = useState('');
  const [theirSats, setTheirSats] = useState('');
  const [myShares, setMyShares] = useState<string[]>([]);
  const [theirShares, setTheirShares] = useState<string[]>([]);
  const [theyAdd, setTheyAdd] = useState(false);
  const [window, setWindow] = useState(144);
  const [confirming, setConfirming] = useState(false);
  const { details } = useMarketDetails(marketId ? [marketId] : []);
  const market: Market | undefined = details.get(marketId);
  const labels = (market?.outcomes ?? []).map((o) => o.label);
  const from = party !== null && addresses.includes(party) ? party : (addresses[0] ?? null);
  const to = other.trim();
  const shareCounts = (texts: string[]) => labels.map((_, i) => parseCount(texts[i] ?? ''));
  const mine: ChannelBalance = { sats: parseCount(mySats), shares: shareCounts(myShares) };
  const theirs: ChannelBalance = {
    sats: theyAdd ? parseCount(theirSats) : 0,
    shares: theyAdd ? shareCounts(theirShares) : labels.map(() => 0),
  };
  const funded = parseCount(mySats) + parseCount(theirSats) > 0 || [...shareCounts(myShares), ...shareCounts(theirShares)].some((n) => n > 0);
  const valid = marketId !== '' && from !== null && to !== '' && labels.length > 0 && funded;
  const setAt = (set: (f: (all: string[]) => string[]) => void) => (index: number, text: string) =>
    set((all) => {
      const next = [...all];
      next[index] = text;
      return next;
    });

  if (confirming && from !== null) {
    return (
      <ConfirmDialog
        title="Open channel"
        action="Open"
        rows={[
          ['Market', market?.title ?? shortAddress(marketId, 8, 4)],
          ['Other party', shortAddress(to, 8, 4)],
          ['Close window', `${window} blocks`],
          ...openingRows([mine, theirs], labels),
        ]}
        onClose={() => setConfirming(false)}
        run={async (options) => {
          const response = JSON.parse(
            (
              await client.channelOpen(
                {
                  marketId,
                  parties: [from, to],
                  openingJson: JSON.stringify([balanceJson(mine), balanceJson(theirs)]),
                  window,
                  feeRate: BigInt(channelFeeRate),
                },
                options,
              )
            ).resultJson,
          );
          const id = String(response.channel_id);
          onOpened(
            response.txid
              ? null
              : {
                  message: { kind: 'open', channelId: id, body: { transaction: response.transaction, party: to, balance: balanceJson(theirs) } },
                  marketId,
                  opening: [mine, theirs],
                },
          );
          await queryClient.invalidateQueries({ queryKey: truthcoinKey() });
          onClose();
        }}
      />
    );
  }

  return (
    <Dialog
      title="Open channel"
      subtitle="This wallet pays the sats and the miner fee. Each side gets its part back at the close."
      onClose={onClose}
      onSubmit={() => valid && setConfirming(true)}
      className="w-[520px]"
    >
      <div className="flex max-h-[60vh] flex-col gap-3 overflow-y-auto">
        <InlineError>{addressError}</InlineError>
        <div>
          <FieldLabel htmlFor="channel-market">Market</FieldLabel>
          <select
            id="channel-market"
            value={marketId}
            onChange={(e) => {
              setMarketId(e.target.value);
              setMyShares([]);
              setTheirShares([]);
            }}
            className={selectClass}
          >
            <option value="">Pick a live market</option>
            {markets.map((m) => (
              <option key={m.marketId} value={m.marketId}>
                {m.title}
              </option>
            ))}
          </select>
        </div>
        {addresses.length > 1 && (
          <div>
            <FieldLabel htmlFor="channel-party">Your address</FieldLabel>
            <select id="channel-party" value={from ?? ''} onChange={(e) => setParty(e.target.value)} className={cx(selectClass, 'font-mono')}>
              {addresses.map((a) => (
                <option key={a} value={a}>
                  {a}
                </option>
              ))}
            </select>
          </div>
        )}
        <div>
          <FieldLabel htmlFor="channel-other">Other party</FieldLabel>
          <TextInput
            id="channel-other"
            placeholder="Their Truthcoin address"
            className="font-mono"
            value={other}
            onChange={(e) => setOther(e.target.value)}
            trailing={
              <button
                type="button"
                className="text-[12px] font-semibold hover:text-accent"
                onClick={() => void pasteText().then((text) => text !== null && setOther(text))}
              >
                PASTE
              </button>
            }
          />
        </div>
        <Heading>You put in</Heading>
        <Amounts id="channel-mine" sats={mySats} onSats={setMySats} shares={myShares} onShares={setAt(setMyShares)} labels={labels} />
        <Segments
          label="Funding"
          expand
          value={theyAdd ? 'both' : 'me'}
          onChange={(v) => setTheyAdd(v === 'both')}
          items={[
            { value: 'me', label: 'Only I fund it' },
            { value: 'both', label: 'They start with funds too' },
          ]}
        />
        {theyAdd && (
          <>
            <Heading>They start with</Heading>
            <Amounts id="channel-theirs" sats={theirSats} onSats={setTheirSats} shares={theirShares} onShares={setAt(setTheirShares)} labels={labels} />
            <p className="text-[12px] text-ink-2">Their sats come from this wallet. Their shares come from them, so they sign first.</p>
          </>
        )}
        <span className="text-[12px] text-ink-2">Wait after a close by one party</span>
        <Segments
          label="Close window"
          expand
          value={window}
          onChange={setWindow}
          items={[
            { value: 36, label: '36 blocks' },
            { value: 144, label: '144 blocks' },
            { value: 1008, label: '1,008 blocks' },
          ]}
        />
        <p className="text-[12px] text-ink-2">Keep the app running during that wait, so it can answer a stale close.</p>
      </div>
      <div className="flex justify-end gap-2">
        <Button variant="secondary" onClick={onClose}>
          Cancel
        </Button>
        <Button type="submit" disabled={!valid}>
          Open channel
        </Button>
      </div>
    </Dialog>
  );
}

/** Restores channel records from a pasted backup. */
function RestoreDialog({ onClose, onRestored }: { onClose: () => void; onRestored: (count: number) => void }) {
  const client = useTruthcoin();
  const queryClient = useQueryClient();
  const [text, setText] = useState('');
  return (
    <ConfirmDialog
      title="Restore records"
      action="Restore"
      rows={[]}
      onClose={onClose}
      run={async (options) => {
        let records: unknown;
        try {
          records = JSON.parse(text);
        } catch {
          records = null;
        }
        if (!Array.isArray(records)) {
          throw new Error('Copy the backup text first, then restore.');
        }
        const { imported } = await client.channelImport({ recordsJson: JSON.stringify(records) }, options);
        onRestored(Number(imported));
        await queryClient.invalidateQueries({ queryKey: truthcoinKey() });
      }}
    >
      <textarea
        aria-label="Channel backup"
        rows={4}
        placeholder="Paste the backup text"
        autoComplete="off"
        spellCheck={false}
        value={text}
        onChange={(e) => setText(e.target.value)}
        className={areaClass}
      />
    </ConfirmDialog>
  );
}
