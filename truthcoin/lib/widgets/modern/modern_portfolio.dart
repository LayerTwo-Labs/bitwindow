import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:truthcoin/models/address_position.dart';
import 'package:truthcoin/pages/market_detail_page.dart';
import 'package:truthcoin/pages/tabs/portfolio_page.dart';
import 'package:truthcoin/routing/open_market.dart';
import 'package:truthcoin/routing/router.dart';
import 'package:truthcoin/widgets/import_key_dialog.dart';
import 'package:truthcoin/widgets/modern/modern_market.dart';
import 'package:truthcoin/widgets/modern/modern_trade_parts.dart';
import 'package:truthcoin/widgets/v2_parts.dart';

/// The Portfolio page: what the shares are worth, the open positions, and the markets that the wallet created.
class PortfolioView extends StatelessWidget {
  final PortfolioViewModel model;

  const PortfolioView({super.key, required this.model});

  static Future<void> _openMarkets() => openMarketsRoute(const MarketExplorerRoute());

  String get _wallet => model.addresses.isEmpty
      ? 'No wallet address yet'
      : '${model.shortAddress(model.headlineAddress!)} · ${model.addresses.length} address${model.addresses.length == 1 ? '' : 'es'}';

  Widget _positions(BuildContext context) {
    if (model.loadError case final error?) {
      return ModernMessageCard(error, error: true, action: 'Try Again', onAction: model.load);
    }
    if (model.positions.isEmpty && !model.isLoading) {
      return const ModernMessageCard('You hold no share yet', action: 'Open the Markets', onAction: _openMarkets);
    }
    return ModernListSliver(
      title: 'Open Positions',
      loadingText: model.positions.isEmpty ? 'Positions load' : null,
      emptyText: '',
      itemCount: model.positions.length,
      itemBuilder: (context, i) => _PositionRow(model: model, holder: model.positions[i]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final formatter = GetIt.I.get<FormatterProvider>();
    return QtPage(
      child: ListenableBuilder(
        listenable: formatter,
        builder: (context, _) => ModernToolPage(
          title: 'Portfolio',
          actions: (context) => [
            ModernRoundButton(icon: SailSVGAsset.refreshCw, tooltip: 'Refresh', onTap: model.load),
          ],
          children: (context) => [
            if (model.loadError == null)
              ModernBigValue(
                formatter.formatSats(model.totalValueSats),
                detail: 'Pays at most ${formatter.formatSats(model.maxPayoutSats)}',
              ),
            _positions(context),
            ModernListSliver(
              title: 'Your Markets',
              error: model.marketsError,
              emptyText: model.isLoading || model.marketsError != null ? '' : 'You created no market yet',
              itemCount: model.yourMarkets.length,
              itemBuilder: (context, i) {
                final market = model.yourMarkets[i];
                return ModernRow(
                  key: ValueKey('own_${market.marketId}'),
                  icon: SailSVGAsset.scale,
                  title: market.title,
                  titleLines: marketTitleLines(context),
                  titleOverValue: SailStyleValues.phoneLayout(context),
                  subtitleLines: SailStyleValues.phoneLayout(context) ? 3 : 2,
                  subtitle: [
                    market.marketState.displayName,
                    '${market.tradingFeePercent} fee',
                    'Liquidity ${formatter.formatBTC(market.liquidity).replaceAll(' ', '\u00a0')}',
                  ].join(' · '),
                  trailing: _volume(formatter, market.totalVolumeSats),
                  onTap: () => model.openMarket(market.marketId, null),
                );
              },
            ),
            ModernCard(
              title: 'Other Actions',
              child: Column(
                children: [
                  ModernRow(
                    key: const ValueKey('portfolio_markets'),
                    icon: SailSVGAsset.scatterChart,
                    title: 'Markets',
                    onTap: _openMarkets,
                  ),
                  ModernRow(
                    key: const ValueKey('portfolio_import'),
                    icon: SailSVGAsset.key,
                    title: 'Import Private Key',
                    subtitle: _wallet,
                    onTap: () => _showImportPanel(context, model.load),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static ModernAmount _volume(FormatterProvider formatter, int sats) {
    final unit = formatter.currentUnit.symbol;
    return ModernAmount(formatter.formatSats(sats).replaceAll(' $unit', ''), '$unit volume', chevron: true);
  }
}

class _PositionRow extends StatelessWidget {
  final PortfolioViewModel model;
  final AddressPosition holder;

  const _PositionRow({required this.model, required this.holder});

  Future<void> _trade() => model.openMarket(holder.position.marketId, holder.position.outcomeIndex);

  @override
  Widget build(BuildContext context) => GestureDetector(
    onSecondaryTapUp: (_) => openRowMenu(context, [menuItem('Trade', () => unawaited(_trade()))]),
    child: ModernRow(
      key: ValueKey('position_${holder.id}'),
      icon: SailSVGAsset.scale,
      title: model.marketTitle(holder.position.marketId),
      titleLines: marketTitleLines(context),
      titleOverValue: SailStyleValues.phoneLayout(context),
      subtitle: '${model.outcomeLabel(holder.position)} · ${formatShares(holder.position.shares)} shares',
      trailing: satsAmount(holder.position.currentValueSats),
      onTap: () => ModernColumns.show(
        context,
        ofWallet: true,
        id: 'position_${holder.id}',
        toggle: false,
        (context, close) => _PositionPanel(model: model, id: holder.id, close: close),
      ),
    ),
  );
}

/// One position: its value, what it pays, and the way to sell it.
class _PositionPanel extends StatefulWidget {
  final PortfolioViewModel model;
  final String id;
  final Future<void> Function() close;

  const _PositionPanel({required this.model, required this.id, required this.close});

  @override
  State<_PositionPanel> createState() => _PositionPanelState();
}

class _PositionPanelState extends State<_PositionPanel> {
  /// The position that the user sells.
  AddressPosition? _selling;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.model, GetIt.I.get<FormatterProvider>()]),
    builder: (context, _) {
      final formatter = GetIt.I.get<FormatterProvider>();
      final model = widget.model;
      final holder = model.positions.where((holder) => holder.id == widget.id).firstOrNull;
      if (_selling case final holder?) {
        return _SellPanel(holder: holder, close: widget.close);
      }
      if (holder == null) {
        return ModernPanel(
          title: 'Your Position',
          close: widget.close,
          children: const [ModernEmpty('This wallet holds no share of this outcome.')],
        );
      }
      final position = holder.position;
      return ModernPanel(
        key: const ValueKey('position_panel'),
        title: 'Your Position',
        close: widget.close,
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            ModernButton('Sell', onPressed: () async => setState(() => _selling = holder)),
            ModernButton(
              'Show Market',
              secondary: true,
              onPressed: () async {
                await widget.close();
                await model.openMarket(position.marketId, position.outcomeIndex);
              },
            ),
          ],
        ),
        children: [
          ModernBigValue(
            formatter.formatSats(position.currentValueSats),
            detail: '${formatShares(position.shares)} shares of ${model.outcomeLabel(position)}',
          ),
          ModernValueRow('Price', sharePrice(position.currentPrice)),
          ModernValueRow('Pays If It Wins', formatter.formatSats(position.shares)),
          ModernValueRow(
            'Address',
            model.shortAddress(holder.address),
            onTap: () => copyValue(context, 'Address', holder.address),
          ),
        ],
      );
    },
  );
}

/// The trade panel of the market of [holder], set to sell its shares.
class _SellPanel extends StatefulWidget {
  final AddressPosition holder;
  final Future<void> Function() close;

  const _SellPanel({required this.holder, required this.close});

  @override
  State<_SellPanel> createState() => _SellPanelState();
}

class _SellPanelState extends State<_SellPanel> {
  late final MarketDetailViewModel _model = MarketDetailViewModel(marketId: widget.holder.position.marketId);
  bool _filled = false;

  @override
  void initState() {
    super.initState();
    _model
      ..addListener(_fill)
      ..init();
  }

  void _fill() {
    if (_filled || _model.isLoading || _model.market == null) return;
    _filled = true;
    _model.sellPosition(widget.holder);
  }

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TradePanel(model: _model, close: widget.close);
}

/// Opens the form that imports a raw key. [onImported] runs once the wallet holds the key.
Future<void> _showImportPanel(BuildContext context, Future<void> Function() onImported) => ModernColumns.show(
  context,
  ofWallet: true,
  id: 'import_key',
  toggle: false,
  (context, close) => _ImportKeyPanel(onImported: onImported, close: close),
);

class _ImportKeyPanel extends StatefulWidget {
  final Future<void> Function() onImported;
  final Future<void> Function() close;

  const _ImportKeyPanel({required this.onImported, required this.close});

  @override
  State<_ImportKeyPanel> createState() => _ImportKeyPanelState();
}

class _ImportKeyPanelState extends State<_ImportKeyPanel> {
  final ImportKeyModel _import = ImportKeyModel();

  Future<void> _run() async {
    await _import.import();
    if (mounted && _import.address != null) await widget.onImported();
  }

  @override
  void dispose() {
    _import.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _import,
    builder: (context, _) {
      final address = _import.address;
      if (address != null) {
        return ModernPanel(
          key: const ValueKey('import_key_done'),
          close: widget.close,
          footer: ModernButton('Done', onPressed: widget.close),
          children: [
            ModernDone(
              title: 'Key Imported',
              address: address,
              rows: [
                const ModernGreyText(keyImportedText),
                ModernValueRow('Address', shortId(address), onTap: () => copyValue(context, 'Address', address)),
                if (_import.error case final error?) ModernCardError(error),
              ],
            ),
          ],
        );
      }
      return ModernPanel(
        key: const ValueKey('import_key_panel'),
        title: 'Import Private Key',
        close: widget.close,
        locked: _import.importing,
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_import.error case final error?) ModernFormError(error),
            ModernButton('Import Key', loading: _import.importing, onPressed: _import.valid ? _run : null),
          ],
        ),
        children: [
          const ModernGreyText(importKeyHelp),
          const SizedBox(height: 8),
          ModernField(
            controller: _import.key,
            label: 'Private Key',
            hint: '64 hex characters',
            obscure: true,
            error: _import.problem,
            trailing: ModernLink('Paste', onTap: () => pasteInto(_import.key)),
            onChanged: (_) => _import.clearError(),
          ),
          const SizedBox(height: 16),
          const ModernText(keyBackupTitle, bold: true, maxLines: 3),
          const ModernGreyText(keyBackupText),
        ],
      );
    },
  );
}
