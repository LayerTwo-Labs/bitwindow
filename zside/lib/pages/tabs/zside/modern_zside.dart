import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/shell.dart';
import 'package:zside/pages/tabs/zside/modern_zside_panels.dart';
import 'package:zside/pages/tabs/zside/zside_melt_cast_page.dart';
import 'package:zside/pages/tabs/zside/zside_transfer_page.dart';
import 'package:zside/providers/cast_provider.dart';
import 'package:zside/providers/zside_provider.dart';
import 'package:zside/widgets/containers/tabs/zside_tab_widgets.dart';
import 'package:zside/zside_module.dart';

/// What the ZSide page shows first: the coins, or the melts and casts in progress.
enum ZSideLead { transfer, meltCast }

enum _Sort { confirmations, amount, address, txid }

/// The coins of ZSide, the actions on them, and the melts and casts in progress.
class ZSideView extends StatefulWidget {
  final ZSideLead lead;

  const ZSideView({super.key, required this.lead});

  @override
  State<ZSideView> createState() => _ZSideViewState();
}

class _ZSideViewState extends State<ZSideView> {
  final ZSideTransferTabViewModel _coins = ZSideTransferTabViewModel();
  final ZSideMeltCastViewModel _work = ZSideMeltCastViewModel();
  final GlobalKey _actions = GlobalKey();
  _Sort _sort = _Sort.amount;
  bool _ascending = true;

  @override
  void initState() {
    super.initState();
    _coins.searchController.addListener(_searchPrivate);
    if (widget.lead == ZSideLead.meltCast) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _leadWithMelt());
    }
  }

  @override
  void dispose() {
    _coins.dispose();
    _work.dispose();
    super.dispose();
  }

  bool get _empty {
    final zside = GetIt.I.get<ZSideProvider>();
    return _coins.balance == 0 && zside.unshieldedUTXOs.isEmpty && zside.shieldedUTXOs.isEmpty;
  }

  void _searchPrivate() => _coins.privateSearchController.text = _coins.searchController.text;

  void _leadWithMelt() {
    final page = _actions.currentContext;
    if (page != null && page.findAncestorStateOfType<ModernColumnsState>()?.oneColumn == false) {
      unawaited(_show(page, 'melt', (close) => MeltPanel(close: close)));
    }
  }

  Future<void> _show(BuildContext context, String id, Widget Function(Future<void> Function() close) panel) =>
      ModernColumns.show(context, id: id, phonePage: true, ofWallet: true, (context, close) => panel(close));

  void _sortBy(_Sort sort) => setState(() {
    _ascending = sort == _sort ? !_ascending : true;
    _sort = sort;
  });

  List<T> _sorted<T>(List<T> coins, Comparable<Object> Function(T coin) of) =>
      [...coins]..sort((a, b) => _ascending ? of(a).compareTo(of(b)) : of(b).compareTo(of(a)));

  Widget _coin({
    required BuildContext context,
    required String id,
    required String address,
    required double amount,
    required int confirmations,
    required SailSVGAsset icon,
    required String action,
    required Widget Function(Future<void> Function() close) panel,
  }) => ModernRow(
    key: ValueKey('${action.toLowerCase()}_$id'),
    icon: icon,
    title: zsideAmount(amount),
    titleColor: getCastColor(amount, SailTheme.of(context).colors),
    subtitle: [
      shortId(address),
      if (SailStyleValues.phoneLayout(context))
        '$confirmations conf'
      else
        '$confirmations confirmation${confirmations == 1 ? '' : 's'}',
    ].join(' · '),
    trailing: _RowAction(action),
    onTap: () => _show(context, '$action $id', panel),
  );

  Widget _menu(String key, List<SailMenuEntity> Function() items) => Builder(
    builder: (context) => ModernRoundButton(
      key: ValueKey(key),
      icon: SailSVGAsset.ellipsis,
      tooltip: 'More',
      onCard: true,
      onTap: () => openRowMenu(context, items()),
    ),
  );

  SailMenuItem _item(String label, FutureOr<void> Function() run) => SailMenuItem(
    onSelected: () => unawaited(Future.sync(run)),
    child: SailText.primary12(label),
  );

  Widget _transparent(BuildContext context) {
    final coins = _sorted(
      _coins.transparentUTXOs,
      (coin) => switch (_sort) {
        _Sort.confirmations => coin.confirmations,
        _Sort.amount => coin.amount,
        _Sort.address => coin.address,
        _Sort.txid => coin.txid,
      },
    );
    return ModernListSliver(
      title: 'Transparent UTXOs',
      trailing: _menu(
        'transparent_menu',
        () => [
          _item(
            'Send Transparent Coins',
            () => _show(
              context,
              'send transparent',
              (close) => ZSideSendPanel(
                title: 'Send Transparent Coins',
                max: () => _coins.maxTransparentSend,
                pay: _coins.payTransparent,
                close: close,
              ),
            ),
          ),
          _item(
            'Receive Transparent Coins',
            () => _show(
              context,
              'receive transparent',
              (close) => ZSideReceivePanel(
                title: 'Receive Transparent Coins',
                newAddress: GetIt.I.get<ZSideRPC>().getSideAddress,
                close: close,
              ),
            ),
          ),
          _item(
            'Copy Address',
            () => tryOrToast(context, 'Could not get a transparent address', () async {
              final address = await GetIt.I.get<ZSideRPC>().getSideAddress();
              if (context.mounted) {
                await copyValue(context, 'Address', address);
              }
            }),
          ),
        ],
      ),
      error: GetIt.I.get<ZSideProvider>().error,
      emptyText: _coins.searchController.text.isEmpty ? 'No transparent UTXOs' : 'No UTXO matches',
      itemCount: coins.length,
      itemBuilder: (context, i) => _coin(
        context: context,
        id: coins[i].raw,
        address: coins[i].address,
        amount: coins[i].amount,
        confirmations: coins[i].confirmations,
        icon: SailSVGAsset.coins,
        action: 'Shield',
        panel: (close) => ShieldPanel(coin: coins[i], close: close),
      ),
    );
  }

  Widget _private(BuildContext context) {
    final coins = _sorted(
      _coins.shieldedUTXOs,
      (coin) => switch (_sort) {
        _Sort.confirmations => coin.confirmations,
        _Sort.amount => coin.amount,
        _Sort.address => coin.address,
        _Sort.txid => coin.txid,
      },
    );
    return ModernListSliver(
      title: 'Private UTXOs',
      trailing: _menu(
        'private_menu',
        () => [
          _item(
            'Send Private Coins',
            () => _show(
              context,
              'send private',
              (close) => ZSideSendPanel(
                title: 'Send Private Coins',
                max: () => _coins.maxPrivateSend,
                pay: _coins.payPrivate,
                close: close,
              ),
            ),
          ),
          _item(
            'Receive Private Coins',
            () => _show(
              context,
              'receive private',
              (close) => ZSideReceivePanel(
                title: 'Receive Private Coins',
                address: _coins.zsideAddress.isEmpty ? null : _coins.zsideAddress,
                newAddress: GetIt.I.get<ZSideRPC>().getNewShieldedAddress,
                close: close,
              ),
            ),
          ),
          _item(
            'Copy Address',
            () => tryOrToast(context, 'Could not get a private address', () async {
              final known = _coins.zsideAddress;
              final address = known.isEmpty ? await GetIt.I.get<ZSideRPC>().getNewShieldedAddress() : known;
              if (context.mounted) {
                await copyValue(context, 'Address', address);
              }
            }),
          ),
        ],
      ),
      emptyText: _coins.searchController.text.isEmpty ? 'No private UTXOs' : 'No UTXO matches',
      itemCount: coins.length,
      itemBuilder: (context, i) => _coin(
        context: context,
        id: '${coins[i].txid}:${coins[i].outindex}',
        address: coins[i].address,
        amount: coins[i].amount,
        confirmations: coins[i].confirmations,
        icon: SailSVGAsset.shield,
        action: 'Deshield',
        panel: (close) => DeshieldPanel(coin: coins[i], close: close),
      ),
    );
  }

  Widget _progress(BuildContext context) => EachMinute(
    builder: (context) {
      final melts = _work.pendingMelts;
      final casts = [..._work.pendingNonEmptyBills]..sort((a, b) => a.executeTime.compareTo(b.executeTime));
      return ModernCard(
        title: 'In Progress',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (melts.isEmpty && casts.isEmpty) const ModernEmpty('No pending melts or casts'),
            for (final melt in melts)
              ModernRow(
                key: ValueKey('melt_${melt.utxo.raw}'),
                icon: SailSVGAsset.snowflake,
                accent: true,
                title: 'Melt ${zsideAmount(melt.utxo.amount)}',
                subtitle: '${shortId(melt.utxo.address)} · ${zsideRunTime(melt.executeTime)}',
                onTap: () => _show(
                  context,
                  'pending melt ${melt.utxo.raw}',
                  (close) => PendingMeltPanel(melt: melt, close: close),
                ),
              ),
            for (final bill in casts)
              ModernRow(
                key: ValueKey('bill_${bill.powerOf}'),
                icon: SailSVGAsset.boxes,
                accent: true,
                title: 'Cast ${zsideAmount(bill.castAmount.toDouble())}',
                subtitle: 'Bill ${bill.powerOf} of $maxCastFactor · ${zsideRunTime(bill.executeTime)}',
                onTap: () => _show(
                  context,
                  'pending cast ${bill.powerOf}',
                  (close) => PendingCastPanel(bill: bill, close: close),
                ),
              ),
          ],
        ),
      );
    },
  );

  Widget _actionRow(BuildContext context) => ModernActionRow(
    key: _actions,
    children: [
      ModernAction(
        icon: SailSVGAsset.shield,
        label: 'Shield',
        onTap: () => _show(context, 'shield', (close) => ShieldPanel(close: close)),
      ),
      ModernAction(
        icon: SailSVGAsset.eye,
        label: 'Deshield',
        onTap: () => _show(context, 'deshield', (close) => DeshieldPanel(close: close)),
      ),
      ModernAction(
        icon: SailSVGAsset.snowflake,
        label: 'Melt',
        onTap: () => _show(context, 'melt', (close) => MeltPanel(close: close)),
      ),
      ModernAction(
        icon: SailSVGAsset.boxes,
        label: 'Cast',
        onTap: () => _show(context, 'cast', (close) => CastPanel(close: close)),
      ),
    ],
  );

  Widget _deposit(BuildContext context) => ModernCard(
    padding: const EdgeInsets.symmetric(horizontal: modernCardPadding, vertical: 10),
    child: ModernRow(
      key: const ValueKey('deposit_coins'),
      icon: SailSVGAsset.arrowDown,
      title: 'Deposit Coins',
      subtitle: 'To get started, you must deposit coins to your sidechain',
      onTap: () => tryOrToast(
        context,
        'Could not move to deposit tab',
        () async => AutoTabsRouter.of(context).setActiveIndex(ShellTabIndex.of(ZSideModule()).parentChain),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => QtPage(
    child: ListenableBuilder(
      listenable: Listenable.merge([_coins, _work, GetIt.I.get<FormatterProvider>()]),
      builder: (context, _) => ModernToolPage(
        title: 'ZSide',
        search: ModernSearch(_coins.searchController, 'Search UTXOs...'),
        menuItems: (context) => sortMenuItems(
          const {
            _Sort.confirmations: 'confirmations',
            _Sort.amount: 'amount',
            _Sort.address: 'address',
            _Sort.txid: 'TXID',
          },
          selected: _sort,
          ascending: _ascending,
          onSelected: _sortBy,
        ),
        children: (context) => [
          _actionRow(context),
          if (_empty) _deposit(context),
          if (widget.lead == ZSideLead.meltCast) _progress(context),
          _transparent(context),
          _private(context),
          if (widget.lead == ZSideLead.transfer) _progress(context),
        ],
      ),
    ),
  );
}

/// What a tap on a coin does, before the chevron of its row.
class _RowAction extends StatelessWidget {
  final String label;

  const _RowAction(this.label);

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 12,
    children: [
      ModernText(label),
      SailSVG.fromAsset(
        SailSVGAsset.chevronRight,
        width: 14,
        height: 14,
        color: SailTheme.of(context).colors.textSecondary,
      ),
    ],
  );
}
