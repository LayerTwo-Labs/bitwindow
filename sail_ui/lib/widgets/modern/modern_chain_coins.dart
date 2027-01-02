import 'package:collection/collection.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// True for a coin in a block that the chain does not let the wallet spend yet.
bool utxoMatures(SidechainUTXO utxo) => utxo.confirmed && !utxo.spendable && utxo.kind == UtxoKind.value;

/// The minutes that one mainchain block takes.
const int l1BlockMinutes = 10;

/// The mean seconds between L1 blocks, from the newest [count] intervals of [blocks]. Null with fewer than two blocks.
double? averageBlockSeconds(Iterable<({int height, int time})> blocks, {int count = 20}) {
  final newest = blocks.sorted((a, b) => b.height.compareTo(a.height)).take(count + 1).toList();
  if (newest.length < 2) {
    return null;
  }
  final seconds = (newest.first.time - newest.last.time) / (newest.first.height - newest.last.height);
  return seconds > 0 ? seconds : null;
}

/// The time that [blocks] L1 blocks take: "about 40 min", or "about 3 h" at 60 minutes or more. Null [blockSeconds]
/// uses the mainchain block time.
String aboutTime(int blocks, double? blockSeconds) {
  final minutes = (blocks * (blockSeconds ?? l1BlockMinutes * 60) / 60).round();
  return minutes < 60 ? 'about $minutes min' : 'about ${(minutes / 60).round()} h';
}

/// "1.0000,0000 ECX ready in 46 blocks (about 3 h)".
String maturingText(String amount, int blocks, double? blockSeconds) {
  final time = aboutTime(blocks, blockSeconds);
  return blocks == 1 ? '$amount ready in 1 block ($time)' : '$amount ready in $blocks blocks ($time)';
}

/// The deposits in [utxos] that still mature, with their L1 blocks left, the first to mature first.
List<({SidechainUTXO utxo, int blocks})> maturingDeposits(Iterable<SidechainUTXO> utxos) => [
  for (final utxo in utxos)
    if ((utxo.type, utxo.l1BlocksLeft) case (OutpointType.deposit, final blocks?) when blocks > 0)
      (utxo: utxo, blocks: blocks),
]..sort((a, b) => a.blocks.compareTo(b.blocks));

/// The Home card of a deposit that the sidechain does not let spend yet.
class MaturingDepositCard extends StatelessWidget {
  final String amount;
  final int blocks;

  /// The mean seconds between L1 blocks. Null uses the mainchain block time.
  final double? blockSeconds;
  final Future<void> Function() onOpen;

  const MaturingDepositCard({
    super.key,
    required this.amount,
    required this.blocks,
    required this.blockSeconds,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) => ModernCard(
    padding: const EdgeInsets.symmetric(horizontal: modernCardPadding, vertical: 6),
    child: ModernRow(
      icon: SailSVGAsset.hourglass,
      title: 'Deposit maturing',
      subtitle: maturingText(amount, blocks, blockSeconds),
      onTap: onOpen,
    ),
  );
}

/// Opens the details of [utxo] beside the page.
Future<void> openUtxo(BuildContext context, SidechainUTXO utxo, String title) => ModernColumns.show(
  context,
  id: 'utxo:${utxo.outpoint}',
  ofWallet: true,
  (context, close) => UtxoPanel(utxo: utxo, title: title, close: close),
);

/// What the coin [utxo] is. [sent] holds the transactions that this wallet sent, or null when the chain lists none.
/// The first output of a sent transaction is the payment, or change with [changeFirst].
String utxoTitle(SidechainUTXO utxo, Set<String>? sent, {bool changeFirst = false}) => switch (utxo.type) {
  _ when utxo.kind == UtxoKind.unknown => _otherTitle(utxo),
  _ when const {UtxoKind.swapOffer, UtxoKind.swapReserved, UtxoKind.swapProven}.contains(utxo.kind) => 'Swap',
  OutpointType.deposit => 'Deposit from ${activeTicker.name}',
  OutpointType.coinbase => 'Block Reward',
  OutpointType.unsuccessfulWithdrawal => 'Withdrawal Returned',
  OutpointType.payout => 'Payout',
  OutpointType.bitnameReservation => 'Bitname Reservation',
  OutpointType.bitname => 'Bitname',
  OutpointType.bitAsset => 'BitAsset',
  OutpointType.bitAssetControl => 'BitAsset Control',
  OutpointType.ammLpToken => 'Liquidity Share',
  OutpointType.regular when utxo.withdrawal => 'Withdrawal',
  OutpointType.regular when sent == null => 'Coin',
  OutpointType.regular =>
    sent!.contains(utxo.outpoint.split(':').first) && (changeFirst || !utxo.outpoint.endsWith(':0'))
        ? 'Change'
        : 'Received',
};

String _otherTitle(SidechainUTXO utxo) => switch (utxo) {
  BitAssetsUTXO(:final output) when (output['content'] as Map).containsKey('BitAssetReservation') =>
    'BitAsset Reservation',
  BitAssetsUTXO() => 'Auction Receipt',
  _ => 'Other Output',
};

String? _utxoState(SidechainUTXO utxo) => !utxo.confirmed
    ? 'Unconfirmed'
    : utxo.withdrawal
    ? 'In a Withdrawal'
    : utxoMatures(utxo)
    ? 'Maturing'
    : null;

/// The amount of [utxo] and its unit. A coin of an asset counts tokens, and a name or a reservation holds no amount.
(String, String) utxoAmount(SidechainUTXO utxo) => switch (utxo.type) {
  _ when utxo.kind == UtxoKind.unknown => ('', ''),
  OutpointType.bitAsset ||
  OutpointType.ammLpToken => (formatWithThousandSpacers(utxo.valueSats), utxo.valueSats == 1 ? 'token' : 'tokens'),
  OutpointType.bitAssetControl || OutpointType.bitname || OutpointType.bitnameReservation => ('', ''),
  _ => (walletAmountText(utxo.withdrawal ? utxo.lockedSats : utxo.valueSats), walletUnitText()),
};

int _bitcoinSats(SidechainUTXO utxo) => utxo.withdrawal
    ? utxo.lockedSats
    : utxoAmount(utxo).$2 == walletUnitText()
    ? utxo.valueSats
    : 0;

/// The transactions that this wallet sent, and those of them that withdraw coins.
typedef SentTransactions = ({Set<String> all, Set<String> withdrawals});

/// Null when the chain lists no transactions.
SentTransactions? _sentIds(SidechainTransactionsProvider transactions) => transactions.sidechainTransactions.isEmpty
    ? null
    : (
        all: {
          for (final tx in transactions.sidechainTransactions)
            if (tx.amount < 0) tx.txid,
        },
        withdrawals: {
          for (final tx in transactions.sidechainTransactions)
            if (tx.category == 'withdrawal') tx.txid,
        },
      );

// A shielded payment of ZSide leaves only its change in the transparent coins, and a withdrawal pays no address here.
String _coinTitle(SidechainUTXO utxo, SentTransactions? sent) => utxoTitle(
  utxo,
  sent?.all,
  changeFirst:
      GetIt.I.get<SidechainRPC>() is ZSideRPC || (sent?.withdrawals.contains(utxo.outpoint.split(':').first) ?? false),
);

/// What sorts the coins of a sidechain wallet.
enum _CoinSort { amount, type, output, address }

/// The coins of [transactions], the largest first. The tokens and the names stand last.
List<SidechainUTXO> _coins(
  SidechainTransactionsProvider transactions, {
  _CoinSort sort = _CoinSort.amount,
  bool ascending = false,
}) {
  final sent = _sentIds(transactions);
  int order(SidechainUTXO a, SidechainUTXO b) => switch (sort) {
    _CoinSort.amount => switch (_bitcoinSats(a).compareTo(_bitcoinSats(b))) {
      0 => a.valueSats.compareTo(b.valueSats),
      final order => order,
    },
    _CoinSort.type => _coinTitle(a, sent).compareTo(_coinTitle(b, sent)),
    _CoinSort.output => a.outpoint.compareTo(b.outpoint),
    _CoinSort.address => a.address.compareTo(b.address),
  };
  return [...transactions.utxos]..sort((a, b) => ascending ? order(a, b) : order(b, a));
}

class UtxoRow extends StatelessWidget {
  final SidechainUTXO utxo;
  final SentTransactions? sent;

  const UtxoRow({super.key, required this.utxo, required this.sent});

  String get _title => _coinTitle(utxo, sent);

  @override
  Widget build(BuildContext context) => ModernRow(
    icon: SailSVGAsset.coins,
    accent: !utxo.confirmed,
    title: _title,
    subtitle: [shortOutput(utxo.outpoint), ?_utxoState(utxo)].join(' · '),
    trailing: ModernAmount(utxoAmount(utxo).$1, utxoAmount(utxo).$2),
    onTap: () => openUtxo(context, utxo, _title),
  );
}

/// The largest coins of the sidechain wallet.
class YourUtxosCard extends StatelessWidget {
  static const int maxRows = 5;

  final SidechainTransactionsProvider transactions;

  const YourUtxosCard({super.key, required this.transactions});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([transactions, transactions.rpc, GetIt.I.get<FormatterProvider>()]),
    builder: (context, _) {
      final coins = transactions.utxosOfActiveWallet ? _coins(transactions) : const <SidechainUTXO>[];
      final waits = transactions.rpc.connected && !transactions.utxosOfActiveWallet;
      final sent = _sentIds(transactions);
      return ModernCard(
        key: const ValueKey('home_utxos'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ModernSectionHead(
              'Your UTXOs',
              size: 18,
              actions: [
                if (coins.isNotEmpty)
                  ModernLink.seeAll(
                    onTap: () => ModernColumns.show(
                      context,
                      id: 'utxos',
                      ofWallet: true,
                      (context, close) => UtxosPanel(transactions: transactions, close: close),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            if (transactions.utxosError case final error? when transactions.rpc.connected) ModernCardError(error),
            if (waits && transactions.utxosError == null)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: LoadingIndicator()),
              )
            else if (coins.isEmpty && !waits)
              const ModernEmpty('No UTXOs yet')
            else
              for (final utxo in coins.take(maxRows)) UtxoRow(key: ValueKey(utxo.outpoint), utxo: utxo, sent: sent),
          ],
        ),
      );
    },
  );
}

/// Every coin of the sidechain wallet.
class UtxosPanel extends StatefulWidget {
  final SidechainTransactionsProvider transactions;
  final Future<void> Function() close;

  const UtxosPanel({super.key, required this.transactions, required this.close});

  @override
  State<UtxosPanel> createState() => _UtxosPanelState();
}

class _UtxosPanelState extends State<UtxosPanel> {
  _CoinSort _sort = _CoinSort.amount;
  bool _ascending = false;

  void _sortBy(_CoinSort sort) => setState(() {
    _ascending = sort != _sort || !_ascending;
    _sort = sort;
  });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.transactions, widget.transactions.rpc, GetIt.I.get<FormatterProvider>()]),
    builder: (context, _) {
      final coins = _coins(widget.transactions, sort: _sort, ascending: _ascending);
      final sent = _sentIds(widget.transactions);
      return ModernPanel(
        title: 'Your UTXOs',
        close: widget.close,
        menuItems: () => sortMenuItems(
          {for (final sort in _CoinSort.values) sort: sort.name},
          selected: _sort,
          ascending: _ascending,
          onSelected: _sortBy,
        ),
        children: [
          if (widget.transactions.utxosError case final error? when widget.transactions.rpc.connected)
            ModernCardError(error),
          for (final utxo in coins) UtxoRow(key: ValueKey(utxo.outpoint), utxo: utxo, sent: sent),
        ],
      );
    },
  );
}

/// The details of one coin, which follow its changes.
class UtxoPanel extends StatefulWidget {
  final SidechainUTXO utxo;
  final String title;
  final Future<void> Function() close;

  const UtxoPanel({super.key, required this.utxo, required this.title, required this.close});

  @override
  State<UtxoPanel> createState() => _UtxoPanelState();
}

class _UtxoPanelState extends State<UtxoPanel> {
  late SidechainUTXO _last = widget.utxo;

  @override
  Widget build(BuildContext context) {
    final transactions = GetIt.I.get<SidechainTransactionsProvider>();
    return ListenableBuilder(
      listenable: Listenable.merge([transactions, GetIt.I.get<FormatterProvider>()]),
      builder: (context, _) {
        final current = transactions.utxos.firstWhereOrNull((u) => u.outpoint == widget.utxo.outpoint);
        _last = current ?? _last;
        return _panel(context, _last, spent: current == null);
      },
    );
  }

  Widget _panel(BuildContext context, SidechainUTXO utxo, {required bool spent}) {
    final (amount, unit) = utxoAmount(utxo);
    return ModernPanel(
      title: widget.title,
      close: widget.close,
      footer: ModernButton('Copy Output', onPressed: () => copyValue(context, 'Output', utxo.outpoint)),
      children: [
        const SizedBox(height: 8),
        if (amount.isNotEmpty) ...[
          FittedBox(fit: BoxFit.scaleDown, child: ModernText('$amount $unit', size: 40, bold: true)),
          const SizedBox(height: 20),
        ],
        ModernValueRow(
          'Status',
          !spent
              ? _utxoState(utxo) ?? 'Confirmed'
              : utxo.confirmed
              ? 'Spent'
              : 'No Longer in This Wallet',
        ),
        ModernValueRow('Output', shortOutput(utxo.outpoint), onTap: () => copyValue(context, 'Output', utxo.outpoint)),
        if (utxo.address.isNotEmpty) ...[
          const ModernGroupTitle('Address'),
          SailTappable(onTap: () => copyValue(context, 'Address', utxo.address), child: ModernAddress(utxo.address)),
        ],
      ],
    );
  }
}
