'use client';

import { useQuery, useQueryClient } from '@tanstack/react-query';
import { type ReactNode, useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { copyIcon, copyLabel, useCopy } from '@/components/modern/copy';
import { Field, FieldPair, Fields, Select } from '@/components/modern/field';
import { ListCard, MenuButton, Panel, ToolPage } from '@/components/modern/page';
import {
  BigValue,
  Button,
  Card,
  CardError,
  Empty,
  FormError,
  GroupTitle,
  IconCircle,
  Link,
  Note,
  PillTabs,
  RoundButton,
  Row,
  SwitchRow,
  ValueRow,
} from '@/components/modern/parts';
import { GreyText, MessageCard, noValue, plural, TradeConfirm } from '@/components/modern/trade';
import { CoinAmount } from '@/components/modern/unit';
import { useTruthcoinOpen } from '@/components/truthcoin-parts';
import { copyText, cx } from '@/components/ui';
import { shortAddress } from '@/lib/format';
import { usePhone } from '@/lib/phone';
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
import { useMoney } from '@/lib/unit';

const channelsHelp = 'Trade the shares of one market with one other party. Only the open and the close go on chain.';
const messagesHelp = 'The two of you pass each step as text, over any chat you trust.';
const backUpTitle = 'Keep the App Running and Back Up After Each Trade';
const backUpText = 'Nothing answers a stale close while the node is stopped, and the seed phrase does not hold channel records.';
const openingText = 'The other party puts shares in, so they sign the opening. Send them the message.';
const restoredText =
  'This wallet no longer knows what it signed, so it cannot trade here. Ask the other party for a signed close, or accept their close.';
const evidenceTitle = 'The Other Party Broke the Rules';
const evidenceText = 'The wallet holds the proof. The node claims the channel by itself while it runs.';
const reserveHelp = 'The least each party keeps. A party that cheats loses everything above it.';
const windowHelp = 'How long a close by one party waits, so the other can answer it.';
const overpricedText = 'This pays more than the shares can ever be worth.';
const openChannelHelp = 'This wallet pays the sats and the miner fee. Each side gets its part back at the close.';
const theirFundsHelp = 'Their sats come from this wallet. Their shares come from them, so they sign first.';
const closeWindowHelp = 'Keep the app running during that wait, so it can answer a stale close.';

const closingTitle = (c: OwnChannel) => (c.postedByMe ? 'You Closed Alone' : 'The Other Party Closed Alone');
const closingText = (c: OwnChannel) =>
  c.windowEnd === null ? 'The close waits out its window.' : `It pays out from block ${c.windowEnd}. Keep the app running until then.`;

const short = (address: string) => shortAddress(address, 8, 4);
const digits = (text: string) => text.replace(/\D/g, '');
const waits = (status: ChannelStatus) => status === 'opening' || status === 'unconfirmed' || status === 'closing';

/** True while the page has room for a panel beside the list. */
const roomForPanel = () => window.matchMedia('(min-width: 1100px)').matches;

/** A step that asks to confirm, then runs its calls. back is the panel before it, after the panel once it ran. */
type Step = {
  title: string;
  action: string;
  rows: [string, string][];
  note?: string | null;
  warning?: string | null;
  run: () => Promise<void>;
  back: View;
  after: View;
};

/** The open panel of the page. */
type View =
  | { kind: 'channel'; id: string }
  | { kind: 'trade'; id: string }
  | { kind: 'open' }
  | { kind: 'restore' }
  | { kind: 'confirm'; step: Step }
  | null;

type Outbox = { text: string; hint: string; channelId: string };

type Notice = { text: string; error: boolean };

type Trade = { buying: boolean; outcomeIndex: number; shares: string; sats: string; feeOnMe: boolean };

const newTrade: Trade = { buying: true, outcomeIndex: 0, shares: '', sats: '', feeOnMe: true };

function useChannels() {
  const client = useTruthcoin();
  return useQuery({
    queryKey: truthcoinKey('channels'),
    queryFn: async () => parseChannels((await client.channelListMine({})).resultJson),
  });
}

async function pasted(): Promise<string> {
  return (await navigator.clipboard.readText()).trim();
}

/** Channels: trade the shares of one market with one other party, off chain. */
export function Channels() {
  const sats = useMoney().coin;
  const openPage = useTruthcoinOpen();
  const client = useTruthcoin();
  const queryClient = useQueryClient();
  const phone = usePhone();
  const channels = useChannels();
  const addresses = useWalletAddresses();
  const markets = useMarkets();
  const list = channels.data ?? [];
  const { details } = useMarketDetails([...new Set(list.flatMap((c) => (c.marketId ? [c.marketId] : [])))]);
  const [view, setView] = useState<View>(null);
  const [openedOnce, setOpenedOnce] = useState(false);
  const [outbox, setOutbox] = useState<Outbox | null>(null);
  const [inbox, setInbox] = useState('');
  const [inboxError, setInboxError] = useState<string | null>(null);
  const [openings, setOpenings] = useState<Map<string, OpenedChannel>>(new Map());
  const [trade, setTrade] = useState<Trade>(newTrade);
  const [working, setWorking] = useState(false);
  const [actionError, setActionError] = useState<string | null>(null);
  const [notice, setNotice] = useState<Notice | null>(null);

  if (!openedOnce && list.length > 0) {
    setOpenedOnce(true);
    if (roomForPanel()) {
      setView({ kind: 'channel', id: list[0].channelId });
    }
  }

  const refresh = () => queryClient.invalidateQueries({ queryKey: truthcoinKey() });
  const addressError = addresses.error ? `Failed to read the wallet addresses: ${errorText(addresses.error)}` : null;

  const marketName = (id: string) => details.get(id)?.title ?? markets.data?.find((m) => m.marketId === id)?.title ?? `Market ${short(id)}`;
  const marketTitle = (c: OwnChannel) => (c.marketId ? marketName(c.marketId) : `Channel ${short(c.channelId)}`);
  const labels = (c: OwnChannel) => {
    const outcomes = (c.marketId ? details.get(c.marketId)?.outcomes : undefined) ?? [];
    return Array.from({ length: c.mine?.shares.length ?? 0 }, (_, i) => outcomes[i]?.label ?? `Outcome ${i + 1}`);
  };
  const describe = (c: OwnChannel, b: ChannelBalance) => describeBalance(b, labels(c));
  const send = (message: ChannelMessage, hint: string) => setOutbox({ text: encodeMessage(message), hint, channelId: message.channelId });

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

  const showChannel = (id: string) => {
    setActionError(null);
    setView({ kind: 'channel', id });
  };

  /** Runs action with the busy flag set. An error lands in actionError. Answers true when it ran. */
  const attempt = async (action: () => Promise<void>): Promise<boolean> => {
    setWorking(true);
    setActionError(null);
    try {
      await action();
      return true;
    } catch (err) {
      setActionError(errorText(err));
      return false;
    } finally {
      setWorking(false);
    }
  };

  const ask = (step: Step) => {
    setActionError(null);
    setView({
      kind: 'confirm',
      step: {
        ...step,
        run: async () => {
          await step.run();
          await refresh();
          setView(step.after);
        },
      },
    });
  };

  const changeInbox = (text: string) => {
    setInbox(text);
    setInboxError(null);
  };

  const execute = async (message: ChannelMessage) => {
    let done: string | null = null;
    switch (message.kind) {
      case 'open': {
        const proof = await client.channelSignActor({
          transactionJson: JSON.stringify(messageMap(message, 'transaction')),
          party: String(message.body.party),
          balanceJson: JSON.stringify(messageMap(message, 'balance')),
        });
        send(
          { kind: 'openSigned', channelId: message.channelId, body: { authorization: JSON.parse(proof.proofJson) } },
          'Opening signed. Send it back so they can open the channel.',
        );
        break;
      }
      case 'openSigned':
        await client.channelSendOpen({ channelId: message.channelId, proofJson: JSON.stringify(message.body.authorization) });
        setOpenings((all) => {
          const next = new Map(all);
          next.delete(message.channelId);
          return next;
        });
        done = 'Channel opening sent';
        break;
      case 'propose': {
        const channel = channelOf(message, list);
        await client.channelStore({ signedStateJson: JSON.stringify(messageMap(message, 'update')) });
        const update = await client.channelSign({ stateJson: JSON.stringify(messageState(message, 'update').raw), signer: channel.party });
        const lockIn = await client.channelSign({
          stateJson: JSON.stringify(messageState(message, 'lock_in', false).raw),
          signer: channel.party,
        });
        send(
          { kind: 'accept', channelId: message.channelId, body: { update: JSON.parse(update.signedJson), lock_in: JSON.parse(lockIn.signedJson) } },
          'Trade accepted. Send this back, then paste their last message.',
        );
        break;
      }
      case 'accept': {
        const channel = channelOf(message, list);
        await client.channelStore({ signedStateJson: JSON.stringify(messageMap(message, 'update')) });
        await client.channelStore({ signedStateJson: JSON.stringify(messageMap(message, 'lock_in')) });
        const lockIn = await client.channelSign({ stateJson: JSON.stringify(messageState(message, 'lock_in').raw), signer: channel.party });
        send(
          { kind: 'finish', channelId: message.channelId, body: { lock_in: JSON.parse(lockIn.signedJson) } },
          'Trade done on your side. Send this last message to finish it for them.',
        );
        break;
      }
      case 'finish':
        await client.channelStore({ signedStateJson: JSON.stringify(messageMap(message, 'lock_in')) });
        done = 'Trade final';
        break;
      case 'close': {
        const channel = channelOf(message, list);
        await client.channelClose({ channelId: message.channelId, closer: channel.party, stateJson: JSON.stringify(messageMap(message, 'state')) });
        done = 'Channel closed';
        break;
      }
    }
    setInbox('');
    setNotice(done ? { text: done, error: false } : null);
  };

  const acceptMessage = async () => {
    if (!read || 'error' in read) {
      return;
    }
    const { message, review } = read;
    if (message.kind === 'openSigned') {
      ask({ title: 'Open Channel', action: 'Open', rows: review.rows, note: null, run: () => execute(message), back: view, after: view });
      return;
    }
    setWorking(true);
    setInboxError(null);
    try {
      await execute(message);
      await refresh();
    } catch (err) {
      setInboxError(errorText(err));
    } finally {
      setWorking(false);
    }
  };

  const backUp = async () => {
    try {
      const { recordsJson } = await client.channelExport({});
      await copyText(recordsJson);
      const records: unknown = JSON.parse(recordsJson);
      setNotice({ text: `Copied ${Array.isArray(records) ? records.length : 0} channel records. Keep them somewhere safe.`, error: false });
    } catch (err) {
      setNotice({ text: errorText(err), error: true });
    }
  };

  const { copy: copyMessage, copied } = useCopy((message) => setNotice({ text: message, error: true }));

  const copy = async (name: string, text: string) => {
    try {
      await copyText(text);
      setNotice({ text: `${name} copied`, error: false });
    } catch (err) {
      setNotice({ text: errorText(err), error: true });
    }
  };

  const forget = (c: OwnChannel) =>
    void attempt(async () => {
      await client.channelForget({ channelId: c.channelId });
      await refresh();
    });

  const closeTogether = (c: OwnChannel) =>
    void attempt(async () => {
      const close = await client.channelSign({ stateJson: JSON.stringify(c.closeState), signer: c.party });
      send({ kind: 'close', channelId: c.channelId, body: { state: JSON.parse(close.signedJson) } }, 'Signed close ready. The channel pays out when they accept it.');
      await refresh();
    });

  const closeAlone = (c: OwnChannel) => {
    const state = c.postable;
    if (state === null && c.stateNumber > 1) {
      setActionError('The wallet holds no state the other party signed. Ask them to close together.');
      return;
    }
    const here: View = { kind: 'channel', id: c.channelId };
    ask({
      title: 'Close Alone',
      action: 'Close',
      rows: [
        ['You Get', c.postableBalances.length === 2 ? describe(c, c.postableBalances[c.myIndex]) : noValue],
        ['They Get', c.postableBalances.length === 2 ? describe(c, c.postableBalances[1 - c.myIndex]) : noValue],
        ['Pays Out After', `${c.window + 6} blocks`],
      ],
      run: async () => {
        await client.channelClose({ channelId: c.channelId, closer: c.party, stateJson: state ? JSON.stringify(state) : undefined });
        setNotice({ text: 'Close posted', error: false });
      },
      back: here,
      after: here,
    });
  };

  const acceptPost = (c: OwnChannel) => {
    const number = c.pendingNumber;
    if (c.pendingBalances.length !== 2 || number === null) {
      setActionError('The node reports no posted state.');
      return;
    }
    const here: View = { kind: 'channel', id: c.channelId };
    ask({
      title: 'Accept Their Close',
      action: 'Accept',
      rows: [
        ['You Get', describe(c, c.pendingBalances[c.myIndex])],
        ['They Get', describe(c, c.pendingBalances[1 - c.myIndex])],
        ['Posted State', `${number}`],
        ['Your Last State', `${c.stateNumber}`],
      ],
      note: null,
      warning: number < c.stateNumber ? 'They posted an old state. Do not accept it. The node answers with your later state while it runs.' : null,
      run: async () => {
        await client.channelClose({ channelId: c.channelId, closer: c.party, accept: true });
        setNotice({ text: 'Channel paid out', error: false });
      },
      back: here,
      after: here,
    });
  };

  const propose = async (c: OwnChannel) => {
    const other = c.otherParty;
    const shares = parseCount(trade.shares);
    const paid = parseCount(trade.sats);
    if (!other || shares <= 0 || trade.sats === '') {
      return;
    }
    const outcomeIndex = trade.outcomeIndex < labels(c).length ? trade.outcomeIndex : 0;
    const outcome = labels(c)[outcomeIndex] ?? 'shares';
    let proposal: { update: unknown; lock_in: unknown } = { update: null, lock_in: null };
    const built = await attempt(async () => {
      const response = await client.channelPropose({
        channelId: c.channelId,
        party: c.party,
        tradeJson: JSON.stringify({
          outcome_index: outcomeIndex,
          shares: trade.buying ? shares : -shares,
          sats: trade.buying ? paid : -paid,
          fee_payer: trade.feeOnMe ? c.party : other,
        }),
      });
      proposal = JSON.parse(response.resultJson);
    });
    if (!built) {
      return;
    }
    const update = parseState(proposal.update);
    const lockIn = proposal.lock_in;
    ask({
      title: 'Propose Trade',
      action: 'Propose',
      rows: [
        ['Trade', `${trade.buying ? 'Buy' : 'Sell'} ${formatCount(shares)} ${outcome}`],
        [trade.buying ? 'You Pay' : 'You Receive', `${formatCount(paid)} sats`],
        ['Price', formatChance(paid / shares)],
        ['Fee', `${formatCount(c.stepFeeSats * 2)} sats, paid by ${trade.feeOnMe ? 'you' : 'them'}`],
        ['You Then Hold', describe(c, update.balances[c.myIndex])],
        ['They Then Hold', describe(c, update.balances[1 - c.myIndex])],
      ],
      note: null,
      warning: paid > shares ? overpricedText : null,
      run: async () => {
        const signed = await client.channelSign({ stateJson: JSON.stringify(update.raw), signer: c.party });
        send(
          { kind: 'propose', channelId: c.channelId, body: { update: JSON.parse(signed.signedJson), lock_in: lockIn } },
          'Trade offer ready. Send it, then paste their answer below.',
        );
        setTrade((t) => ({ ...t, shares: '', sats: '' }));
      },
      back: { kind: 'trade', id: c.channelId },
      after: { kind: 'channel', id: c.channelId },
    });
  };

  const find = (id: string) => list.find((c) => c.channelId === id) ?? null;

  let panel: ReactNode = null;
  if (view?.kind === 'channel') {
    panel = (
      <ChannelPanel
        channel={find(view.id)}
        title={(c) => marketTitle(c)}
        describe={describe}
        outbox={outbox?.channelId === view.id ? outbox.text : null}
        working={working}
        error={actionError}
        onClose={() => setView(null)}
        copied={copied}
        onCopy={copyMessage}
        onCopyAddress={(address) => void copy('Address', address)}
        onForget={forget}
        onAcceptPost={acceptPost}
        onPropose={(c) => {
          setActionError(null);
          setView({ kind: 'trade', id: c.channelId });
        }}
        onCloseTogether={closeTogether}
        onCloseAlone={closeAlone}
      />
    );
  } else if (view?.kind === 'trade') {
    const id = view.id;
    panel = (
      <TradePanel
        channel={find(id)}
        labels={(c) => labels(c)}
        trade={trade}
        onTrade={setTrade}
        working={working}
        error={actionError}
        onBack={() => showChannel(id)}
        onPropose={(c) => void propose(c)}
      />
    );
  } else if (view?.kind === 'open') {
    panel = (
      <OpenChannelPanel
        addresses={addresses.data ?? []}
        addressError={addressError}
        markets={(markets.data ?? []).filter((m) => m.state === 'trading')}
        onClose={() => setView(null)}
        onOpened={(opened) => {
          if (opened) {
            setOpenings((all) => new Map(all).set(opened.message.channelId, opened));
            send(opened.message, 'The other party puts shares in. Send this for their signature.');
          } else {
            setNotice({ text: 'Channel opening sent', error: false });
          }
          setView(null);
        }}
      />
    );
  } else if (view?.kind === 'restore') {
    panel = (
      <RestorePanel
        onClose={() => setView(null)}
        onRestored={(count) => {
          setNotice({ text: `Restored ${count} channel records`, error: false });
          setView(null);
        }}
      />
    );
  } else if (view?.kind === 'confirm') {
    const { step } = view;
    panel = (
      <TradeConfirm
        title={step.title}
        action={step.action}
        rows={step.rows}
        note={step.note}
        warning={step.warning}
        run={step.run}
        onBack={() => setView(step.back)}
      />
    );
  }

  let channelList: ReactNode;
  if (channels.error) {
    channelList = (
      <MessageCard text={`Failed to load the channels: ${errorText(channels.error)}`} error action="Try Again" onAction={() => void channels.refetch()} />
    );
  } else if (list.length === 0 && !channels.isPending) {
    channelList = (
      <MessageCard
        text="No channel yet. Open one with a trading partner, or paste the message they sent you."
        action="Open Channel"
        onAction={() => setView({ kind: 'open' })}
      />
    );
  } else {
    channelList = (
      <ListCard
        title="Your Channels"
        trailing={
          list.length > 0 && (
            <span className="shrink-0 text-[14px] text-ink-2">
              {[`${openCount} open`, ...(closingCount > 0 ? [`${closingCount} closing`] : []), sats(mySats)].join(' · ')}
            </span>
          )
        }
        loading={list.length === 0 ? 'Channels load' : null}
        empty=""
      >
        {list.map((c) => (
          <Row
            key={c.channelId}
            icon="arrowRightLeft"
            accent={waits(c.status)}
            title={marketTitle(c)}
            titleLines={phone ? 6 : 2}
            subtitle={[
              c.status === 'unconfirmed' ? 'Waits for its block' : channelStatusNames[c.status],
              ...(c.status === 'open' ? [plural(Math.floor((c.stateNumber - 1) / 2), 'trade')] : []),
              // The word joiner keeps the short address on one line.
              ...(c.otherParty ? [`with ${short(c.otherParty).replace('…', '…⁠')}`] : []),
            ].join(' · ')}
            subtitleLines={phone ? 3 : 2}
            trailing={c.mine ? <CoinAmount sats={c.mine.sats} /> : undefined}
            chevron
            onClick={() => showChannel(c.channelId)}
          />
        ))}
      </ListCard>
    );
  }

  const inboxErrors = [addressError, read && 'error' in read ? read.error : null, inboxError].filter((e) => e);

  return (
    <ToolPage
      title="Channels"
      onBack={() => openPage('more')}
      actions={
        <>
          <RoundButton icon="plus" label="Open Channel" onClick={() => setView({ kind: 'open' })} />
          <MenuButton
            icon="menu"
            label="More Actions"
            items={[
              { label: 'Refresh', onSelect: () => void refresh() },
              { label: 'Back Up Records', onSelect: () => void backUp() },
              { label: 'Restore Records', onSelect: () => setView({ kind: 'restore' }) },
            ]}
          />
        </>
      }
      panel={panel}
    >
      {channelList}
      <Card title="Other Party">
        <GreyText>{messagesHelp}</GreyText>
        {outbox && (
          <div className="flex items-center gap-3 pb-2">
            <div className="min-w-0 flex-1">
              <Row
                icon={copyIcon(copied === outbox.text)}
                accent
                title={copyLabel(copied === outbox.text, outbox.hint)}
                titleLines={3}
                subtitle={outbox.text}
                trailing={null}
                onClick={() => copyMessage(outbox.text)}
              />
            </div>
            <Link label="Done" onClick={() => setOutbox(null)} />
          </div>
        )}
        <PasteField
          value={inbox}
          onChange={changeInbox}
          placeholder="Paste a message from the other party"
          lines={3}
          error={inboxErrors.length > 0 ? inboxErrors.join('\n') : null}
        />
        {read && 'review' in read && (
          <div className="flex flex-col pt-4">
            <p className="line-clamp-3 text-[16px] leading-[1.25] font-medium">{read.review.title}</p>
            {read.review.rows.map(([label, value]) => (
              <ValueRow key={label} label={label} value={value} />
            ))}
            <FormError error={read.review.warning} />
            <div className="pt-2">
              <Button label={read.review.action} loading={working} onClick={() => void acceptMessage()} />
            </div>
          </div>
        )}
        {notice &&
          (notice.error ? (
            <CardError error={notice.text} />
          ) : (
            <p role="status" className="pt-2 text-[14px] leading-[1.25] text-ink-2">
              {notice.text}
            </p>
          ))}
        {list.length > 0 && (
          <div className="flex items-center gap-3 pt-4">
            <IconCircle icon="shield" />
            <div className="flex min-w-0 flex-1 flex-col">
              <span className="line-clamp-3 text-[16px] leading-[1.25]">{backUpTitle}</span>
              <span className="line-clamp-5 text-[14px] leading-[1.25] text-ink-2">{backUpText}</span>
            </div>
          </div>
        )}
      </Card>
    </ToolPage>
  );
}

/** A Field with a Paste link at its end. A failed paste shows under the field. */
function PasteField({
  label,
  value,
  onChange,
  placeholder,
  lines,
  error,
}: {
  label?: string;
  value: string;
  onChange: (value: string) => void;
  placeholder: string;
  lines?: number;
  error?: string | null;
}) {
  const [pasteError, setPasteError] = useState<string | null>(null);
  const paste = async () => {
    setPasteError(null);
    try {
      onChange(await pasted());
    } catch (err) {
      setPasteError(`Could not paste: ${err instanceof Error ? err.message : String(err)}`);
    }
  };
  return (
    <Field
      label={label}
      value={value}
      onChange={(text) => {
        setPasteError(null);
        onChange(text);
      }}
      placeholder={placeholder}
      lines={lines}
      error={error ?? pasteError}
      trailing={<Link label="Paste" onClick={() => void paste()} />}
    />
  );
}

/** One channel: its terms, a trade, and the ways out. */
function ChannelPanel({
  channel,
  title,
  describe,
  outbox,
  working,
  error,
  copied,
  onClose,
  onCopy,
  onCopyAddress,
  onForget,
  onAcceptPost,
  onPropose,
  onCloseTogether,
  onCloseAlone,
}: {
  channel: OwnChannel | null;
  title: (c: OwnChannel) => string;
  describe: (c: OwnChannel, b: ChannelBalance) => string;
  /** The message to send for this channel, or null. */
  outbox: string | null;
  working: boolean;
  error: string | null;
  /** The text of the last copy, for copiedMs after it. */
  copied: string | null;
  onClose: () => void;
  onCopy: (text: string) => void;
  onCopyAddress: (address: string) => void;
  onForget: (c: OwnChannel) => void;
  onAcceptPost: (c: OwnChannel) => void;
  onPropose: (c: OwnChannel) => void;
  onCloseTogether: (c: OwnChannel) => void;
  onCloseAlone: (c: OwnChannel) => void;
}) {
  const sats = useMoney().coin;
  if (!channel) {
    return (
      <Panel title="Channel" onClose={onClose}>
        <Empty>This wallet has no record of that channel.</Empty>
      </Panel>
    );
  }
  const { mine, theirs, otherParty: other, status } = channel;
  const shares = mine ? describe(channel, mine).split(' · ').slice(1) : [];
  const states: [string | null, string][] = [
    ...(status === 'opening' ? [[null, openingText] as [null, string]] : []),
    ...(status === 'unconfirmed' ? [[null, 'The opening waits for its block.'] as [null, string]] : []),
    ...(channel.restored ? [['Restored Record', restoredText] as [string, string]] : []),
    ...(channel.hasEvidence ? [[evidenceTitle, evidenceText] as [string, string]] : []),
    ...(status === 'closing' ? [[closingTitle(channel), closingText(channel)] as [string, string]] : []),
  ];
  return (
    <Panel
      title="Channel"
      onClose={onClose}
      busy={working}
      footer={
        (error || status === 'opening' || status === 'closing' || channel.canSign) && (
          <>
            <FormError error={error} />
            {status === 'opening' && <Button label="Forget This Opening" secondary loading={working} onClick={() => onForget(channel)} />}
            {status === 'closing' && !channel.postedByMe && !channel.hasEvidence && (
              <Button label="Accept and Pay Out Now" loading={working} onClick={() => onAcceptPost(channel)} />
            )}
            {channel.canSign && <Button label="Propose Trade" loading={working} onClick={() => onPropose(channel)} />}
          </>
        )
      }
    >
      {mine && <BigValue value={sats(mine.sats)} detail={['You hold', ...shares].join(' · ')} />}
      <ValueRow label="Market" value={title(channel)} />
      {other && <ValueRow label="Other Party" value={short(other)} onClick={() => onCopyAddress(other)} />}
      <ValueRow label="Status" value={channelStatusNames[status]} />
      {theirs && <ValueRow label="They Hold" value={describe(channel, theirs)} />}
      {channel.marketId !== null && status !== 'opening' && status !== 'unconfirmed' && (
        <>
          <ValueRow label="Trades So Far" value={`${Math.floor((channel.stateNumber - 1) / 2)}`} />
          <div title={reserveHelp}>
            <ValueRow label="Reserve Each" value={sats(channel.reserveSats)} />
          </div>
          <ValueRow label="Fee per Trade" value={sats(channel.stepFeeSats * 2)} />
          <div title={windowHelp}>
            <ValueRow label="Close Window" value={`${channel.window} blocks`} />
          </div>
        </>
      )}
      {states.map(([heading, text]) => (
        <div key={text} className="flex flex-col pt-3">
          {heading && (
            <span className={cx('line-clamp-3 text-[16px] leading-[1.25] font-medium', heading === evidenceTitle && 'text-negative')}>{heading}</span>
          )}
          <span className="line-clamp-6 text-[14px] leading-[1.25]">{text}</span>
        </div>
      ))}
      {(channel.canSign || outbox !== null) && <GroupTitle>Other Actions</GroupTitle>}
      {outbox !== null && (
        <Row
          icon={copyIcon(copied === outbox)}
          accent
          title={copyLabel(copied === outbox, 'Copy Message')}
          subtitle="Send it to the other party"
          onClick={() => onCopy(outbox)}
        />
      )}
      {channel.canSign && (
        <>
          <Row icon="check" title="Close Together" subtitle="Pays out at once: you sign, they send it" onClick={() => onCloseTogether(channel)} />
          <Row icon="x" title="Close Alone" subtitle={`Pays out after ${channel.window} blocks`} onClick={() => onCloseAlone(channel)} />
        </>
      )}
    </Panel>
  );
}

/** A trade with the other party: shares for sats, at a price that both agree on. */
function TradePanel({
  channel,
  labels,
  trade,
  onTrade,
  working,
  error,
  onBack,
  onPropose,
}: {
  channel: OwnChannel | null;
  labels: (c: OwnChannel) => string[];
  trade: Trade;
  onTrade: (trade: Trade) => void;
  working: boolean;
  error: string | null;
  onBack: () => void;
  onPropose: (c: OwnChannel) => void;
}) {
  if (!channel?.canSign) {
    return (
      <Panel title="Trade" onClose={null} onBack={onBack}>
        <Empty>This channel cannot trade now.</Empty>
      </Panel>
    );
  }
  const outcomes = labels(channel);
  const shares = parseCount(trade.shares);
  const paid = parseCount(trade.sats);
  const canPropose = shares > 0 && trade.sats !== '';
  return (
    <Panel
      title="Trade"
      onClose={null}
      onBack={onBack}
      busy={working}
      footer={
        <>
          <FormError error={error} />
          <FormError error={canPropose && paid > shares ? overpricedText : null} />
          <Note>A share pays 1 sat if it wins.</Note>
          <div className="pt-2">
            <Button label="Propose Trade" loading={working} onClick={canPropose ? () => onPropose(channel) : null} />
          </div>
        </>
      }
    >
      <PillTabs
        tabs={[
          { id: 'buy', label: 'Buy Shares' },
          { id: 'sell', label: 'Sell Shares' },
        ]}
        selected={trade.buying ? 'buy' : 'sell'}
        onChange={(id) => onTrade({ ...trade, buying: id === 'buy' })}
      />
      <div className="pt-4">
        <Fields>
          <Select
            label="Outcome"
            options={outcomes.map((label, i) => ({ value: i, label }))}
            selected={trade.outcomeIndex < outcomes.length ? trade.outcomeIndex : 0}
            onChange={(i) => onTrade({ ...trade, outcomeIndex: i })}
          />
          <FieldPair>
            <Field label="Shares" placeholder="100" inputMode="numeric" value={trade.shares} onChange={(v) => onTrade({ ...trade, shares: digits(v) })} />
            <Field
              label={trade.buying ? 'You Pay (sats)' : 'You Receive (sats)'}
              placeholder="62"
              inputMode="numeric"
              value={trade.sats}
              onChange={(v) => onTrade({ ...trade, sats: digits(v) })}
            />
          </FieldPair>
          <Select
            label="Fee"
            options={[
              { value: 'me', label: 'I Pay the Fee' },
              { value: 'them', label: 'They Pay the Fee' },
            ]}
            selected={trade.feeOnMe ? 'me' : 'them'}
            onChange={(v) => onTrade({ ...trade, feeOnMe: v === 'me' })}
          />
        </Fields>
      </div>
      <div className="pt-2">
        <ValueRow label="Price" value={canPropose ? formatChance(paid / shares) : noValue} />
      </div>
    </Panel>
  );
}

/** A sats field, and one share field for each outcome. */
function Amounts({
  sats: satsText,
  onSats,
  shares,
  onShares,
  labels,
}: {
  sats: string;
  onSats: (text: string) => void;
  shares: string[];
  onShares: (index: number, text: string) => void;
  labels: string[];
}) {
  return (
    <div className="flex flex-col pt-1">
      <Fields>
        <Field label="Sats" placeholder="0" inputMode="numeric" value={satsText} onChange={(v) => onSats(digits(v))} />
        {labels.map((label, i) => (
          <Field
            key={label}
            label={`${label} Shares`}
            placeholder="0"
            inputMode="numeric"
            value={shares[i] ?? ''}
            onChange={(v) => onShares(i, digits(v))}
          />
        ))}
      </Fields>
      {labels.length === 0 && <GreyText>Pick a market to add shares.</GreyText>}
    </div>
  );
}

/** Opens a channel on one market, paid by this wallet. */
function OpenChannelPanel({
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
  const [marketId, setMarketId] = useState<string | null>(null);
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
  const market: Market | undefined = marketId ? details.get(marketId) : undefined;
  const labels = (market?.outcomes ?? []).map((o) => o.label);
  const from = party !== null && addresses.includes(party) ? party : (addresses[0] ?? null);
  const to = other.trim();
  const shareCounts = (texts: string[]) => labels.map((_, i) => parseCount(texts[i] ?? ''));
  const mine: ChannelBalance = { sats: parseCount(mySats), shares: shareCounts(myShares) };
  const theirs: ChannelBalance = {
    sats: theyAdd ? parseCount(theirSats) : 0,
    shares: theyAdd ? shareCounts(theirShares) : labels.map(() => 0),
  };
  const funded = mine.sats + theirs.sats > 0 || [...mine.shares, ...theirs.shares].some((n) => n > 0);
  const valid = marketId !== null && from !== null && to !== '' && labels.length > 0 && funded;
  const setAt = (set: (f: (all: string[]) => string[]) => void) => (index: number, text: string) =>
    set((all) => {
      const next = [...all];
      next[index] = text;
      return next;
    });

  if (confirming && marketId !== null && from !== null) {
    return (
      <TradeConfirm
        title="Open Channel"
        action="Open"
        rows={[
          ['Market', market?.title ?? short(marketId)],
          ['Other Party', short(to)],
          ['Close Window', `${window} blocks`],
          ...openingRows([mine, theirs], labels),
        ]}
        onBack={() => setConfirming(false)}
        run={async () => {
          const response = JSON.parse(
            (
              await client.channelOpen({
                marketId,
                parties: [from, to],
                openingJson: JSON.stringify([balanceJson(mine), balanceJson(theirs)]),
                window,
                feeRate: BigInt(channelFeeRate),
              })
            ).resultJson,
          );
          const id = String(response.channel_id);
          await queryClient.invalidateQueries({ queryKey: truthcoinKey() });
          onOpened(
            response.txid
              ? null
              : {
                  message: { kind: 'open', channelId: id, body: { transaction: response.transaction, party: to, balance: balanceJson(theirs) } },
                  marketId,
                  opening: [mine, theirs],
                },
          );
        }}
      />
    );
  }

  return (
    <Panel
      title="Open Channel"
      onClose={onClose}
      footer={
        <>
          <FormError error={addressError} />
          <Note>{openChannelHelp}</Note>
          <div className="pt-2">
            <Button label="Open Channel" onClick={valid ? () => setConfirming(true) : null} />
          </div>
        </>
      }
    >
      <GreyText>{channelsHelp}</GreyText>
      <div className="pt-2">
        <Fields>
          <Select
            label="Market"
            placeholder="Pick a live market"
            options={markets.map((m) => ({ value: m.marketId, label: m.title }))}
            selected={marketId}
            onChange={(id) => {
              setMarketId(id);
              setMyShares([]);
              setTheirShares([]);
            }}
          />
          {addresses.length > 1 && (
            <Select label="Your Address" options={addresses.map((a) => ({ value: a, label: short(a) }))} selected={from} onChange={setParty} />
          )}
          <PasteField label="Other Party" placeholder="Their Truthcoin address" value={other} onChange={setOther} />
        </Fields>
      </div>
      <GroupTitle>You Put In</GroupTitle>
      <Amounts sats={mySats} onSats={setMySats} shares={myShares} onShares={setAt(setMyShares)} labels={labels} />
      <div className="pt-4">
        <SwitchRow icon="coins" title="They Start with Funds Too" value={theyAdd} onChange={setTheyAdd} />
      </div>
      {theyAdd && (
        <>
          <GroupTitle>They Start With</GroupTitle>
          <Amounts sats={theirSats} onSats={setTheirSats} shares={theirShares} onShares={setAt(setTheirShares)} labels={labels} />
          <GreyText>{theirFundsHelp}</GreyText>
        </>
      )}
      <div className="pt-2">
        <Select
          label="Wait After a Close by One Party"
          options={[
            { value: 36, label: '36 blocks' },
            { value: 144, label: '144 blocks' },
            { value: 1008, label: '1,008 blocks' },
          ]}
          selected={window}
          onChange={setWindow}
        />
      </div>
      <GreyText>{closeWindowHelp}</GreyText>
    </Panel>
  );
}

/** The records of a backup text, or null when the text is no backup. */
function backupRecords(text: string): unknown[] | null {
  try {
    const records: unknown = JSON.parse(text);
    return Array.isArray(records) ? records : null;
  } catch {
    return null;
  }
}

/** Restores channel records from a pasted backup. */
function RestorePanel({ onClose, onRestored }: { onClose: () => void; onRestored: (count: number) => void }) {
  const client = useTruthcoin();
  const queryClient = useQueryClient();
  const [text, setText] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const restore = async () => {
    const records = backupRecords(text);
    if (!records) {
      setError('Copy the backup text first, then restore.');
      return;
    }
    setBusy(true);
    setError(null);
    try {
      const { imported } = await client.channelImport({ recordsJson: JSON.stringify(records) });
      await queryClient.invalidateQueries({ queryKey: truthcoinKey() });
      onRestored(Number(imported));
    } catch (err) {
      setError(errorText(err));
    } finally {
      setBusy(false);
    }
  };
  return (
    <Panel
      title="Restore Records"
      onClose={onClose}
      busy={busy}
      footer={
        <>
          <FormError error={error} />
          <Button label="Restore Records" loading={busy} onClick={text.trim() ? () => void restore() : null} />
        </>
      }
    >
      <PasteField placeholder="Paste the backup text" lines={4} value={text} onChange={setText} />
    </Panel>
  );
}
