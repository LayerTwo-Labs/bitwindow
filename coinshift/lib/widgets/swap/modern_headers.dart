import 'package:coinshift/pages/tabs/btc_headers_page.dart';
import 'package:coinshift/widgets/swap/modern_swap_page.dart';
import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';

DateTime _time(BtcHeaderInfo header) => DateTime.fromMillisecondsSinceEpoch(header.time * 1000);

/// A height with spaces between the thousands. The anchor has no L2 block.
String _l2Block(BtcHeaderInfo header) =>
    header.arrivedL2Height < 0 ? header.arrivedDisplay : formatWithThousandSpacers(header.arrivedL2Height);

/// The BTC headers that CoinShift holds.
class BtcHeadersView extends StatelessWidget {
  final BtcHeadersViewModel model;

  const BtcHeadersView({super.key, required this.model});

  @override
  Widget build(BuildContext context) => SwapToolPage(
    tab: SwapTab.headers,
    children: (context) => [
      ModernListSliver(
        title: 'BTC Headers',
        trailing: model.headers.isEmpty
            ? null
            : ModernText(
                '${model.headers.length} headers shown',
                size: 14,
                color: SailTheme.of(context).colors.textSecondary,
              ),
        error: model.failure,
        loadingText: model.tip == null && model.failure == null ? 'Loading the BTC headers' : null,
        emptyText: 'No BTC headers yet',
        itemCount: model.headers.length,
        itemBuilder: (context, i) => _HeaderRow(header: model.headers[i]),
      ),
    ],
  );
}

class _HeaderRow extends StatelessWidget {
  final BtcHeaderInfo header;

  const _HeaderRow({required this.header});

  @override
  Widget build(BuildContext context) => ModernRow(
    key: ValueKey('header_${header.height}'),
    icon: SailSVGAsset.layers,
    title: formatWithThousandSpacers(header.height),
    subtitle: shortId(header.hash),
    trailing: ModernAmount(formatAgo(_time(header), DateTime.now()), 'L2 block ${_l2Block(header)}', chevron: true),
    onTap: () => ModernColumns.show(
      context,
      id: header.hash,
      phonePage: true,
      (context, close) => BtcHeaderPanel(header: header, close: close),
    ),
  );
}

/// One BTC header.
class BtcHeaderPanel extends StatelessWidget {
  final BtcHeaderInfo header;
  final Future<void> Function() close;

  const BtcHeaderPanel({super.key, required this.header, required this.close});

  @override
  Widget build(BuildContext context) {
    final work = header.chainworkDisplay;
    return ModernPanel(
      title: 'Block ${formatWithThousandSpacers(header.height)}',
      close: close,
      footer: ModernButton('Copy Hash', secondary: true, onPressed: () => copyValue(context, 'Hash', header.hash)),
      children: [
        ModernSumRow('Hash', shortId(header.hash)),
        ModernSumRow('Time', formatTime(_time(header))),
        ModernSumRow('Bits', header.bitsDisplay),
        ModernSumRow(
          'Work',
          shortId(work.substring(2)),
          chevron: false,
          onTap: () => copyValue(context, 'Work', work),
        ),
        ModernSumRow('L2 Block', _l2Block(header)),
      ],
    );
  }
}
