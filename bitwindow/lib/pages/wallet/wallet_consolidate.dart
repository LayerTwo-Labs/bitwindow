import 'package:sidechain_core/utils/bitcoin_address.dart';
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
enum _SelectionBase { limit, all, none }

/// Merges many small coins into one, in transactions the standard size limit
/// caps.
class ConsolidateTab extends StatefulWidget {
  const ConsolidateTab({super.key});

  @override
  State<ConsolidateTab> createState() => _ConsolidateTabState();
}

class _ConsolidateTabState extends State<ConsolidateTab> {
  TransactionProvider get _txProvider => GetIt.I<TransactionProvider>();
  CoinSelectionProvider get _coinSelection => GetIt.I<CoinSelectionProvider>();
  ConsolidationProvider get _consolidation => GetIt.I<ConsolidationProvider>();
  WalletReaderProvider get _walletReader => GetIt.I<WalletReaderProvider>();
  FormatterProvider get _formatter => GetIt.I<FormatterProvider>();
  PsbtDraftProvider get _drafts => GetIt.I<PsbtDraftProvider>();
  AddressBookProvider get _addressBook => GetIt.I<AddressBookProvider>();

  /// The values the size slider steps through, in satoshis.
  static const List<int> limitSteps = [1000, 5000, 10000, 50000, 100000, 500000, 1000000, 5000000, 10000000, 100000000];

  int _limitIndex = 4;
  int _feeRate = 1;
  bool _hideFrozen = false;
  _SelectionBase _base = _SelectionBase.limit;
  final Map<String, bool> _overrides = {};
  String? _error;

  int get _limitSats => limitSteps[_limitIndex];

  List<UnspentOutput> get _coins => _txProvider.utxos;

  /// Why the coins or their freeze marks did not read. The rows then show the last good read, and the plan button is off.
  String? get _readError => _txProvider.error ?? _coinSelection.error;

  /// True until the coins of the active wallet read, so an empty list does not show as a wallet with no coins.
  bool get _coinsLoading => !_txProvider.coinsRead && _txProvider.error == null;

  /// The holds as of the last build.
  CoinHolds _holds = CoinHolds(frozen: {}, locked: {});

  bool _isLocked(String outpoint) => _holds.of(outpoint) == CoinHold.locked;

  /// A frozen coin, or a coin a saved transaction spends. No consolidation takes one.
  bool _isFrozen(String outpoint) => _holds.isHeld(outpoint);

  List<UnspentOutput> get _visibleCoins {
    final coins = _coins.where((c) => !_hideFrozen || !_isFrozen(c.output)).toList();
    coins.sort((a, b) => a.valueSats.compareTo(b.valueSats));
    return coins;
  }

  /// The limit picks the coins. A tick or an untick beats the limit.
  bool _isSelected(UnspentOutput coin) {
    if (_isFrozen(coin.output)) {
      return false;
    }
    final override = _overrides[coin.output];
    if (override != null) {
      return override;
    }
    switch (_base) {
      case _SelectionBase.limit:
        return coin.valueSats.toInt() <= _limitSats;
      case _SelectionBase.all:
        return true;
      case _SelectionBase.none:
        return false;
    }
  }

  List<UnspentOutput> get _selectedCoins => _coins.where(_isSelected).toList();

  /// The output the consolidation pays to. It must match the address the send
  /// asks for, or the size and the fee read wrong.
  CoinScriptKind get _destinationKind {
    final wallet = _walletReader.activeWallet;
    if (wallet == null) {
      return CoinScriptKind.p2tr;
    }
    return destinationKindFor(wallet.defaultAddressType);
  }

  ConsolidationPlan get _plan => planConsolidation(
    coins: _selectedCoins,
    feeRateSatPerVbyte: _feeRate,
    frozenOutpoints: _holds.all,
    destinationKind: _destinationKind,
  );

  void _setBase(_SelectionBase base) {
    setState(() {
      _base = base;
      _overrides.clear();
    });
  }

  void _toggle(String outpoint, bool value) {
    setState(() => _overrides[outpoint] = value);
  }

  Future<void> _start() async {
    final blocked = consolidationBlockReason(_walletReader.activeWallet);
    if (blocked != null) {
      setState(() => _error = blocked);
      return;
    }
    final walletId = _walletReader.activeWalletId;
    if (walletId == null) {
      setState(() => _error = 'No wallet is active.');
      return;
    }

    setState(() => _error = null);
    try {
      await _consolidation.start(walletId: walletId, plan: _plan);
    } catch (e) {
      if (mounted) {
        setState(() => _error = errorText(e));
      }
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _txProvider,
    builder: (context, child) => SailSkeletonizer(
      description: 'Waiting for enforcer to start and wallet to sync..',
      enabled: _coinsLoading,
      child: child!,
    ),
    child: Builder(builder: _tab),
  );

  Widget _tab(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([_txProvider, _coinSelection, _consolidation, _formatter, _drafts, _addressBook]),
      builder: (context, child) {
        _holds = CoinHolds(frozen: _coinSelection.frozenOutpoints, locked: _drafts.lockedOutpoints);
        final blocked = consolidationBlockReason(_walletReader.activeWallet);
        if (blocked != null) {
          return SailCard(
            title: 'Consolidate',
            subtitle: 'Merge many small coins into one coin.',
            child: SailText.secondary13(blocked),
          );
        }

        if (!SailStyleValues.phoneLayout(context)) {
          final plan = _plan;
          final running = _consolidation.running;
          final waits = running ? null : _consolidation.startBlockReason;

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
                        child: _ProgressCard(consolidation: _consolidation),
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
                    if (_error != null) SailInlineError(_error!),
                    SailRow(
                      spacing: SailStyleValues.padding12,
                      children: [
                        Expanded(child: SailText.secondary13('Fee rate')),
                        SizedBox(
                          width: 130,
                          child: _FeeRateDropdown(
                            value: _feeRate,
                            onChanged: (value) => setState(() => _feeRate = value ?? 1),
                          ),
                        ),
                      ],
                    ),
                    SailDetailGroup(
                      fill: SailDetailFill.canvas,
                      children: [
                        SailDetailLine(wrap: true, label: 'Coins', value: '${plan.coinCount}'),
                        SailDetailLine(wrap: true, label: 'Transactions', value: '${plan.transactionCount}'),
                        SailDetailLine(wrap: true, label: 'Largest transaction', value: '${plan.largestVbytes} vB'),
                        SailDetailLine(wrap: true, label: 'Total fee', value: _formatter.formatSats(plan.totalFeeSats)),
                        SailDetailLine(
                          wrap: true,
                          label: 'You get',
                          value: _formatter.formatSats(plan.totalOutputSats),
                        ),
                      ],
                    ),
                    SailButton(
                      label: 'Consolidate ${plan.coinCount} coins',
                      disabled: plan.isEmpty || running || waits != null || _coinsLoading || _readError != null,
                      loading: running,
                      onPressed: _start,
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
              if (_consolidation.runs.isNotEmpty) _ProgressCard(consolidation: _consolidation),
              _planCard(),
            ],
          ),
        );
      },
    );
  }

  Widget _limitCard() {
    final belowLimit = _coins.where((c) => !_isFrozen(c.output) && c.valueSats.toInt() <= _limitSats).toList();
    final belowSats = belowLimit.fold<int>(0, (sum, c) => sum + c.valueSats.toInt());
    final phone = SailStyleValues.phoneLayout(context);

    return SailCard(
      title: 'Coin size limit',
      subtitle: 'Select every coin below this value.',
      widgetHeaderEnd: phone ? null : SailText.primary15(_formatter.formatSats(_limitSats), bold: true),
      child: SailColumn(
        spacing: SailStyleValues.padding08,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SailSlider(
            showSteps: !phone,
            trackColor: phone ? SailTheme.of(context).colors.divider : null,
            value: _limitIndex.toDouble(),
            min: 0,
            max: (limitSteps.length - 1).toDouble(),
            divisions: limitSteps.length - 1,
            onChanged: (value) {
              _limitIndex = value.round();
              _setBase(_SelectionBase.limit);
            },
          ),
          if (phone) ...[
            SailText.primary15(_formatter.formatSats(_limitSats), bold: true),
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
    final coins = _visibleCoins;
    final frozenCount = _coins.where((c) => _isFrozen(c.output)).length;
    final phone = SailStyleValues.phoneLayout(context);

    final table = SailTable(
      phoneColumns: const [0, 1, 2],
      shrinkWrap: phone,
      getRowId: (index) => coins[index].output,
      rowCount: coins.length,
      emptyPlaceholder: _coinsLoading ? null : 'This wallet holds no coins',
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
        final frozen = _isFrozen(coin.output);
        final (amount, unit) = splitAmountUnit(_formatter.formatSats(coin.valueSats.toInt()));

        return [
          SailTableCell(
            value: '',
            child: SailCheckbox(
              value: _isSelected(coin),
              enabled: !frozen,
              onChanged: frozen ? null : (value) => _toggle(coin.output, value),
            ),
          ),
          SailTableCell(value: coin.hasReceivedAt() ? formatTime(coin.receivedAt.toDateTime().toLocal()) : '—'),
          if (phone)
            SailTableCell(value: _formatter.formatSats(coin.valueSats.toInt()), monospace: true)
          else
            SailTableCell(value: amount, secondaryValue: unit, monospace: true, alignment: Alignment.centerRight),
          coinLabelCell(
            _isLocked(coin.output)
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
        subtitle: '${_selectedCoins.length} of ${coinCountText(_coins.length)} selected',
        error: _readError,
        child: SailColumn(
          spacing: SailStyleValues.padding08,
          children: [
            SailRow(
              mainAxisSize: MainAxisSize.max,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                SailButton(
                  label: _hideFrozen ? 'Show frozen ($frozenCount)' : 'Hide frozen ($frozenCount)',
                  variant: ButtonVariant.ghost,
                  onPressed: () async => setState(() => _hideFrozen = !_hideFrozen),
                ),
                SailButton(
                  label: 'Select all',
                  variant: ButtonVariant.ghost,
                  onPressed: () async => _setBase(_SelectionBase.all),
                ),
                SailButton(
                  label: 'Clear',
                  variant: ButtonVariant.ghost,
                  onPressed: () async => _setBase(_SelectionBase.none),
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
      subtitle: '${_selectedCoins.length} of ${coinCountText(_coins.length)} selected',
      error: _readError,
      bottomPadding: false,
      widgetHeaderEnd: SailRow(
        spacing: SailStyleValues.padding08,
        children: [
          SailCheckbox(
            value: _hideFrozen,
            label: 'Hide frozen ($frozenCount)',
            onChanged: (value) => setState(() => _hideFrozen = value),
          ),
          SailRowMenuButton(
            items: () => [
              SailMenuItem(onSelected: () => _setBase(_SelectionBase.all), child: SailText.primary12('Select all')),
              SailMenuItem(onSelected: () => _setBase(_SelectionBase.none), child: SailText.primary12('Clear')),
            ],
          ),
        ],
      ),
      child: table,
    );
  }

  List<String> _planNotes(ConsolidationPlan plan) => [
    'A new address for each transaction. Every address belongs to this wallet.',
    'A transaction stops at $consolidationTargetVbytes vB, below the $maxStandardTxVbytes vB standard limit. '
        'A legacy coin takes more space than a taproot coin, so the size caps a transaction, not the coin count.',
    'BitWindow freezes each coin until its transaction confirms. '
        'The wallet holds ${coinCountText(_coinsAfter(plan))} after this run. '
        'Run the flow again to merge them further.',
    ...consolidationSkipNotes(plan),
  ];

  Widget _planCard() {
    final plan = _plan;
    final running = _consolidation.running;
    final waits = running ? null : _consolidation.startBlockReason;

    return SailCard(
      title: 'Plan',
      error: _error,
      child: SailColumn(
        spacing: SailStyleValues.padding12,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SailRow(
            spacing: SailStyleValues.padding12,
            children: [
              Expanded(child: SailText.secondary13('Fee rate')),
              SizedBox(
                width: 130,
                child: _FeeRateDropdown(value: _feeRate, onChanged: (value) => setState(() => _feeRate = value ?? 1)),
              ),
            ],
          ),
          _planRow('Coins', '${plan.coinCount}'),
          _planRow('Transactions', '${plan.transactionCount}'),
          _planRow('Largest transaction', '${plan.largestVbytes} vB'),
          _planRow('Total fee', _formatter.formatSats(plan.totalFeeSats)),
          _planRow('You get', _formatter.formatSats(plan.totalOutputSats)),
          for (final note in _planNotes(plan)) _note(note),
          if (waits != null) _note(waits),
          SizedBox(
            width: double.infinity,
            child: SailButton(
              label: 'Consolidate ${plan.coinCount} coins',
              disabled: plan.isEmpty || running || waits != null || _coinsLoading || _readError != null,
              loading: running,
              onPressed: _start,
            ),
          ),
        ],
      ),
    );
  }

  /// The coins the wallet holds after every transaction confirms. Each merged
  /// coin becomes one output, and every coin outside the plan stays.
  int _coinsAfter(ConsolidationPlan plan) => _coins.length - plan.coinCount + plan.transactionCount;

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
  final ConsolidationProvider consolidation;

  const _ProgressCard({required this.consolidation});

  @override
  Widget build(BuildContext context) {
    final formatter = GetIt.I<FormatterProvider>();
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
              subtitle: '${formatter.formatSats(run.outputSats)} · ${_statusLabel(run)}',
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
                      label: 'Send again',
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
                StatusDotLabel(label: _statusLabel(run), tone: _statusTone(run.status)),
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
                                child: SailText.primary12('Send again'),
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
      title: 'Consolidation runs',
      subtitle:
          'BitWindow sent ${consolidation.sentCount} of ${transactionCountText(runs.length)}. '
          '${transactionCountText(consolidation.confirmedCount)} confirmed.',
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
                if (_canClear)
                  SailButton(
                    label: 'Clear',
                    variant: ButtonVariant.ghost,
                    onPressed: () async => consolidation.clear(),
                  ),
              ],
            )
          : consolidation.running || _canClear
          ? SailRowMenuButton(
              items: () => [
                if (consolidation.running)
                  SailMenuItem(onSelected: () async => consolidation.requestStop(), child: SailText.primary12('Stop')),
                if (_canClear)
                  SailMenuItem(onSelected: () async => consolidation.clear(), child: SailText.primary12('Clear')),
              ],
            )
          : null,
      child: phone ? rows : SingleChildScrollView(child: rows),
    );
  }

  // Clear refuses while a run holds frozen coins, because those runs are the only record of them.
  bool get _canClear => !consolidation.running && !consolidation.runs.any((r) => r.coinsFrozen);

  SailStatusTone _statusTone(ConsolidationRunStatus status) => switch (status) {
    ConsolidationRunStatus.queued => SailStatusTone.neutral,
    ConsolidationRunStatus.sending || ConsolidationRunStatus.pending => SailStatusTone.warning,
    ConsolidationRunStatus.confirmed => SailStatusTone.success,
    ConsolidationRunStatus.failed => SailStatusTone.error,
    ConsolidationRunStatus.stopped => SailStatusTone.neutral,
  };

  String _statusLabel(ConsolidationRun run) {
    if (consolidation.isDropped(run)) {
      return 'Not in mempool';
    }
    switch (run.status) {
      case ConsolidationRunStatus.queued:
        return 'Waits';
      case ConsolidationRunStatus.sending:
        return 'Sends';
      case ConsolidationRunStatus.pending:
        return 'In the mempool';
      case ConsolidationRunStatus.confirmed:
        return 'Confirmed';
      case ConsolidationRunStatus.failed:
        return 'Failed';
      case ConsolidationRunStatus.stopped:
        return 'Stopped';
    }
  }
}

class _FeeRateDropdown extends StatelessWidget {
  final int value;
  final ValueChanged<int?> onChanged;

  const _FeeRateDropdown({required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) => SailDropdownButton<int>(
    value: value,
    items: const [
      1,
      2,
      5,
      10,
      20,
      50,
    ].map((rate) => SailDropdownItem<int>(value: rate, label: '$rate ${activeTicker.feeRate}')).toList(),
    onChanged: onChanged,
  );
}
