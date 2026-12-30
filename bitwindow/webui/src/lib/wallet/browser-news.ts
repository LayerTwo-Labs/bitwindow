import { Code, ConnectError } from '@connectrpc/connect';
import type {
  BroadcastNewsRequest,
  CoinNews,
  CommentNewsRequest,
  EstimateNewsFeeRequest,
  ReactNewsRequest,
} from '@/gen/misc/v1/misc_pb';
import { NewsAction } from '@/gen/misc/v1/misc_pb';
import { CoinNewsInputError, commentTlvs, encodeReaction, encodeStory, itemId, textLen } from '@/lib/coin-news-codec';
import type { BrowserWalletApi, L1Data, L1Fee } from '@/lib/wallet/types';

/** The CoinNews reads that the comment rules need. */
export interface NewsReads {
  listCoinNews(req: object): Promise<{ coinNews: CoinNews[] }>;
}

/** Runs encode, with a bad field as InvalidArgument. */
function encoded<T>(encode: () => T): T {
  try {
    return encode();
  } catch (err) {
    if (err instanceof CoinNewsInputError) {
      throw new ConnectError(err.message, Code.InvalidArgument);
    }
    throw err;
  }
}

/** The fee of a story: its sats, else its rate, else the rate of the wallet. */
async function storyFee(wallet: BrowserWalletApi, req: BroadcastNewsRequest): Promise<L1Fee> {
  if (req.feeSats > 0n) {
    return { sats: req.feeSats };
  }
  if (req.feeSatPerVbyte > 0n) {
    return { rateSatVb: Number(req.feeSatPerVbyte) };
  }
  return { rateSatVb: await wallet.feeRate() };
}

function requiredFee(feeSats: bigint): L1Fee {
  if (feeSats === 0n) {
    throw new ConnectError('fee_sats must be set', Code.InvalidArgument);
  }
  return { sats: feeSats };
}

const zeroItem = new Uint8Array(12);

function commentData(req: { body: string; url: string; lang: string; replyQuote?: string }, parent: Uint8Array): L1Data {
  return { kind: 'comment', parent, tlvs: commentTlvs({ ...req, replyQuote: req.replyQuote ?? '' }) };
}

/** The data of the action of a fee estimate. Signatures and IDs are zero: only the size counts. */
function estimateData(req: EstimateNewsFeeRequest): L1Data {
  switch (req.action) {
    case NewsAction.STORY:
      return {
        kind: 'bytes',
        bytes: encodeStory({
          topic: '00000000',
          headline: req.headline,
          content: req.body,
          url: req.url,
          lang: req.lang,
          subtype: req.subtype,
          nsfw: req.nsfw,
        }),
      };
    case NewsAction.COMMENT:
      return commentData(req, zeroItem);
    case NewsAction.REACTION:
      return { kind: 'bytes', bytes: encodeReaction(zeroItem, req.emoji) };
    case NewsAction.TOPIC:
      throw new ConnectError('the browser wallet does not support topic creation', Code.Unimplemented);
    case NewsAction.UNSPECIFIED:
      throw new ConnectError('action must be set', Code.InvalidArgument);
  }
}

/** Applies the comment rules (spec §7.1) of the root story of req. */
async function checkComment(reads: NewsReads, req: CommentNewsRequest): Promise<void> {
  const rootId = req.rootId || req.parentId;
  const story = (await reads.listCoinNews({})).coinNews.find((n) => n.itemId === rootId);
  if (story === undefined) {
    throw new ConnectError('the story is not in a block yet', Code.FailedPrecondition);
  }
  if (req.feeSats < story.feeSats) {
    throw new ConnectError('coinnews: comment fee is lower than the story fee', Code.InvalidArgument);
  }
  if (textLen(req.body.trim()) > story.maxCommentChars) {
    throw new ConnectError('coinnews: comment is longer than the story', Code.InvalidArgument);
  }
}

/** The CoinNews sends of the node MiscService, built and signed by the browser wallet. */
export function newsNode(wallet: () => BrowserWalletApi, reads: () => NewsReads) {
  return {
    broadcastNews: async (req: BroadcastNewsRequest) => {
      if (req.topic === '') {
        throw new ConnectError('topic must be set', Code.InvalidArgument);
      }
      const bytes = encoded(() => encodeStory(req));
      const w = wallet();
      return { txid: await w.sendL1Data({ kind: 'bytes', bytes }, await storyFee(w, req)) };
    },
    commentNews: async (req: CommentNewsRequest) => {
      const data = encoded(() => {
        if (req.rootId !== '') {
          itemId(req.rootId, 'root_id');
        }
        return commentData(req, itemId(req.parentId, 'parent_id'));
      });
      const fee = requiredFee(req.feeSats);
      await checkComment(reads(), req);
      return { txid: await wallet().sendL1Data(data, fee) };
    },
    reactNews: async (req: ReactNewsRequest) => {
      const bytes = encoded(() => encodeReaction(itemId(req.parentId, 'parent_id'), req.emoji));
      return { txid: await wallet().sendL1Data({ kind: 'bytes', bytes }, requiredFee(req.feeSats)) };
    },
    estimateNewsFee: async (req: EstimateNewsFeeRequest) => {
      const data = encoded(() => estimateData(req));
      const w = wallet();
      const preview = await w.previewL1Data(data, { rateSatVb: await w.feeRate() });
      return {
        vsize: preview.vsize,
        feeSatPerVbyte: Number(preview.feeSats) / Number(preview.vsize),
        feeSats: preview.feeSats,
      };
    },
  };
}
