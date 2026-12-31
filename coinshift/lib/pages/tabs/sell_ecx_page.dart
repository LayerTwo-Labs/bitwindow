import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:coinshift/widgets/swap/export_descriptor_dialog.dart';
import 'package:coinshift/widgets/swap/modern_sell.dart';
import 'package:coinshift/widgets/swap/swap_view.dart';
import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// The maker side of ECX-for-BTC swaps: our offers, their reservations and the BTC they received.
@RoutePage()
class SellEcxPage extends StatelessWidget {
  const SellEcxPage({super.key});

  @override
  Widget build(BuildContext context) {
    final classic = SailTheme.of(context).isClassic;
    return QtPage(
      child: ViewModelBuilder<SellEcxViewModel>.reactive(
        viewModelBuilder: () => GetIt.I.get<SellEcxViewModel>(),
        disposeViewModel: false,
        onViewModelReady: (model) => model.attach(),
        onDispose: (model) => model.detach(),
        builder: (context, model, _) {
          if (!classic) {
            return SellEcxView(model: model);
          }
          final panel = _panel(context, model);
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: SailColumn(
                  spacing: SailStyleValues.padding12,
                  children: [
                    _SellHeader(model: model),
                    Expanded(flex: 3, child: _OffersCard(model: model)),
                    Expanded(flex: 3, child: _MakerReservationsCard(model: model)),
                    Expanded(flex: 2, child: _BtcBalanceCard(model: model)),
                  ],
                ),
              ),
              if (panel != null) ...[const SizedBox(width: SailStyleValues.padding12), panel],
            ],
          );
        },
      ),
    );
  }

  Widget? _panel(BuildContext context, SellEcxViewModel model) {
    switch (model.panel) {
      case SellPanel.create:
      case SellPanel.modify:
        return SailSidePanel(
          title: model.panel == SellPanel.create ? 'Create Offer' : 'Modify Offer',
          onClose: () async => model.closePanel(),
          child: _OfferForm(model: model),
        );
      case SellPanel.offer:
        final offer = model.selectedOffer;
        if (offer == null) return null;
        return SailSidePanel(
          title: 'Offer ${offer.shortId}',
          onClose: () async => model.closePanel(),
          child: _OfferDetails(model: model, offer: offer),
        );
      case SellPanel.reservation:
        final row = model.selectedReservation;
        if (row == null) return null;
        return SailSidePanel(
          title: 'Reservation ${row.shortId}',
          onClose: () async => model.closePanel(),
          child: _MakerReservationDetails(model: model, row: row),
        );
      case SellPanel.closed:
        return null;
    }
  }
}

class _SellHeader extends StatelessWidget {
  final SellEcxViewModel model;

  const _SellHeader({required this.model});

  @override
  Widget build(BuildContext context) {
    final b = model.balance;
    final btc = model.btcBalance;
    final theme = SailTheme.of(context);
    return SailColumn(
      spacing: SailStyleValues.padding04,
      children: [
        Wrap(
          spacing: SailStyleValues.padding16,
          runSpacing: SailStyleValues.padding04,
          children: [
            SailText.primary13('Available ${b == null ? '—' : swapAmount(b.availableSats)} ECX'),
            SailText.primary13('Locked in swaps ${b == null ? '—' : swapAmount(b.lockedInSwapsSats)} ECX'),
            SailText.primary13('BTC received ${btc == null ? '—' : swapAmount(btc.receivedSats)} BTC'),
            if (btc != null) SailText.secondary13('pending ${swapAmount(btc.pendingSats)} BTC'),
            SailText.secondary13(swapBtcTipLine(model.btcTip, tag: model.btcTag)),
          ],
        ),
        if (model.failure != null) SailText.secondary13(model.failure!, color: theme.colors.error),
        if (model.actionError != null) SailText.secondary13(model.actionError!, color: theme.colors.error),
        if (model.actionMessage != null) SailText.secondary13(model.actionMessage!),
      ],
    );
  }
}

class _OffersCard extends StatelessWidget {
  final SellEcxViewModel model;

  const _OffersCard({required this.model});

  @override
  Widget build(BuildContext context) {
    final offers = model.offers;
    final tip = model.btcTip;
    final inUse = offers.where((o) => o.addressInUse).toList();
    return SailCard(
      title: 'My Offers',
      widgetHeaderEnd: SailButton(
        label: 'Create Offer',
        variant: ButtonVariant.outline,
        onPressed: () async => model.openCreate(),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final o in inUse)
            SailText.secondary13('${o.shortId}: $swapAddressInUseText', color: SailTheme.of(context).colors.orange),
          Expanded(
            child: SailTable(
              getRowId: (i) => offers[i].id,
              selectedRowId: model.panel == SellPanel.offer ? model.selectedId : null,
              onSelectedRow: (id) => id == null ? model.closePanel() : model.selectOffer(id),
              headerBuilder: (context) => const [
                SailTableHeaderCell(name: 'State'),
                SailTableHeaderCell(name: 'Offer'),
                SailTableHeaderCell(name: 'ECX', alignment: Alignment.centerRight),
                SailTableHeaderCell(name: 'BTC', alignment: Alignment.centerRight),
                SailTableHeaderCell(name: 'Price (BTC/ECX)', alignment: Alignment.centerRight),
                SailTableHeaderCell(name: 'Bond'),
                SailTableHeaderCell(name: 'Window'),
                SailTableHeaderCell(name: 'Confs'),
                SailTableHeaderCell(name: 'Lifetime'),
                SailTableHeaderCell(name: 'L2 Burials'),
              ],
              rowBuilder: (context, i, selected) {
                final o = offers[i];
                return [
                  SailTableCell(value: o.displayState),
                  SailTableCell(value: o.shortId, copyValue: o.id, monospace: true),
                  SailTableCell(value: swapAmount(o.escrowSats), alignment: Alignment.centerRight),
                  SailTableCell(value: swapAmount(o.terms.btcSats), alignment: Alignment.centerRight),
                  SailTableCell(value: swapPrice(o.priceBtcPerEcx), alignment: Alignment.centerRight),
                  SailTableCell(value: swapBond(o.terms.bondSats, o.bondPercent)),
                  SailTableCell(value: '${o.terms.window}'),
                  SailTableCell(value: '${o.terms.minConfs}'),
                  SailTableCell(value: swapHeightLeft(o.terms.reserveUntil, tip)),
                  SailTableCell(value: '${o.l2Burials}'),
                ];
              },
              contextMenuItems: (id) => [
                SailMenuItem(onSelected: () async => model.cancelOffer(id), child: SailText.primary12('Cancel')),
                SailMenuItem(onSelected: () async => model.openModify(id), child: SailText.primary12('Modify')),
                SailMenuItem(
                  onSelected: () async => model.showExport(context, id),
                  child: SailText.primary12('Export Descriptor'),
                ),
              ],
              rowCount: offers.length,
              emptyPlaceholder: 'No offers',
            ),
          ),
        ],
      ),
    );
  }
}

class _MakerReservationsCard extends StatelessWidget {
  final SellEcxViewModel model;

  const _MakerReservationsCard({required this.model});

  @override
  Widget build(BuildContext context) {
    final rows = model.reservations;
    return SailCard(
      title: "My Offers' Reservations",
      child: SailTable(
        getRowId: (i) => rows[i].id,
        selectedRowId: model.panel == SellPanel.reservation ? model.selectedId : null,
        onSelectedRow: (id) => id == null ? model.closePanel() : model.selectReservation(id),
        headerBuilder: (context) => const [
          SailTableHeaderCell(name: 'ID'),
          SailTableHeaderCell(name: 'State'),
          SailTableHeaderCell(name: 'Watch Address'),
          SailTableHeaderCell(name: 'BTC', alignment: Alignment.centerRight),
          SailTableHeaderCell(name: 'Pay By'),
          SailTableHeaderCell(name: 'Timeout'),
        ],
        rowBuilder: (context, i, selected) {
          final r = rows[i];
          return [
            SailTableCell(value: r.shortId, copyValue: r.id, monospace: true),
            SailTableCell(value: makerStateLabel(r)),
            SailTableCell(value: r.watchAddress ?? '—', monospace: true),
            SailTableCell(value: swapAmount(r.terms.btcSats), alignment: Alignment.centerRight),
            SailTableCell(value: '${r.payDeadline}'),
            SailTableCell(value: '${r.timeoutAt}'),
          ];
        },
        rowCount: rows.length,
        emptyPlaceholder: 'No reservations of your offers',
      ),
    );
  }
}

/// The state of a reservation as its maker sees it.
String makerStateLabel(SwapRowView r) => r.late ? '${r.displayState}; late: bond paid to you' : r.displayState;

class _BtcBalanceCard extends StatelessWidget {
  final SellEcxViewModel model;

  const _BtcBalanceCard({required this.model});

  @override
  Widget build(BuildContext context) {
    final offers = model.btcBalance?.offers ?? const <SwapBtcOfferBalance>[];
    return SailCard(
      title: 'BTC Balance',
      child: SailTable(
        getRowId: (i) => '${offers[i].accountIndex}',
        selectableRows: false,
        headerBuilder: (context) => const [
          SailTableHeaderCell(name: 'Offer'),
          SailTableHeaderCell(name: 'Received', alignment: Alignment.centerRight),
          SailTableHeaderCell(name: 'Pending', alignment: Alignment.centerRight),
          SailTableHeaderCell(name: 'Payments'),
          SailTableHeaderCell(name: 'Exported'),
          SailTableHeaderCell(name: ''),
        ],
        rowBuilder: (context, i, selected) {
          final o = offers[i];
          final id = o.offerIds.firstOrNull ?? o.payments.firstOrNull?.id;
          return [
            SailTableCell(value: btcBalanceLabel(o), monospace: true),
            SailTableCell(value: swapAmount(o.receivedSats), alignment: Alignment.centerRight),
            SailTableCell(value: swapAmount(o.pendingSats), alignment: Alignment.centerRight),
            SailTableCell(value: btcPaymentsLabel(o.payments)),
            SailTableCell(value: o.exported ? 'yes' : 'no'),
            SailTableCell(
              value: 'Export Descriptor',
              child: SailButton(
                label: 'Export Descriptor',
                small: true,
                insideTable: true,
                variant: ButtonVariant.outline,
                disabled: id == null,
                onPressed: () async => unawaited(model.showExport(context, id!)),
              ),
            ),
          ];
        },
        rowCount: offers.length,
        emptyPlaceholder: 'No BTC received yet',
      ),
    );
  }
}

/// The payments counted by state, e.g. "1 received, 1 reclaimed".
String btcPaymentsLabel(List<SwapBtcPayment> payments) {
  if (payments.isEmpty) return '0';
  final counts = <SwapBtcPaymentState, int>{};
  for (final p in payments) {
    counts[p.state] = (counts[p.state] ?? 0) + 1;
  }
  return [
    for (final state in SwapBtcPaymentState.values)
      if (counts[state] != null) '${counts[state]} ${_paymentStateWord(state)}',
  ].join(', ');
}

String _paymentStateWord(SwapBtcPaymentState state) => switch (state) {
  SwapBtcPaymentState.received => 'received',
  SwapBtcPaymentState.pending => 'pending',
  SwapBtcPaymentState.notProven => 'not proven',
  SwapBtcPaymentState.reclaimed => 'reclaimed',
  SwapBtcPaymentState.unknown => 'unknown',
};

/// The offers of an account, else the reservations it was paid for, else its index.
String btcBalanceLabel(SwapBtcOfferBalance o) {
  if (o.offerIds.isNotEmpty) return o.offerIds.map(swapShortId).join(', ');
  if (o.payments.isEmpty) return 'Account ${o.accountIndex}';
  return 'Reserved: ${o.payments.map((p) => swapShortId(p.id)).join(', ')}';
}

class _OfferForm extends StatelessWidget {
  final SellEcxViewModel model;

  const _OfferForm({required this.model});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final modify = model.panel == SellPanel.modify;
    return SailColumn(
      spacing: SailStyleValues.padding12,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SailTextField(
          label: 'ECX Amount (sats)',
          hintText: 'ECX to sell',
          controller: model.escrowController,
          readOnly: modify,
        ),
        SailTextField(label: 'BTC Amount (sats)', hintText: 'BTC to receive', controller: model.btcController),
        if (model.formDust)
          SailText.secondary13('Under ${model.swapParams.dustSats} sats: $swapDustText', color: theme.colors.orange),
        SailTextField(
          label: 'Bond %',
          hintText: 'Bond in percent of the ECX',
          controller: model.bondPercentController,
          suffix: '${model.formBondSats} sats',
        ),
        if (model.formZeroBond) SailText.secondary13(swapZeroBondWarning, color: theme.colors.orange),
        SailTextField(
          label: 'Lifetime (BTC Height)',
          hintText: 'Reservable until this BTC height',
          controller: model.lifetimeController,
        ),
        SailTextField(label: 'Window (BTC Blocks)', hintText: 'Blocks to pay', controller: model.windowController),
        SailTextField(
          label: 'Min Confs (${model.swapParams.minConfsMin}..${model.swapParams.minConfsMax})',
          hintText: 'BTC confirmations until final',
          controller: model.minConfsController,
        ),
        if (model.formError != null) SailText.secondary13(model.formError!, color: theme.colors.error),
        SailButton(
          label: modify ? 'Modify Offer' : 'Create Offer',
          disabled: model.formError != null,
          onPressed: () => confirmOffer(context, model),
        ),
      ],
    );
  }
}

class _OfferDetails extends StatelessWidget {
  final SellEcxViewModel model;
  final SwapOffer offer;

  const _OfferDetails({required this.model, required this.offer});

  @override
  Widget build(BuildContext context) {
    return SailColumn(
      spacing: SailStyleValues.padding12,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (offer.addressInUse) SailText.secondary13(swapAddressInUseText, color: SailTheme.of(context).colors.orange),
        Wrap(
          spacing: SailStyleValues.padding08,
          runSpacing: SailStyleValues.padding08,
          children: [
            SailButton(label: 'Cancel', variant: ButtonVariant.outline, onPressed: () => model.cancelOffer(offer.id)),
            SailButton(
              label: 'Modify',
              variant: ButtonVariant.outline,
              onPressed: () async => model.openModify(offer.id),
            ),
            SailButton(
              label: 'Export Descriptor',
              variant: ButtonVariant.outline,
              onPressed: () async => unawaited(model.showExport(context, offer.id)),
            ),
          ],
        ),
        SailDetailGroup(
          children: [
            SailStackedDetail(label: 'ID', value: offer.id),
            SailStackedDetail(label: 'State', value: offer.displayState),
            SailStackedDetail(label: 'ECX', value: swapAmount(offer.escrowSats)),
            SailStackedDetail(label: 'BTC', value: swapAmount(offer.terms.btcSats)),
            SailStackedDetail(label: 'Bond', value: swapBond(offer.terms.bondSats, offer.bondPercent)),
            SailStackedDetail(label: 'Lifetime', value: swapHeightLeft(offer.terms.reserveUntil, model.btcTip)),
            SailStackedDetail(label: 'Next Child', value: '${offer.nextChild}'),
          ],
        ),
      ],
    );
  }
}

class _MakerReservationDetails extends StatelessWidget {
  final SellEcxViewModel model;
  final SwapRowView row;

  const _MakerReservationDetails({required this.model, required this.row});

  @override
  Widget build(BuildContext context) {
    final reclaim = SailButton(
      label: 'Reclaim',
      disabled: !row.reclaimable,
      onPressed: () async => unawaited(showReclaimDialog(context, model, row.id)),
    );
    return SailColumn(
      spacing: SailStyleValues.padding12,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: row.reclaimable ? reclaim : SailTooltip(message: reclaimDisabledTooltip(row), child: reclaim),
        ),
        SailDetailGroup(
          children: [
            SailStackedDetail(label: 'ID', value: row.id),
            SailStackedDetail(label: 'State', value: makerStateLabel(row)),
            SailStackedDetail(label: 'Watch Address', value: row.watchAddress ?? '—'),
            SailStackedDetail(label: 'BTC', value: swapAmount(row.terms.btcSats)),
            SailStackedDetail(label: 'Pay By', value: 'BTC block ${row.payDeadline}'),
            SailStackedDetail(label: 'Timeout', value: 'BTC block ${row.timeoutAt}'),
          ],
        ),
      ],
    );
  }
}

/// Shows the terms of the form, then creates or modifies the offer on Confirm.
Future<void> confirmOffer(BuildContext context, SellEcxViewModel model) async {
  if (model.formError != null) {
    return;
  }
  final label = model.panel == SellPanel.modify ? 'Modify Offer' : 'Create Offer';
  final confirmed = await widgetDialog<bool>(
    context: context,
    title: label,
    maxWidth: 480,
    child: SailDetailGroup(
      children: [
        SailDetailLine(label: 'You Sell', value: '${swapAmount(model.formEscrowSats!)} ECX'),
        SailDetailLine(label: 'You Get', value: '${swapAmount(model.formBtcSats!)} BTC'),
        SailDetailLine(label: 'Bond', value: '${swapAmount(model.formBondSats)} ECX'),
        SailDetailLine(label: 'Lifetime', value: 'BTC block ${model.lifetimeController.text.trim()}'),
        SailDetailLine(label: 'Window', value: '${model.windowController.text.trim()} BTC blocks'),
        SailDetailLine(label: 'Min Confs', value: model.minConfsController.text.trim()),
        SailDetailLine(label: 'BTC Tip', value: '${model.btcTip ?? '—'}'),
      ],
    ),
    action: SailDialogAction(label: label, onPressed: () async => Navigator.of(context, rootNavigator: true).pop(true)),
  );
  if (confirmed != true) {
    return;
  }
  await model.submitForm();
}

/// Why Reclaim is off for [row].
String reclaimDisabledTooltip(SwapRowView row) =>
    'Reclaimable once CoinShift sees BTC block ${row.timeoutAt} (timeout_at) without a proof; until then the taker may '
    'still prove';

const swapReclaimText = 'Withdraw the ECX, or offer it again on the next address of this offer';

/// Asks Withdraw or Re-offer, then reclaims [id].
Future<void> showReclaimDialog(BuildContext context, SellEcxViewModel model, String id) => widgetDialog<void>(
  context: context,
  title: 'Reclaim ${swapShortId(id)}',
  subtitle: swapReclaimText,
  maxWidth: 440,
  child: Builder(
    builder: (dialogContext) {
      Future<void> run(SwapReclaimMode mode) async {
        Navigator.of(dialogContext, rootNavigator: true).pop();
        await model.reclaim(id, mode);
      }

      return SailRow(
        spacing: SailStyleValues.padding08,
        children: [
          SailButton(label: 'Withdraw', onPressed: () => run(SwapReclaimMode.withdraw)),
          SailButton(label: 'Re-offer', variant: ButtonVariant.outline, onPressed: () => run(SwapReclaimMode.reoffer)),
        ],
      );
    },
  ),
);

enum SellPanel { closed, create, modify, offer, reservation }

class SellEcxViewModel extends BaseViewModel {
  final Duration pollInterval;

  CoinShiftRPC get _rpc => GetIt.I.get<CoinShiftRPC>();

  SwapParams? params;
  int? btcTip;

  /// `test` or `mainnet`: the BTC header mode, read once.
  late final BtcTagReader _btcTag = BtcTagReader(_rpc, notifyListeners);
  String? get btcTag => _btcTag.tag;
  CoinShiftWalletBalance? balance;

  /// Our offers.
  List<SwapOffer> offers = [];

  /// Reservations of our offers.
  List<SwapRowView> reservations = [];
  SwapBtcBalance? btcBalance;
  String? failure;
  String? actionError;
  String? actionMessage;

  // True once a poll shows the effect [actionMessage] reports.
  bool Function()? _shown;
  int _actionCount = 0;

  SellPanel panel = SellPanel.closed;
  String? selectedId;

  final escrowController = TextEditingController();
  final btcController = TextEditingController();
  final bondPercentController = TextEditingController();
  final lifetimeController = TextEditingController();
  final windowController = TextEditingController();
  final minConfsController = TextEditingController();

  // Bond % text and sats of the offer being modified.
  (String, int)? _modifyBond;

  Timer? _timer;
  int _attached = 0;

  SellEcxViewModel({this.pollInterval = const Duration(seconds: 5)}) {
    for (final c in _controllers) {
      c.addListener(notifyListeners);
    }
  }

  List<TextEditingController> get _controllers => [
    escrowController,
    btcController,
    bondPercentController,
    lifetimeController,
    windowController,
    minConfsController,
  ];

  SwapParams get swapParams => params ?? SwapParams.regtest;

  /// Polls while a page shows this model.
  void attach() {
    if (_attached++ > 0) return;
    unawaited(refresh());
    _timer = Timer.periodic(pollInterval, (_) => unawaited(refresh()));
  }

  void detach() {
    if (--_attached > 0) return;
    _timer?.cancel();
    _timer = null;
  }

  Future<void> refresh() async {
    try {
      params = await _rpc.getSwapParams();
      try {
        btcTip = (await _rpc.getBtcHeaderTip()).height;
      } catch (_) {
        btcTip = null;
      }
      _btcTag.read();
      balance = await _rpc.getWalletBalance();
      offers = (await _rpc.listSwapOffers()).where((o) => o.mine).toList();
      final res = await _rpc.listSwapReservations();
      final history = await _rpc.listSwapHistory();
      reservations = swapRows(res, history, SwapRole.maker);
      btcBalance = await _rpc.getSwapBtcBalance();
      failure = null;
      if (_shown?.call() ?? false) _clearAction();
    } catch (e) {
      failure = 'Could not read the swaps: ${swapErrorText(e)}';
    }
    notifyListeners();
  }

  SwapOffer? get selectedOffer => offers.where((o) => o.id == selectedId).firstOrNull;
  SwapRowView? get selectedReservation => reservations.where((r) => r.id == selectedId).firstOrNull;

  void selectOffer(String id) => _open(SellPanel.offer, id, user: true);
  void selectReservation(String id) => _open(SellPanel.reservation, id, user: true);
  void closePanel() => _open(SellPanel.closed, null, user: true);

  // A [user] action clears the last action's result.
  void _open(SellPanel p, String? id, {bool user = false}) {
    if (user) _clearAction();
    panel = p;
    selectedId = id;
    notifyListeners();
  }

  /// Opens the form with the node defaults.
  void openCreate() {
    final p = swapParams;
    _modifyBond = null;
    escrowController.clear();
    btcController.clear();
    bondPercentController.text = '1';
    lifetimeController.text = btcTip == null ? '' : '${btcTip! + p.defaultLifetime}';
    windowController.text = '${p.defaultWindow}';
    minConfsController.text = '${p.defaultMinConfs}';
    _open(SellPanel.create, null, user: true);
  }

  /// Opens the form with the terms of offer [id].
  void openModify(String id) {
    final o = offers.where((o) => o.id == id).firstOrNull;
    if (o == null) return;
    escrowController.text = '${o.escrowSats}';
    btcController.text = '${o.terms.btcSats}';
    bondPercentController.text = _trim(o.bondPercent);
    _modifyBond = (bondPercentController.text, o.terms.bondSats);
    lifetimeController.text = '${o.terms.reserveUntil}';
    windowController.text = '${o.terms.window}';
    minConfsController.text = '${o.terms.minConfs}';
    _open(SellPanel.modify, id, user: true);
  }

  static String _trim(double v) => v.toStringAsFixed(6).replaceFirst(RegExp(r'\.?0+$'), '');

  int? _int(TextEditingController c) => int.tryParse(c.text.trim());

  int? get formEscrowSats => _int(escrowController);
  int? get formBtcSats => _int(btcController);

  int get formBondSats {
    final kept = _modifyBond;
    if (panel == SellPanel.modify && kept != null && kept.$1 == bondPercentController.text) return kept.$2;
    final escrow = _int(escrowController);
    final pct = double.tryParse(bondPercentController.text.trim());
    if (escrow == null || pct == null || pct < 0) return 0;
    return (escrow * pct / 100 - 1e-9).ceil().clamp(0, escrow);
  }

  bool get formDust {
    final btc = _int(btcController);
    return btc != null && btc > 0 && btc < swapParams.dustSats;
  }

  bool get formZeroBond => (_int(escrowController) ?? 0) > 0 && formBondSats == 0;

  /// The first invalid field of the form, null when it can be sent.
  String? get formError {
    final p = swapParams;
    final escrow = _int(escrowController);
    final btc = _int(btcController);
    final pct = double.tryParse(bondPercentController.text.trim());
    final lifetime = _int(lifetimeController);
    final window = _int(windowController);
    final confs = _int(minConfsController);
    if (escrow == null || escrow <= 0) return 'Enter the ECX amount in sats';
    if (btc == null || btc <= 0) return 'Enter the BTC amount in sats';
    if (pct == null || pct < 0 || pct > 100) return 'Bond % must be between 0 and 100';
    if (lifetime == null || (btcTip != null && lifetime <= btcTip!)) {
      return 'Lifetime must be a BTC height above the tip';
    }
    if (window == null || window < p.windowMin || window > p.windowMax) {
      return 'Window must be ${p.windowMin}..${p.windowMax}';
    }
    if (confs == null || confs < p.minConfsMin || confs > p.minConfsMax) {
      return 'Min confs must be ${p.minConfsMin}..${p.minConfsMax}';
    }
    return null;
  }

  Future<void> submitForm() async {
    if (formError != null) return;
    final modifyId = panel == SellPanel.modify ? selectedId : null;
    await _act(() async {
      final SwapTxResult r;
      if (modifyId == null) {
        r = await _rpc.createSwapOffer(
          escrowSats: _int(escrowController)!,
          btcSats: _int(btcController)!,
          reserveUntil: _int(lifetimeController),
          bondSats: formBondSats,
          window: _int(windowController),
          minConfs: _int(minConfsController),
        );
      } else {
        r = await _rpc.modifySwapOffer(
          modifyId,
          btcSats: _int(btcController),
          bondSats: formBondSats,
          window: _int(windowController),
          minConfs: _int(minConfsController),
          reserveUntil: _int(lifetimeController),
        );
      }
      _open(SellPanel.closed, null);
      final newId = r.id ?? '${r.txid}:0';
      return (
        '${modifyId == null ? 'Offer created' : 'Offer modified'}: ${r.txid}',
        () => offers.any((o) => o.id == newId),
      );
    });
  }

  Future<void> cancelOffer(String id) => _act(() async {
    final r = await _rpc.cancelSwapOffer(id);
    if (selectedId == id) _open(SellPanel.closed, null);
    return ('Offer cancelled: ${r.txid}', () => !offers.any((o) => o.id == id));
  });

  Future<void> reclaim(String id, SwapReclaimMode mode) => _act(() async {
    final r = await _rpc.reclaimSwap(id, mode: mode);
    if (mode == SwapReclaimMode.reoffer && r.id != null) {
      return ('Re-offered as ${r.id}', () => offers.any((o) => o.id == r.id));
    }
    return ('Reclaimed: ${r.txid}', () => !reservations.any((x) => x.id == id && !x.closed));
  });

  /// Exports the descriptor of the offer of [id] and shows it.
  Future<void> showExport(BuildContext context, String id) async {
    final export = await exportDescriptor(id);
    if (export == null || !context.mounted) return;
    await showExportDescriptorDialog(context, export, onSweep: sweepOf(id, export));
  }

  /// The descriptor of the offer of [id]. Null sets [actionError].
  Future<SwapDescriptorExport?> exportDescriptor(String id) async {
    _clearAction();
    try {
      return await _rpc.exportSwapOfferDescriptor(id);
    } catch (e) {
      actionError = swapErrorText(e);
      notifyListeners();
      return null;
    }
  }

  /// Sweeps the BTC of [export] into the BTC guest wallet. Only regtest has it.
  Future<String> Function()? sweepOf(String id, SwapDescriptorExport export) =>
      export.network == 'regtest' ? () async => (await _rpc.sweepToBtcGuest(id)).txid : null;

  void _clearAction() {
    _actionCount++;
    actionError = null;
    actionMessage = null;
    _shown = null;
  }

  /// Runs [action]; its message stays until the next user action or a later poll that shows its effect.
  Future<void> _act(Future<(String, bool Function())> Function() action) async {
    _clearAction();
    final count = _actionCount;
    String? message;
    String? error;
    bool Function()? shown;
    try {
      (message, shown) = await action();
    } catch (e) {
      error = swapErrorText(e);
    }
    // A user action meanwhile wins.
    if (count == _actionCount) {
      actionMessage = message;
      actionError = error;
    }
    notifyListeners();
    await refresh();
    if (count == _actionCount && message != null) _shown = shown;
  }

  @override
  void dispose() {
    _timer?.cancel();
    for (final c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }
}
