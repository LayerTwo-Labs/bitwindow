import type { DescService } from '@bufbuild/protobuf';
import { type Client, createClient, type Transport } from '@connectrpc/connect';
import { BitnamesService } from '@/gen/bitnames/v1/bitnames_pb';
import { BitwindowdService } from '@/gen/bitwindowd/v1/bitwindowd_pb';
import { CoinShiftService } from '@/gen/coinshift/v1/coinshift_pb';
import { DrivechainService } from '@/gen/drivechain/v1/drivechain_pb';
import { ExplorerService } from '@/gen/explorer/v1/explorer_pb';
import { HealthService } from '@/gen/health/v1/health_pb';
import { M4Service } from '@/gen/m4/v1/m4_pb';
import { MempoolService } from '@/gen/mempool/v1/mempool_pb';
import { MiscService } from '@/gen/misc/v1/misc_pb';
import { BitcoinConfService } from '@/gen/orchestrator/v1/bitcoin_conf_pb';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { SidechainService } from '@/gen/sidechain/v1/sidechain_pb';
import { ThunderService } from '@/gen/thunder/v1/thunder_pb';
import { TruthcoinService } from '@/gen/truthcoin/v1/truthcoin_pb';

type MethodName<S extends DescService> = Extract<keyof S['method'], string>;

function reads<S extends DescService, const M extends readonly MethodName<S>[]>(service: S, methods: M) {
  return { service, methods };
}

/** The node read methods that public mode may call, by service. The server forward allows the same list. */
export const publicReadMethods = {
  orchestrator: reads(OrchestratorService, ['getMainchainBlockchainInfo', 'getEnforcerBlockchainInfo', 'getSyncStatus', 'watchSyncStatus', 'getBTCPrice', 'getCoreMempoolInfo']),
  explorer: reads(ExplorerService, ['getOverview', 'getBlock', 'listBlocks', 'getTransaction', 'getAddress', 'getWithdrawals']),
  mempool: reads(MempoolService, ['listTransactions', 'getStats', 'watchStats']),
  thunder: reads(ThunderService, ['getBlockCount', 'getBlock', 'getBestMainchainBlockHash', 'getBestSidechainBlockHash', 'getBmmInclusions', 'getSidechainWealth', 'getPendingWithdrawalBundle', 'getLatestFailedWithdrawalBundleHeight']),
  truthcoin: reads(TruthcoinService, ['getBlockCount', 'getBlock', 'getBestMainchainBlockHash', 'getBestSidechainBlockHash', 'getBmmInclusions', 'getSidechainWealth', 'getPendingWithdrawalBundle', 'getLatestFailedWithdrawalBundleHeight', 'getTransaction', 'getTransactionInfo', 'marketList', 'marketGet', 'marketPriceHistory', 'marketPositions', 'listOpenPeriods', 'calculateInitialLiquidity', 'slotStatus', 'slotList', 'slotGet', 'votePeriod', 'voteList', 'voteVoter', 'voteVoters', 'votecoinBalance']),
  coinshift: reads(CoinShiftService, ['getBlockCount', 'getBlock', 'getBestMainchainBlockHash', 'getBestSidechainBlockHash', 'getBmmInclusions', 'getSidechainWealth', 'getPendingWithdrawalBundle', 'getLatestFailedWithdrawalBundleHeight']),
  bitnames: reads(BitnamesService, ['getBlockCount', 'getBlock', 'getBestMainchainBlockHash', 'getBestSidechainBlockHash', 'getBmmInclusions', 'getSidechainWealth', 'getPendingWithdrawalBundle', 'getLatestFailedWithdrawalBundleHeight']),
  bitwindowd: reads(BitwindowdService, ['getSyncInfo', 'watchSyncInfo', 'getFireplaceStats', 'watchFireplaceStats', 'getPrice', 'listRecentTransactions', 'watchRecentTransactions', 'listBlocks', 'getNetworkStats', 'listBlockStats', 'listMiningPools']),
  drivechain: reads(DrivechainService, ['listSidechains', 'listSidechainProposals', 'listWithdrawals', 'listDrivechainActivity']),
  sidechain: reads(SidechainService, ['getDetectedWithdrawals', 'getWithdrawalByTxid']),
  m4: reads(M4Service, ['getM4History', 'getVotes']),
  misc: reads(MiscService, ['listOPReturn', 'listOPReturnTexts', 'listTopics', 'listChainTopics', 'listCoinNews', 'listComments']),
  health: reads(HealthService, ['check']),
  bitcoinConf: reads(BitcoinConfService, ['listNetworks']),
} as const;

/** The node read clients of public mode. They hold only the methods of `publicReadMethods`. */
export interface PublicReadClient {
  orchestrator: Pick<Client<typeof OrchestratorService>, 'getMainchainBlockchainInfo' | 'getEnforcerBlockchainInfo' | 'getSyncStatus' | 'watchSyncStatus' | 'getBTCPrice' | 'getCoreMempoolInfo'>;
  explorer: Pick<Client<typeof ExplorerService>, 'getOverview' | 'getBlock' | 'listBlocks' | 'getTransaction' | 'getAddress' | 'getWithdrawals'>;
  mempool: Pick<Client<typeof MempoolService>, 'listTransactions' | 'getStats' | 'watchStats'>;
  thunder: Pick<Client<typeof ThunderService>, 'getBlockCount' | 'getBlock' | 'getBestMainchainBlockHash' | 'getBestSidechainBlockHash' | 'getBmmInclusions' | 'getSidechainWealth' | 'getPendingWithdrawalBundle' | 'getLatestFailedWithdrawalBundleHeight'>;
  truthcoin: Pick<Client<typeof TruthcoinService>, 'getBlockCount' | 'getBlock' | 'getBestMainchainBlockHash' | 'getBestSidechainBlockHash' | 'getBmmInclusions' | 'getSidechainWealth' | 'getPendingWithdrawalBundle' | 'getLatestFailedWithdrawalBundleHeight' | 'getTransaction' | 'getTransactionInfo' | 'marketList' | 'marketGet' | 'marketPriceHistory' | 'marketPositions' | 'listOpenPeriods' | 'calculateInitialLiquidity' | 'slotStatus' | 'slotList' | 'slotGet' | 'votePeriod' | 'voteList' | 'voteVoter' | 'voteVoters' | 'votecoinBalance'>;
  coinshift: Pick<Client<typeof CoinShiftService>, 'getBlockCount' | 'getBlock' | 'getBestMainchainBlockHash' | 'getBestSidechainBlockHash' | 'getBmmInclusions' | 'getSidechainWealth' | 'getPendingWithdrawalBundle' | 'getLatestFailedWithdrawalBundleHeight'>;
  bitnames: Pick<Client<typeof BitnamesService>, 'getBlockCount' | 'getBlock' | 'getBestMainchainBlockHash' | 'getBestSidechainBlockHash' | 'getBmmInclusions' | 'getSidechainWealth' | 'getPendingWithdrawalBundle' | 'getLatestFailedWithdrawalBundleHeight'>;
  bitwindowd: Pick<Client<typeof BitwindowdService>, 'getSyncInfo' | 'watchSyncInfo' | 'getFireplaceStats' | 'watchFireplaceStats' | 'getPrice' | 'listRecentTransactions' | 'watchRecentTransactions' | 'listBlocks' | 'getNetworkStats' | 'listBlockStats' | 'listMiningPools'>;
  drivechain: Pick<Client<typeof DrivechainService>, 'listSidechains' | 'listSidechainProposals' | 'listWithdrawals' | 'listDrivechainActivity'>;
  sidechain: Pick<Client<typeof SidechainService>, 'getDetectedWithdrawals' | 'getWithdrawalByTxid'>;
  m4: Pick<Client<typeof M4Service>, 'getM4History' | 'getVotes'>;
  misc: Pick<Client<typeof MiscService>, 'listOPReturn' | 'listOPReturnTexts' | 'listTopics' | 'listChainTopics' | 'listCoinNews' | 'listComments'>;
  health: Pick<Client<typeof HealthService>, 'check'>;
  bitcoinConf: Pick<Client<typeof BitcoinConfService>, 'listNetworks'>;
}

/** Read clients over a transport to the server read forward. */
export function publicReadClient(transport: Transport): PublicReadClient {
  const pick = <S extends DescService, M extends MethodName<S>>(entry: {
    service: S;
    methods: readonly M[];
  }): Pick<Client<S>, M> => {
    const client = createClient(entry.service, transport);
    return Object.fromEntries(entry.methods.map((m) => [m, client[m]])) as Pick<Client<S>, M>;
  };
  return {
    orchestrator: pick(publicReadMethods.orchestrator),
    explorer: pick(publicReadMethods.explorer),
    mempool: pick(publicReadMethods.mempool),
    thunder: pick(publicReadMethods.thunder),
    truthcoin: pick(publicReadMethods.truthcoin),
    coinshift: pick(publicReadMethods.coinshift),
    bitnames: pick(publicReadMethods.bitnames),
    bitwindowd: pick(publicReadMethods.bitwindowd),
    drivechain: pick(publicReadMethods.drivechain),
    sidechain: pick(publicReadMethods.sidechain),
    m4: pick(publicReadMethods.m4),
    misc: pick(publicReadMethods.misc),
    health: pick(publicReadMethods.health),
    bitcoinConf: pick(publicReadMethods.bitcoinConf),
  };
}
