import 'dart:async';
import 'dart:math';

import 'package:auto_route/auto_route.dart';
import 'package:coinshift/widgets/swap/modern_buy.dart';
import 'package:coinshift/widgets/swap/pay_panel.dart';
import 'package:coinshift/widgets/swap/reserve_dialog.dart';
import 'package:coinshift/widgets/swap/swap_view.dart';
import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// The taker side of ECX-for-BTC swaps: the order book, our reservations and how to pay them.
@RoutePage()
class BuyEcxPage extends StatelessWidget {
  const BuyEcxPage({super.key});

  @override
  Widget build(BuildContext context) {
    final classic = SailTheme.of(context).isClassic;
    return QtPage(
      child: ViewModelBuilder<BuyEcxViewModel>.reactive(
        viewModelBuilder: () => GetIt.I.get<BuyEcxViewModel>(),
        disposeViewModel: false,
        onViewModelReady: (model) => model.attach(),
        onDispose: (model) => model.detach(),
        builder: (context, model, _) {
          if (!classic) {
            return BuyEcxView(model: model);
          }
          final selected = model.selected;
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: SailColumn(
                  spacing: SailStyleValues.padding12,
                  children: [
                    if (model.failure != null)
                      SailText.secondary13(model.failure!, color: SailTheme.of(context).colors.error),
                    Expanded(child: _OffersCard(model: model)),
                    Expanded(child: _TakerReservationsCard(model: model)),
                  ],
                ),
              ),
              if (selected != null) ...[
                const SizedBox(width: SailStyleValues.padding12),
                PayPanel(model: model, row: selected),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _OffersCard extends StatelessWidget {
  final BuyEcxViewModel model;

  const _OffersCard({required this.model});

  @override
  Widget build(BuildContext context) {
    final offers = model.offers;
    final tip = model.btcTip;
    final guest = model.guestTip;
    final filters = BuyFilter.values;
    return SailCard(
      title: 'Offers',
      widgetHeaderEnd: SailRow(
        spacing: SailStyleValues.padding08,
        mainAxisSize: MainAxisSize.min,
        children: [
          SailText.secondary12(swapBtcTipLine(tip, tag: model.btcTag, guest: guest)),
          SailSegments(
            labels: const ['All', 'Not Mine'],
            activeIndex: filters.indexOf(model.filter),
            onSelect: (i) => model.setFilter(filters[i]),
          ),
          SailIconBoxButton(
            icon: SailSVGAsset.refreshCw,
            tooltip: 'Refresh',
            size: sailV2FieldHeight,
            onPressed: model.refresh,
          ),
        ],
      ),
      child: SailTable(
        getRowId: (i) => offers[i].id,
        selectableRows: false,
        headerBuilder: (context) => const [
          SailTableHeaderCell(name: '', sortable: false),
          SailTableHeaderCell(name: 'Offer'),
          SailTableHeaderCell(name: 'ECX', alignment: Alignment.centerRight),
          SailTableHeaderCell(name: 'BTC', alignment: Alignment.centerRight),
          SailTableHeaderCell(name: 'Price', alignment: Alignment.centerRight),
          SailTableHeaderCell(name: 'Bond'),
          SailTableHeaderCell(name: 'Window'),
          SailTableHeaderCell(name: 'Confs'),
        ],
        rowBuilder: (context, i, selected) {
          final o = offers[i];
          final expired = o.state == SwapOfferState.expired;
          return [
            SailTableCell(
              value: expired ? 'Expired' : 'Reserve',
              child: SailButton(
                key: ValueKey('reserve_${o.id}'),
                label: expired ? 'Expired' : 'Reserve',
                small: true,
                insideTable: true,
                variant: ButtonVariant.outline,
                disabled: expired,
                onPressed: () async => unawaited(showReserveDialog(context, model, o)),
              ),
            ),
            SailTableCell(value: o.mine ? '${o.shortId} (mine)' : o.shortId, copyValue: o.id, monospace: true),
            SailTableCell(value: swapAmount(o.escrowSats), alignment: Alignment.centerRight),
            SailTableCell(value: swapAmount(o.terms.btcSats), alignment: Alignment.centerRight),
            SailTableCell(value: swapPrice(o.priceBtcPerEcx), alignment: Alignment.centerRight),
            SailTableCell(value: swapBondPercent(o.terms.bondSats, o.bondPercent)),
            SailTableCell(value: '${o.terms.window}'),
            SailTableCell(value: '${o.terms.minConfs}'),
          ];
        },
        rowCount: offers.length,
        emptyPlaceholder: 'No offers',
      ),
    );
  }
}

class _TakerReservationsCard extends StatelessWidget {
  final BuyEcxViewModel model;

  const _TakerReservationsCard({required this.model});

  @override
  Widget build(BuildContext context) {
    final rows = model.reservations;
    final tip = model.btcTip;
    return SailCard(
      title: 'My Reservations',
      child: SailTable(
        getRowId: (i) => rows[i].id,
        selectedRowId: model.selectedId,
        onSelectedRow: (id) => model.select(id),
        headerBuilder: (context) => const [
          SailTableHeaderCell(name: 'ID'),
          SailTableHeaderCell(name: 'BTC', alignment: Alignment.centerRight),
          SailTableHeaderCell(name: 'Pay By'),
          SailTableHeaderCell(name: 'Blocks Left'),
          SailTableHeaderCell(name: 'State'),
        ],
        rowBuilder: (context, i, selected) {
          final r = rows[i];
          return [
            SailTableCell(value: r.shortId, copyValue: r.id, monospace: true),
            SailTableCell(value: swapAmount(r.terms.btcSats), alignment: Alignment.centerRight),
            SailTableCell(value: '${r.payDeadline}'),
            SailTableCell(value: tip == null || !r.awaitsProof ? '—' : '${max(0, r.payDeadline - tip)}'),
            SailTableCell(value: r.displayState),
          ];
        },
        rowCount: rows.length,
        emptyPlaceholder: 'No reservations',
      ),
    );
  }
}

enum BuyFilter { all, notMine }

class BuyEcxViewModel extends BaseViewModel {
  final Duration pollInterval;

  CoinShiftRPC get _rpc => GetIt.I.get<CoinShiftRPC>();

  SwapParams? params;

  /// The BTC tip in CoinShift.
  int? btcTip;

  /// The tip of the BTC guest node, when one runs.
  int? guestTip;

  /// `test` or `mainnet`: the BTC header mode, read once.
  late final BtcTagReader _btcTag = BtcTagReader(_rpc, notifyListeners);
  String? get btcTag => _btcTag.tag;
  CoinShiftWalletBalance? balance;
  List<SwapOffer> allOffers = [];

  /// Our reservations as taker.
  List<SwapRowView> reservations = [];
  BuyFilter filter = BuyFilter.all;

  String? selectedId;

  /// Instructions of the selected reservation, from the last poll only.
  SwapPaymentInstructions? instructions;
  String? instructionsError;
  bool rush = false;

  /// The real BTC tip the user typed for the selected reservation, for a node without a BTC node to ask.
  int? realBtcTip;
  final realBtcTipController = TextEditingController();

  String? failure;
  String? actionError;
  String? actionMessage;

  /// `<txid>[:vout]` of the BTC payment.
  final txidController = TextEditingController();
  String? _prefilledFor;
  int _instructionsRead = 0;

  Timer? _timer;
  int _attached = 0;

  BuyEcxViewModel({this.pollInterval = const Duration(seconds: 5)});

  SwapParams get swapParams => params ?? SwapParams.regtest;
  bool get isRegtest => params?.isRegtest ?? false;

  List<SwapOffer> get offers => filter == BuyFilter.all ? allOffers : allOffers.where((o) => !o.mine).toList();
  SwapRowView? get selected => reservations.where((r) => r.id == selectedId).firstOrNull;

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
    final errors = <String>[];
    try {
      params = await _rpc.getSwapParams();
      try {
        btcTip = (await _rpc.getBtcHeaderTip()).height;
      } catch (e) {
        btcTip = null;
        errors.add('Could not read the BTC tip: ${swapErrorText(e)}');
      }
      guestTip = await _readGuestTip(errors);
      _btcTag.read();
      balance = await _rpc.getWalletBalance();
      allOffers = await _rpc.listSwapOffers();
      final res = await _rpc.listSwapReservations();
      final history = await _rpc.listSwapHistory();
      reservations = swapRows(res, history, SwapRole.taker);
    } catch (e) {
      errors.add('Could not read the swaps: ${swapErrorText(e)}');
    }
    failure = errors.isEmpty ? null : errors.join('\n');
    final tip = btcTip;
    final typed = realBtcTip;
    // CoinShift has a later BTC block than the typed tip, so the typed tip is old.
    if (tip != null && typed != null && tip > typed) {
      _clearRealBtcTip();
    }
    await _readInstructions();
    notifyListeners();
  }

  Future<int?> _readGuestTip(List<String> errors) async {
    if (!isRegtest || !GetIt.I.isRegistered<OrchestratorRPC>()) {
      return null;
    }
    try {
      final guest = await GetIt.I.get<OrchestratorRPC>().getBtcGuest();
      return guest.running ? guest.height.toInt() : null;
    } catch (e) {
      errors.add('Could not read the BTC guest: ${swapErrorText(e)}');
      return null;
    }
  }

  void _clearRealBtcTip() {
    realBtcTip = null;
    realBtcTipController.clear();
  }

  // Only the newest read applies, and a failed one drops the instructions, so no stale address stays.
  Future<void> _readInstructions() async {
    final read = ++_instructionsRead;
    final id = selectedId;
    final status = selected?.status;
    if (id == null || (status != SwapHistoryStatus.pendingL2 && status != SwapHistoryStatus.reserved)) {
      instructions = null;
      instructionsError = null;
      _clearRealBtcTip();
      _prefill();
      return;
    }
    try {
      final i = await _rpc.getSwapPaymentInstructions(id, realBtcTip: realBtcTip, rush: rush);
      if (read != _instructionsRead) return;
      instructions = i;
      instructionsError = null;
    } catch (e) {
      if (read != _instructionsRead) return;
      instructions = null;
      instructionsError = swapErrorText(e);
    }
    _prefill();
  }

  // Fills the TxID field from the stored payment once per reservation.
  void _prefill() {
    final id = selectedId;
    final paid = instructions?.paid ?? selected?.paid;
    if (id == null || paid == null || _prefilledFor == id || txidController.text.trim().isNotEmpty) return;
    txidController.text = '$paid';
    _prefilledFor = id;
  }

  void setFilter(BuyFilter f) {
    filter = f;
    notifyListeners();
  }

  /// Opens the Pay panel of reservation [id], or closes it for null.
  Future<void> select(String? id) async {
    if (id != selectedId) {
      instructions = null;
      instructionsError = null;
      actionError = null;
      actionMessage = null;
      rush = false;
      txidController.clear();
      _prefilledFor = null;
      _clearRealBtcTip();
    }
    selectedId = id;
    notifyListeners();
    await _readInstructions();
    notifyListeners();
  }

  /// Re-reads the instructions with the typed real BTC tip; empty or invalid clears it.
  Future<void> setRealBtcTip() async {
    final tip = int.tryParse(realBtcTipController.text.trim());
    realBtcTip = tip != null && tip >= 0 ? tip : null;
    notifyListeners();
    await _readInstructions();
    notifyListeners();
  }

  Future<void> setRush(bool value) async {
    rush = value;
    notifyListeners();
    await _readInstructions();
    notifyListeners();
  }

  /// Reserves [offer] and opens the Pay panel of the new reservation.
  Future<bool> reserve(SwapOffer offer, {required bool rush, required bool acceptDust}) async {
    String? resId;
    final ok = await _act(() async {
      final r = await _rpc.reserveSwapOffer(offer.id, rush: rush ? true : null, acceptDust: acceptDust ? true : null);
      resId = r.id;
      return 'Reserved: ${r.txid}';
    });
    if (ok && resId != null) {
      await select(resId);
      if (rush) await setRush(true);
    }
    return ok;
  }

  Future<bool> relay() => _act(() async {
    final r = await _rpc.relayBtcHeaders();
    return r.count == 0 ? 'No BTC headers to relay' : 'Relayed ${r.count} BTC headers';
  });

  Future<bool> payFromGuest() => _act(() async {
    final r = await _rpc.payFromBtcGuest(selectedId!);
    txidController.text = r.txid;
    _prefilledFor = selectedId;
    return 'Paid ${r.sats} sats from the BTC guest wallet: ${r.txid}';
  });

  Future<bool> mineAndRelay() => _act(() async {
    await GetIt.I.get<OrchestratorRPC>().mineBtcGuest(1);
    final r = await _rpc.relayBtcHeaders();
    return 'Mined 1 BTC block, relayed ${r.count} BTC headers';
  });

  /// The txid and optional vout typed in the TxID field.
  (String, int?)? get typedPayment {
    final text = txidController.text.trim();
    final parts = text.split(':');
    if (text.isEmpty || parts.length > 2 || parts.first.isEmpty || parts.first.contains(RegExp(r'\s'))) return null;
    if (parts.length == 1) return (parts.first, null);
    final vout = int.tryParse(parts[1]);
    return vout == null || vout < 0 ? null : (parts.first, vout);
  }

  Future<bool> markPaid() => _act(() async {
    final (txid, vout) = typedPayment ?? (throw Exception('enter <txid>[:vout]'));
    await _rpc.markSwapPaid(selectedId!, txid, vout: vout);
    return 'Payment stored: the wallet looks it up on the BTC node, relays the headers and proves';
  });

  Future<bool> prove() => _act(() async {
    final (txid, vout) = typedPayment ?? (throw Exception('enter <txid>[:vout]'));
    final r = await _rpc.proveSwapPayment(selectedId!, txid, vout: vout);
    return 'Prove sent: ${r.txid}';
  });

  Future<bool> _act(Future<String> Function() action) async {
    actionError = null;
    actionMessage = null;
    var ok = false;
    try {
      actionMessage = await action();
      ok = true;
    } catch (e) {
      actionError = swapErrorText(e);
    }
    notifyListeners();
    await refresh();
    return ok;
  }

  @override
  void dispose() {
    _timer?.cancel();
    txidController.dispose();
    realBtcTipController.dispose();
    super.dispose();
  }
}
