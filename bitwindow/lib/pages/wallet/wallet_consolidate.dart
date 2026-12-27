import 'package:bitwindow/pages/explorer/block_explorer_dialog.dart';
import 'package:bitwindow/pages/wallet/coin_hold.dart';
import 'package:bitwindow/pages/wallet/wallet_utxos.dart';
import 'package:bitwindow/providers/address_book_provider.dart';
import 'package:bitwindow/providers/coin_selection_provider.dart';
import 'package:bitwindow/providers/consolidation_provider.dart';
import 'package:bitwindow/providers/psbt_draft_provider.dart';
import 'package:bitwindow/providers/transactions_provider.dart';
import 'package:bitwindow/utils/consolidation.dart';
import 'package:bitwindow/utils/error_text.dart';
import 'package:bitwindow/widgets/v2_details.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/gen/wallet/v1/wallet.pb.dart';
import 'package:sidechain_core/utils/bitcoin_address.dart';

/// Why consolidation cannot run on [wallet], or null when it can.
///
/// Consolidation broadcasts on its own. A wallet that cannot sign on its own
/// must not start one, because the send fails after the coins already froze.
String? consolidationBlockReason(WalletData? wallet) {
  if (wallet == null) {
    return 'No wallet is active.';
  }
  if (wallet.isWatchOnly) {
    return 'This wallet is watch-only. It holds no private key, so BitWindow cannot sign a consolidation.';
  }
  if (wallet.isMultisig) {
    return 'This wallet is a multisig wallet. Each transaction needs a signature from every cosigner, '
        'so build the transaction in the Multisig Lounge instead.';
  }
  return null;
}

/// "1 coin" or "[count] coins".
String coinCountText(int count) => count == 1 ? '1 coin' : '$count coins';

/// "1 transaction" or "[count] transactions".
String transactionCountText(int count) => count == 1 ? '1 transaction' : '$count transactions';

/// One note for each reason [plan] leaves a selected coin out.
List<String> consolidationSkipNotes(ConsolidationPlan plan) => [
  for (final reason in ConsolidationSkipReason.values)
    if (plan.skippedFor(reason).length case final count when count > 0) _skipNote(reason, count),
];

String _skipNote(ConsolidationSkipReason reason, int count) {
  final one = count == 1;
  switch (reason) {
    case ConsolidationSkipReason.frozen:
      return one ? '1 coin is frozen. The plan leaves it out.' : '$count coins are frozen. The plan leaves them out.';
    case ConsolidationSkipReason.unconfirmed:
      return one
          ? '1 coin waits for its first confirmation. Another wallet sent it, so the plan leaves it out.'
          : '$count coins wait for their first confirmation. Another wallet sent them, so the plan leaves them out.';
    case ConsolidationSkipReason.tooSmall:
      return one
          ? '1 coin is worth less than the fee to spend it. The plan leaves it out.'
          : '$count coins are worth less than the fee to spend them. The plan leaves them out.';
    case ConsolidationSkipReason.unknownSize:
      return one
          ? '1 coin carries a script BitWindow cannot size. '
                'A transaction that holds it could pass the size limit, so the plan leaves it out.'
          : '$count coins carry a script BitWindow cannot size. '
                'A transaction that holds them could pass the size limit, so the plan leaves them out.';
    case ConsolidationSkipReason.alone:
      return 'The plan leaves out ${coinCountText(count)}, because no other selected coin can merge with '
          '${one ? 'it' : 'them'}. Select one more coin.';
  }
}

/// What the table selects before the user ticks a single coin.
enum ConsolidationSelection { limit, all, none }

/// The coins that the user selects to merge, their plan, and its start.
class ConsolidateViewModel extends BaseViewModel {
  TransactionProvider get _txProvider => GetIt.I<TransactionProvider>();
  CoinSelectionProvider get _coinSelection => GetIt.I<CoinSelectionProvider>();
  WalletReaderProvider get _walletReader => GetIt.I<WalletReaderProvider>();
  PsbtDraftProvider get _drafts => GetIt.I<PsbtDraftProvider>();
  ConsolidationProvider get consolidation => GetIt.I<ConsolidationProvider>();

  /// The values the size slider steps through, in satoshis.
  static const List<int> limitSteps = [1000, 5000, 10000, 50000, 100000, 500000, 1000000, 5000000, 10000000, 100000000];

  static const List<int> feeRates = [1, 2, 5, 10, 20, 50];

  int limitIndex = 4;
  int _feeRate = feeRates.first;
  bool _hideFrozen = false;
  ConsolidationSelection _base = ConsolidationSelection.limit;
  final Map<String, bool> _overrides = {};

  /// Why the last start failed, or null.
  String? failure;

  /// The holds as of the last change.
  late CoinHolds _holds;

  late final Listenable _sources = Listenable.merge([
    _txProvider,
    _coinSelection,
    consolidation,
    _drafts,
    GetIt.I<AddressBookProvider>(),
  ]);

  ConsolidateViewModel() {
    _readHolds();
    _sources.addListener(_onChange);
  }

  @override
  void dispose() {
    _sources.removeListener(_onChange);
    super.dispose();
  }

  void _onChange() {
    _readHolds();
    notifyListeners();
  }

  void _readHolds() => _holds = CoinHolds(frozen: _coinSelection.frozenOutpoints, locked: _drafts.lockedOutpoints);

  int get limitSats => limitSteps[limitIndex];

  int get feeRate => _feeRate;
  set feeRate(int value) {
    _feeRate = value;
    notifyListeners();
  }

  bool get hideFrozen => _hideFrozen;
  set hideFrozen(bool value) {
    _hideFrozen = value;
    notifyListeners();
  }

  List<UnspentOutput> get coins => _txProvider.utxos;

  /// Why consolidation cannot run on the active wallet, or null when it can.
  String? get blockReason => consolidationBlockReason(_walletReader.activeWallet);

  /// Why the coins or their freeze marks did not read. The rows then show the last good read, and the plan button is off.
  String? get readError => _txProvider.error ?? _coinSelection.error;

  /// True until the coins of the active wallet read, so an empty list does not show as a wallet with no coins.
  bool get coinsLoading => !_txProvider.coinsRead && _txProvider.error == null;

  bool isLocked(String outpoint) => _holds.of(outpoint) == CoinHold.locked;

  /// A frozen coin, or a coin a saved transaction spends. No consolidation takes one.
  bool isFrozen(String outpoint) => _holds.isHeld(outpoint);

  int get frozenCount => coins.where((c) => isFrozen(c.output)).length;

  List<UnspentOutput> get visibleCoins {
    final shown = coins.where((c) => !_hideFrozen || !isFrozen(c.output)).toList();
    shown.sort((a, b) => a.valueSats.compareTo(b.valueSats));
    return shown;
  }

  List<UnspentOutput> get coinsBelowLimit =>
      coins.where((c) => !isFrozen(c.output) && c.valueSats.toInt() <= limitSats).toList();

  /// The limit picks the coins. A tick or an untick beats the limit.
  bool isSelected(UnspentOutput coin) {
    if (isFrozen(coin.output)) {
      return false;
    }
    final override = _overrides[coin.output];
    if (override != null) {
      return override;
    }
    switch (_base) {
      case ConsolidationSelection.limit:
        return coin.valueSats.toInt() <= limitSats;
      case ConsolidationSelection.all:
        return true;
      case ConsolidationSelection.none:
        return false;
    }
  }

  List<UnspentOutput> get selectedCoins => coins.where(isSelected).toList();

  /// The output the consolidation pays to. It must match the address the send
  /// asks for, or the size and the fee read wrong.
  CoinScriptKind get _destinationKind {
    final wallet = _walletReader.activeWallet;
    if (wallet == null) {
      return CoinScriptKind.p2tr;
    }
    return destinationKindFor(wallet.defaultAddressType);
  }

  ConsolidationPlan get plan => planConsolidation(
    coins: selectedCoins,
    feeRateSatPerVbyte: _feeRate,
    frozenOutpoints: _holds.all,
    destinationKind: _destinationKind,
  );

  /// Selects by [base], and drops each tick of the user.
  void select(ConsolidationSelection base) {
    _base = base;
    _overrides.clear();
    notifyListeners();
  }

  void setLimit(int index) {
    limitIndex = index;
    select(ConsolidationSelection.limit);
  }

  void toggle(String outpoint, bool value) {
    _overrides[outpoint] = value;
    notifyListeners();
  }

  /// Why [start] waits for the last consolidation, or null.
  String? get waitReason => consolidation.running ? null : consolidation.startBlockReason;

  bool canStart(ConsolidationPlan plan) =>
      !plan.isEmpty && !consolidation.running && waitReason == null && !coinsLoading && readError == null;

  /// What a plan does with addresses, sizes and freeze marks.
  List<String> aboutNotes(ConsolidationPlan plan) => [
    'A new address for each transaction. Every address belongs to this wallet.',
    'A transaction stops at $consolidationTargetVbytes vB, below the $maxStandardTxVbytes vB standard limit. '
        'A legacy coin takes more space than a taproot coin, so the size caps a transaction, not the coin count.',
    'BitWindow freezes each coin until its transaction confirms. '
        'The wallet holds ${coinCountText(_coinsAfter(plan))} after this run. '
        'Run the flow again to merge them further.',
  ];

  /// The coins the wallet holds after every transaction confirms. Each merged
  /// coin becomes one output, and every coin outside the plan stays.
  int _coinsAfter(ConsolidationPlan plan) => coins.length - plan.coinCount + plan.transactionCount;

  Future<void> start() async {
    final walletId = _walletReader.activeWalletId;
    failure = blockReason ?? (walletId == null ? 'No wallet is active.' : null);
    notifyListeners();
    if (failure != null || walletId == null) {
      return;
    }
    try {
      await consolidation.start(walletId: walletId, plan: plan);
    } catch (e) {
      failure = errorText(e);
      notifyListeners();
    }
  }

  // Clear refuses while a run holds frozen coins, because those runs are the only record of them.
  bool get canClear => !consolidation.running && !consolidation.runs.any((r) => r.coinsFrozen);

  String get progressText =>
      'BitWindow sent ${consolidation.sentCount} of ${transactionCountText(consolidation.runs.length)}. '
      '${transactionCountText(consolidation.confirmedCount)} confirmed.';

  String statusLabel(ConsolidationRun run) => consolidation.isDropped(run)
      ? 'Not in mempool'
      : switch (run.status) {
          ConsolidationRunStatus.queued => 'Waits',
          ConsolidationRunStatus.sending => 'Sends',
          ConsolidationRunStatus.pending => 'In the mempool',
          ConsolidationRunStatus.confirmed => 'Confirmed',
          ConsolidationRunStatus.failed => 'Failed',
          ConsolidationRunStatus.stopped => 'Stopped',
        };
}

/// Merges many small coins into one, in transactions the standard size limit
/// caps.
class ConsolidateTab extends StatefulWidget {
  const ConsolidateTab({super.key});

  @override
  State<ConsolidateTab> createState() => _ConsolidateTabState();
}

class _ConsolidateTabState extends State<ConsolidateTab> {
  final ConsolidateViewModel _model = ConsolidateViewModel();

  ConsolidationProvider get _consolidation => _model.consolidation;
  FormatterProvider get _formatter => GetIt.I<FormatterProvider>();

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _model,
    builder: (context, child) => SailSkeletonizer(
      description: 'Waiting for enforcer to start and wallet to sync..',
      enabled: _model.coinsLoading,
      child: child!,
    ),
    child: Builder(builder: _tab),
  );

  Widget _tab(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([_model, _formatter]),
      builder: (context, child) {
        final blocked = _model.blockReason;
        if (blocked != null) {
          return SailCard(
            title: 'Consolidate',
            subtitle: 'Merge many small coins into one coin.',
            child: SailText.secondary13(blocked),
          );
        }

        if (!SailStyleValues.phoneLayout(context)) {
          final plan = _model.plan;
          final running = _consolidation.running;
          final waits = _model.waitReason;

          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _limitCard(),
                    const SizedBox(height: SailStyleValues.padding12),
                    Expanded(child: _coinsCard()),
                    if (_consolidation.runs.isNotEmpty) ...[
                      const SizedBox(height: SailStyleValues.padding12),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 280),
                        child: _ProgressCard(model: _model),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: SailStyleValues.padding12),
              SailSidePanel(
                title: 'Plan',
                child: SailColumn(
                  spacing: SailStyleValues.padding12,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_model.failure case final error?) SailInlineError(error),
                    SailRow(
                      spacing: SailStyleValues.padding12,
                      children: [
                        Expanded(child: SailText.secondary13('Fee Rate')),
                        SizedBox(
                          width: 130,
                          child: _FeeRateDropdown(
                            value: _model.feeRate,
                            onChanged: (value) => _model.feeRate = value ?? 1,
                          ),
                        ),
                      ],
                    ),
                    SailDetailGroup(
                      fill: SailDetailFill.canvas,
                      children: [
                        SailDetailLine(wrap: true, label: 'Coins', value: '${plan.coinCount}'),
                        SailDetailLine(wrap: true, label: 'Transactions', value: '${plan.transactionCount}'),
                        SailDetailLine(wrap: true, label: 'Largest Transaction', value: '${plan.largestVbytes} vB'),
                        SailDetailLine(wrap: true, label: 'Total Fee', value: _formatter.formatSats(plan.totalFeeSats)),
                        SailDetailLine(
                          wrap: true,
                          label: 'You Get',
                          value: _formatter.formatSats(plan.totalOutputSats),
                        ),
                      ],
                    ),
                    SailButton(
                      label: 'Consolidate ${plan.coinCount} Coins',
                      disabled: !_model.canStart(plan),
                      loading: running,
                      onPressed: _model.start,
                    ),
                    if (waits != null) SailText.secondary12(waits),
                    for (final note in _planNotes(plan)) SailText.secondary12(note),
                  ],
                ),
              ),
            ],
          );
        }

        return SingleChildScrollView(
          child: SailColumn(
            spacing: SailStyleValues.padding16,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _limitCard(),
              _coinsCard(),
              if (_consolidation.runs.isNotEmpty) _ProgressCard(model: _model),
              _planCard(),
            ],
          ),
        );
      },
    );
  }

  Widget _limitCard() {
    final belowLimit = _model.coinsBelowLimit;
    final belowSats = belowLimit.fold<int>(0, (sum, c) => sum + c.valueSats.toInt());
    final phone = SailStyleValues.phoneLayout(context);

    return SailCard(
      title: 'Coin Size Limit',
      subtitle: 'Select every coin below this value.',
      widgetHeaderEnd: phone ? null : SailText.primary15(_formatter.formatSats(_model.limitSats), bold: true),
      child: SailColumn(
        spacing: SailStyleValues.padding08,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SailSlider(
            showSteps: !phone,
            trackColor: phone ? SailTheme.of(context).colors.divider : null,
            value: _model.limitIndex.toDouble(),
            min: 0,
            max: (ConsolidateViewModel.limitSteps.length - 1).toDouble(),
            divisions: ConsolidateViewModel.limitSteps.length - 1,
            onChanged: (value) => _model.setLimit(value.round()),
          ),
          if (phone) ...[
            SailText.primary15(_formatter.formatSats(_model.limitSats), bold: true),
            SailText.secondary12(
              '${coinCountText(belowLimit.length)} ${belowLimit.length == 1 ? 'is' : 'are'} below the limit',
            ),
            SailText.secondary12(_formatter.formatSats(belowSats)),
          ] else
            SailRow(
              spacing: SailStyleValues.padding12,
              children: [
                Expanded(
                  child: SailText.secondary12(
                    '${coinCountText(belowLimit.length)} ${belowLimit.length == 1 ? 'is' : 'are'} below the limit',
                  ),
                ),
                SailText.secondary12(_formatter.formatSats(belowSats)),
              ],
            ),
        ],
      ),
    );
  }

  Widget _coinsCard() {
    final coins = _model.visibleCoins;
    final frozenCount = _model.frozenCount;
    final phone = SailStyleValues.phoneLayout(context);

    final table = SailTable(
      phoneColumns: const [0, 1, 2],
      shrinkWrap: phone,
      getRowId: (index) => coins[index].output,
      rowCount: coins.length,
      emptyPlaceholder: _model.coinsLoading ? null : 'This wallet holds no coins',
      headerBuilder: (context) => const [
        SailTableHeaderCell(name: ''),
        SailTableHeaderCell(name: 'Date'),
        SailTableHeaderCell(name: 'Amount', alignment: Alignment.centerRight),
        SailTableHeaderCell(name: 'Label'),
        SailTableHeaderCell(name: 'Coin'),
        SailTableHeaderCell(name: 'Address'),
      ],
      rowBuilder: (context, row, selected) {
        final coin = coins[row];
        final frozen = _model.isFrozen(coin.output);
        final (amount, unit) = splitAmountUnit(_formatter.formatSats(coin.valueSats.toInt()));

        return [
          SailTableCell(
            value: '',
            child: SailCheckbox(
              value: _model.isSelected(coin),
              enabled: !frozen,
              onChanged: frozen ? null : (value) => _model.toggle(coin.output, value),
            ),
          ),
          SailTableCell(value: coin.hasReceivedAt() ? formatTime(coin.receivedAt.toDateTime().toLocal()) : '—'),
          if (phone)
            SailTableCell(value: _formatter.formatSats(coin.valueSats.toInt()), monospace: true)
          else
            SailTableCell(value: amount, secondaryValue: unit, monospace: true, alignment: Alignment.centerRight),
          coinLabelCell(
            _model.isLocked(coin.output)
                ? 'Locked'
                : frozen
                ? 'Frozen'
                : coinLabel(coin),
            columnChars: 12,
          ),
          SailTableCell(
            value: '${coin.output.substring(0, 6)}..:${coin.output.split(':').last}',
            copyValue: coin.output,
          ),
          SailTableCell(
            value: shortenId(displayAddress(coin.address)),
            copyValue: displayAddress(coin.address),
            monospace: true,
          ),
        ];
      },
    );

    if (phone) {
      return SailCard(
        title: 'Coins',
        subtitle: '${_model.selectedCoins.length} of ${coinCountText(_model.coins.length)} selected',
        error: _model.readError,
        child: SailColumn(
          spacing: SailStyleValues.padding08,
          children: [
            SailRow(
              mainAxisSize: MainAxisSize.max,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                SailButton(
                  label: _model.hideFrozen ? 'Show Frozen ($frozenCount)' : 'Hide Frozen ($frozenCount)',
                  variant: ButtonVariant.ghost,
                  onPressed: () async => _model.hideFrozen = !_model.hideFrozen,
                ),
                SailButton(
                  label: 'Select All',
                  variant: ButtonVariant.ghost,
                  onPressed: () async => _model.select(ConsolidationSelection.all),
                ),
                SailButton(
                  label: 'Clear',
                  variant: ButtonVariant.ghost,
                  onPressed: () async => _model.select(ConsolidationSelection.none),
                ),
              ],
            ),
            table,
          ],
        ),
      );
    }

    return SailCard(
      title: 'Coins',
      subtitle: '${_model.selectedCoins.length} of ${coinCountText(_model.coins.length)} selected',
      error: _model.readError,
      bottomPadding: false,
      widgetHeaderEnd: SailRow(
        spacing: SailStyleValues.padding08,
        children: [
          SailCheckbox(
            value: _model.hideFrozen,
            label: 'Hide Frozen ($frozenCount)',
            onChanged: (value) => _model.hideFrozen = value,
          ),
          SailRowMenuButton(
            items: () => [
              SailMenuItem(
                onSelected: () => _model.select(ConsolidationSelection.all),
                child: SailText.primary12('Select All'),
              ),
              SailMenuItem(
                onSelected: () => _model.select(ConsolidationSelection.none),
                child: SailText.primary12('Clear'),
              ),
            ],
          ),
        ],
      ),
      child: table,
    );
  }

  List<String> _planNotes(ConsolidationPlan plan) => [
    ..._model.aboutNotes(plan),
    ...consolidationSkipNotes(plan),
  ];

  Widget _planCard() {
    final plan = _model.plan;
    final running = _consolidation.running;
    final waits = _model.waitReason;

    return SailCard(
      title: 'Plan',
      error: _model.failure,
      child: SailColumn(
        spacing: SailStyleValues.padding12,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SailRow(
            spacing: SailStyleValues.padding12,
            children: [
              Expanded(child: SailText.secondary13('Fee Rate')),
              SizedBox(
                width: 130,
                child: _FeeRateDropdown(value: _model.feeRate, onChanged: (value) => _model.feeRate = value ?? 1),
              ),
            ],
          ),
          _planRow('Coins', '${plan.coinCount}'),
          _planRow('Transactions', '${plan.transactionCount}'),
          _planRow('Largest Transaction', '${plan.largestVbytes} vB'),
          _planRow('Total Fee', _formatter.formatSats(plan.totalFeeSats)),
          _planRow('You Get', _formatter.formatSats(plan.totalOutputSats)),
          for (final note in _planNotes(plan)) _note(note),
          if (waits != null) _note(waits),
          SizedBox(
            width: double.infinity,
            child: SailButton(
              label: 'Consolidate ${plan.coinCount} Coins',
              disabled: !_model.canStart(plan),
              loading: running,
              onPressed: _model.start,
            ),
          ),
        ],
      ),
    );
  }

  Widget _planRow(String label, String value) => SailRow(
    spacing: SailStyleValues.padding12,
    children: [
      Expanded(child: SailText.secondary13(label)),
      SailText.primary13(value, bold: true),
    ],
  );

  Widget _note(String text) {
    if (SailStyleValues.phoneLayout(context)) {
      return SailText.secondary12(text);
    }
    final theme = SailTheme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(SailStyleValues.padding12),
      decoration: BoxDecoration(
        color: theme.colors.backgroundSecondary,
        borderRadius: context.sailTheme.chrome.radiusSmall,
      ),
      child: SailText.secondary12(text),
    );
  }
}

class _ProgressCard extends StatelessWidget {
  final ConsolidateViewModel model;

  const _ProgressCard({required this.model});

  @override
  Widget build(BuildContext context) {
    final formatter = GetIt.I<FormatterProvider>();
    final consolidation = model.consolidation;
    final runs = consolidation.runs;
    final phone = SailStyleValues.phoneLayout(context);

    final rows = SailColumn(
      spacing: phone ? 0 : SailStyleValues.padding08,
      withDivider: phone,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (phone)
          for (final run in runs)
            SailListRow(
              title: '${run.index + 1} of ${runs.length} · ${run.coinCount} coins',
              subtitle: '${formatter.formatSats(run.outputSats)} · ${model.statusLabel(run)}',
              trailing: SailRow(
                children: [
                  if (run.txid != null)
                    SailButton(
                      label: 'Show',
                      variant: ButtonVariant.ghost,
                      onPressed: () async => showTransactionDetails(context, run.txid!),
                    ),
                  if (consolidation.isDropped(run))
                    SailButton(
                      label: 'Send Again',
                      variant: ButtonVariant.ghost,
                      onPressed: () async => consolidation.sendAgain(run),
                    ),
                  if (run.canUnfreeze)
                    SailButton(
                      label: 'Unfreeze',
                      variant: ButtonVariant.ghost,
                      onPressed: () async => consolidation.unfreeze(run),
                    ),
                ],
              ),
            )
        else
          for (final run in runs)
            SailRow(
              spacing: SailStyleValues.padding12,
              children: [
                SizedBox(
                  width: 110,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SailText.primary13('${run.index + 1} of ${runs.length}'),
                      SailText.secondary12('${run.coinCount} coins'),
                    ],
                  ),
                ),
                SizedBox(width: 110, child: SailText.secondary13('${run.vbytes} vB')),
                Expanded(child: SailText.primary13(formatter.formatSats(run.outputSats))),
                StatusDotLabel(label: model.statusLabel(run), tone: _statusTone(run.status)),
                SizedBox(
                  width: 28,
                  child: run.txid != null || run.canUnfreeze
                      ? SailRowMenuButton(
                          filled: false,
                          items: () => [
                            if (run.txid != null)
                              SailMenuItem(
                                onSelected: () => showTransactionDetails(context, run.txid!),
                                child: SailText.primary12('Show'),
                              ),
                            if (consolidation.isDropped(run))
                              SailMenuItem(
                                onSelected: () async => consolidation.sendAgain(run),
                                child: SailText.primary12('Send Again'),
                              ),
                            if (run.canUnfreeze)
                              SailMenuItem(
                                onSelected: () async => consolidation.unfreeze(run),
                                child: SailText.primary12('Unfreeze'),
                              ),
                          ],
                        )
                      : null,
                ),
              ],
            ),
        for (final run in runs.where((r) => r.error != null))
          SailText.secondary12('Transaction ${run.index + 1}: ${run.error}'),
      ],
    );

    return SailCard(
      title: 'Consolidation Runs',
      subtitle: model.progressText,
      widgetHeaderEnd: phone
          ? SailRow(
              spacing: SailStyleValues.padding08,
              children: [
                if (consolidation.running)
                  SailButton(
                    label: 'Stop',
                    variant: ButtonVariant.outline,
                    onPressed: () async => consolidation.requestStop(),
                  ),
                if (model.canClear)
                  SailButton(
                    label: 'Clear',
                    variant: ButtonVariant.ghost,
                    onPressed: () async => consolidation.clear(),
                  ),
              ],
            )
          : consolidation.running || model.canClear
          ? SailRowMenuButton(
              items: () => [
                if (consolidation.running)
                  SailMenuItem(onSelected: () async => consolidation.requestStop(), child: SailText.primary12('Stop')),
                if (model.canClear)
                  SailMenuItem(onSelected: () async => consolidation.clear(), child: SailText.primary12('Clear')),
              ],
            )
          : null,
      child: phone ? rows : SingleChildScrollView(child: rows),
    );
  }

  SailStatusTone _statusTone(ConsolidationRunStatus status) => switch (status) {
    ConsolidationRunStatus.queued => SailStatusTone.neutral,
    ConsolidationRunStatus.sending || ConsolidationRunStatus.pending => SailStatusTone.warning,
    ConsolidationRunStatus.confirmed => SailStatusTone.success,
    ConsolidationRunStatus.failed => SailStatusTone.error,
    ConsolidationRunStatus.stopped => SailStatusTone.neutral,
  };
}

class _FeeRateDropdown extends StatelessWidget {
  final int value;
  final ValueChanged<int?> onChanged;

  const _FeeRateDropdown({required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) => SailDropdownButton<int>(
    value: value,
    items: ConsolidateViewModel.feeRates
        .map((rate) => SailDropdownItem<int>(value: rate, label: '$rate ${activeTicker.feeRate}'))
        .toList(),
    onChanged: onChanged,
  );
}
