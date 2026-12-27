import 'dart:async';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/pages/sidechains/sidechain_overview_page.dart' show sendAddressHint;
import 'package:sail_ui/sail_ui.dart';

enum _ChainRead { fee, pools, addresses }

/// The payment that the user makes on a sidechain.
class ChainSendModel extends BaseViewModel {
  final SidechainRPC _rpc = GetIt.I.get<SidechainRPC>();
  final SidechainBalanceProvider _balance = GetIt.I.get<SidechainBalanceProvider>();
  final SidechainTransactionsProvider _transactions = GetIt.I.get<SidechainTransactionsProvider>();
  final AmountController amount = AmountController();
  final TextEditingController address = TextEditingController();

  int? _feeSats;

  /// The two pools of ZSide. An address takes only coins of its own pool. Null on the other chains.
  ({int shieldedSats, int transparentSats})? _pools;
  Set<String> _ownAddresses = {};
  String _checkedAddress = '';
  String? sendError;

  /// The error of each background read, until the same read succeeds.
  final Map<_ChainRead, String> _readErrors = {};
  String? get readError => _readErrors.values.firstOrNull;

  /// The payment that went out, or null.
  ({int sats, String address, String txid})? sent;

  ChainSendModel() {
    amount.addListener(_onChange);
    address.addListener(_onAddress);
    _balance.addListener(_followBalance);
    unawaited(_read());
  }

  void _onChange() {
    if (isBusy || !amount.followMax(maxSats)) {
      notifyListeners();
    }
  }

  Future<void> fillMax() async => amount.fillMax(maxSats!);

  Future<void> _read() async {
    await _run(_ChainRead.fee, () async => _feeSats = btcToSatoshi(await _rpc.sideEstimateFee()));
    await _run(_ChainRead.pools, _readPools);
  }

  Future<void> _run(_ChainRead what, Future<void> Function() read) async {
    try {
      await read();
      _readErrors.remove(what);
    } catch (e) {
      _readErrors[what] = '$e';
    }
    if (!disposed) {
      _onChange();
    }
  }

  /// Reads the addresses of the wallet again for each new address, which the wallet can own since a moment.
  void _onAddress() {
    _onChange();
    final to = address.text.trim();
    if (to != _checkedAddress) {
      _checkedAddress = to;
      if (to.isNotEmpty && !_ownAddresses.contains(to)) {
        unawaited(_readOwnAddresses());
      }
    }
  }

  Future<void> _readOwnAddresses() =>
      _run(_ChainRead.addresses, () async => _ownAddresses = (await _rpc.getWalletAddresses()).toSet());

  Future<void> _readPools() async {
    if (_rpc case final ZSideRPC zside) {
      final read = await zside.getBalanceBreakdown();
      _pools = (shieldedSats: read.availableShieldedSats, transparentSats: read.availableTransparentSats);
    }
  }

  Future<void> _followBalance() async {
    _onChange();
    await _run(_ChainRead.pools, _readPools);
  }

  bool get shielded => _rpc is ZSideRPC && isZSideShieldedAddress(address.text);

  /// The kind of the address on ZSide, else null.
  String? get addressKind => _rpc is! ZSideRPC || address.text.trim().isEmpty
      ? null
      : shielded
      ? 'Private'
      : 'Transparent';

  int get balanceSats => switch (_pools) {
    final pools? => pools.shieldedSats + pools.transparentSats,
    null => btcToSatoshi(_balance.balance),
  };

  /// Null while the pools of ZSide are not known.
  int? get maxSats {
    final available = switch (_pools) {
      final pools? => shielded ? pools.shieldedSats : pools.transparentSats,
      null => _rpc is ZSideRPC ? null : balanceSats,
    };
    return available == null ? null : max(available - (_feeSats ?? 0) - btcToSatoshi(_rpc.feeRateReserve), 0);
  }

  bool get overBalance => switch (maxSats) {
    final max? => (amount.sats ?? 0) > max,
    null => false,
  };

  String get fee {
    final fee = _feeSats;
    return _rpc.feeRateSatPerByte != null
        ? '${_rpc.feeRateSatPerByte} sat/byte'
        : fee == null
        ? '—'
        : GetIt.I.get<FormatterProvider>().formatSats(fee);
  }

  /// A chain with a fee rate knows the fee only once it builds the payment.
  String get balanceAfterLabel => _rpc.feeRateSatPerByte == null ? 'Balance After' : 'Balance Before the Fee';

  /// True when the payment stays in the wallet.
  bool get _toSelf => _ownAddresses.contains(address.text.trim());

  /// The balance after the payment, or null while there is no valid payment.
  int? get balanceAfter {
    final sats = amount.sats;
    return sats == null || sats == 0 || maxSats == null || overBalance
        ? null
        : balanceSats - (_toSelf ? 0 : sats) - (_feeSats ?? 0);
  }

  bool get canSend => !isBusy && _feeSats != null && address.text.trim().isNotEmpty && balanceAfter != null;

  Future<void> send() async {
    final to = address.text.trim();
    final sats = amount.sats!;
    sendError = null;
    setBusy(true);
    try {
      final txid = switch (_rpc) {
        final ZSideRPC zside when shielded => await zside.sendShielded(to, sats.toDouble(), _feeSats!.toDouble()),
        final ZSideRPC zside => await zside.sendTransparent(to, sats.toDouble(), _feeSats!.toDouble()),
        final rpc => await rpc.sideSend(to, satoshiToBTC(sats), false),
      };
      sent = (sats: sats, address: to, txid: txid);
      unawaited(_balance.fetch());
      unawaited(_transactions.fetch());
    } catch (e) {
      sendError = '$e';
      if (disposed) {
        GetIt.I.get<NotificationProvider>().add(
          title: 'Could not send the coins',
          content: '$e',
          dialogType: DialogType.error,
        );
      }
    } finally {
      setBusy(false);
    }
  }

  @override
  void dispose() {
    _balance.removeListener(_followBalance);
    amount.dispose();
    address.dispose();
    super.dispose();
  }
}

/// The Send panel of a sidechain.
class ChainSendPanel extends StatelessWidget {
  final Sidechain chain;
  final Future<void> Function() close;

  const ChainSendPanel({super.key, required this.chain, required this.close});

  @override
  Widget build(BuildContext context) => ViewModelBuilder<ChainSendModel>.reactive(
    viewModelBuilder: ChainSendModel.new,
    builder: (context, model, _) => ListenableBuilder(
      listenable: GetIt.I.get<FormatterProvider>(),
      builder: (context, _) {
        final formatter = GetIt.I.get<FormatterProvider>();
        if (model.sent case final sent?) {
          return ModernPanel(
            close: close,
            footer: ModernButton('Done', onPressed: close),
            children: [
              ModernDone(
                title: 'Sent ${formatter.formatSats(sent.sats)} to',
                address: sent.address,
                rows: [ModernValueRow('TXID', shortId(sent.txid), onTap: () => copyValue(context, 'TXID', sent.txid))],
              ),
            ],
          );
        }
        final after = model.balanceAfter;
        return ModernPanel(
          title: 'Send',
          close: close,
          locked: model.isBusy,
          footer: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ModernSumRow(model.balanceAfterLabel, after == null ? '—' : formatter.formatSats(after)),
              const SizedBox(height: 12),
              if (model.sendError ?? model.readError case final error?) ModernFormError(error),
              if (model.overBalance) ModernFormError('You can send ${formatter.formatSats(model.maxSats!)} at most.'),
              ModernButton('Send', loading: model.isBusy, onPressed: model.canSend ? model.send : null),
            ],
          ),
          children: [
            ModernAmountField(
              controller: model.amount,
              maxSats: model.maxSats,
              onMax: model.maxSats == null ? null : model.fillMax,
            ),
            ModernFieldRow(
              key: const ValueKey('send_to'),
              icon: SailSVGAsset.arrowUp,
              label: 'To',
              hint: sendAddressHint(chain.name),
              controller: model.address,
              detail: model.addressKind,
            ),
            ModernFactRow(icon: SailSVGAsset.clock, title: 'Fee', subtitle: model.fee),
          ],
        );
      },
    ),
  );
}

/// The Receive panel of a sidechain. ZSide has a private and a transparent address.
class ChainReceivePanel extends StatefulWidget {
  final Sidechain chain;
  final Future<void> Function() close;

  const ChainReceivePanel({super.key, required this.chain, required this.close});

  @override
  State<ChainReceivePanel> createState() => _ChainReceivePanelState();
}

class _ChainReceivePanelState extends State<ChainReceivePanel> {
  final AddressProvider _addresses = GetIt.I.get<AddressProvider>();
  bool _private = false;
  bool _reading = false;
  String? _privateAddress;

  /// Counts the stops of the node, so an answer for its old wallet does not land.
  int _run = 0;
  bool _up = false;
  String? _error;

  ZSideRPC? get _zside => widget.chain is ZSide ? GetIt.I.get<ZSideRPC>() : null;

  @override
  void initState() {
    super.initState();
    if (_zside case final node?) {
      _private = true;
      _up = node.connected;
      node.addListener(_followNode);
      unawaited(_readNew(private: true));
    }
  }

  @override
  void dispose() {
    _zside?.removeListener(_followNode);
    super.dispose();
  }

  /// A node that comes back can hold another wallet, so its old private address goes.
  void _followNode() {
    final up = _zside!.connected;
    if (up == _up) {
      return;
    }
    _up = up;
    _run++;
    setState(() {
      _privateAddress = null;
      _reading = false;
    });
    if (up) {
      unawaited(_readNew(private: true));
    }
  }

  Future<void> _readNew({required bool private}) async {
    final run = _run;
    setState(() {
      _reading = true;
      _error = null;
    });
    try {
      if (private) {
        final address = await _zside!.getNewShieldedAddress();
        if (run != _run) {
          return;
        }
        _privateAddress = address;
      } else {
        await _addresses.newReceiveAddress();
      }
    } catch (e) {
      if (run != _run) {
        return;
      }
      _error = '$e';
    }
    if (mounted) {
      setState(() => _reading = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _addresses,
    builder: (context, _) {
      final address = _private ? _privateAddress : _addresses.receiveAddress;
      return ModernPanel(
        title: 'Receive',
        close: widget.close,
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            ModernButton('Copy', onPressed: address == null ? null : () => copyValue(context, 'Address', address)),
            ModernButton(
              'New Address',
              secondary: true,
              loading: _reading,
              onPressed: () => _readNew(private: _private),
            ),
          ],
        ),
        children: [
          if (_zside != null)
            Center(
              child: ModernPillTabs(
                labels: const ['Private', 'Transparent'],
                selected: _private ? 0 : 1,
                onChanged: (i) {
                  setState(() {
                    _private = i == 0;
                    _error = null;
                  });
                  if (_private && _privateAddress == null && !_reading) {
                    unawaited(_readNew(private: true));
                  }
                },
              ),
            ),
          ModernQr(data: address, address: address ?? '', error: _error ?? (_private ? null : _addresses.error)),
          if (address != null && _error != null) ModernFormError(_error!),
          ModernText(
            'Send only ${widget.chain.name} coins to this address.',
            size: 14,
            maxLines: 3,
            align: TextAlign.center,
            color: SailTheme.of(context).colors.textSecondary,
          ),
        ],
      );
    },
  );
}
