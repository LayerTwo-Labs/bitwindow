import 'dart:async';
import 'dart:math';

import 'package:auto_route/auto_route.dart';
import 'package:coinshift/widgets/swap/modern_headers.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// The guest-chain headers CoinShift holds, in sub-tabs (Classic only): an Overview, then BTC and LTC. Each shows its newest 100 best-chain headers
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
          const SingleTabItem(label: 'Overview', child: GuestHeadersOverview()),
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

/// Every guest chain at a glance: headers held, their size, the tip and how far behind its source.
class GuestHeadersOverview extends StatelessWidget {
  const GuestHeadersOverview({super.key});

  @override
  Widget build(BuildContext context) {
    return ViewModelBuilder<HeadersOverviewViewModel>.reactive(
      viewModelBuilder: () => HeadersOverviewViewModel(),
      builder: (context, model, _) {
        final rows = model.chains;
        return SailCard(
          title: 'Overview',
          subtitle: 'The guest-chain headers CoinShift holds',
          child: SailTable(
            getRowId: (index) => rows[index].chain.name,
            headerBuilder: (context) => const [
              SailTableHeaderCell(name: 'Chain'),
              SailTableHeaderCell(name: 'Mode'),
              SailTableHeaderCell(name: 'Headers'),
              SailTableHeaderCell(name: 'Size'),
              SailTableHeaderCell(name: 'Tip'),
              SailTableHeaderCell(name: 'Tip Time'),
              SailTableHeaderCell(name: 'Source Tip'),
              SailTableHeaderCell(name: 'Status'),
            ],
            rowBuilder: (context, index, selected) {
              final r = rows[index];
              return [
                SailTableCell(value: r.chain.symbol),
                SailTableCell(value: r.info?.mode ?? '—'),
                SailTableCell(value: r.count?.toString() ?? '—', monospace: true),
                SailTableCell(value: r.count == null ? '—' : formatBytes(r.count! * headerBytes)),
                SailTableCell(value: r.tip?.height.toString() ?? '—', monospace: true),
                SailTableCell(value: r.tip == null ? '—' : '${formatHeaderTime(r.tip!.time)} (${r.age})'),
                SailTableCell(value: r.info?.sourceTip?.toString() ?? '—', monospace: true),
                SailTableCell(value: r.status),
              ];
            },
            rowCount: rows.length,
            emptyPlaceholder: 'Loading the guest chains',
          ),
        );
      },
    );
  }
}

/// Bytes of one header.
const headerBytes = 80;

/// [bytes] as B, KB or MB.
String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

/// One chain's row in the overview.
class GuestChainSummary {
  final GuestChain chain;
  final BtcHeaderInfo? tip;
  final BtcChainInfo? info;
  final String? failure;
  final DateTime now;

  const GuestChainSummary(this.chain, {this.tip, this.info, this.failure, required this.now});

  /// Headers held, the checkpoint included.
  int? get count => tip == null || info == null ? null : tip!.height - info!.anchorHeight + 1;

  /// How long ago the tip was mined.
  String get age {
    final seconds = now.difference(DateTime.fromMillisecondsSinceEpoch(tip!.time * 1000)).inSeconds;
    if (seconds < 120) return '${max(seconds, 0)} s ago';
    if (seconds < 7200) return '${seconds ~/ 60} min ago';
    if (seconds < 172800) return '${seconds ~/ 3600} h ago';
    return '${seconds ~/ 86400} days ago';
  }

  String get status {
    if (failure != null) return failure!;
    final info = this.info;
    if (info == null) return 'Loading';
    if (info.sourceError != null) return 'Source unreachable';
    if (info.isForged) return 'Test headers, forged on relay';
    final sourceTip = info.sourceTip;
    if (sourceTip == null) return 'No source';
    final behind = sourceTip - info.tipHeight;
    if (behind <= 0) return 'Up to date';
    return '$behind ${behind == 1 ? 'block' : 'blocks'} behind';
  }
}

class HeadersOverviewViewModel extends BaseViewModel {
  CoinShiftRPC get _rpc => GetIt.I.get<CoinShiftRPC>();

  final Map<GuestChain, BtcHeaderInfo> _tips = {};
  final Map<GuestChain, BtcChainInfo> _infos = {};
  final Map<GuestChain, String> _failures = {};
  int _refreshes = 0;
  Timer? _timer;

  HeadersOverviewViewModel({Duration pollInterval = const Duration(seconds: 5)}) {
    unawaited(refresh());
    _timer = Timer.periodic(pollInterval, (_) => unawaited(refresh()));
  }

  List<GuestChainSummary> get chains {
    final now = DateTime.now();
    return [
      for (final chain in GuestChain.values)
        GuestChainSummary(chain, tip: _tips[chain], info: _infos[chain], failure: _failures[chain], now: now),
    ];
  }

  Future<void> refresh() async {
    for (final chain in GuestChain.values) {
      final ltc = chain == GuestChain.ltc;
      try {
        _tips[chain] = ltc ? await _rpc.getLtcHeaderTip() : await _rpc.getBtcHeaderTip();
        // the source tip comes from a public API: read it on every [GuestHeadersViewModel.chainEvery]th refresh
        if (!_infos.containsKey(chain) || _refreshes % GuestHeadersViewModel.chainEvery == 0) {
          _infos[chain] = ltc ? await _rpc.getLtcChainInfo() : await _rpc.getBtcChainInfo();
        }
        _failures.remove(chain);
      } catch (e) {
        _failures[chain] = 'Could not read the ${chain.symbol} headers: $e';
      }
    }
    _refreshes++;
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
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
