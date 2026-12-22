import 'dart:async';
import 'dart:math';

import 'package:auto_route/auto_route.dart';
import 'package:coinshift/widgets/swap/modern_headers.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// The guest-chain headers CoinShift holds, in two sub-tabs (Classic only): BTC and LTC. Each shows its newest 100 best-chain headers
/// under a line that says which chain they are: test headers (from the local regtest BTC guest, or forged by CoinShift
/// for LTC), or real mainnet headers.
@RoutePage()
class BtcHeadersPage extends StatelessWidget {
  const BtcHeadersPage({super.key});

  @override
  Widget build(BuildContext context) {
    if (!SailTheme.of(context).isClassic) {
      return const QtPage(child: GuestHeadersView(chain: GuestChain.btc));
    }
    return QtPage(
      child: InlineTabBar(
        tabs: [
          for (final chain in GuestChain.values)
            SingleTabItem(
              label: chain.symbol,
              child: GuestHeadersView(key: ValueKey('${chain.name}_headers'), chain: chain),
            ),
        ],
      ),
    );
  }
}

/// A guest header chain CoinShift tracks.
enum GuestChain {
  btc('BTC'),
  ltc('LTC');

  const GuestChain(this.symbol);

  final String symbol;
}

/// One chain's headers: its mode, its sync state and the newest headers; LTC adds a relay button.
class GuestHeadersView extends StatelessWidget {
  final GuestChain chain;

  const GuestHeadersView({super.key, required this.chain});

  @override
  Widget build(BuildContext context) {
    final symbol = chain.symbol;
    return ViewModelBuilder<GuestHeadersViewModel>.reactive(
      viewModelBuilder: () => GuestHeadersViewModel(chain: chain),
      builder: (context, model, _) {
        final tip = model.tip;
        final rows = model.headers;
        final info = model.chainInfo;
        return SailCard(
          title: symbol,
          subtitle: tip != null
              ? 'Tip ${tip.height}  ${tip.hash}  chainwork ${tip.chainworkDisplay}  (${rows.length} headers shown)'
              : model.failure == null
              ? 'Loading the $symbol headers'
              : null,
          widgetHeaderEnd: chain == GuestChain.ltc && info != null
              ? SailButton(
                  key: const ValueKey('ltc_relay'),
                  label: info.isForged ? 'Forge ${GuestHeadersViewModel.forgeCount} LTC headers' : 'Relay LTC headers',
                  loadingLabel: info.isForged ? 'Forging' : 'Relaying',
                  variant: ButtonVariant.outline,
                  onPressed: model.relay,
                )
              : null,
          child: SailColumn(
            spacing: SailStyleValues.padding12,
            children: [
              if (info != null)
                SailColumn(
                  key: ValueKey('${chain.name}_chain_mode'),
                  spacing: SailStyleValues.padding04,
                  children: [
                    SailText.primary13(info.modeLine, bold: true),
                    SailText.secondary13(info.syncLine),
                  ],
                ),
              if (model.relayNote != null) SailText.secondary13(model.relayNote!),
              // a failed refresh shows even over cached headers, which may be stale
              if (model.failure != null) SailText.secondary13(model.failure!),
              Expanded(
                child: SailTable(
                  getRowId: (index) => rows[index].hash,
                  headerBuilder: (context) => const [
                    SailTableHeaderCell(name: 'Height'),
                    SailTableHeaderCell(name: 'Hash'),
                    SailTableHeaderCell(name: 'Time'),
                    SailTableHeaderCell(name: 'Bits'),
                    SailTableHeaderCell(name: 'Work'),
                    SailTableHeaderCell(name: 'L2 Block'),
                  ],
                  rowBuilder: (context, index, selected) {
                    final h = rows[index];
                    return [
                      SailTableCell(value: '${h.height}', monospace: true),
                      SailTableCell(value: h.shortHash, copyValue: h.hash, monospace: true),
                      SailTableCell(value: formatHeaderTime(h.time)),
                      SailTableCell(value: h.bitsDisplay, monospace: true),
                      SailTableCell(value: h.chainworkDisplay, monospace: true),
                      SailTableCell(value: h.arrivedDisplay),
                    ];
                  },
                  rowCount: rows.length,
                  onDoubleTap: (hash) => Clipboard.setData(ClipboardData(text: hash)),
                  emptyPlaceholder: 'No $symbol headers yet',
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// A header time as local yyyy-MM-dd HH:mm:ss.
String formatHeaderTime(int unixSeconds) {
  final t = DateTime.fromMillisecondsSinceEpoch(unixSeconds * 1000).toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
}

class GuestHeadersViewModel extends BaseViewModel {
  static const shown = 100;

  /// Test LTC headers one Forge press makes.
  static const forgeCount = 6;

  final GuestChain chain;

  CoinShiftRPC get _rpc => GetIt.I.get<CoinShiftRPC>();

  BtcHeaderInfo? tip;

  /// The mode and the source's tip; read on every [chainEvery]th refresh, since a real-mode source is a public API.
  BtcChainInfo? chainInfo;
  static const chainEvery = 6;
  int _refreshes = 0;

  /// Newest first.
  List<BtcHeaderInfo> headers = [];
  String? failure;

  /// What the last relay did.
  String? relayNote;
  Timer? _timer;

  GuestHeadersViewModel({this.chain = GuestChain.btc, Duration pollInterval = const Duration(seconds: 5)}) {
    unawaited(refresh());
    _timer = Timer.periodic(pollInterval, (_) => unawaited(refresh()));
  }

  bool get _ltc => chain == GuestChain.ltc;

  Future<void> refresh() async {
    try {
      final newTip = _ltc ? await _rpc.getLtcHeaderTip() : await _rpc.getBtcHeaderTip();
      final start = max(0, newTip.height - (shown - 1));
      final rows = _ltc ? await _rpc.listLtcHeaders(start, shown) : await _rpc.listBtcHeaders(start, shown);
      tip = newTip;
      headers = rows.reversed.toList();
      if (chainInfo == null || _refreshes % chainEvery == 0) {
        try {
          chainInfo = _ltc ? await _rpc.getLtcChainInfo() : await _rpc.getBtcChainInfo();
        } catch (_) {
          // an older node has no chain info: the headers still show
        }
      }
      _refreshes++;
      failure = null;
    } catch (e) {
      failure = 'Could not read the ${chain.symbol} headers: $e';
    }
    notifyListeners();
  }

  /// Relays LTC headers: forges [forgeCount] in test mode, or relays the source's new real ones.
  Future<void> relay() async {
    try {
      final forged = chainInfo?.isForged ?? false;
      final r = await _rpc.relayLtcHeaders(maxHeaders: forged ? forgeCount : null);
      relayNote = switch (r) {
        RelayBtcHeadersResult(txid: final txid?) =>
          '${forged ? 'Forged' : 'Relayed'} LTC headers ${r.firstHeight}..${r.lastHeight} in $txid; the next ECX block adds them',
        RelayBtcHeadersResult(pendingTxid: final txid?) => 'Your LTC header tx $txid is still waiting for an ECX block',
        RelayBtcHeadersResult(note: final note?) => note,
        _ => 'No new LTC headers to relay',
      };
    } catch (e) {
      relayNote = 'Could not relay LTC headers: $e';
    }
    notifyListeners();
    await refresh();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
