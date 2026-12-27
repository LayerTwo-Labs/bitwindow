import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/pages/router.gr.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/chain_navigator.dart';

/// The bundle that holds [withdrawal], or null while it waits for one.
String? withdrawalBundle(MyWithdrawal withdrawal, {required Set<String> proposed, required String? proposedM6id}) =>
    withdrawal.paidIn ?? (proposed.contains(withdrawal.outpoint) ? proposedM6id : null);

/// The status of a withdrawal in [bundle]. [hash] is the bundle hash to show, and [status] is its mainchain status.
String withdrawalStatus({
  required String? bundle,
  required String? hash,
  required BundleStatus? status,
  required int? votes,
  required int threshold,
}) {
  if (bundle == null || hash == null) {
    return 'Waiting for a bundle';
  }
  final id = shortenId(hash);
  if (status == BundleStatus.paidOut) {
    return 'Paid out in bundle $id';
  }
  if (status == BundleStatus.failed) {
    return 'Bundle $id failed';
  }
  if (votes == null) {
    return 'In bundle $id';
  }
  return 'In bundle $id · ${bundleVotes(votes, threshold)} votes';
}

/// Records the withdrawal [txid] in [sent]. Its coins are already out, so a failure shows as a notification and not as
/// a failed send.
Future<void> followWithdrawal(SentWithdrawals sent, String txid) async {
  try {
    await sent.add(txid);
  } catch (e) {
    GetIt.I.get<NotificationProvider>().add(
      title: 'Could not save the pending withdrawal',
      content: '$e',
      dialogType: DialogType.error,
    );
  }
}

/// One row of Your withdrawals.
class YourWithdrawalRow {
  final MyWithdrawal withdrawal;

  /// The bundle the row opens in Withdrawal Explorer, or null.
  final String? bundle;
  final String status;

  /// True while no sidechain block holds the withdrawal.
  final bool unconfirmed;

  const YourWithdrawalRow({
    required this.withdrawal,
    required this.bundle,
    required this.status,
    this.unconfirmed = false,
  });
}

/// YourWithdrawalsModel reads the withdrawals of this wallet and the bundle each one is in.
class YourWithdrawalsModel extends BaseViewModel {
  final SidechainRPC _rpc = GetIt.I.get<SidechainRPC>();
  final OrchestratorRPC _orchestrator = GetIt.I.get<OrchestratorRPC>();
  late final bool _ownsHistory = !GetIt.I.isRegistered<WithdrawalHistoryProvider>();
  late final WithdrawalHistoryProvider history = _ownsHistory
      ? WithdrawalHistoryProvider(slot: () => _rpc.chain.slot)
      : GetIt.I.get<WithdrawalHistoryProvider>();

  List<MyWithdrawal>? _mine;
  Set<String> _proposed = const {};
  String? _proposedM6id;
  List<MyWithdrawal> _unconfirmed = const [];
  String? readError;

  Timer? _timer;
  bool _reading = false;
  bool _disposed = false;

  /// Reads [unconfirmedRows] too.
  final bool unconfirmed;

  YourWithdrawalsModel({this.unconfirmed = false}) {
    history.addListener(notifyListeners);
    unawaited(refresh());
    _timer = Timer.periodic(explorerRefreshInterval, (_) => refresh());
  }

  bool get loaded => _mine != null;

  /// The withdrawals that no sidechain block holds. [rows] leaves them out.
  List<YourWithdrawalRow> get unconfirmedRows => [
    for (final withdrawal in _unconfirmed)
      YourWithdrawalRow(withdrawal: withdrawal, bundle: null, status: 'Unconfirmed', unconfirmed: true),
  ];

  /// The withdrawals that wait or sit in a bundle, then the paid ones, newest bundle first.
  List<YourWithdrawalRow> get rows {
    final mine = _mine;
    if (mine == null) {
      return const [];
    }
    final out = [
      for (final withdrawal in mine) _row(withdrawal),
    ];
    return out..sort((a, b) => _height(b).compareTo(_height(a)));
  }

  /// The [rows], where the rows of one bundle stand in the order of their outpoints. The node lists them in a random
  /// order.
  List<YourWithdrawalRow> get orderedRows => rows.sorted((a, b) {
    final byHeight = _height(b).compareTo(_height(a));
    return byHeight == 0 ? a.withdrawal.outpoint.compareTo(b.withdrawal.outpoint) : byHeight;
  });

  int _height(YourWithdrawalRow row) =>
      row.withdrawal.paidIn == null ? 1 << 62 : history.find(row.withdrawal.paidIn!)?.height ?? 0;

  YourWithdrawalRow _row(MyWithdrawal withdrawal) {
    final bundle = withdrawalBundle(withdrawal, proposed: _proposed, proposedM6id: _proposedM6id);
    final record = bundle == null ? null : history.find(bundle);
    return YourWithdrawalRow(
      withdrawal: withdrawal,
      bundle: bundle,
      status: withdrawalStatus(
        bundle: bundle,
        hash: record == null ? bundle : txidOrder(record.m6id),
        status: record?.status,
        votes: record == null ? null : history.votesOf(record.m6id),
        threshold: history.voteThreshold,
      ),
    );
  }

  /// Shows the bundle of [row] in Withdrawal Explorer.
  Future<void> open(YourWithdrawalRow row) async {
    final bundle = row.bundle;
    if (bundle == null) {
      return;
    }
    final record = history.find(bundle);
    if (record == null) {
      withdrawalExplorerView.value = 1;
    } else {
      history.reveal(record.m6id);
      withdrawalExplorerView.value = 0;
    }
    await GetIt.I.get<ChainNavigator>().openTab(const WithdrawalExplorerRoute());
  }

  Future<void> refresh() async {
    if (_reading) {
      return;
    }
    _reading = true;
    final before = (_mine, _proposed, _proposedM6id, readError, _unconfirmed);
    try {
      final walletId = unconfirmed ? GetIt.I.get<WalletReaderProvider>().activeWalletId : null;
      final waiting = walletId == null ? const <MyWithdrawal>[] : await SentWithdrawals(_rpc, walletId).waiting();
      final mine = await _rpc.myWithdrawals();
      final proposed = bundleOutpoints(await _rpc.callRAW('pending_withdrawal_bundle'));
      final next = await _orchestrator.explorer.getWithdrawals(_rpc.chain.registryKey);
      _mine = mine;
      _unconfirmed = withoutListed(waiting, mine);
      _proposed = proposed;
      _proposedM6id = next.bundle.present ? next.bundle.m6id : null;
      readError = null;
    } catch (e) {
      readError = e.toString();
    } finally {
      _reading = false;
    }
    if (_disposed) {
      return;
    }
    if (!const ListEquality<MyWithdrawal>().equals(before.$1, _mine) ||
        !const SetEquality<String>().equals(before.$2, _proposed) ||
        before.$3 != _proposedM6id ||
        before.$4 != readError ||
        !const ListEquality<MyWithdrawal>().equals(before.$5, _unconfirmed)) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    history.removeListener(notifyListeners);
    if (_ownsHistory) {
      history.dispose();
    }
    super.dispose();
  }
}

/// YourWithdrawals lists the withdrawals of this wallet. A click on a row shows its bundle.
class YourWithdrawals extends StatelessWidget {
  const YourWithdrawals({super.key});

  @override
  Widget build(BuildContext context) {
    return ViewModelBuilder<YourWithdrawalsModel>.reactive(
      viewModelBuilder: () => YourWithdrawalsModel(),
      builder: (context, model, child) {
        final rows = model.rows;
        return SailCard(
          title: 'Your Withdrawals',
          subtitle: SailStyleValues.phoneLayout(context) ? null : 'Newest first. A click on a row shows its bundle.',
          error: model.readError,
          bottomPadding: false,
          child: SailTable(
            shrinkWrap: true,
            getRowId: (index) => rows[index].withdrawal.outpoint,
            headerBuilder: (context) => const [
              SailTableHeaderCell(name: 'Amount'),
              SailTableHeaderCell(name: 'Mainchain Fee'),
              SailTableHeaderCell(name: 'Destination'),
              SailTableHeaderCell(name: 'Status', alignment: Alignment.centerRight),
            ],
            rowBuilder: (context, index, selected) {
              final row = rows[index];
              return [
                SailTableCell(value: explorerAmount(context, row.withdrawal.valueSats)),
                SailTableCell(value: explorerAmount(context, row.withdrawal.mainFeeSats)),
                SailTableCell(value: row.withdrawal.mainAddress, monospace: true),
                SailTableCell(value: row.status, alignment: Alignment.centerRight),
              ];
            },
            rowCount: rows.length,
            onRowTap: (rowId) {
              final row = rows.firstWhereOrNull((r) => r.withdrawal.outpoint == rowId);
              if (row != null) {
                unawaited(model.open(row));
              }
            },
            emptyPlaceholder: model.loaded
                ? 'No withdrawals yet.'
                : model.readError != null
                ? 'Cannot read your withdrawals'
                : 'Reading your withdrawals',
          ),
        );
      },
    );
  }
}
