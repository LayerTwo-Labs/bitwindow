import { create } from '@bufbuild/protobuf';
import { timestampNow } from '@bufbuild/protobuf/wkt';
import { Code, ConnectError } from '@connectrpc/connect';
import { type TruthcoinBallot as BallotRow, UserDataItemSchema } from '@/gen/web/v1/user_data_pb';
import { buyLimitSats, parsePeriod, parseVotes } from '@/lib/truthcoin';
import type { BrowserNodeImpl } from '@/lib/wallet/browser-node';
import { fromHex, toHex } from '@/lib/wallet/bytes';
import type { PublicSession } from '@/lib/wallet/public-session';
import {
  buyQuoteJson,
  decisionVotingPeriod,
  marketShares,
  marketTxPow,
  normalizeVote,
  sellQuoteJson,
} from '@/lib/wallet/truthcoin-tx';
import { type TruthcoinBallot, type TruthcoinTxPow, truthcoinTradeQuote } from '@/lib/wallet-core';

/** The vault preference key of the Truthcoin auto reveal switch. */
export const autoRevealKey = 'truthcoin_auto_reveal';

interface MarketJson {
  creator_address: string;
  beta: number;
  trading_fee_rate: number;
  outcomes: { outcome_index: number; price: number }[];
  tx_pow_hash_selector?: number;
  tx_pow_ordering?: number;
  tx_pow_difficulty?: number;
}

/** The market data that a quote and a trade need. */
interface QuoteMarket {
  beta: number;
  tradingFee: number;
  prices: number[];
  pow?: TruthcoinTxPow;
  author: string;
}

async function quoteMarket(session: PublicSession, marketId: string): Promise<QuoteMarket> {
  const json = (await session.read.truthcoin.marketGet({ marketId })).marketJson;
  if (json === '' || json === 'null') {
    throw new ConnectError('Market not found', Code.NotFound);
  }
  const m = JSON.parse(json) as MarketJson;
  return {
    beta: m.beta,
    tradingFee: m.trading_fee_rate,
    prices: [...m.outcomes].sort((a, b) => a.outcome_index - b.outcome_index).map((o) => o.price),
    pow: marketTxPow(m),
    author: m.creator_address,
  };
}

function quote(market: QuoteMarket, outcomeIndex: number, shares: bigint) {
  const floor = shares < 0n ? -shares : 0n;
  return truthcoinTradeQuote(marketShares(market.prices, market.beta, floor), market.beta, market.tradingFee, [
    { outcomeIndex, shares },
  ]);
}

function ballotRows(session: PublicSession): { id: string; value: BallotRow }[] {
  const { vault, walletId } = session.open();
  return vault.userData(walletId).flatMap((d) =>
    d.item.item.case === 'truthcoinBallot' ? [{ id: d.id, value: d.item.item.value }] : [],
  );
}

function ballotOf(row: BallotRow): TruthcoinBallot {
  return {
    voterKeyIndex: row.voterKeyIndex,
    votingPeriod: row.votingPeriod,
    votes: row.votes.map((v) => ({ decisionId: v.decisionId, value: v.value })),
  };
}

async function putBallot(session: PublicSession, value: BallotRow, id?: string): Promise<string> {
  const { vault, walletId } = session.open();
  return vault.putUserData(create(UserDataItemSchema, { item: { case: 'truthcoinBallot', value } }), { id, walletId });
}

function autoRevealOn(session: PublicSession): boolean {
  const { vault, walletId } = session.open();
  const row = vault
    .userData(walletId)
    .find((d) => d.item.item.case === 'preference' && d.item.item.value.key === autoRevealKey);
  return row?.item.item.case !== 'preference' || row.item.item.value.value !== 'false';
}

function voterKeyIndex(session: PublicSession, voter: string): number {
  const index = session.open().wallet.truthcoinKeyIndex(voter);
  if (index === undefined) {
    throw new ConnectError('the voter is not a Truthcoin address of this wallet', Code.InvalidArgument);
  }
  return index;
}

async function votecoinHolders(session: PublicSession): Promise<{ address: string; units: bigint }[]> {
  const addresses = session.open().wallet.truthcoinAddresses();
  const units = await Promise.all(
    addresses.map(async (address) => (await session.read.truthcoin.votecoinBalance({ address })).votecoinUnits),
  );
  return addresses.flatMap((address, i) => (units[i] > 0n ? [{ address, units: units[i] }] : []));
}

/** The given Votecoin actor, else the sole holder of the wallet, else the voter address. */
async function votecoinActor(session: PublicSession, given: string | undefined): Promise<string> {
  if (given !== undefined) {
    return given;
  }
  const holders = await votecoinHolders(session);
  return holders.length === 1 ? holders[0].address : session.open().wallet.truthcoinVoterAddress();
}

/** The Truthcoin procedures that the browser wallet of `session` answers. */
export function truthcoinNode(session: PublicSession): BrowserNodeImpl['truthcoin'] {
  const wallet = () => session.open().wallet;
  const feeRate = (rate: bigint | undefined) => (rate === undefined ? undefined : BigInt(rate));

  return {
    getBalance: async () => {
      const b = await wallet().truthcoinBalance();
      return { availableSats: b.confirmedSats, totalSats: b.confirmedSats + b.pendingSats };
    },
    getNewAddress: async () => ({ address: await wallet().truthcoinReceiveAddress() }),
    getWalletAddresses: () => ({ addresses: wallet().truthcoinAddresses() }),
    transfer: async (req) => ({ txid: await wallet().truthcoinSend(req.address, req.amountSats, feeRate(req.feeRate)) }),
    withdraw: async (req) => ({
      txid: await wallet().truthcoinWithdraw(req.address, req.amountSats, req.mainFeeSats, feeRate(req.feeRate)),
    }),
    marketBuyPreview: async (req) => {
      const market = await quoteMarket(session, req.marketId);
      const q = quote(market, req.outcomeIndex, req.sharesAmount);
      const minerFeeSats = await wallet().truthcoinBuyMinerFeeSats({
        marketId: req.marketId,
        outcomeIndex: req.outcomeIndex,
        shares: req.sharesAmount,
        maxCostSats: BigInt(buyLimitSats(Number(q.netCostSats))),
        pow: market.pow,
      });
      return { resultJson: buyQuoteJson(q, market.beta, req.outcomeIndex, minerFeeSats) };
    },
    marketSellPreview: async (req) => {
      const market = await quoteMarket(session, req.marketId);
      return { resultJson: sellQuoteJson(quote(market, req.outcomeIndex, -req.sharesAmount), market.beta, req.outcomeIndex) };
    },
    marketBuy: async (req) => {
      if (req.dryRun || req.maxCost === undefined) {
        throw new ConnectError('the browser wallet buys only with a price limit', Code.Unimplemented);
      }
      const market = await quoteMarket(session, req.marketId);
      const txid = await wallet().truthcoinTrade({
        marketId: req.marketId,
        outcomeIndex: req.outcomeIndex,
        shares: BigInt(Math.round(req.sharesAmount)),
        maxCostSats: req.maxCost,
        pow: market.pow,
      });
      return { resultJson: JSON.stringify({ txid }) };
    },
    marketSell: async (req) => {
      if (req.dryRun) {
        throw new ConnectError('the browser wallet does not support a dry run', Code.Unimplemented);
      }
      const market = await quoteMarket(session, req.marketId);
      const txid = await wallet().truthcoinTrade({
        marketId: req.marketId,
        outcomeIndex: req.outcomeIndex,
        shares: -req.sharesAmount,
        maxCostSats: -(req.minProceeds ?? 0n),
        pow: market.pow,
        seller: req.sellerAddress,
      });
      return { resultJson: JSON.stringify({ txid }) };
    },
    marketAmplifyBeta: async (req) => {
      const market = await quoteMarket(session, req.marketId);
      return { txid: await wallet().truthcoinAmplifyBeta(req.marketId, req.amountSats, market.author) };
    },
    getVoterAddress: async () => ({ address: await wallet().truthcoinVoterAddress() }),
    voterAddresses: async () => ({
      votersJson: JSON.stringify(
        (await votecoinHolders(session)).map((h) => ({ address: h.address, votecoin_balance: Number(h.units) })),
      ),
    }),
    voteSubmit: async (req) => {
      const items = JSON.parse(req.votesJson) as { decision_id: string; vote_value: number | null }[];
      if (items.length === 0) {
        throw new ConnectError('Ballot cannot be empty', Code.InvalidArgument);
      }
      const votingPeriod = decisionVotingPeriod(items[0].decision_id);
      if (items.some((v) => decisionVotingPeriod(v.decision_id) !== votingPeriod)) {
        throw new ConnectError('All votes in ballot must be for same period', Code.InvalidArgument);
      }
      const period = parsePeriod((await session.read.truthcoin.votePeriod({ periodId: votingPeriod })).periodJson);
      const decisions = new Map((period?.decisions ?? []).map((d) => [d.id, d]));
      const votes = items.map((v) => {
        const decision = decisions.get(v.decision_id);
        if (decision === undefined) {
          throw new ConnectError(`Decision ${v.decision_id} does not exist`, Code.NotFound);
        }
        return { decisionId: fromHex(v.decision_id), value: normalizeVote(decision, v.vote_value) };
      });
      const voter = await votecoinActor(session, req.voter);
      const keyIndex = voterKeyIndex(session, voter);
      let rowId: string | undefined;
      const sealed = await wallet().truthcoinSealBallot({ votingPeriod, votes, voter }, async (salt) => {
        rowId = await putBallot(session, {
          $typeName: 'web.v1.TruthcoinBallot',
          votingPeriod,
          voterKeyIndex: keyIndex,
          votes: votes.map((v) => ({ $typeName: 'web.v1.TruthcoinBallot.Vote', decisionId: v.decisionId, value: v.value })),
          salt,
          revealTx: new Uint8Array(),
          sealTxid: new Uint8Array(),
          revealTxid: new Uint8Array(),
          sealedAt: timestampNow(),
        });
      });
      const row = ballotRows(session).find((r) => r.id === rowId);
      if (row === undefined) {
        throw new Error('the vault lost the sealed ballot');
      }
      await putBallot(session, { ...row.value, revealTx: sealed.revealTx ?? new Uint8Array(), sealTxid: fromHex(sealed.txid) }, row.id);
      return { txid: sealed.txid };
    },
    voteReveal: async (req) => {
      const keyIndex = voterKeyIndex(session, await votecoinActor(session, req.voter));
      const row = ballotRows(session).find((r) => r.value.votingPeriod === req.votingPeriod && r.value.voterKeyIndex === keyIndex);
      if (row === undefined) {
        throw new ConnectError(`This wallet does not hold the sealed ballot for period ${req.votingPeriod}`, Code.NotFound);
      }
      return { txid: await reveal(session, row) };
    },
    transferVotecoin: async (req) => ({
      txid: await wallet().truthcoinTransferVotecoin(req.dest, req.votecoinUnits, await votecoinActor(session, req.sender)),
    }),
    votecoinTransfer: async (req) => ({
      txid: await wallet().truthcoinTransferVotecoin(req.dest, req.votecoinUnits, await votecoinActor(session, undefined)),
    }),
  };
}

/** Broadcasts the signed reveal of the seal, else asks the passkey and signs a new one. Writes the reveal txid to the row. */
async function reveal(session: PublicSession, row: { id: string; value: BallotRow }): Promise<string> {
  const w = session.open().wallet;
  let txid: string | undefined;
  if (row.value.revealTx.length > 0) {
    try {
      txid = await w.truthcoinBroadcast(row.value.revealTx);
    } catch (err) {
      if (ConnectError.from(err).code !== Code.InvalidArgument) {
        throw err;
      }
    }
  }
  txid ??= await w.truthcoinRevealBallot(ballotOf(row.value), row.value.salt);
  await putBallot(session, { ...row.value, revealTxid: fromHex(txid) }, row.id);
  return txid;
}

/** Reveals each signed reveal of the open wallet whose period takes reveals. It asks no passkey. */
export async function autoReveal(session: PublicSession): Promise<string[]> {
  if (session.snapshot().status !== 'open' || !autoRevealOn(session)) {
    return [];
  }
  const due = ballotRows(session).filter((r) => r.value.revealTxid.length === 0 && r.value.revealTx.length > 0);
  if (due.length === 0) {
    return [];
  }
  const status = JSON.parse((await session.read.truthcoin.slotStatus({})).statusJson) as { current_period?: number };
  const last = (status.current_period ?? 0) - 1;
  const period = parsePeriod((await session.read.truthcoin.votePeriod({ periodId: last })).periodJson);
  if (period === null || period.status.toLowerCase() !== 'closed') {
    return [];
  }
  const addresses = session.open().wallet.truthcoinAddresses();
  const txids: string[] = [];
  for (const row of due.filter((r) => r.value.votingPeriod === last)) {
    const voter = addresses[row.value.voterKeyIndex];
    const votes = parseVotes((await session.read.truthcoin.voteList({ voter, periodId: last })).votesJson);
    if (votes.length > 0) {
      continue;
    }
    let txid: string;
    try {
      txid = await session.open().wallet.truthcoinBroadcast(row.value.revealTx);
    } catch (err) {
      const e = ConnectError.from(err);
      if (e.code !== Code.InvalidArgument) {
        throw err;
      }
      await putBallot(session, { ...row.value, revealTx: new Uint8Array() }, row.id);
      throw new Error(`The reveal failed: ${e.rawMessage}`);
    }
    txids.push(txid);
    await putBallot(session, { ...row.value, revealTxid: fromHex(txid) }, row.id);
  }
  return txids;
}

/** Runs `autoReveal` on each new Truthcoin tip while the page is open. Returns the stop function. */
export function watchAutoReveal(
  session: PublicSession,
  on: { revealed: (txid: string) => void; failed: (err: Error) => void },
): () => void {
  let tip = '';
  let running = false;
  return session.subscribeWallet(() => {
    const state = session.snapshot();
    const now = state.status === 'open' ? state.wallet.truthcoinTip() : undefined;
    const key = now ? `${now.height}:${toHex(now.hash)}` : '';
    if (running || key === '' || key === tip) {
      return;
    }
    tip = key;
    running = true;
    autoReveal(session)
      .then((txids) => txids.forEach(on.revealed), (err: unknown) => on.failed(err instanceof Error ? err : new Error(String(err))))
      .finally(() => {
        running = false;
      });
  });
}
