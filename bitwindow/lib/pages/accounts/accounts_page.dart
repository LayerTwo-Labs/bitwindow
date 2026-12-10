import 'dart:async';

import 'package:bitwindow/log_window.dart';
import 'package:bitwindow/pages/wallet/wallet_overview.dart';
import 'package:bitwindow/models/account_activity.dart';
import 'package:bitwindow/pages/accounts/account_parts.dart';
import 'package:bitwindow/pages/accounts/activity_page.dart';
import 'package:bitwindow/pages/accounts/activity_table.dart';
import 'package:bitwindow/pages/accounts/other_slots.dart';
import 'package:bitwindow/pages/accounts/bmm_tab.dart';
import 'package:bitwindow/pages/accounts/move_panel.dart';
import 'package:bitwindow/pages/accounts/utxo_table.dart';
import 'package:bitwindow/pages/accounts/withdrawal_explorer_tab.dart';
import 'package:bitwindow/pages/explorer/block_explorer_dialog.dart';
import 'package:bitwindow/pages/sidechains_page.dart';
import 'package:bitwindow/pages/accounts/accounts_tab_page.dart';
import 'package:bitwindow/pages/root_page.dart';
import 'package:bitwindow/pages/wallet/widgets/wallet_v2_parts.dart';
import 'package:bitwindow/providers/accounts_provider.dart';
import 'package:bitwindow/providers/sidechain_provider.dart';
import 'package:bitwindow/routing/router.dart';
import 'package:bitwindow/widgets/node_mode_chip.dart';
import 'package:collection/collection.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// The account the Accounts tab shows. Null shows all accounts.
final ValueNotifier<String?> selectedAccount = ValueNotifier<String?>(null);

/// The pending value of [accounts], such as "+0.0600,0000", or "—" for none.
String pendingText(int sats) => sats == 0 ? '—' : '${sats > 0 ? '+' : '-'}${walletAmountText(sats.abs())}';

/// "Today 17:58", or "31 Oct 18:42".
String lastActivityText(DateTime? time, DateTime now) =>
    time == null ? 'No activity' : '${activityRowDate(time, now)} ${walletRowTime(time)}';

/// The key of each account the activity of the Accounts tab opens, by row.
Future<void> openActivity({String? itemId}) async {
  ActivityPage.select(itemId);
  await GetIt.I.get<AppRouter>().navigate(SidechainsRoute(children: [const ActivityRoute()]));
}

/// The top card of the accounts home and of one account: total, key numbers, Send, Receive and Move.
class AccountStrip extends StatelessWidget {
  final String label;
  final int totalSats;
  final List<Widget> stats;
  final bool loading;

  /// True shows no total, because a balance read failed.
  final bool failed;
  final VoidCallback onSend;
  final VoidCallback onReceive;
  final VoidCallback onMove;

  const AccountStrip({
    super.key,
    required this.label,
    required this.totalSats,
    required this.stats,
    required this.onSend,
    required this.onReceive,
    required this.onMove,
    this.loading = false,
    this.failed = false,
  });

  @override
  Widget build(BuildContext context) {
    final formatter = GetIt.I<FormatterProvider>();
    return WalletStripScroll(
      child: SailStrip(
        lead: SailSkeletonizer(
          description: 'Waiting for the balance',
          enabled: loading,
          child: WalletAmountBlock(
            label: label,
            amount: failed ? '-' : formatter.formatSats(totalSats),
            sats: failed ? null : '${formatWithThousandSpacers(totalSats)} sats',
          ),
        ),
        stats: stats,
        actions: [
          SailButton(key: const Key('strip_send'), label: 'Send', onPressed: () async => onSend()),
          SailButton(
            key: const Key('strip_receive'),
            label: 'Receive',
            variant: ButtonVariant.secondary,
            onPressed: () async => onReceive(),
          ),
          SailButton(
            key: const Key('strip_move'),
            label: 'Move',
            variant: ButtonVariant.secondary,
            onPressed: () async => onMove(),
          ),
        ],
      ),
    );
  }
}

/// A card with a bold title, actions at the right, and a child of its own height.
class AccountsCard extends StatelessWidget {
  final String title;
  final List<Widget> actions;
  final String? error;
  final Widget child;

  const AccountsCard({super.key, required this.title, this.actions = const [], this.error, required this.child});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    return DecoratedBox(
      decoration: theme.chrome.panel(theme.colors),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Row(
                children: [
                  Expanded(child: SailText.primary16(title, bold: true)),
                  for (final action in actions) ...[const SizedBox(width: 8), action],
                ],
              ),
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8, right: 8),
                child: SailText.primary13(error!, color: theme.colors.error, overflow: TextOverflow.visible),
              ),
            const SizedBox(height: 8),
            Flexible(child: child),
          ],
        ),
      ),
    );
  }
}

/// The id of the last row of the accounts table.
const String addAccountRowId = 'add_account';

/// A menu item with an icon at the left.
SailMenuItem accountMenuItem(SailSVGAsset icon, String label, VoidCallback onSelected) => SailMenuItem(
  onSelected: onSelected,
  child: Builder(
    builder: (context) => Row(
      children: [
        SailSVG.fromAsset(icon, width: 14, height: 14, color: SailTheme.of(context).colors.text),
        const SizedBox(width: 10),
        SailText.primary13(label, bold: true),
      ],
    ),
  ),
);

/// The width of the Deposit and Withdraw buttons of a sidechain row.
const double _moveButtonsWidth = 200;

/// The id of the group label over the other slots.
const String otherSlotsRowId = 'other_slots';

/// The accounts of the active wallet, one row each, a row that opens the sidechain list, and [otherSlots].
class AccountsTable extends StatelessWidget {
  final AccountsProvider accounts;
  final DateTime now;

  /// Opens the Move panel from [from] to [to].
  final void Function(String from, String to) onMove;
  final VoidCallback onAdd;

  /// The active slots that are no account. Empty shows no Other slots group.
  final List<OtherSlot> otherSlots;

  const AccountsTable({
    super.key,
    required this.accounts,
    required this.now,
    required this.onMove,
    required this.onAdd,
    this.otherSlots = const [],
  });

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final rows = accounts.accounts;
    final watchOnly = GetIt.I<WalletReaderProvider>().activeWallet?.isWatchOnly ?? false;
    final slots = watchOnly ? const <OtherSlot>[] : otherSlots;
    final ids = [
      for (final a in rows) a.key,
      if (!watchOnly) addAccountRowId,
      if (slots.isNotEmpty) otherSlotsRowId,
      for (final s in slots) s.rowId,
    ];
    final slotById = {for (final s in slots) s.rowId: s};
    return SailTable(
      shrinkWrap: true,
      cellHeight: activityRowHeight,
      rowCount: ids.length,
      selectableRows: false,
      resizableColumns: false,
      getRowId: (i) => ids[i],
      sectionLabel: (i) => ids[i] == otherSlotsRowId ? 'Other slots' : null,
      rowHasMenu: (id) => id != addAccountRowId,
      onRowTap: (id) {
        if (id == addAccountRowId) {
          onAdd();
          return;
        }
        if (slotById.containsKey(id)) {
          return;
        }
        if (id == bitcoinAccountKey) {
          openWalletSubtab('Overview');
          return;
        }
        selectedAccount.value = id;
      },
      headerBuilder: (context) => const [
        SailTableHeaderCell(name: 'Sidechain', padding: chainHeaderPadding, sortable: false),
        SailTableHeaderCell(name: 'Status', padding: accountCellPadding, sortable: false),
        SailTableHeaderCell(name: 'Pending', padding: accountCellPadding, sortable: false),
        SailTableHeaderCell(name: 'Last activity', padding: accountCellPadding, sortable: false),
        SailTableHeaderCell(
          name: 'Balance',
          padding: accountCellPadding,
          alignment: Alignment.centerRight,
          sortable: false,
        ),
        SailTableHeaderCell(name: '', padding: accountCellPadding, sortable: false),
      ],
      rowBuilder: (context, row, selected) {
        if (slotById[ids[row]] case final slot?) {
          return _slotCells(context, slot);
        }
        if (row >= rows.length) {
          return [
            chainTitleCell(
              icon: SailSVGAsset.plus,
              name: 'Add new sidechain',
              detail: 'Opens the sidechain list: start, download, add or remove a sidechain.',
            ),
            const SailTableCell(value: '', padding: accountCellPadding),
            const SailTableCell(value: '', padding: accountCellPadding),
            const SailTableCell(value: '', padding: accountCellPadding),
            const SailTableCell(value: '', padding: accountCellPadding),
            SailTableCell(
              value: '',
              width: _moveButtonsWidth,
              padding: accountCellPadding,
              child: Align(
                alignment: Alignment.centerRight,
                child: SailSVG.fromAsset(
                  SailSVGAsset.chevronRight,
                  width: 14,
                  height: 14,
                  color: theme.colors.textSecondary,
                ),
              ),
            ),
          ];
        }
        final account = rows[row];
        final last = accounts.lastActivity(account.key);
        return [
          chainTitleCell(icon: account.icon, name: account.name, detail: account.kindLabel),
          statusTableCell(
            tone: account.nodeTone,
            status: account.nodeLabel,
            detail: account.height == null ? null : 'block ${formatWithThousandSpacers(account.height!)}',
            padding: accountCellPadding,
          ),
          SailTableCell(value: pendingText(account.pendingSats), padding: accountCellPadding),
          SailTableCell(
            value: last == null ? 'No activity' : activityRowDate(last, now),
            secondaryValue: last == null ? null : walletRowTime(last),
            padding: accountCellPadding,
          ),
          SailTableCell(
            value: account.balanceKnown ? walletAmountText(account.balanceSats) : '—',
            secondaryValue: walletUnitText(),
            alignment: Alignment.centerRight,
            padding: accountCellPadding,
          ),
          SailTableCell(
            value: '',
            width: _moveButtonsWidth,
            padding: accountCellPadding,
            child: account.isBitcoin
                ? null
                : Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      SailButton(
                        key: Key('deposit_${account.key}'),
                        label: 'Deposit',
                        variant: ButtonVariant.secondary,
                        onPressed: () async => onMove(bitcoinAccountKey, account.key),
                      ),
                      const SizedBox(width: 6),
                      SailButton(
                        key: Key('withdraw_${account.key}'),
                        label: 'Withdraw',
                        variant: ButtonVariant.secondary,
                        onPressed: () async => onMove(account.key, bitcoinAccountKey),
                      ),
                    ],
                  ),
          ),
        ];
      },
      contextMenuItems: (id) {
        if (slotById[id] case final slot?) {
          return sidechainMenuItems(context, slot: slot.slot, name: slot.name);
        }
        final account = accounts.account(id);
        if (account == null) {
          return const [];
        }
        if (account.isBitcoin) {
          return [
            accountMenuItem(SailSVGAsset.externalLink, 'Open Bitcoin', () => openWalletSubtab('Overview')),
            accountMenuItem(
              SailSVGAsset.arrowDownUp,
              'Move',
              () => onMove(bitcoinAccountKey, moveTargets(rows, bitcoinAccountKey).firstOrNull?.key ?? ''),
            ),
          ];
        }
        return sidechainMenuItems(
          context,
          slot: account.slot!,
          name: account.name,
          onMove: () => onMove(account.key, bitcoinAccountKey),
        );
      },
    );
  }

  List<SailTableCell> _slotCells(BuildContext context, OtherSlot slot) {
    final binary = slot.binary;
    final status = binary == null ? null : sidechainNodeStatus(binary);
    const none = SailTableCell(value: '—', padding: accountCellPadding);
    return [
      chainTitleCell(icon: slot.icon, name: slot.name, detail: 'Sidechain · slot ${slot.slot}'),
      if (status == null)
        none
      else
        statusTableCell(
          tone: status.tone,
          status: status.label,
          detail: status.detail ?? '—',
          padding: accountCellPadding,
        ),
      none,
      none,
      const SailTableCell(value: '—', alignment: Alignment.centerRight, padding: accountCellPadding),
      SailTableCell(
        value: '',
        width: _moveButtonsWidth,
        padding: accountCellPadding,
        child: binary == null ? null : _SlotButton(binary: binary),
      ),
    ];
  }
}

/// Start for a downloaded node that does not run, Download for one that is not downloaded, else nothing.
class _SlotButton extends StatelessWidget {
  final Sidechain binary;

  const _SlotButton({required this.binary});

  @override
  Widget build(BuildContext context) {
    final binaries = GetIt.I<BinaryProvider>();
    final localBuilds = !GetIt.I.isRegistered<NodeModeProvider>() || GetIt.I<NodeModeProvider>().localBuildsAvailable;
    final downloading =
        GetIt.I.isRegistered<DownloadProvider>() && GetIt.I<DownloadProvider>().statusFor(binary.type) != null;
    if (!localBuilds ||
        downloading ||
        binaries.isSidechainUp(binary) ||
        binaries.isInitializing(binary) ||
        binaries.isStopping(binary)) {
      return const SizedBox.shrink();
    }
    final download = !binary.isDownloaded;
    return Align(
      alignment: Alignment.centerRight,
      child: SailButton(
        key: Key('${download ? 'download' : 'start'}_slot_${binary.slot}'),
        label: download ? 'Download' : 'Start',
        variant: ButtonVariant.secondary,
        onPressed: () async {
          try {
            if (download) {
              await downloadSidechain(context, binaries, binary);
            } else {
              await startSidechainNode(binary);
            }
          } catch (e) {
            if (context.mounted) {
              showSailToast(
                context,
                'Could not ${download ? 'download' : 'start'} ${binary.name}: $e',
                variant: SailToastVariant.destructive,
              );
            }
          }
        },
      ),
    );
  }
}

/// The "…" menu of a sidechain account: open, move, deposit, node actions, withdrawals, details, settings and logs.
/// A slot with no account, [onMove] null, gets no Open, Move, Restart or Stop.
List<SailMenuEntity> sidechainMenuItems(
  BuildContext context, {
  required int slot,
  required String name,
  VoidCallback? onMove,
}) {
  final binaries = GetIt.I<BinaryProvider>();
  final binary = binaries.binaries.whereType<Sidechain>().firstWhereOrNull((b) => b.slot == slot);
  final info = GetIt.I.isRegistered<SidechainProvider>() ? GetIt.I<SidechainProvider>().sidechains[slot]?.info : null;
  final connection = binary == null ? null : sidechainConnection(binary);
  Future<void> run(String what, Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      if (context.mounted) {
        showSailToast(context, 'Could not $what $name: $e', variant: SailToastVariant.destructive);
      }
    }
  }

  final account = onMove != null;
  return [
    if (account && binary != null)
      accountMenuItem(
        SailSVGAsset.externalLink,
        'Open $name',
        () => unawaited(run('open', () => openSidechain(binary))),
      ),
    if (onMove != null) accountMenuItem(SailSVGAsset.arrowDownUp, 'Move', onMove),
    accountMenuItem(
      SailSVGAsset.arrowDown,
      'Deposit to an address',
      () => unawaited(showDepositModal(context, slot, info?.title ?? name)),
    ),
    if (binary != null) ...[
      if (binary.updateAvailable)
        accountMenuItem(
          SailSVGAsset.download,
          'Update $name',
          () => unawaited(run('update', () => binaries.update(binary))),
        ),
      if (account) ...[
        accountMenuItem(
          SailSVGAsset.refreshCw,
          'Restart $name',
          () => unawaited(run('restart', () => binaries.restart(binary))),
        ),
        accountMenuItem(
          SailSVGAsset.x,
          'Stop $name',
          () => unawaited(run('stop', () => binaries.stop(binary))),
        ),
      ],
    ],
    const SailMenuItemDivider(),
    accountMenuItem(SailSVGAsset.layers, 'See withdrawals', () => unawaited(openWithdrawalAdmin(slot))),
    if (info != null) ...[
      accountMenuItem(SailSVGAsset.info, 'Details', () => unawaited(showSidechainDetails(context, info))),
      if (info.chaintipTxid.isNotEmpty)
        accountMenuItem(
          SailSVGAsset.search,
          'Show chaintip transaction',
          () => unawaited(showTransactionDetails(context, info.chaintipTxid)),
        ),
    ],
    if (connection != null)
      accountMenuItem(
        SailSVGAsset.settings,
        'Node settings',
        () => unawaited(
          showThemedDialog(
            context: context,
            builder: (context) => ChainSettingsModal(connection: connection),
          ),
        ),
      ),
    if (binary != null)
      accountMenuItem(
        SailSVGAsset.menu,
        'Logs',
        () => unawaited(openLogWindow('${binary.name} Logs', binary.logPath(), binary.type)),
      ),
  ];
}

/// The banner over the Accounts tab while the Bitcoin wallet uses Electrum: a sidechain needs Bitcoin Core.
class CoreNeededBanner extends StatelessWidget {
  const CoreNeededBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(color: theme.colors.backgroundSecondary, borderRadius: theme.chrome.radius),
      child: Row(
        children: [
          SailSVG.fromAsset(SailSVGAsset.triangleAlert, width: 20, height: 20, color: theme.colors.text),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SailText.primary13('Sidechains need Bitcoin Core', bold: true),
                SailText.primary12(
                  'Your Bitcoin wallet uses Electrum. The first start downloads and checks the chain.',
                  color: theme.colors.textSecondary,
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          SailButton(
            key: const Key('start_core'),
            label: 'Start Bitcoin Core',
            variant: ButtonVariant.secondary,
            onPressed: () async => NodeModeChip.open(),
          ),
        ],
      ),
    );
  }
}

/// The Accounts tab: Overview, Withdrawal explorer and BMM.
class AccountsHome extends StatelessWidget {
  /// The clock of the date lines.
  final DateTime Function() now;

  const AccountsHome({super.key, this.now = DateTime.now});

  static const String overview = 'Overview';
  static const String withdrawalExplorer = 'Withdrawal explorer';
  static const String bmm = 'BMM';

  static final GlobalKey<InlineTabBarState> _tabs = GlobalKey<InlineTabBarState>();
  static String? _pending;

  /// Shows the tab [label] now, or when the tab bar next shows.
  static void open(String label) {
    final state = _tabs.currentState;
    final index = state?.widget.tabs.indexWhere((t) => t.label == label) ?? -1;
    if (state == null || index < 0) {
      _pending = label;
      return;
    }
    state.setIndex(index, null);
  }

  @override
  Widget build(BuildContext context) {
    final pending = _pending;
    _pending = null;
    const labels = [overview, withdrawalExplorer, bmm];
    return InlineTabBar(
      key: _tabs,
      initialIndex: pending == null ? 0 : labels.indexOf(pending),
      tabs: [
        SingleTabItem(
          label: overview,
          child: AccountsOverview(now: now),
        ),
        SingleTabItem(
          label: withdrawalExplorer,
          child: WithdrawalExplorerTab(now: now),
        ),
        SingleTabItem(
          label: bmm,
          child: BmmTab(now: now),
        ),
      ],
    );
  }
}

/// The newest rows the overview shows.
const int recentActivityCount = 8;

/// The Overview of the Accounts tab: the total of all accounts, the accounts, the newest activity and the coins.
class AccountsOverview extends StatefulWidget {
  /// The clock of the date lines.
  final DateTime Function() now;

  const AccountsOverview({super.key, this.now = DateTime.now});

  @override
  State<AccountsOverview> createState() => _AccountsOverviewState();
}

class _AccountsOverviewState extends State<AccountsOverview> {
  bool _moving = false;
  String _moveFrom = bitcoinAccountKey;
  String? _moveTo;
  bool _showAllSlots = false;
  final ClientSettings _settings = GetIt.I<ClientSettings>();

  @override
  void initState() {
    super.initState();
    unawaited(_loadShowAllSlots());
  }

  Future<void> _loadShowAllSlots() async {
    final setting = await _settings.getValue(ShowAllSlotsSetting());
    if (mounted) {
      setState(() => _showAllSlots = setting.value);
    }
  }

  Future<void> _setShowAllSlots(bool value) async {
    setState(() => _showAllSlots = value);
    try {
      await _settings.setValue(ShowAllSlotsSetting(newValue: value));
    } catch (e) {
      if (!mounted) {
        return;
      }
      setState(() => _showAllSlots = !value);
      showSailToast(context, 'Could not save the setting: $e', variant: SailToastVariant.destructive);
    }
  }

  void _move(String from, String? to) => setState(() {
    _moving = true;
    _moveFrom = from;
    _moveTo = to;
  });

  Future<void> _close() async => setState(() => _moving = false);

  /// The sources of the rows of the other slots.
  List<Listenable> get _slotSources => [
    if (GetIt.I.isRegistered<SidechainProvider>()) GetIt.I<SidechainProvider>(),
    GetIt.I<BinaryProvider>(),
    if (GetIt.I.isRegistered<DownloadProvider>()) GetIt.I<DownloadProvider>(),
    if (GetIt.I.isRegistered<SyncProvider>()) GetIt.I<SyncProvider>(),
  ];

  @override
  Widget build(BuildContext context) {
    final accounts = GetIt.I<AccountsProvider>();
    final reader = GetIt.I<WalletReaderProvider>();
    return ListenableBuilder(
      listenable: Listenable.merge([accounts, GetIt.I<FormatterProvider>(), if (_showAllSlots) ..._slotSources]),
      builder: (context, _) {
        final now = widget.now();
        final watchOnly = reader.activeWallet?.isWatchOnly ?? false;
        final last = accounts.lastActivity();
        final recent = accounts.activity.take(recentActivityCount).toList();
        final electrum = reader.activeWallet?.isElectrum ?? false;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (electrum) ...[const CoreNeededBanner(), const SizedBox(height: walletGap)],
            AccountStrip(
              label: 'All chains',
              totalSats: accounts.totalSats,
              loading: accounts.accounts.isEmpty || !accounts.accounts.first.loaded,
              failed: accounts.balanceError != null,
              stats: [
                SailStat(label: 'Pending', value: pendingText(accounts.pendingSats)),
                SailStat(label: 'In withdrawal bundles', value: walletAmountText(accounts.inBundleSats)),
                SailStat(
                  label: 'Sidechains',
                  value: accountsSummary(
                    sidechains: accounts.sidechainCount,
                    watchOnly: watchOnly,
                  ),
                ),
                SailStat(label: 'Last activity', value: last == null ? 'No activity' : formatTimeAgo(last, now)),
              ],
              onSend: () => openWalletSubtab('Send'),
              onReceive: () => openWalletSubtab('Receive'),
              onMove: () => _move(bitcoinAccountKey, null),
            ),
            const SizedBox(height: walletGap),
            Expanded(
              child: SailPageWithPanel(
                narrowWidth: walletNarrowWidth,
                panel: _moving
                    ? MovePanel(key: ValueKey('$_moveFrom>$_moveTo'), from: _moveFrom, to: _moveTo, onClose: _close)
                    : null,
                child: CustomScrollView(
                  slivers: [
                    SliverToBoxAdapter(
                      child: AccountsCard(
                        key: const Key('accounts_card'),
                        title: 'Sidechains',
                        actions: [
                          if (!watchOnly) ...[
                            SailText.secondary12('Show all slots'),
                            SailSwitch(
                              key: const Key('show_all_slots'),
                              value: _showAllSlots,
                              onChanged: (value) => unawaited(_setShowAllSlots(value)),
                            ),
                          ],
                        ],
                        child: AccountsTable(
                          accounts: accounts,
                          now: now,
                          onMove: _move,
                          onAdd: () => unawaited(openSidechainSlots()),
                          otherSlots: _showAllSlots ? otherSlots(accounts) : const [],
                        ),
                      ),
                    ),
                    const SliverToBoxAdapter(child: SizedBox(height: walletGap)),
                    SliverToBoxAdapter(
                      child: AccountsCard(
                        title: 'Recent activity',
                        error: accounts.readError,
                        actions: [
                          SailButton(
                            key: const Key('see_all_activity'),
                            label: 'See all activity',
                            variant: ButtonVariant.ghost,
                            small: true,
                            onPressed: () async => openActivity(),
                          ),
                        ],
                        child: SailSkeletonizer(
                          description: 'Waiting for the wallet history',
                          enabled: !accounts.activityLoaded,
                          child: ActivityTable(
                            items: recent,
                            now: now,
                            shrinkWrap: true,
                            emptyText: accounts.activityLoaded ? 'No activity yet' : null,
                            onTap: (item) => unawaited(openActivity(itemId: item.id)),
                          ),
                        ),
                      ),
                    ),
                    const SliverToBoxAdapter(child: SizedBox(height: walletGap)),
                    SliverSailTable(
                      minHeight: 0,
                      child: AccountsCard(
                        key: const Key('utxos_card'),
                        title: 'UTXOs',
                        child: AccountUtxoTable(
                          utxos: accounts.utxos,
                          now: now,
                          emptyText: 'No coins yet',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// A maturing amount without padding zeros, e.g. '250' or '1 234 sats'.
String compactMaturing(double btc, BitcoinUnit unit) {
  if (unit == BitcoinUnit.btc && btc == btc.truncateToDouble()) {
    return '${btc.toInt()}';
  }
  return formatBitcoinWithUnit(btc, unit);
}

/// The left end of the status bar: "2.1100,0000 ECX in 3 accounts".
class AccountsStatusBalance extends StatelessWidget {
  const AccountsStatusBalance({super.key});

  @override
  Widget build(BuildContext context) {
    final accounts = GetIt.I<AccountsProvider>();
    final formatter = GetIt.I<FormatterProvider>();
    final balance = GetIt.I.isRegistered<BalanceProvider>() ? GetIt.I<BalanceProvider>() : null;
    return ListenableBuilder(
      listenable: Listenable.merge([accounts, formatter, ?balance]),
      builder: (context, _) {
        if (accounts.accounts.isEmpty || GetIt.I<WalletReaderProvider>().hasNoWallet) {
          return SailText.secondary12('No wallet');
        }
        final count = accounts.accounts.length;
        final error = accounts.balanceError;
        final total = error == null ? formatter.formatSats(accounts.totalSats) : '-';
        final maturing = error == null ? balance?.maturingBalance ?? 0 : 0.0;
        final maturingText = maturing > 0 ? ' (+${compactMaturing(maturing, formatter.currentUnit)} maturing)' : '';
        return SailTooltip(
          message: error == null ? 'Total of every chain' : 'Could not read the balance: $error',
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SailStatusDot(tone: error == null ? SailStatusTone.neutral : SailStatusTone.error),
              const SizedBox(width: 8),
              SailText.secondary12('$total on $count chain${count == 1 ? '' : 's'}$maturingText'),
            ],
          ),
        );
      },
    );
  }
}
