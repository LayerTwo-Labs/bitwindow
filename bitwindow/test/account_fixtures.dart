import 'package:bitwindow/models/account_activity.dart';
import 'package:bitwindow/models/account_bundles.dart';
import 'package:bitwindow/models/account_utxos.dart';
import 'package:bitwindow/providers/accounts_provider.dart';
import 'package:fixnum/fixnum.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/explorer/v1/explorer.pb.dart' as pb;
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';

WalletTransaction l1Tx(
  String txid, {
  int received = 0,
  int sent = 0,
  int fee = 0,
  int confirmations = 3,
  DateTime? time,
  String address = '',
  int? depositSlot,
  bool immature = false,
  bool coinbase = false,
}) {
  final tx = WalletTransaction(
    txid: txid,
    receivedSatoshi: Int64(received),
    sentSatoshi: Int64(sent),
    feeSats: Int64(fee),
    confirmations: confirmations,
    address: address,
    immature: immature,
    coinbase: coinbase || immature,
    maturityConfirmations: immature ? 100 : 0,
    confirmationTime: Confirmation(
      height: 100,
      timestamp: Timestamp.fromDateTime(time ?? DateTime(2026, 10, 12, 8, 3)),
    ),
  );
  if (depositSlot != null) {
    tx.depositRequest = DepositRequest(slot: depositSlot, destination: 's${depositSlot}_dest');
  }
  return tx;
}

CoreTransaction sideTx(String txid, int sats, {int confirmations = 6, DateTime? time, double fee = 0}) {
  final when = time ?? DateTime(2026, 11, 1, 14, 2);
  return CoreTransaction(
    address: '',
    category: sats < 0 ? 'send' : 'receive',
    amount: sats.toDouble(),
    label: '',
    vout: 0,
    fee: fee,
    confirmations: confirmations,
    trusted: confirmations > 0,
    blockhash: '',
    blockindex: 0,
    blocktime: when.millisecondsSinceEpoch ~/ 1000,
    txid: txid,
    time: when,
    timereceived: when,
    comment: '',
    bip125Replaceable: 'no',
    abandoned: false,
    raw: '$txid$sats$confirmations',
  );
}

/// The clock of the fixture pages.
final DateTime fixtureNow = DateTime(2026, 12, 10, 15, 30);

const String fixtureWithdrawalTxid = '7c41e2d09ab3f5c6d7e8f90112233445566778899aabbccddeeff00112233445';
const String fixtureDepositTxid = '3f9a0c71e2b4d5a6978812ab34cd56ef7890a1b2c3d4e5f60718293a4b5c6d7e';

const List<AccountInfo> fixtureAccounts = [
  AccountInfo(
    key: bitcoinAccountKey,
    name: bitcoinAccountName,
    icon: SailSVGAsset.bitcoin,
    balanceSats: 127350000,
    pendingSats: 4000000,
    node: AccountNode.synced,
    height: 903412,
  ),
  AccountInfo(
    key: 'thunder',
    name: 'Thunder',
    slot: 9,
    icon: SailSVGAsset.zap,
    balanceSats: 60000000,
    inBundleSats: 20000000,
    node: AccountNode.synced,
    height: 18220,
  ),
  AccountInfo(
    key: 'zside',
    name: 'zSide',
    slot: 6,
    icon: SailSVGAsset.shield,
    balanceSats: 23000000,
    node: AccountNode.syncing,
    height: 4120,
  ),
];

/// Activity of every kind, merged as the provider does.
List<ActivityItem> fixtureActivity() {
  final today = DateTime(2026, 12, 10, 9, 12);
  final yesterday = DateTime(2026, 12, 9, 17, 40);
  return mergeActivity(
    bitcoin: [
      l1Tx(
        fixtureDepositTxid,
        sent: 6000000,
        fee: 1000,
        depositSlot: 9,
        confirmations: 2,
        time: today,
      ),
      l1Tx(
        'a1b2c3d4e5f60718293a4b5c6d7e8f90a1b2c3d4e5f60718293a4b5c6d7e8f90',
        received: 4000000,
        confirmations: 0,
        address: 'bc1qxy2kgdygjrsqtzq2n0yrf2493p83kkfjhx0wlh',
        time: today,
      ),
      l1Tx(
        'cb00c3d4e5f60718293a4b5c6d7e8f90a1b2c3d4e5f60718293a4b5c6d7e8f90',
        received: 312500000,
        confirmations: 37,
        immature: true,
        time: yesterday,
      ),
      l1Tx(
        '9f8e7d6c5b4a39281706f5e4d3c2b1a09f8e7d6c5b4a39281706f5e4d3c2b1a0',
        sent: 1500000,
        fee: 1000,
        confirmations: 140,
        address: 'bc1q9h6tq3wlzr3wl0r8d8yv8p0n7nq6s5yq4x2k0f',
        time: DateTime(2026, 12, 2, 11),
      ),
    ],
    sidechains: [
      SidechainHistory(
        key: 'thunder',
        name: 'Thunder',
        slot: 9,
        transactions: [
          sideTx(fixtureWithdrawalTxid, -20001000, fee: 0.00001, time: yesterday, confirmations: 140),
          sideTx(
            '5e6f7a8b9c0d1e2f3a4b5c6d7e8f9a0b1c2d3e4f5a6b7c8d9e0f1a2b3c4d5e6f',
            3000000,
            time: DateTime(2026, 11, 28, 8),
          ),
        ],
        withdrawals: const [
          WithdrawalFacts(
            outpoint: '$fixtureWithdrawalTxid:0',
            mainAddress: 'bc1qwd7kz0yq9r9e0m4gq6c9p3rdh0f9u4yx5n2v8a',
            valueSats: 20000000,
            mainFeeSats: 10000,
            bundleId: fixtureLeadingBundle,
            bundleStatus: BundleStatus.pending,
            bundleHeight: 903300,
            votes: 1506,
            voteThreshold: 6048,
          ),
        ],
      ),
      SidechainHistory(
        key: 'zside',
        name: 'zSide',
        slot: 6,
        transactions: [
          sideTx(
            '0a0b0c0d0e0f101112131415161718191a1b1c1d1e1f202122232425262728',
            2300000,
            time: DateTime(2026, 11, 20, 10),
          ),
        ],
      ),
    ],
  );
}

const String fixtureLeadingBundle = 'a3d0aaaa000000000000000000000000000000000000000000000000000077b1';

/// The bundles of Thunder and zSide: one assembling, two in voting, one paid out and one failed.
List<ChainBundles> fixtureBundles() => [
  ChainBundles(
    key: 'thunder',
    name: 'Thunder',
    slot: 9,
    icon: SailSVGAsset.zap,
    bundles: [
      BundleRecord(
        m6id: txidOrder('3a90${'0' * 56}c11f'),
        height: 899300,
        status: BundleStatus.paidOut,
        time: DateTime(2026, 11, 21, 11, 5),
      ),
      BundleRecord(
        m6id: txidOrder('e91c${'0' * 56}02fa'),
        height: 901870,
        status: BundleStatus.pending,
        time: DateTime(2026, 11, 30, 9, 12),
      ),
      BundleRecord(
        m6id: txidOrder(fixtureLeadingBundle),
        height: 903300,
        status: BundleStatus.pending,
        time: DateTime(2026, 12, 9, 2, 10),
      ),
    ],
    votes: {txidOrder(fixtureLeadingBundle): 1506, txidOrder('e91c${'0' * 56}02fa'): 212},
    voteThreshold: 6048,
    leading: txidOrder(fixtureLeadingBundle),
    next: pb.WithdrawalBundle(
      present: true,
      totalValueSats: Int64(45000000),
      withdrawals: [for (var i = 0; i < 4; i++) pb.Withdrawal(valueSats: Int64(11250000))],
    ),
    contents: {
      txidOrder(fixtureLeadingBundle): pb.WithdrawalBundle(
        present: true,
        totalValueSats: Int64(65000000),
        totalMainFeesSats: Int64(70000),
        totalWeight: 4816,
        withdrawals: [for (var i = 0; i < 7; i++) pb.Withdrawal()],
      ),
      txidOrder('3a90${'0' * 56}c11f'): pb.WithdrawalBundle(present: true, totalValueSats: Int64(120000000)),
    },
    mine: fixtureActivity().map((i) => i.withdrawal).nonNulls.toList(),
  ),
  ChainBundles(
    key: 'zside',
    name: 'zSide',
    slot: 6,
    icon: SailSVGAsset.shield,
    bundles: [
      BundleRecord(
        m6id: txidOrder('77e2${'0' * 56}9b10'),
        height: 898115,
        status: BundleStatus.failed,
        time: DateTime(2026, 11, 12, 8, 3),
      ),
    ],
    voteThreshold: 6048,
  ),
];

/// The coins of Bitcoin and Thunder.
List<AccountUtxo> fixtureUtxos() => mergeUtxos(
  bitcoin: [
    UnspentOutput(
      output: '9c1e${'0' * 56}44d2:0',
      address: 'bc1qxy2kgdygjrsqtzq2n0yrf2493p83kkfjhx0wlh',
      valueSats: Int64(100000000),
      confirmations: 1204,
      receivedAt: Timestamp.fromDateTime(DateTime(2026, 10, 2, 10, 15)),
    ),
    UnspentOutput(
      output: 'b72a${'0' * 56}0f19:1',
      address: 'bc1q9h6tq3wlzr3wl0r8d8yv8p0n7nq6s5yq4x2k0f',
      valueSats: Int64(50000000),
      isChange: true,
      confirmations: 310,
      receivedAt: Timestamp.fromDateTime(DateTime(2026, 10, 24, 8, 40)),
    ),
  ],
  sidechains: [
    SidechainCoins(
      key: 'thunder',
      utxos: [
        SidechainUTXO(
          outpoint: '5e6f7a8b9c0d1e2f3a4b5c6d7e8f9a0b1c2d3e4f5a6b7c8d9e0f1a2b3c4d5e6f:1',
          address: 'tq8fthunderaddress2m4k',
          valueSats: 3000000,
          type: OutpointType.regular,
        ),
        SidechainUTXO(
          outpoint: '77d0${'0' * 56}a9e4:1',
          address: 'tq3rthunderaddress8hzd',
          valueSats: 30000000,
          type: OutpointType.deposit,
        ),
      ],
      transactions: [sideTx('5e6f7a8b9c0d1e2f3a4b5c6d7e8f9a0b1c2d3e4f5a6b7c8d9e0f1a2b3c4d5e6f', 3000000)],
    ),
  ],
);
