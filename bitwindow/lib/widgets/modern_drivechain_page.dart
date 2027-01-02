import 'package:bitwindow/models/account_activity.dart';
import 'package:bitwindow/models/modern_activity.dart';
import 'package:bitwindow/models/move_model.dart';
import 'package:bitwindow/pages/sidechains_page.dart';
import 'package:bitwindow/providers/accounts_provider.dart';
import 'package:bitwindow/providers/sidechain_provider.dart';
import 'package:bitwindow/sidechains/hosted_modules.dart';
import 'package:bitwindow/widgets/drivechain_activity.dart';
import 'package:bitwindow/widgets/modern_bmm.dart';
import 'package:bitwindow/widgets/modern_drivechain.dart';
import 'package:bitwindow/widgets/modern_move.dart';
import 'package:bitwindow/widgets/modern_moves.dart';
import 'package:bitwindow/widgets/modern_sidechains.dart';
import 'package:bitwindow/widgets/open_tool.dart';
import 'package:collection/collection.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// Everything that goes between L1 and the sidechains: the moves of the user, the events of every chain, and the
/// tools of BIP300. [drivechainFilter] limits the page to one chain.
class ModernDrivechainPage extends StatelessWidget {
  /// Shows in place of the content while the page cannot read the sidechains.
  final Widget? gate;

  /// Shows above the content.
  final List<Widget> notices;

  const ModernDrivechainPage({super.key, this.gate, this.notices = const []});

  @override
  Widget build(BuildContext context) {
    final phone = SailStyleValues.phoneLayout(context);
    if (gate case final gate?) {
      return ModernColumns(
        reserveSide: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const ModernPageHead('Drivechain'),
            for (final notice in notices)
              Padding(
                padding: const EdgeInsets.only(bottom: modernGap),
                child: notice,
              ),
            Expanded(child: gate),
          ],
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final oneColumn = phone || constraints.maxWidth < ModernColumns.twoColumnWidth;
        return ModernColumns(
          side: const DrivechainTools(),
          child: _BundleRequests(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ModernPageHead('Drivechain', actions: [_ChainFilter(phone: phone)]),
                  for (final notice in notices)
                    Padding(
                      padding: const EdgeInsets.only(bottom: modernGap),
                      child: notice,
                    ),
                  const _OnTheWay(),
                  const _Events(),
                  if (oneColumn) ...[const SizedBox(height: modernGap), const DrivechainTools()],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Opens the panel of [bundleRequest] beside the page.
class _BundleRequests extends StatefulWidget {
  final Widget child;

  const _BundleRequests({required this.child});

  @override
  State<_BundleRequests> createState() => _BundleRequestsState();
}

class _BundleRequestsState extends State<_BundleRequests> {
  @override
  void initState() {
    super.initState();
    bundleRequest.addListener(_schedule);
    _schedule();
  }

  @override
  void dispose() {
    bundleRequest.removeListener(_schedule);
    super.dispose();
  }

  void _schedule() {
    if (bundleRequest.value == null) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final request = bundleRequest.value;
      if (request == null || !mounted) {
        return;
      }
      bundleRequest.value = null;
      showBundles(context, slot: request.slot, m6id: request.m6id, toggle: false);
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// The chain that the page shows alone, or every chain.
class _ChainFilter extends StatelessWidget {
  /// The phone header names each chain that BitWindow hosts, so only another slot shows here.
  final bool phone;

  const _ChainFilter({required this.phone});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([drivechainFilter, GetIt.I.get<SidechainProvider>()]),
    builder: (context, _) {
      final theme = SailTheme.of(context);
      final slot = drivechainFilter.value;
      if (phone && (slot == null || hostedModules.any((m) => m.chain.slot == slot))) {
        return const SizedBox.shrink();
      }
      return SelectionContainer.disabled(
        child: Semantics(
          button: true,
          child: SailTappable(
            key: const ValueKey('drivechain_filter'),
            onTap: () async {
              if (slot != null) {
                drivechainFilter.value = null;
                return;
              }
              await openRowMenu(context, [
                for (final chain in moveChains())
                  SailMenuItem(
                    onSelected: () => drivechainFilter.value = chain.slot,
                    child: SailText.primary13(moveChainLabel(chain)),
                  ),
              ]);
            },
            borderRadius: BorderRadius.circular(modernControlHeight / 2),
            child: Container(
              height: modernControlHeight,
              padding: const EdgeInsets.symmetric(horizontal: 18),
              decoration: BoxDecoration(
                color: theme.colors.backgroundSecondary,
                borderRadius: BorderRadius.circular(modernControlHeight / 2),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 10,
                children: [
                  ModernText(slot == null ? 'All Chains' : slotLabel(slot)),
                  SailSVG.fromAsset(
                    slot == null ? SailSVGAsset.chevronDown : SailSVGAsset.x,
                    width: 12,
                    height: 12,
                    color: theme.colors.text,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// The deposits and withdrawals of the user that are not complete.
class _OnTheWay extends StatelessWidget {
  const _OnTheWay();

  @override
  Widget build(BuildContext context) {
    final accounts = GetIt.I.get<AccountsProvider>();
    return ListenableBuilder(
      listenable: Listenable.merge([accounts, drivechainFilter, GetIt.I.get<FormatterProvider>()]),
      builder: (context, _) {
        final slot = drivechainFilter.value;
        final moves = [
          for (final move in followReturns(accounts.history))
            if (move.pending && !move.dropped && !isWaitingDeposit(move) && (slot == null || move.slot == slot)) move,
        ];
        final error = accounts.readError;
        if (moves.isEmpty && error == null) {
          return const SizedBox.shrink();
        }
        return Padding(
          padding: const EdgeInsets.only(bottom: modernGap),
          child: ModernCard(
            key: const ValueKey('drivechain_yours'),
            title: 'Yours, on the Way',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (error != null) ModernCardError(error),
                for (final move in moves)
                  MoveRow(
                    key: ValueKey('yours_${move.id}'),
                    move: move,
                    named: slot == null,
                    onTap: () => ModernColumns.show(
                      context,
                      id: 'yours:${move.id}',
                      ofWallet: true,
                      (context, close) => LiveMoveReceipt(move: move, close: close),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The drivechain events, one tab for each kind.
class _Events extends StatefulWidget {
  const _Events();

  @override
  State<_Events> createState() => _EventsState();
}

class _EventsState extends State<_Events> {
  DrivechainActivityTab _tab = DrivechainActivityTab.overview;

  @override
  Widget build(BuildContext context) => ViewModelBuilder<DrivechainActivityViewModel>.reactive(
    viewModelBuilder: () => DrivechainActivityViewModel(),
    builder: (context, model, _) => ListenableBuilder(
      listenable: Listenable.merge([drivechainFilter, GetIt.I.get<AccountsProvider>()]),
      builder: (context, _) => _card(model, drivechainFilter.value),
    ),
  );

  Widget _card(DrivechainActivityViewModel model, int? slot) {
    final moves = walletMoves();
    final waiting = drivechainTabShowsDeposits(_tab) ? waitingDeposits(moves, slot) : const <ActivityItem>[];
    return ModernCard(
      key: const ValueKey('drivechain_events'),
      title: 'Drivechain Activity',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 4),
          ModernPillTabs(
            labels: [for (final tab in DrivechainActivityTab.values) tab.label],
            selected: _tab.index,
            onChanged: (i) => setState(() => _tab = DrivechainActivityTab.values[i]),
          ),
          const SizedBox(height: 8),
          DrivechainEventList(
            model: model,
            waiting: waiting,
            events: [
              for (final event in eventsBesides(drivechainEventsOf(model.events, _tab), waiting))
                if (slot == null || event.slot == slot) event,
            ],
            showChain: slot == null,
            own: OwnDrivechain(moves),
          ),
        ],
      ),
    );
  }
}

/// The tools for work between the chains.
class DrivechainTools extends StatelessWidget {
  const DrivechainTools({super.key});

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: GetIt.I.get<SidechainProvider>(), builder: (context, _) => _tools(context));

  Widget _tools(BuildContext context) {
    final servesFast = moveChains().any(MoveModel.servesFast);
    int? slot() => drivechainFilter.value;
    ModernRow tool(String title, SailSVGAsset icon, Future<void> Function()? onTap, {String? subtitle}) =>
        ModernRow(key: ValueKey('tool_$title'), icon: icon, title: title, subtitle: subtitle, onTap: onTap);
    return ModernCard(
      key: const ValueKey('drivechain_tools'),
      title: 'Other Actions',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          tool(
            'Your History',
            SailSVGAsset.clock,
            subtitle: 'Deposits and withdrawals',
            () => showMoves(context, slot: slot()),
          ),
          tool(
            'Fast Withdrawal',
            SailSVGAsset.zap,
            subtitle: 'From Thunder or BitNames II',
            servesFast
                ? () => showMove(
                    context,
                    fast: true,
                    chain:
                        moveChains().firstWhereOrNull((chain) => chain.slot == slot() && MoveModel.servesFast(chain)) ??
                        moveChains().firstWhereOrNull(MoveModel.servesFast),
                  )
                : null,
          ),
          tool(
            'BMM',
            SailSVGAsset.layers,
            subtitle: 'Bid to mine a sidechain block',
            () => showBmm(context, slot: slot()),
          ),
          tool('Withdrawal Explorer', SailSVGAsset.search, () => showBundles(context, slot: slot())),
          tool('M4 Explorer', SailSVGAsset.refreshCw, () => openWithdrawalAdmin(slot())),
          tool('Sidechain Activation', SailSVGAsset.badgeCheck, openSidechainActivation),
          tool('Sidechain Withdrawal Admin', SailSVGAsset.shield, () => openWithdrawalAdmin(slot())),
          tool('All Sidechains', SailSVGAsset.boxes, () => showSidechainList(context, slot: slot())),
        ],
      ),
    );
  }
}
