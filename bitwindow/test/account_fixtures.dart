import 'package:bitwindow/models/account_activity.dart';
import 'package:bitwindow/providers/accounts_provider.dart';
import 'package:fixnum/fixnum.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:sail_ui/sail_ui.dart';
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
            bundleId: 'a3d0aaaa0000000000000000000000000000000000000000000000000077b1',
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
