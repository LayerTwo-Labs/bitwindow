import 'dart:async';

import 'package:bitassets/pages/tabs/auction_browser_page.dart';
import 'package:bitassets/pages/tabs/dutch_auction_page.dart';
import 'package:bitassets/providers/asset_analytics_provider.dart';
import 'package:bitassets/providers/bitassets_provider.dart';
import 'package:bitassets/routing/router.dart';
import 'package:bitassets/widgets/asset_format.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/shell/chain_navigator.dart';

const _sortLabels = {
  AuctionSort.startBlockDesc: 'Newest First',
  AuctionSort.startBlockAsc: 'Oldest First',
  AuctionSort.priceDesc: 'Highest Price',
  AuctionSort.priceAsc: 'Lowest Price',
  AuctionSort.amountDesc: 'Largest Amount',
  AuctionSort.amountAsc: 'Smallest Amount',
};

const _filterLabels = {
  AuctionFilter.all: 'All',
  AuctionFilter.active: 'Active',
  AuctionFilter.upcoming: 'Upcoming',
  AuctionFilter.ended: 'Ended',
};

String _blocks(int count) => count == 1 ? '1 block' : '${formatWithThousandSpacers(count)} blocks';

/// When an auction starts or ends, from the current block.
String auctionTime(DutchAuctionEntry auction, int currentBlock) {
  final end = auction.startBlock + auction.duration;
  return currentBlock < auction.startBlock
      ? 'Starts in ${_blocks(auction.startBlock - currentBlock)}'
      : currentBlock >= end
      ? 'Ended'
      : 'Ends in ${_blocks(end - currentBlock)}';
}

/// The Auctions page: every auction with its search, filters and sort.
class ModernAuctionBrowser extends StatelessWidget {
  final AuctionBrowserViewModel model;

  const ModernAuctionBrowser({super.key, required this.model});

  @override
  Widget build(BuildContext context) {
    final filters = _filterLabels.keys.toList();
    final auctions = model.filteredAuctions;
    final all = model.currentFilter == AuctionFilter.all;
    return ModernToolPage(
      title: 'Auctions',
      search: ModernSearch(model.searchController, 'Search by auction ID or asset...'),
      menuItems: (context) => [
        for (final MapEntry(key: sort, value: label) in _sortLabels.entries)
          SailMenuItem(
            onSelected: () => model.setSort(sort),
            child: SailText.primary12(label, bold: sort == model.currentSort),
          ),
        const SailMenuItemDivider(),
        SailMenuItem(onSelected: () => unawaited(model.refresh()), child: SailText.primary12('Refresh')),
      ],
      actions: (context) => [
        ModernRoundButton(
          icon: SailSVGAsset.plus,
          tooltip: 'Create Auction',
          onTap: () => GetIt.I.get<ChainNavigator>().openTab(const DutchAuctionTabRoute()),
        ),
      ],
      tabs: ModernPillTabs(
        labels: [for (final filter in filters) '${_filterLabels[filter]} ${model.countFor(filter)}'],
        selected: filters.indexOf(model.currentFilter),
        onCard: false,
        onChanged: (index) => model.setFilter(filters[index]),
      ),
      children: (context) => [
        AuctionList(
          title: 'Dutch Auctions',
          trailing: ModernText(
            'Current Block: ${model.currentBlock}',
            size: 14,
            color: SailTheme.of(context).colors.textSecondary,
          ),
          model: model,
          auctions: auctions,
          emptyText: model.searchController.text.isNotEmpty
              ? 'No auctions match your search'
              : all
              ? 'No auctions yet'
              : 'No ${model.currentFilter.name} auctions',
        ),
      ],
    );
  }
}

/// The Dutch Auction page: every auction, and the form that creates one.
class ModernDutchAuction extends StatelessWidget {
  final DutchAuctionViewModel model;

  const ModernDutchAuction({super.key, required this.model});

  @override
  Widget build(BuildContext context) => ViewModelBuilder<AuctionBrowserViewModel>.reactive(
    viewModelBuilder: AuctionBrowserViewModel.new,
    builder: (context, browser, _) => ModernToolPage(
      title: 'Dutch Auction',
      search: ModernSearch(model.searchController, 'Search auctions...'),
      children: (context) => [
        ModernActionRow(
          children: [CreateAuctionAction(model: model, browser: browser)],
        ),
        AuctionList(
          title: 'Dutch Auctions',
          model: browser,
          auctions: model.filteredAuctions,
          emptyText: model.searchController.text.isEmpty ? 'No auctions yet' : 'No auctions match your search',
        ),
      ],
    ),
  );
}

/// The round button that opens the form of a new auction.
class CreateAuctionAction extends StatelessWidget {
  final DutchAuctionViewModel model;
  final AuctionBrowserViewModel browser;
  final String label;

  const CreateAuctionAction({super.key, required this.model, required this.browser, this.label = 'Create Auction'});

  @override
  Widget build(BuildContext context) => ModernAction(
    icon: SailSVGAsset.hourglass,
    label: label,
    onTap: () => ModernColumns.show(
      context,
      ofWallet: true,
      id: 'create_auction',
      phonePage: true,
      (_, close) => CreateAuctionPanel(model: model, browser: browser, page: context, close: close),
    ),
  );
}

/// A card of auctions. [ModernToolPage] builds its rows as they scroll into view.
class AuctionList extends ModernListSliver {
  AuctionList({
    super.key,
    required super.title,
    super.trailing,
    required AuctionBrowserViewModel model,
    required List<DutchAuctionEntry> auctions,
    required super.emptyText,
  }) : super(
         error: model.bitAssetsProvider.auctionsError ?? model.blockError,
         loadingText: model.isLoading && model.bitAssetsProvider.auctionsError == null ? 'Loading auctions...' : null,
         itemCount: auctions.length,
         itemBuilder: (context, i) => _AuctionRow(auction: auctions[i], model: model),
       );
}

class _AuctionRow extends StatelessWidget {
  final DutchAuctionEntry auction;
  final AuctionBrowserViewModel model;

  const _AuctionRow({required this.auction, required this.model});

  @override
  Widget build(BuildContext context) {
    final active = model.getAuctionStatus(auction) == 'Active';
    final quote = auction.quoteAsset;
    final price = model.getCurrentPrice(auction);
    final amount = assetNumber(quote, price);
    final unit = assetAmount(quote, price).substring(amount.length + 1);
    return ModernRow(
      icon: model.isFavorite(assetKey(auction.baseAsset)) ? SailSVGAsset.star : SailSVGAsset.hourglass,
      title: '${assetName(auction.baseAsset)} for ${assetName(quote)}',
      subtitle: auctionTime(auction, model.currentBlock),
      trailing: ModernAmount(
        amount,
        active ? '$unit now' : unit,
        chevron: true,
      ),
      onTap: () => ModernColumns.show(
        context,
        ofWallet: true,
        id: 'auction_${auction.id}',
        phonePage: true,
        (context, close) => ModernAuctionPanel(model: model, id: auction.id, first: auction, close: close),
      ),
    );
  }
}

/// One auction: its price, the bid, its actions and its terms.
class ModernAuctionPanel extends StatefulWidget {
  final AuctionBrowserViewModel model;
  final String id;

  /// The auction at the time of the open, which shows after the chain drops it.
  final DutchAuctionEntry first;
  final Future<void> Function() close;

  const ModernAuctionPanel({
    super.key,
    required this.model,
    required this.id,
    required this.first,
    required this.close,
  });

  @override
  State<ModernAuctionPanel> createState() => _ModernAuctionPanelState();
}

class _ModernAuctionPanelState extends State<ModernAuctionPanel> {
  final TextEditingController _bid = TextEditingController();
  bool _bidding = false;
  String? _error;

  AuctionBrowserViewModel get model => widget.model;

  DutchAuctionEntry get auction =>
      model.allAuctions.where((auction) => auction.id == widget.id).firstOrNull ?? widget.first;

  @override
  void dispose() {
    _bid.dispose();
    super.dispose();
  }

  Future<void> _placeBid() async {
    final amount = int.tryParse(_bid.text.trim());
    if (amount == null || amount <= 0) {
      setState(() => _error = 'Please enter a valid bid amount');
      return;
    }
    setState(() {
      _bidding = true;
      _error = null;
    });
    String? error;
    try {
      await model.submitBid(
        auction,
        amount,
        onAccepted: () {
          if (mounted) {
            _bid.clear();
          }
        },
      );
    } catch (e) {
      error = '$e';
    }
    if (mounted) {
      setState(() {
        _bidding = false;
        _error = error;
      });
    } else if (error != null) {
      model.notificationProvider.add(title: 'Bid Failed', content: error, dialogType: DialogType.error);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([model, GetIt.I.get<FormatterProvider>()]),
    builder: (context, _) => ModernPanelStack(home: _home),
  );

  Widget _home(BuildContext context) {
    final auction = this.auction;
    final status = model.getAuctionStatus(auction);
    final active = status == 'Active';
    final base = auction.baseAsset;
    final quote = auction.quoteAsset;
    final alert = model.alertOf(auction);
    final favorite = model.isFavorite(assetKey(base));
    final passed = model.currentBlock - auction.startBlock;
    return ModernPanel(
      title: active ? 'Bid on Auction' : '${assetName(base)} for ${assetName(quote)}',
      close: widget.close,
      locked: _bidding,
      footer: active
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_error case final error?) ModernFormError(error),
                ModernButton('Place Bid', loading: _bidding, onPressed: _placeBid),
              ],
            )
          : null,
      children: [
        ModernBigValue(
          assetAmount(quote, model.getCurrentPrice(auction)),
          detail: switch (status) {
            'Upcoming' => 'Initial Price',
            'Ended' => 'Final Price',
            _ => 'Current Price',
          },
        ),
        if (active)
          ModernField(
            controller: _bid,
            label: 'Bid Amount in ${assetUnit(quote)}',
            hint: '0',
            keyboardType: TextInputType.number,
          ),
        ModernSumRow('Available', assetAmount(base, auction.baseAmount)),
        ModernSumRow('Status', active ? auctionTime(auction, model.currentBlock) : status),
        const ModernGroupTitle('Other Actions'),
        if (active)
          ModernRow(
            icon: SailSVGAsset.bell,
            title: 'Price Alert',
            subtitle: switch (alert) {
              null => 'Not set',
              final alert =>
                '${alert.alertWhenBelow ? 'Drops below' : 'Rises above'} '
                    '${formatWithThousandSpacers(alert.targetPrice)} ${assetUnit(quote)}',
            },
            onTap: () async => ModernPanelStack.of(context).push(
              (_) => PriceAlertPanel(model: model, auction: auction, close: widget.close),
            ),
          ),
        ModernRow(
          icon: SailSVGAsset.star,
          title: favorite ? 'Remove from Favorites' : 'Add to Favorites',
          subtitle: assetName(base),
          onTap: () => tryOrToast(context, 'Could not save the favorite', () => model.toggleFavorite(assetKey(base))),
        ),
        ModernRow(
          icon: SailSVGAsset.copy,
          title: 'Copy Auction ID',
          subtitle: shortId(auction.id),
          onTap: () => copyValue(context, 'Auction ID', auction.id),
        ),
        const ModernGroupTitle('Details'),
        if (status != 'Upcoming') ModernValueRow('Initial Price', assetAmount(quote, auction.initialPrice)),
        if (status != 'Ended') ModernValueRow('Final Price', assetAmount(quote, auction.finalPrice)),
        ModernValueRow('Start Block', formatWithThousandSpacers(auction.startBlock)),
        ModernValueRow(
          'Duration',
          active ? '$passed of ${_blocks(auction.duration)}' : _blocks(auction.duration),
        ),
        for (final (label, id) in [('Base Asset', base), ('Quote Asset', quote)])
          ModernValueRow(
            label,
            isNativeAsset(id) ? assetName(id) : id,
            onTap: () => copyValue(context, label, id),
          ),
      ],
    );
  }
}

/// Sets, changes or removes the price alert of an auction.
class PriceAlertPanel extends StatefulWidget {
  final AuctionBrowserViewModel model;
  final DutchAuctionEntry auction;
  final Future<void> Function() close;

  const PriceAlertPanel({super.key, required this.model, required this.auction, required this.close});

  @override
  State<PriceAlertPanel> createState() => _PriceAlertPanelState();
}

class _PriceAlertPanelState extends State<PriceAlertPanel> {
  late final TextEditingController _price = TextEditingController(
    text: widget.model.alertOf(widget.auction)?.targetPrice.toString(),
  );
  late bool _below = widget.model.alertOf(widget.auction)?.alertWhenBelow ?? true;
  String? _error;

  @override
  void dispose() {
    _price.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function(VoidCallback done) action) async {
    void done() {
      if (mounted) {
        unawaited(ModernPanelStack.of(context).pop());
      }
    }

    try {
      await action(done);
    } catch (e) {
      if (mounted) {
        setState(() => _error = '$e');
      }
    }
  }

  Future<void> _save() async {
    final price = int.tryParse(_price.text.trim());
    if (price == null || price <= 0) {
      setState(() => _error = 'Please enter a valid target price');
      return;
    }
    await _run(
      (done) => widget.model.saveAlert(widget.auction, targetPrice: price, alertWhenBelow: _below, onSaved: done),
    );
  }

  @override
  Widget build(BuildContext context) {
    final model = widget.model;
    final auction = widget.auction;
    final quote = auction.quoteAsset;
    final set = model.alertOf(auction) != null;
    return ModernPanel(
      title: set ? 'Edit Price Alert' : 'Set Price Alert',
      close: widget.close,
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          if (_error case final error?) ModernFormError(error),
          ModernButton(set ? 'Update Alert' : 'Set Alert', onPressed: _save),
          if (set)
            ModernButton(
              'Remove Alert',
              secondary: true,
              onPressed: () => _run((done) => model.removeAlert(auction, onRemoved: done)),
            ),
        ],
      ),
      children: [
        ModernSumRow(
          'Current Price',
          '${formatWithThousandSpacers(model.getCurrentPrice(auction))} ${assetUnit(quote)}',
        ),
        const SizedBox(height: 4),
        ModernField(
          controller: _price,
          label: 'Target Price (${assetUnit(quote)})',
          hint: 'Alert when price reaches this value',
          keyboardType: TextInputType.number,
        ),
        const SizedBox(height: 12),
        ModernLabelled(
          label: 'Alert When Price:',
          child: ModernPillTabs(
            labels: const ['Drops Below', 'Rises Above'],
            selected: _below ? 0 : 1,
            onChanged: (index) => setState(() => _below = index == 0),
          ),
        ),
      ],
    );
  }
}

/// The form that creates an auction.
class CreateAuctionPanel extends StatelessWidget {
  final DutchAuctionViewModel model;
  final AuctionBrowserViewModel browser;

  /// The page under the panel, which shows the result after the panel closes.
  final BuildContext page;
  final Future<void> Function() close;

  const CreateAuctionPanel({
    super.key,
    required this.model,
    required this.browser,
    required this.page,
    required this.close,
  });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      model,
      browser,
      model.baseAssetController,
      model.quoteAssetController,
    ]),
    builder: (context, _) {
      final base = model.baseAssetController.text.trim();
      final quote = model.quoteAssetController.text.trim();
      String withUnit(String label, String asset) => asset.isEmpty ? label : '$label (${assetUnit(asset)})';
      ModernField number(TextEditingController controller, String label, String hint, {String? detail}) => ModernField(
        controller: controller,
        label: label,
        hint: hint,
        detail: detail,
        keyboardType: TextInputType.number,
      );
      return ModernPanel(
        title: 'Create Auction',
        close: close,
        busy: model.createLoading,
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (model.createError case final error?) ModernFormError(error),
            ModernButton(
              'Create Auction',
              loading: model.createLoading,
              onPressed: () => model.createDutchAuction(page),
            ),
          ],
        ),
        children: [
          ModernFields(
            children: [
              AssetIdField(
                controller: model.baseAssetController,
                label: 'Base Asset',
                hint: 'Asset to auction',
              ),
              AssetIdField(
                controller: model.quoteAssetController,
                label: 'Quote Asset',
                hint: 'Quote asset',
              ),
              number(model.baseAmountController, withUnit('Amount to Auction', base), '0'),
              ModernFieldPair(
                children: [
                  number(
                    model.startBlockController,
                    'Start Block',
                    '0',
                    detail: 'Current Block: ${formatWithThousandSpacers(browser.currentBlock)}',
                  ),
                  number(model.durationController, 'Duration (Blocks)', '0'),
                ],
              ),
              ModernFieldPair(
                children: [
                  number(model.initialPriceController, withUnit('Initial Price', quote), '0'),
                  number(model.finalPriceController, withUnit('Final Price', quote), '0'),
                ],
              ),
            ],
          ),
          const SizedBox(height: 4),
          ModernSumRow('Network Fee', networkFeeEstimate),
        ],
      );
    },
  );
}

/// Selects an asset by its name, or takes the id of another asset.
class AssetIdField extends StatefulWidget {
  final TextEditingController controller;
  final String label;
  final String hint;

  const AssetIdField({super.key, required this.controller, required this.label, required this.hint});

  @override
  State<AssetIdField> createState() => _AssetIdFieldState();
}

class _AssetIdFieldState extends State<AssetIdField> {
  static const _other = 'other';

  late bool _typed = widget.controller.text.isNotEmpty && !_options.containsKey(widget.controller.text);

  Map<String, String> get _options => {
    nativeAssetId: assetName(nativeAssetId),
    for (final entry in GetIt.I.get<BitAssetsProvider>().entries)
      entry.hash: entry.plaintextName ?? shortId(entry.hash),
  };

  void _select(String id) {
    setState(() => _typed = id == _other);
    widget.controller.text = _typed ? '' : id;
  }

  @override
  Widget build(BuildContext context) {
    final text = widget.controller.text;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        ModernSelect<String>(
          label: widget.label,
          options: {..._options, _other: 'Other Asset ID'},
          selected: _typed ? _other : text,
          hint: widget.hint,
          onChanged: _select,
        ),
        if (_typed) ModernField(controller: widget.controller, hint: '${widget.label} ID'),
      ],
    );
  }
}
