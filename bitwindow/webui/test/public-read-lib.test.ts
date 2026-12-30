import { createRouterTransport } from '@connectrpc/connect';
import { describe, expect, expectTypeOf, it } from 'vitest';
import { HealthService } from '@/gen/health/v1/health_pb';
import { type PublicReadClient, publicReadClient, publicReadMethods } from '@/lib/wallet';

type Listed = typeof publicReadMethods;
type Services = keyof PublicReadClient;

/** The read forward allowlist of the server, by procedure path. */
const forwardAllowlist = [
  '/orchestrator.v1.OrchestratorService/GetMainchainBlockchainInfo',
  '/orchestrator.v1.OrchestratorService/GetEnforcerBlockchainInfo',
  '/orchestrator.v1.OrchestratorService/GetSyncStatus',
  '/orchestrator.v1.OrchestratorService/WatchSyncStatus',
  '/orchestrator.v1.OrchestratorService/GetBTCPrice',
  '/orchestrator.v1.OrchestratorService/GetCoreMempoolInfo',
  '/explorer.v1.ExplorerService/GetOverview',
  '/explorer.v1.ExplorerService/GetBlock',
  '/explorer.v1.ExplorerService/ListBlocks',
  '/explorer.v1.ExplorerService/GetTransaction',
  '/explorer.v1.ExplorerService/GetAddress',
  '/explorer.v1.ExplorerService/GetWithdrawals',
  '/mempool.v1.MempoolService/ListTransactions',
  '/mempool.v1.MempoolService/GetStats',
  '/mempool.v1.MempoolService/WatchStats',
  '/thunder.v1.ThunderService/GetBlockCount',
  '/thunder.v1.ThunderService/GetBlock',
  '/thunder.v1.ThunderService/GetBestMainchainBlockHash',
  '/thunder.v1.ThunderService/GetBestSidechainBlockHash',
  '/thunder.v1.ThunderService/GetBmmInclusions',
  '/thunder.v1.ThunderService/GetSidechainWealth',
  '/thunder.v1.ThunderService/GetPendingWithdrawalBundle',
  '/thunder.v1.ThunderService/GetLatestFailedWithdrawalBundleHeight',
  '/truthcoin.v1.TruthcoinService/GetBlockCount',
  '/truthcoin.v1.TruthcoinService/GetBlock',
  '/truthcoin.v1.TruthcoinService/GetBestMainchainBlockHash',
  '/truthcoin.v1.TruthcoinService/GetBestSidechainBlockHash',
  '/truthcoin.v1.TruthcoinService/GetBmmInclusions',
  '/truthcoin.v1.TruthcoinService/GetSidechainWealth',
  '/truthcoin.v1.TruthcoinService/GetPendingWithdrawalBundle',
  '/truthcoin.v1.TruthcoinService/GetLatestFailedWithdrawalBundleHeight',
  '/truthcoin.v1.TruthcoinService/GetTransaction',
  '/truthcoin.v1.TruthcoinService/GetTransactionInfo',
  '/truthcoin.v1.TruthcoinService/MarketList',
  '/truthcoin.v1.TruthcoinService/MarketGet',
  '/truthcoin.v1.TruthcoinService/MarketPriceHistory',
  '/truthcoin.v1.TruthcoinService/MarketPositions',
  '/truthcoin.v1.TruthcoinService/ListOpenPeriods',
  '/truthcoin.v1.TruthcoinService/CalculateInitialLiquidity',
  '/truthcoin.v1.TruthcoinService/SlotStatus',
  '/truthcoin.v1.TruthcoinService/SlotList',
  '/truthcoin.v1.TruthcoinService/SlotGet',
  '/truthcoin.v1.TruthcoinService/VotePeriod',
  '/truthcoin.v1.TruthcoinService/VoteList',
  '/truthcoin.v1.TruthcoinService/VoteVoter',
  '/truthcoin.v1.TruthcoinService/VoteVoters',
  '/truthcoin.v1.TruthcoinService/VotecoinBalance',
  '/coinshift.v1.CoinShiftService/GetBlockCount',
  '/coinshift.v1.CoinShiftService/GetBlock',
  '/coinshift.v1.CoinShiftService/GetBestMainchainBlockHash',
  '/coinshift.v1.CoinShiftService/GetBestSidechainBlockHash',
  '/coinshift.v1.CoinShiftService/GetBmmInclusions',
  '/coinshift.v1.CoinShiftService/GetSidechainWealth',
  '/coinshift.v1.CoinShiftService/GetPendingWithdrawalBundle',
  '/coinshift.v1.CoinShiftService/GetLatestFailedWithdrawalBundleHeight',
  '/bitnames.v1.BitnamesService/GetBlockCount',
  '/bitnames.v1.BitnamesService/GetBlock',
  '/bitnames.v1.BitnamesService/GetBestMainchainBlockHash',
  '/bitnames.v1.BitnamesService/GetBestSidechainBlockHash',
  '/bitnames.v1.BitnamesService/GetBmmInclusions',
  '/bitnames.v1.BitnamesService/GetSidechainWealth',
  '/bitnames.v1.BitnamesService/GetPendingWithdrawalBundle',
  '/bitnames.v1.BitnamesService/GetLatestFailedWithdrawalBundleHeight',
  '/bitwindowd.v1.BitwindowdService/GetSyncInfo',
  '/bitwindowd.v1.BitwindowdService/WatchSyncInfo',
  '/bitwindowd.v1.BitwindowdService/GetFireplaceStats',
  '/bitwindowd.v1.BitwindowdService/WatchFireplaceStats',
  '/bitwindowd.v1.BitwindowdService/GetPrice',
  '/bitwindowd.v1.BitwindowdService/ListRecentTransactions',
  '/bitwindowd.v1.BitwindowdService/WatchRecentTransactions',
  '/bitwindowd.v1.BitwindowdService/ListBlocks',
  '/bitwindowd.v1.BitwindowdService/GetNetworkStats',
  '/bitwindowd.v1.BitwindowdService/ListBlockStats',
  '/bitwindowd.v1.BitwindowdService/ListMiningPools',
  '/drivechain.v1.DrivechainService/ListSidechains',
  '/drivechain.v1.DrivechainService/ListSidechainProposals',
  '/drivechain.v1.DrivechainService/ListWithdrawals',
  '/drivechain.v1.DrivechainService/ListDrivechainActivity',
  '/sidechain.v1.SidechainService/GetDetectedWithdrawals',
  '/sidechain.v1.SidechainService/GetWithdrawalByTxid',
  '/m4.v1.M4Service/GetM4History',
  '/m4.v1.M4Service/GetVotes',
  '/misc.v1.MiscService/ListOPReturn',
  '/misc.v1.MiscService/ListOPReturnTexts',
  '/misc.v1.MiscService/ListTopics',
  '/misc.v1.MiscService/ListChainTopics',
  '/misc.v1.MiscService/ListCoinNews',
  '/misc.v1.MiscService/ListComments',
  '/health.v1.HealthService/Check',
  '/orchestrator.v1.BitcoinConfService/ListNetworks',
];

describe('public read client', () => {
  it('has the same methods in the list and in the client type', () => {
    expectTypeOf<keyof Listed>().toEqualTypeOf<Services>();
    expectTypeOf<Listed['orchestrator']['methods'][number]>().toEqualTypeOf<keyof PublicReadClient['orchestrator']>();
    expectTypeOf<Listed['explorer']['methods'][number]>().toEqualTypeOf<keyof PublicReadClient['explorer']>();
    expectTypeOf<Listed['mempool']['methods'][number]>().toEqualTypeOf<keyof PublicReadClient['mempool']>();
    expectTypeOf<Listed['thunder']['methods'][number]>().toEqualTypeOf<keyof PublicReadClient['thunder']>();
    expectTypeOf<Listed['bitwindowd']['methods'][number]>().toEqualTypeOf<keyof PublicReadClient['bitwindowd']>();
    expectTypeOf<Listed['drivechain']['methods'][number]>().toEqualTypeOf<keyof PublicReadClient['drivechain']>();
    expectTypeOf<Listed['sidechain']['methods'][number]>().toEqualTypeOf<keyof PublicReadClient['sidechain']>();
    expectTypeOf<Listed['m4']['methods'][number]>().toEqualTypeOf<keyof PublicReadClient['m4']>();
    expectTypeOf<Listed['misc']['methods'][number]>().toEqualTypeOf<keyof PublicReadClient['misc']>();
    expectTypeOf<Listed['health']['methods'][number]>().toEqualTypeOf<keyof PublicReadClient['health']>();
  });

  it('lists the paths of the server read forward', () => {
    const paths = Object.values(publicReadMethods).flatMap((entry) =>
      entry.methods.map((m) => {
        const method = (entry.service.method as Record<string, { name: string }>)[m];
        return `/${entry.service.typeName}/${method.name}`;
      }),
    );
    expect(paths.sort()).toEqual([...forwardAllowlist].sort());
  });

  it('builds clients with only the listed methods', async () => {
    const transport = createRouterTransport(({ service }) => {
      service(HealthService, { check: () => ({ serviceStatuses: [] }) });
    });
    const client = publicReadClient(transport);
    expect(Object.keys(client.health)).toEqual(['check']);
    expect(Object.keys(client.explorer).sort()).toEqual([...publicReadMethods.explorer.methods].sort());
    expect(await client.health.check({})).toBeDefined();
  });
});
