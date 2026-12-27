import 'dart:async';
import 'dart:math';

import 'package:auto_route/auto_route.dart';
import 'package:bitwindow/env.dart';
import 'package:bitwindow/main.dart' show SubWindowTypes;
import 'package:bitwindow/pages/explorer/block_explorer_dialog.dart';
import 'package:bitwindow/pages/explorer/load_transaction_dialog.dart';
import 'package:bitwindow/providers/blockchain_provider.dart';
import 'package:bitwindow/providers/news_provider.dart';
import 'package:bitwindow/routing/router.dart';
import 'package:bitwindow/utils/compact_number.dart';
import 'package:bitwindow/utils/error_text.dart';
import 'package:bitwindow/utils/explorer_url.dart';
import 'package:bitwindow/utils/web_link.dart';
import 'package:bitwindow/widgets/coinnews.dart';
import 'package:bitwindow/widgets/headline_highlight_text_field.dart';
import 'package:bitwindow/widgets/modern_broadcast.dart';
import 'package:bitwindow/widgets/modern_graffiti.dart';
import 'package:bitwindow/widgets/modern_home.dart';
import 'package:bitwindow/widgets/modern_topics.dart';
import 'package:bitwindow/widgets/news_cost.dart';
import 'package:bitwindow/widgets/news_send.dart';
import 'package:bitwindow/widgets/news_topics.dart';
import 'package:collection/collection.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart' show Theme;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sidechain_core/providers/price_provider.dart';
import 'package:sidechain_core/rpcs/stream_supervisor.dart';

@RoutePage()
class OverviewPage extends StatefulWidget {
  const OverviewPage({super.key});

  @override
  State<OverviewPage> createState() => _OverviewPageState();
}

class _OverviewPageState extends State<OverviewPage> {
  @override
  Widget build(BuildContext context) {
    // A kept-alive tab that is not shown stops the tickers and polls below it.
    final tabs = TabsRouterScope.of(context, watch: true)?.controller;
    return TickerMode(
      enabled: tabs == null || tabs.current.name == OverviewRoute.name,
      child: QtPage(
        child: context.sailTheme.isClassic
            ? HomepageHidden(
                ids: const {'soft_forks'},
                child: HomepageView(
                  provider: GetIt.I.get<HomepageProvider>(),
                  editButton: false,
                  stretch: const {'coin_news'},
                ),
              )
            : const ModernHome(),
      ),
    );
  }
}

class FireplaceViewModel extends BaseViewModel {
  final PriceProvider priceProvider = GetIt.I.get<PriceProvider>();
  final BitwindowRPC api = GetIt.I.get<BitwindowRPC>();
  final EnforcerRPC _enforcerRPC = GetIt.I<EnforcerRPC>();
  late final StreamSupervisor<WatchFireplaceStatsResponse> _statsWatch;
  late final StreamSubscription<bool> _statsHealth;

  bool get loading => _enforcerRPC.initializingBinary;

  String get priceStatus => priceProvider.priceStatus;
  String get price => priceProvider.formattedPrice;
  String get priceTitle => activeTicker == Ticker.bitcoin ? 'Bitcoin Price' : '${activeTicker.symbol} Price';

  FireplaceViewModel() {
    priceProvider.addListener(notifyListeners);
    _enforcerRPC.addListener(notifyListeners);
    _statsWatch = StreamSupervisor<WatchFireplaceStatsResponse>(
      // A recreated connection replaces api.bitwindowd, so resolve it per call.
      subscribe: () => api.bitwindowd.watchFireplaceStats().transform(
        StreamTransformer.fromHandlers(
          handleError: (error, stackTrace, sink) {
            _onStatsError(error);
            sink.addError(error, stackTrace);
          },
        ),
      ),
      onEvent: applyStatsFrame,
      onTransportDeath: () {},
      logger: GetIt.I.get<Logger>(),
      tag: 'FireplaceViewModel',
    );
    _statsHealth = _statsWatch.healthStream.listen(_onStatsHealth);
    _statsWatch.start();
  }

  /// The stats of the last frame, or null before it.
  GetFireplaceStatsResponse? stats;

  /// The stream failed, so the stats are missing or not current.
  bool statsFailed = false;

  @visibleForTesting
  void applyStatsFrame(WatchFireplaceStatsResponse frame) {
    if (frame.heartbeat) {
      return;
    }
    if (frame.stats == stats && !statsFailed) {
      return;
    }
    stats = frame.stats;
    statsFailed = false;
    notifyListeners();
  }

  void _onStatsError(Object error) {
    if (!isExpectedBootError(error)) {
      _markStatsFailed();
    }
  }

  void _onStatsHealth(bool healthy) {
    if (!healthy) {
      _markStatsFailed();
    }
  }

  void _markStatsFailed() {
    if (statsFailed) {
      return;
    }
    statsFailed = true;
    notifyListeners();
  }

  @override
  void dispose() {
    priceProvider.removeListener(notifyListeners);
    _enforcerRPC.removeListener(notifyListeners);
    unawaited(_statsHealth.cancel());
    unawaited(_statsWatch.dispose());
    super.dispose();
  }
}

class FireplaceStats extends StatelessWidget {
  const FireplaceStats({super.key});

  @override
  Widget build(BuildContext context) {
    return ViewModelBuilder<FireplaceViewModel>.reactive(
      viewModelBuilder: () => FireplaceViewModel(),
      builder: (context, model, child) => FireplaceStatsView(
        priceStatus: () => model.priceStatus,
        price: model.price,
        priceTitle: model.priceTitle,
        stats: model.statsFailed ? null : model.stats,
        failed: model.statsFailed,
        loading: model.loading,
      ),
    );
  }
}

class FireplaceStat extends StatelessWidget {
  final String title;
  final String subtitle;
  final String value;
  final SailSVGAsset icon;
  final bool bitcoinAmount;
  final bool loading;

  const FireplaceStat({
    super.key,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.icon,
    this.bitcoinAmount = false,
    this.loading = false,
  });

  @override
  Widget build(BuildContext context) {
    final details = LoadingDetails(
      enabled: loading,
      description: 'Waiting for enforcer to boot and wallet to sync..',
    );
    if (SailStyleValues.phoneLayout(context)) {
      return SailStatRow(title: title, subtitle: subtitle, value: value, loading: details);
    }
    return _StripStat(title: title, subtitle: subtitle, value: value, loading: details);
  }
}

/// One stat of the v2 stats strip: label, value, period.
class _StripStat extends StatelessWidget {
  final String title;
  final String subtitle;
  final String value;
  final LoadingDetails loading;

  const _StripStat({required this.title, required this.subtitle, required this.value, required this.loading});

  @override
  Widget build(BuildContext context) {
    return SailSkeletonizer(
      description: loading.description,
      enabled: loading.enabled,
      child: SailColumn(
        spacing: SailStyleValues.padding04,
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          SailText.secondary12(title),
          SailText.primary22(value, bold: true),
          SailText.secondary12(subtitle),
        ],
      ),
    );
  }
}

class TransactionsViewModel extends BaseViewModel {
  final BlockchainProvider blockchainProvider = GetIt.I.get<BlockchainProvider>();
  TransactionsViewModel() {
    blockchainProvider.addListener(notifyListeners);
  }

  @override
  void dispose() {
    blockchainProvider.removeListener(notifyListeners);
    super.dispose();
  }

  List<Block> get recentBlocks => blockchainProvider.blocks;
  List<RecentTransaction> get recentTransactions => blockchainProvider.recentTransactions;

  String? get recentError => _readError('the latest transactions', blockchainProvider.recentError);
  String? get blocksError => _readError('the latest blocks', blockchainProvider.blocksError);

  static String? _readError(String what, String? error) => error == null ? null : 'Could not read $what: $error';
}

class QtSeparator extends StatelessWidget {
  final double width;

  const QtSeparator({
    super.key,
    this.width = double.infinity,
  });

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: width,
      ),
      child: Container(
        height: 1.5,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: const [0.0, 0.35, 0.36, 1.0],
            colors: [
              theme.colors.divider,
              theme.colors.divider.withValues(alpha: 0.3),
              theme.colors.background,
              theme.colors.background,
            ],
          ),
        ),
      ),
    );
  }
}

class LatestTransactionTable extends StatefulWidget {
  final List<RecentTransaction> entries;

  /// True when the last read failed, so an empty table says nothing about the chain.
  final bool readFailed;

  const LatestTransactionTable({
    super.key,
    required this.entries,
    this.readFailed = false,
  });

  @override
  State<LatestTransactionTable> createState() => _LatestTransactionTableState();
}

class _LatestTransactionTableState extends State<LatestTransactionTable> {
  String sortColumn = 'height';
  bool sortAscending = false;

  void onSort(String column) {
    setState(() {
      sortAscending = sortColumn == column ? !sortAscending : true;
      sortColumn = column;
    });
  }

  /// A mempool transaction is newer than each confirmed one.
  static int _height(RecentTransaction tx) => tx.hasConfirmedInBlock() ? tx.confirmedInBlock : 1 << 32;

  int compare(RecentTransaction a, RecentTransaction b) {
    final result = switch (sortColumn) {
      'fee' => a.feeSats.compareTo(b.feeSats),
      'txid' => a.txid.compareTo(b.txid),
      'size' => a.virtualSize.compareTo(b.virtualSize),
      'height' => _height(a).compareTo(_height(b)),
      _ => a.time.toDateTime().compareTo(b.time.toDateTime()),
    };
    return sortAscending ? result : -result;
  }

  void _show(List<RecentTransaction> entries, String txid) {
    final tx = entries.firstWhereOrNull((tx) => tx.txid == txid);
    if (tx != null) {
      showRecentTransaction(context, tx);
    }
  }

  @override
  Widget build(BuildContext context) {
    final entries = sortedInChainOrder(widget.entries, compare);
    final phone = SailStyleValues.phoneLayout(context);
    final classic = context.sailTheme.isClassic;
    return SailTable(
      getRowId: (index) => entries[index].txid,
      phoneColumns: const [0, 1, 4],
      headerBuilder: (context) => [
        SailTableHeaderCell(
          name: 'Time',
          onSort: () => onSort('time'),
        ),
        SailTableHeaderCell(
          name: classic ? 'sats' : 'Fee',
          onSort: () => onSort('fee'),
        ),
        SailTableHeaderCell(
          name: 'TxID',
          onSort: () => onSort('txid'),
        ),
        SailTableHeaderCell(
          name: 'Size',
          onSort: () => onSort('size'),
        ),
        SailTableHeaderCell(
          name: 'Height',
          onSort: () => onSort('height'),
        ),
      ],
      rowBuilder: (context, row, selected) {
        final entry = entries[row];
        return [
          SailTableCell(value: formatTime(entry.time.toDateTime())),
          SailTableCell(
            value: classic ? compactSats(entry.feeSats.toInt()) : entry.feeSats.toString(),
            hugContent: phone || classic,
          ),
          SailTableCell(value: shortHash(entry.txid), copyValue: entry.txid),
          SailTableCell(value: entry.virtualSize.toString()),
          SailTableCell(
            value: entry.confirmedInBlock == 0 ? '-' : entry.confirmedInBlock.toString(),
            hugContent: phone,
          ),
        ];
      },
      onDoubleTap: (txid) => _show(entries, txid),
      rowMenuButton: false,
      contextMenuItems: (txid) => [showTransactionMenuItem(() => _show(entries, txid))],
      rowCount: entries.length,
      emptyPlaceholder: widget.readFailed ? null : 'No transactions yet',
      sortColumnIndex: _transactionColumns.indexOf(sortColumn),
      sortAscending: sortAscending,
      onSort: (columnIndex, ascending) {
        onSort(_transactionColumns[columnIndex]);
      },
    );
  }
}

const _transactionColumns = ['time', 'fee', 'txid', 'size', 'height'];

/// Sorts [rows] by [compare]. Equal rows keep the chain order of the server.
List<T> sortedInChainOrder<T>(List<T> rows, int Function(T a, T b) compare) {
  final indexed = rows.indexed.toList()
    ..sort((a, b) {
      final result = compare(a.$2, b.$2);
      return result != 0 ? result : a.$1.compareTo(b.$1);
    });
  return [for (final (_, row) in indexed) row];
}

const _blockColumns = ['time', 'height', 'hash', 'txs', 'pool'];

/// The first and last 8 characters of [hash].
String shortHash(String hash) =>
    hash.length <= 19 ? hash : '${hash.substring(0, 8)}...${hash.substring(hash.length - 8)}';

/// Opens the Block Explorer window at the block [hash].
void openBlockInExplorer(String hash) =>
    unawaited(GetIt.I.get<WindowProvider>().open(SubWindowTypes.blockExplorer, arguments: {'block_hash': hash}));

/// Opens the transaction view of [tx], read from its block when it is confirmed.
void showRecentTransaction(BuildContext context, RecentTransaction tx) =>
    unawaited(showLoadTransactionDialog(context, txid: tx.txid, blockHash: tx.blockHash));

SailMenuItem showTransactionMenuItem(VoidCallback onSelected) =>
    SailMenuItem(onSelected: onSelected, child: SailText.primary12('Show Transaction'));

SailMenuItem viewBlockMenuItem(String hash) =>
    SailMenuItem(onSelected: () => openBlockInExplorer(hash), child: SailText.primary12('View on Block Explorer'));

class LatestBlocksTable extends StatefulWidget {
  final List<Block> blocks;

  /// True when the last read failed, so an empty table says nothing about the chain.
  final bool readFailed;

  const LatestBlocksTable({
    super.key,
    required this.blocks,
    this.readFailed = false,
  });

  @override
  State<LatestBlocksTable> createState() => _LatestBlocksTableState();
}

class _LatestBlocksTableState extends State<LatestBlocksTable> {
  String sortColumn = 'height';
  bool sortAscending = false;

  void onSort(String column) {
    setState(() {
      sortAscending = sortColumn == column ? !sortAscending : true;
      sortColumn = column;
    });
  }

  int compare(Block a, Block b) {
    final result = switch (sortColumn) {
      'height' => a.height.compareTo(b.height),
      'hash' => a.hash.compareTo(b.hash),
      'txs' => a.txCount.compareTo(b.txCount),
      'pool' => a.pool.name.compareTo(b.pool.name),
      _ => a.blockTime.toDateTime().compareTo(b.blockTime.toDateTime()),
    };
    return sortAscending ? result : -result;
  }

  @override
  Widget build(BuildContext context) {
    final blocks = sortedInChainOrder(widget.blocks, compare);
    final classic = context.sailTheme.isClassic;
    return SailTable(
      getRowId: (index) => blocks[index].hash,
      phoneColumns: const [0, 1, 4],
      headerBuilder: (context) => [
        const SailTableHeaderCell(name: 'Time'),
        const SailTableHeaderCell(name: 'Height'),
        const SailTableHeaderCell(name: 'Block Hash'),
        const SailTableHeaderCell(name: 'Txs'),
        const SailTableHeaderCell(name: 'Pool'),
      ],
      rowBuilder: (context, row, selected) {
        final entry = blocks[row];
        return [
          SailTableCell(value: formatTime(entry.blockTime.toDateTime())),
          SailTableCell(value: classic ? withCommas(entry.height) : entry.height.toString()),
          SailTableCell(value: shortHash(entry.hash), copyValue: entry.hash),
          SailTableCell(value: entry.txCount.toString()),
          SailTableCell(value: entry.hasPool() ? entry.pool.name : ''),
        ];
      },
      onDoubleTap: openBlockInExplorer,
      rowMenuButton: false,
      contextMenuItems: (hash) => [viewBlockMenuItem(hash)],
      rowCount: blocks.length,
      emptyPlaceholder: widget.readFailed ? null : 'No blocks yet',
      sortColumnIndex: _blockColumns.indexOf(sortColumn),
      sortAscending: sortAscending,
      onSort: (columnIndex, ascending) {
        onSort(_blockColumns[columnIndex]);
      },
    );
  }
}

/// Opens the Broadcast News dialog on [topic], or on the topic of the last broadcast when [topic] is null.
Future<void> displayBroadcastNewsDialog(BuildContext context, {String? topic}) async {
  if (!context.sailTheme.isClassic) {
    return showBroadcastNewsPanel(context, topic: topic);
  }
  await widgetDialog(
    context: context,
    maxWidth: broadcastDialogWidth(context),
    title: 'Broadcast News',
    subtitle: 'Broadcast News to the whole world',
    headerEnd: SailRowMenuButton(
      items: () => [
        SailMenuItem(
          onSelected: () => showNewsHelp(context),
          child: SailText.primary12('Help'),
        ),
      ],
    ),
    child: BroadcastNewsView(topic: topic),
  );
}

Future<void> displayNewsOverviewDialog(BuildContext context, {required CoinNews news}) async {
  await widgetDialog(
    context: context,
    title: news.headline,
    subtitle: '',
    child: NewsOverviewView(news: news),
  );
}

Future<void> displayCreateTopicDialog(BuildContext context) async {
  if (!context.sailTheme.isClassic) {
    return showTopicsPanel(context);
  }
  await widgetDialog(
    context: context,
    title: 'Manage News Subscriptions',
    subtitle: 'View, subscribe to, and create news topics',
    maxWidth: 700,
    child: const ManageNewsSubscriptionsView(),
  );
}

Future<void> displayGraffitiExplorerDialog(BuildContext context) async {
  if (!context.sailTheme.isClassic) {
    return showGraffitiPage(context);
  }
  await showThemedDialog(
    context: context,
    builder: (context) => const SailModal(
      child: SizedBox(
        width: 900,
        height: 700,
        child: GraffitiExplorerView(inDialog: true),
      ),
    ),
  );
}

/// Explains Broadcast News.
const newsHelpText =
    'With this page you can pay a fee to broadcast news on any topic. '
    'Clicking "Broadcast" will create a transaction with an OP_RETURN '
    'output that encodes the text you have entered.\n\n'
    'The highlighted green portion is your headline (up to 64 bytes). '
    'Press Enter to end the headline early - everything after becomes content.\n\n'
    'Anyone subscribed to the topic will see posts filtered by time and '
    'sorted by fee amount.';

/// Explains the Broadcast News dialog.
void showNewsHelp(BuildContext context) {
  showThemedDialog(
    context: context,
    builder: (context) => SailDialog(
      title: 'News Help',
      withCloseButton: true,
      child: SailText.secondary13(newsHelpText),
    ),
  );
}

/// The width of the Broadcast News dialog that keeps a full headline of the widest letter on one line.
double broadcastDialogWidth(BuildContext context) {
  // The card and the field around the text, and room for the cursor.
  const chrome = 56.0;
  // A text field lays its style over the body text of the theme, as here.
  final theme = Theme.of(context);
  final base = theme.useMaterial3 ? theme.textTheme.bodyLarge : theme.textTheme.titleMedium;
  final style = SailStyleValues.thirteen.copyWith(
    fontSize: 13,
    fontFamily: context.sailTheme.chrome.fontFamily,
    fontFeatures: const [FontFeature.disable('calt')],
  );
  final painter = TextPainter(
    text: TextSpan(text: 'W' * headlineMaxBytes, style: base?.merge(style) ?? style),
    textDirection: TextDirection.ltr,
    textScaler: MediaQuery.textScalerOf(context),
  )..layout();
  final width = painter.width + chrome;
  painter.dispose();
  return max(740, width.ceilToDouble());
}

class BroadcastNewsView extends StatelessWidget {
  /// The topic that the dialog selects first. Null selects the topic of the last broadcast.
  final String? topic;

  const BroadcastNewsView({super.key, this.topic});

  @override
  Widget build(BuildContext context) {
    return ViewModelBuilder<BroadcastNewsViewModel>.reactive(
      viewModelBuilder: () => BroadcastNewsViewModel(topic: topic),
      builder: (context, viewModel, child) {
        final fee = SailTextField(
          controller: viewModel.feeController,
          hintText: 'Fee',
          textFieldType: viewModel.feeUnit == BitcoinUnit.btc ? TextFieldType.bitcoin : TextFieldType.number,
          suffixWidget: Padding(
            padding: const EdgeInsets.only(right: 8),
            child: SailText.secondary12(viewModel.feeUnit.symbol),
          ),
        );
        return SingleChildScrollView(
          child: SailColumn(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: SailStyleValues.padding12,
            mainAxisSize: MainAxisSize.min,
            leadingSpacing: true,
            children: [
              if (viewModel.topicReadError case final error?) SailInlineError(error),
              if (viewModel.noTopics)
                SailRow(
                  spacing: SailStyleValues.padding12,
                  children: [SailText.secondary13('No News Topics'), const ManageTopicsButton()],
                )
              else
                SailDropdownButton<String>(
                  items: topicDropdownItems(viewModel.topics),
                  onChanged: viewModel.setTopic,
                  value: viewModel.topic?.topic,
                  hint: 'Select a topic',
                ),
              HeadlineHighlightTextField(
                controller: viewModel.messageController,
                label: 'Message (Highlighted = Headline)',
                hintText: 'First 64 bytes (or until Enter) is the headline',
                minLines: 9,
              ),
              fee,
              if (viewModel.broadcastError ?? viewModel.inputError case final error?)
                SailInlineError(error)
              else
                FeeQuoteText(quote: viewModel.fee),
              SizedBox(
                width: double.infinity,
                child: SailButton(
                  label: 'Broadcast',
                  onPressed: () async => viewModel.broadcastNews(context),
                  disabled: !viewModel.canBroadcast,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class LastUsedTopicSetting extends SettingValue<String> {
  @override
  String get key => 'last_used_broadcast_topic';

  LastUsedTopicSetting({super.newValue});

  @override
  String defaultValue() => '';

  @override
  String? fromJson(String jsonString) {
    return jsonString;
  }

  @override
  String toJson() {
    return value;
  }

  @override
  SettingValue<String> withValue([String? value]) {
    return LastUsedTopicSetting(newValue: value);
  }
}

class BroadcastNewsViewModel extends BaseViewModel {
  final NewsProvider _newsProvider = GetIt.I.get<NewsProvider>();
  final BitwindowRPC _api = GetIt.I.get<BitwindowRPC>();
  final ClientSettings _settings = GetIt.I.get<ClientSettings>();

  // Single unified controller for headline + content
  final HeadlineHighlightController messageController = HeadlineHighlightController();
  final TextEditingController feeController = TextEditingController();
  final TextEditingController urlController = TextEditingController();

  // Story subtype (spec §10): 0=link, 1=text, 2=ask, 3=show, 4=poll, 5=job.
  int subtype = 0;
  bool nsfw = false;

  void setSubtype(int? value) {
    if (value == null) {
      return;
    }
    subtype = value;
    _onInputChanged();
  }

  void setNsfw(bool value) {
    nsfw = value;
    _onInputChanged();
  }

  /// The fee that the wallet pays for the story when the fee field is empty.
  late final FeeQuote fee = FeeQuote(notifyListeners);

  void _estimateFeeLater() {
    if (headline.trim().isEmpty || feeController.text.trim().isNotEmpty || inputError != null) {
      fee.update(null);
      return;
    }
    fee.update(
      () => _api.misc.estimateNewsFee(
        NewsAction.NEWS_ACTION_STORY,
        headline: headline,
        body: content,
        url: urlController.text.trim(),
        subtype: subtype,
        nsfw: nsfw,
      ),
    );
  }

  final SettingsProvider _unitSettings = GetIt.I.get<SettingsProvider>();

  BitcoinUnit get feeUnit => _unitSettings.bitcoinUnit;

  /// The unit of the text in the fee field.
  late BitcoinUnit _typedUnit;

  /// Keeps the typed fee when the display unit changes.
  void _onUnitChanged() {
    final from = _typedUnit;
    if (feeUnit == from) {
      return;
    }
    _typedUnit = feeUnit;
    final text = feeController.text;
    if (text.isNotEmpty) {
      final sats = parseAmountToSatoshis(text, from);
      feeController.text = feeUnit == BitcoinUnit.btc ? satoshiToBTC(sats).toStringAsFixed(8) : '$sats';
    }
    notifyListeners();
  }

  String? _topicId;

  /// The selected topic, looked up by ID so a new read of the topics keeps it.
  Topic? get topic => topics.firstWhereOrNull((t) => t.topic == _topicId);

  List<Topic> get topics => _newsProvider.topics;
  bool get noTopics => _newsProvider.noTopics;
  String? get topicReadError => _newsProvider.topicReadError;

  String get headline => messageController.text.substring(0, headlineEndIndex(messageController.text));

  /// The text after the headline, without the line break that ends the headline.
  String get content => storyBody(messageController.text);

  /// True when the headline holds more than white space and a topic is selected.
  bool get canBroadcast => headline.trim().isNotEmpty && topic != null;

  String? broadcastError;

  /// Why the fee or the link field is not valid, or null when both are valid.
  String? get inputError {
    if (feeController.text.isNotEmpty && parseAmountToSatoshis(feeController.text, feeUnit) <= 0) {
      return feeUnit == BitcoinUnit.btc
          ? 'Enter a fee greater than zero. Use up to 8 decimal places.'
          : 'Enter a fee greater than zero.';
    }
    final link = urlController.text.trim();
    if (link.isNotEmpty && webLink(link) == null) {
      return 'Enter a link that starts with http:// or https://.';
    }
    return null;
  }

  /// The topic of the last broadcast, until the dialog has a topic.
  String? _lastUsedTopicId;

  BroadcastNewsViewModel({String? topic}) : _topicId = topic {
    _typedUnit = feeUnit;
    _unitSettings.addListener(_onUnitChanged);
    _newsProvider.addListener(_onTopicsChanged);
    if (topic == null) {
      _loadLastUsedTopic();
    }
    messageController.addListener(_onInputChanged);
    feeController.addListener(_onInputChanged);
    urlController.addListener(_onInputChanged);
  }

  void _onInputChanged() {
    broadcastError = null;
    _estimateFeeLater();
    notifyListeners();
  }

  Future<void> _loadLastUsedTopic() async {
    final setting = LastUsedTopicSetting();
    _lastUsedTopicId = (await _settings.getValue(setting)).value;
    _selectFirstTopic();

    // Defer notifyListeners to avoid mouse tracker assertion during dialog initialization
    WidgetsBinding.instance.addPostFrameCallback((_) {
      notifyListeners();
    });
  }

  void _onTopicsChanged() {
    _selectFirstTopic();
    notifyListeners();
  }

  /// Selects the topic of the last broadcast, or the first topic, when the dialog has no topic.
  void _selectFirstTopic() {
    final lastUsed = _lastUsedTopicId;
    if (_topicId != null || lastUsed == null) {
      return;
    }
    _topicId = topics.any((t) => t.topic == lastUsed) ? lastUsed : topics.firstOrNull?.topic;
  }

  void setTopic(String? topicId) {
    if (topicId == null) {
      return;
    }

    _topicId = topicId;
    broadcastError = null;

    // Defer notifyListeners to avoid mouse tracker assertion during dropdown interaction
    WidgetsBinding.instance.addPostFrameCallback((_) {
      notifyListeners();
    });
  }

  /// Broadcasts the story, then calls [close], or leaves the dialog.
  Future<void> broadcastNews(BuildContext context, {Future<void> Function()? close}) async {
    final topicId = topic?.topic;
    if (!canBroadcast || topicId == null) {
      return;
    }

    if (inputError != null) {
      return;
    }

    broadcastError = null;
    setBusy(true);
    try {
      final feeSats = feeController.text.isNotEmpty ? parseAmountToSatoshis(feeController.text, feeUnit) : null;
      final link = urlController.text.trim();
      await sendNews(
        () => _api.misc.broadcastNews(
          topicId,
          headline,
          content,
          url: link.isEmpty ? null : link,
          subtype: subtype,
          nsfw: nsfw,
          feeSats: feeSats,
        ),
        shown: () => !disposed,
      );

      await _settings.setValue(LastUsedTopicSetting(newValue: topicId));
      unawaited(_newsProvider.fetch());

      GetIt.I.get<NotificationProvider>().add(
        title: 'News Broadcast',
        content: headline,
        dialogType: DialogType.success,
      );
      if (!context.mounted) {
        return;
      }
      await (close ?? () async => Navigator.of(context).pop())();
    } catch (e) {
      broadcastError = errorText(e);
    } finally {
      setBusy(false);
    }
  }

  @override
  void dispose() {
    fee.dispose();
    _unitSettings.removeListener(_onUnitChanged);
    _newsProvider.removeListener(_onTopicsChanged);
    messageController.removeListener(_onInputChanged);
    messageController.dispose();
    feeController.removeListener(_onInputChanged);
    feeController.dispose();
    urlController.removeListener(_onInputChanged);
    urlController.dispose();
    super.dispose();
  }
}

class NewsOverviewView extends StatelessWidget {
  final CoinNews news;

  const NewsOverviewView({
    super.key,
    required this.news,
  });

  @override
  Widget build(BuildContext context) {
    return SailText.primary12(news.content);
  }
}

class ManageNewsSubscriptionsView extends StatelessWidget {
  const ManageNewsSubscriptionsView({super.key});

  @override
  Widget build(BuildContext context) {
    return ViewModelBuilder<ManageNewsSubscriptionsViewModel>.reactive(
      viewModelBuilder: () => ManageNewsSubscriptionsViewModel(),
      builder: (context, viewModel, child) {
        return SizedBox(
          height: 400,
          child: InlineTabBar(
            onTabChanged: viewModel.setTab,
            endWidget: viewModel.tab == 0
                ? SailRowMenuButton(
                    items: () => [
                      SailMenuItem(
                        onSelected: () => viewModel.exportTopics(context),
                        child: SailText.primary12('Export'),
                      ),
                      SailMenuItem(
                        onSelected: () => viewModel.restoreDefaults(context),
                        child: SailText.primary12('Restore Defaults'),
                      ),
                    ],
                  )
                : null,
            tabs: [
              SingleTabItem(
                label: 'Your Topics',
                child: _YourTopicsTab(viewModel: viewModel),
              ),
              SingleTabItem(
                label: 'Subscribe',
                child: _SubscribeTab(viewModel: viewModel),
              ),
              SingleTabItem(
                label: 'Create Topic',
                child: _CreateTopicTab(viewModel: viewModel),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// A name longer than the app allows takes the width that the other columns leave, so the row "…" stays in the table.
SailTableCell _topicNameCell(Topic topic) => topic.name.characters.length <= topicNameCharacters
    ? SailTableCell(value: topic.name)
    : SailTableCell(
        value: topic.name,
        fill: true,
        child: SailText.primary13(topic.name, overflow: TextOverflow.ellipsis),
      );

/// How long a topic keeps its stories: "7 days", or "Forever" for 0.
String retentionText(int days) => switch (days) {
  <= 0 => 'Forever',
  1 => '1 day',
  _ => '$days days',
};

class _YourTopicsTab extends StatelessWidget {
  final ManageNewsSubscriptionsViewModel viewModel;

  const _YourTopicsTab({required this.viewModel});

  @override
  Widget build(BuildContext context) {
    return SailColumn(
      spacing: SailStyleValues.padding16,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (viewModel.topicReadError case final error?) SailInlineError(error),
        Expanded(
          child: SailTable(
            getRowId: (index) => viewModel.topics[index].topic,
            phoneColumns: const [0, 3],
            headerBuilder: (context) => [
              const SailTableHeaderCell(name: 'Name'),
              const SailTableHeaderCell(name: 'Identifier'),
              const SailTableHeaderCell(name: 'Retention'),
              const SailTableHeaderCell(name: 'Status'),
            ],
            rowBuilder: (context, row, selected) {
              final topic = viewModel.topics[row];
              return [
                _topicNameCell(topic),
                SailTableCell(value: topic.topic, monospace: true),
                SailTableCell(value: retentionText(topic.retentionDays), hugContent: true),
                SailTableCell(
                  value: topic.confirmed ? 'Confirmed' : 'Pending',
                  textColor: topic.confirmed ? context.sailTheme.colors.success : context.sailTheme.colors.orange,
                ),
              ];
            },
            contextMenuItems: (rowId) => [
              SailMenuItem(
                onSelected: () async => viewModel.leave(viewModel.topics.firstWhere((t) => t.topic == rowId)),
                child: SailText.primary12('Leave'),
              ),
            ],
            rowCount: viewModel.topics.length,
            emptyPlaceholder: 'No topics subscribed',
            onDoubleTap: (rowId) {
              final topic = viewModel.topics.firstWhere((t) => t.topic == rowId);
              if (topic.txid.isNotEmpty) {
                showTransactionDetails(context, topic.txid);
              }
            },
          ),
        ),
        if (viewModel.topicActionError case final error?) SailInlineError(error),
        if (viewModel.importError != null) SailInlineError(viewModel.importError!),
        SizedBox(
          width: double.infinity,
          child: SailButton(
            label: 'Import',
            variant: ButtonVariant.secondary,
            onPressed: () async => viewModel.importTopics(context),
          ),
        ),
      ],
    );
  }
}

class _SubscribeTab extends StatelessWidget {
  final ManageNewsSubscriptionsViewModel viewModel;

  const _SubscribeTab({required this.viewModel});

  @override
  Widget build(BuildContext context) {
    return SailColumn(
      spacing: SailStyleValues.padding16,
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.start,
      children: [
        if (viewModel.topicReadError case final error?) SailInlineError(error),
        SailText.secondary13('Add News Topic by URL:'),
        SailTextField(
          controller: viewModel.urlController,
          hintText: SailStyleValues.phoneLayout(context)
              ? 'e.g. 7{a1a1a1a1}US Weekly'
              : 'Enter URL e.g. 7{a1a1a1a1}US Weekly',
          suffixWidget: SailButton(
            label: 'Paste',
            variant: ButtonVariant.ghost,
            small: true,
            onPressed: () async => viewModel.pasteUrl(),
          ),
        ),
        if (viewModel.subscribeError ?? viewModel.urlError case final error?)
          SailInlineError(error)
        else if (viewModel.listedTopic case final topic?)
          SailText.secondary12('${topic.name} (${topic.topic}) is already in Your Topics. It costs nothing.')
        else if (viewModel.chainTopic case final topic?)
          SailText.secondary12('${topic.name} (${topic.topic}) is on the chain. Add subscribes to it at no cost.')
        else if (viewModel.urlTopic case final line?)
          FeeQuoteText(
            quote: viewModel.subscribeFee,
            lead: 'No topic ${line.topic} is on the chain. Add creates it.  ',
          ),
        if (viewModel.otherTopics case final others when others.isNotEmpty) ...[
          SailText.secondary13('Other Topics on the Chain:'),
          Expanded(
            child: SailTable(
              getRowId: (index) => others[index].topic,
              phoneColumns: const [0, 2],
              headerBuilder: (context) => const [
                SailTableHeaderCell(name: 'Name'),
                SailTableHeaderCell(name: 'Identifier'),
                SailTableHeaderCell(name: 'Status'),
              ],
              rowBuilder: (context, row, selected) {
                final topic = others[row];
                return [
                  _topicNameCell(topic),
                  SailTableCell(value: topic.topic, monospace: true),
                  SailTableCell(
                    value: topic.confirmed ? 'Confirmed' : 'Pending',
                    textColor: topic.confirmed ? context.sailTheme.colors.success : context.sailTheme.colors.orange,
                  ),
                ];
              },
              contextMenuItems: (rowId) => [
                SailMenuItem(
                  onSelected: () async => viewModel.subscribe(context, others.firstWhere((t) => t.topic == rowId)),
                  child: SailText.primary12('Subscribe'),
                ),
              ],
              rowCount: others.length,
            ),
          ),
        ],
        SailText.secondary12(
          'URL format: {days}{identifier}Name\n'
          'Example: 7{a1a1a1a1}US Weekly means a topic named "US Weekly" with identifier a1a1a1a1 and 7 day retention',
          color: context.sailTheme.colors.textTertiary,
        ),
        SizedBox(
          width: double.infinity,
          child: SailButton(
            label: 'Add',
            onPressed: viewModel.canAdd ? () async => viewModel.addFromUrl(context) : null,
          ),
        ),
      ],
    );
  }
}

class _CreateTopicTab extends StatelessWidget {
  final ManageNewsSubscriptionsViewModel viewModel;

  const _CreateTopicTab({required this.viewModel});

  @override
  Widget build(BuildContext context) {
    final pendingTopics = viewModel.topics.where((t) => !t.confirmed).toList();
    final phone = SailStyleValues.phoneLayout(context);

    return SingleChildScrollView(
      child: SailColumn(
        spacing: SailStyleValues.padding16,
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          SailTextField(
            label: 'Title',
            controller: viewModel.nameController,
            hintText: 'Enter title (e.g. "US Weekly")',
          ),
          SailTextField(
            label: 'Header Bytes (8 Hex Chars to Identify This News Type)',
            controller: viewModel.identifierController,
            hintText: 'Enter header bytes e.g. A1A1A1A1',
          ),
          SailTextField(
            label: 'Retention Days (0 = Infinite, Max 255)',
            controller: viewModel.retentionDaysController,
            hintText: '7',
          ),
          SizedBox(
            width: double.infinity,
            child: SailButton(
              label: 'Create Topic',
              onPressed: viewModel.canCreate ? () async => viewModel.createTopic(context) : null,
            ),
          ),
          if (viewModel.createTopicError case final error?)
            SailInlineError(error)
          else if (viewModel.existingTopicText case final text?)
            SailText.secondary12(text)
          else if (viewModel.createInputError case final error?)
            SailInlineError(error)
          else
            FeeQuoteText(quote: viewModel.createFee),
          if (pendingTopics.isNotEmpty) ...[
            const SailSpacing(SailStyleValues.padding08),
            SailText.secondary13('Pending Topics (Awaiting Confirmation)'),
            ...pendingTopics.map(
              (topic) => SailTappable(
                onTap: phone ? () async => showTransactionDetails(context, topic.txid) : null,
                onDoubleTap: phone ? null : () async => showTransactionDetails(context, topic.txid),
                borderRadius: context.sailTheme.chrome.radius,
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
                  decoration: BoxDecoration(
                    color: context.sailTheme.colors.backgroundSecondary,
                    borderRadius: context.sailTheme.chrome.radius,
                  ),
                  child: SailRow(
                    spacing: SailStyleValues.padding08,
                    children: [
                      SailText.primary13(topic.name),
                      SailText.secondary12('(${topic.topic})'),
                      const Spacer(),
                      if (phone)
                        SailText.secondary12('Tap to view tx', maxLines: 1)
                      else
                        SailText.secondary12(
                          'double-click to view tx',
                          italic: true,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class ManageNewsSubscriptionsViewModel extends BaseViewModel {
  final NewsProvider _newsProvider = GetIt.I.get<NewsProvider>();
  final BitwindowRPC _api = GetIt.I.get<BitwindowRPC>();

  List<Topic> get topics => _newsProvider.topics;
  List<Topic> get chainTopics => _newsProvider.chainTopics;
  String? get topicReadError => _newsProvider.topicReadError;

  /// The topics on the chain that are not in Your Topics.
  List<Topic> get otherTopics => chainTopics.where((t) => _listed(t.topic.toLowerCase()) == null).toList();

  /// The open tab: 0 Your Topics, 1 Subscribe, 2 Create Topic.
  int tab = 0;

  void setTab(int index) {
    tab = index;
    notifyListeners();
  }

  final TextEditingController identifierController = TextEditingController();
  final TextEditingController nameController = TextEditingController();
  final TextEditingController urlController = TextEditingController();
  final TextEditingController retentionDaysController = TextEditingController(text: '7');

  bool get canCreate =>
      (identifierController.text.isNotEmpty || nameController.text.isNotEmpty) && existingTopic == null;

  /// Why the Create Topic fields do not make a valid topic, or null when they do or are empty.
  String? get createInputError {
    if (identifierController.text.isEmpty && nameController.text.isEmpty) {
      return null;
    }
    return topicError(topic: identifierController.text, name: nameController.text, retentionDays: _retentionDays);
  }

  /// The topic of the Create Topic identifier when Your Topics or the chain has it.
  Topic? get existingTopic {
    final id = identifierController.text.trim().toLowerCase();
    return _listed(id) ?? _onChain(id);
  }

  /// Why Create Topic cannot create the topic of the identifier, or null when it can.
  String? get existingTopicText => existingTopicNote(' on the Subscribe tab');

  /// [place] names where the user can subscribe.
  String? existingTopicNote(String place) => switch (existingTopic) {
    null => null,
    final topic when _listed(topic.topic.toLowerCase()) != null =>
      '${topic.name} (${topic.topic}) is already in Your Topics. It costs nothing.',
    final topic => '${topic.name} (${topic.topic}) is on the chain. Subscribe to it$place at no cost.',
  };

  String? createTopicError;
  String? subscribeError;
  String? importError;

  /// Why the last Leave failed.
  String? topicActionError;

  /// The fee to create the topic of the Create Topic fields.
  late final FeeQuote createFee = FeeQuote(notifyListeners);

  /// The fee to create the topic of the URL when no such topic is on the chain.
  late final FeeQuote subscribeFee = FeeQuote(notifyListeners);

  /// The topic of the URL field, when the URL is valid.
  TopicLine? urlTopic;

  /// The topic in Your Topics with the identifier of the URL.
  Topic? get listedTopic => _listed(urlTopic?.topic);

  /// The topic of the URL when it is on the chain and not in Your Topics.
  Topic? get chainTopic => listedTopic == null ? _onChain(urlTopic?.topic) : null;

  bool get canAdd => urlController.text.trim().isNotEmpty && listedTopic == null;

  /// Why Add cannot use the URL, or null when it can or the field is empty.
  String? get urlError {
    if (urlController.text.trim().isEmpty) {
      return null;
    }
    if (urlTopic case final line?) {
      return listedTopic == null && chainTopic == null ? line.creationError : null;
    }
    return TopicLine.formatError;
  }

  Topic? _listed(String? topic) => topics.firstWhereOrNull((t) => t.topic.toLowerCase() == topic);

  Topic? _onChain(String? topic) => chainTopics.firstWhereOrNull((t) => t.topic.toLowerCase() == topic);

  ManageNewsSubscriptionsViewModel() {
    _newsProvider.addListener(_onTopicsChanged);
    identifierController.addListener(_onTopicInputChanged);
    nameController.addListener(_onTopicInputChanged);
    urlController.addListener(_onUrlChanged);
    retentionDaysController.addListener(_onTopicInputChanged);
  }

  int? get _retentionDays {
    final text = retentionDaysController.text.trim();
    return text.isEmpty ? 7 : int.tryParse(text);
  }

  void _onTopicInputChanged() {
    createTopicError = null;
    final name = nameController.text;
    final days = _retentionDays;
    final valid = createInputError == null && existingTopic == null && identifierController.text.isNotEmpty;
    createFee.update(
      valid ? () => estimateTopicFee(TopicLine(retentionDays: days!, topic: '', name: name)) : null,
    );
    notifyListeners();
  }

  void _onTopicsChanged() {
    if (listedTopic != null || chainTopic != null) {
      subscribeFee.update(null);
    }
    if (existingTopic != null) {
      createFee.update(null);
    }
    notifyListeners();
  }

  void _onUrlChanged() {
    subscribeError = null;
    final line = urlTopic = TopicLine.tryParse(urlController.text);
    subscribeFee.update(
      line == null || line.creationError != null || listedTopic != null || chainTopic != null
          ? null
          : () => estimateTopicFee(line),
    );
    notifyListeners();
  }

  void _setCreateTopicError(String error) {
    createTopicError = error;
    notifyListeners();
  }

  Future<void> createTopic(BuildContext context) async {
    if (!canCreate || createInputError != null) {
      return;
    }
    final retentionDays = _retentionDays;

    createTopicError = null;
    notifyListeners();
    try {
      final name = nameController.text;
      final response = await sendNews(
        () => _api.misc.createTopic(identifierController.text, name, retentionDays: retentionDays!),
        shown: () => !disposed,
        done: 'Topic Created',
        detail: name,
      );
      await _newsProvider.fetch();
      if (!context.mounted) {
        return;
      }
      showSailToast(context, 'Topic created! txid: ${response.txid.substring(0, 8)}...');
      identifierController.clear();
      nameController.clear();
      retentionDaysController.text = '7';
    } catch (e) {
      _setCreateTopicError(errorText(e));
    }
  }

  Future<void> pasteUrl() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (data?.text != null) {
      urlController.text = data!.text!;
    }
  }

  Future<void> addFromUrl(BuildContext context) async {
    final line = urlTopic;
    if (line == null || urlError != null || listedTopic != null) {
      return;
    }
    if (chainTopic case final topic?) {
      await subscribe(context, topic);
      return;
    }

    try {
      final response = await sendNews(
        () => _api.misc.createTopic(line.topic, line.name, retentionDays: line.retentionDays),
        shown: () => !disposed,
        done: 'Topic Created',
        detail: line.name,
      );
      await _newsProvider.fetch();
      if (!context.mounted) {
        return;
      }
      showSailToast(context, 'Subscribed to "${line.name}"! txid: ${response.txid.substring(0, 8)}...');
      urlController.clear();
    } catch (e) {
      subscribeError = errorText(e);
      notifyListeners();
    }
  }

  /// Adds [topic], which is on the chain, to Your Topics. It costs nothing.
  Future<void> subscribe(BuildContext context, Topic topic) async {
    subscribeError = null;
    notifyListeners();
    try {
      await _api.misc.setTopicSubscribed(topic.topic, true);
    } catch (e) {
      subscribeError = errorText(e);
      notifyListeners();
      return;
    }
    await _newsProvider.fetch();
    if (urlTopic?.topic == topic.topic.toLowerCase()) {
      urlController.clear();
    }
    if (!context.mounted) {
      return;
    }
    showSailToast(context, 'Subscribed to "${topic.name}"');
  }

  /// Removes [topic] from Your Topics.
  Future<void> leave(Topic topic) async {
    topicActionError = null;
    notifyListeners();
    try {
      await _api.misc.setTopicSubscribed(topic.topic, false);
    } catch (e) {
      topicActionError = errorText(e);
      notifyListeners();
      return;
    }
    await _newsProvider.fetch();
  }

  Future<void> exportTopics(BuildContext context) async {
    final urls = topics.map((t) => '${t.retentionDays}{${t.topic}}${t.name}').join('\n');
    await Clipboard.setData(ClipboardData(text: urls));
    if (!context.mounted) {
      return;
    }
    showSailToast(context, 'Topics exported to clipboard');
  }

  Future<void> importTopics(BuildContext context) async {
    importError = null;
    notifyListeners();
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    if (text == null || text.trim().isEmpty) {
      importError = 'Clipboard is empty';
      notifyListeners();
      return;
    }
    if (!context.mounted) {
      return;
    }

    final result = await _import(
      context,
      TopicImport.fromText(text, listed: (t) => _listed(t) != null, onChain: _onChain),
    );
    if (result == null || !context.mounted) {
      return;
    }
    final (:added, :refused) = result;
    _setImportError(
      refused.length == 1 ? 'Failed to import 1 line.' : 'Failed to import ${refused.length} lines.',
      refused,
    );
    if (added > 0) {
      showSailToast(context, 'Imported $added topic(s)');
    } else if (refused.isEmpty) {
      showSailToast(context, 'No new topics to import');
    }
  }

  Future<void> restoreDefaults(BuildContext context) async {
    importError = null;
    notifyListeners();
    const defaults = [
      TopicLine(topic: 'a1a1a1a1', name: 'US Weekly', retentionDays: 7),
      TopicLine(topic: 'a2a2a2a2', name: 'Japan Weekly', retentionDays: 7),
    ];

    final result = await _import(
      context,
      TopicImport.of(
        [for (final line in defaults) (where: '${line.name} (${line.topic})', line: line)],
        listed: (t) => _listed(t) != null,
        onChain: _onChain,
      ),
    );
    if (result == null || !context.mounted) {
      return;
    }
    final (:added, :refused) = result;
    _setImportError(
      refused.length == 1
          ? 'Failed to restore 1 default topic.'
          : 'Failed to restore ${refused.length} default topics.',
      refused,
    );
    if (added > 0) {
      showSailToast(context, 'Restored $added default topic(s)');
    } else if (refused.isEmpty) {
      showSailToast(context, 'All default topics already exist');
    }
  }

  void _setImportError(String head, List<RefusedLine> refused) {
    if (refused.isEmpty) {
      return;
    }
    importError = [head, ...refusedLineTexts(refused)].join('\n');
    notifyListeners();
  }

  /// Subscribes to the free topics of [import], and creates its new topics
  /// after the user accepts the fees. Returns the number of added topics and
  /// each refused line, or null when the user backs out.
  Future<({int added, List<RefusedLine> refused})?> _import(BuildContext context, TopicImport import) async {
    if (import.toCreate.isNotEmpty) {
      final priced = await priceNewTopics([for (final topic in import.toCreate) topic.line]);
      if (!context.mounted || !await confirmNewTopics(context, priced, import)) {
        return null;
      }
    }

    final refused = [...import.refused];
    var added = 0;
    for (final (:where, :topic) in import.free) {
      try {
        await _api.misc.setTopicSubscribed(topic.topic, true);
        added++;
      } catch (e) {
        refused.add((where: where, reason: errorText(e)));
      }
    }
    for (final (:where, :line) in import.toCreate) {
      try {
        await sendNews(
          () => _api.misc.createTopic(line.topic, line.name, retentionDays: line.retentionDays),
          shown: () => !disposed,
          done: 'Topic Created',
          detail: line.name,
        );
        added++;
      } catch (e) {
        refused.add((where: where, reason: errorText(e)));
      }
    }
    await _newsProvider.fetch();
    return (added: added, refused: refused);
  }

  @override
  void dispose() {
    createFee.dispose();
    subscribeFee.dispose();
    _newsProvider.removeListener(_onTopicsChanged);
    identifierController.removeListener(_onTopicInputChanged);
    identifierController.dispose();
    nameController.removeListener(_onTopicInputChanged);
    nameController.dispose();
    retentionDaysController.removeListener(_onTopicInputChanged);
    retentionDaysController.dispose();
    urlController.removeListener(_onUrlChanged);
    urlController.dispose();
    super.dispose();
  }
}

class NewGraffitiView extends StatelessWidget {
  const NewGraffitiView({
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return ViewModelBuilder<NewGraffitiViewModel>.reactive(
      viewModelBuilder: () => NewGraffitiViewModel(),
      builder: (context, viewModel, child) {
        return SailColumn(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: SailStyleValues.padding16,
          mainAxisSize: MainAxisSize.min,
          leadingSpacing: true,
          children: [
            SailTextField(
              label: 'Message',
              controller: viewModel.messageController,
              onChanged: viewModel.onMessageEdited,
              hintText: 'Enter a message',
              size: TextFieldSize.small,
              minLines: 1,
              maxLines: 4,
            ),
            if (viewModel.graffitiError != null) SailInlineError(viewModel.graffitiError!),
            SizedBox(
              width: double.infinity,
              child: SailButton(
                label: 'Broadcast',
                onPressed: () => viewModel.createGraffiti(context),
                disabled: viewModel.messageController.text.isEmpty,
              ),
            ),
            if (viewModel.graffitiResult case final link?)
              Semantics(
                liveRegion: true,
                child: Wrap(
                  spacing: SailStyleValues.padding08,
                  runSpacing: SailStyleValues.padding04,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SailRow(
                      spacing: SailStyleValues.padding08,
                      children: [
                        SailSVG.fromAsset(SailSVGAsset.iconInfo, width: 16, color: context.sailTheme.colors.success),
                        SailText.primary13(NewGraffitiViewModel.broadcastTitle),
                      ],
                    ),
                    NotificationLinkText(link: link),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

class NewGraffitiViewModel extends BaseViewModel {
  static const broadcastTitle = 'Graffiti broadcast';
  final TextEditingController messageController = TextEditingController();
  final OrchestratorWalletRPC _orchestratorWallet = GetIt.I<OrchestratorRPC>().wallet;
  WalletReaderProvider get _walletReader => GetIt.I<WalletReaderProvider>();

  int _draftRevision = 0;

  String? graffitiError;
  NotificationLink? graffitiResult;

  NewGraffitiViewModel() {
    messageController.addListener(_onMessageChanged);
  }

  void _onMessageChanged() {
    graffitiError = null;
    notifyListeners();
  }

  /// Counts an edit of the user, which keeps the draft after a broadcast.
  void onMessageEdited(String _) {
    _draftRevision++;
  }

  Future<void> createGraffiti(BuildContext context) async {
    final message = messageController.text;
    final draftRevision = _draftRevision;
    if (message.isEmpty) {
      return;
    }

    graffitiError = null;
    graffitiResult = null;
    setBusy(true);
    try {
      final walletId = _walletReader.activeWalletId;
      if (walletId == null) {
        throw Exception('No active wallet');
      }

      final address = (await _orchestratorWallet.issueAddress(walletId)).address;
      final txid = (await _orchestratorWallet.sendTransaction(
        walletId: walletId,
        destinations: {address: 10000}, // 0.0001 BTC
        opReturnMessage: message,
        feeRateSatPerVbyte: 1,
      )).txid;

      final network = GetIt.I.get<BitcoinConfProvider>().network;
      final link = NotificationLink(text: 'View Transaction', url: mempoolTxUrl(txid, network));
      graffitiResult = link;
      notifyListeners();
      GetIt.I.get<NotificationProvider>().add(
        title: broadcastTitle,
        content: txid,
        dialogType: DialogType.success,
        links: [link],
      );

      if (!context.mounted || _draftRevision != draftRevision) {
        return;
      }
      messageController.clear();
    } catch (e) {
      graffitiError = 'Could not broadcast graffiti: $e';
    } finally {
      setBusy(false);
    }
  }

  @override
  void dispose() {
    messageController.removeListener(_onMessageChanged);
    messageController.dispose();
    super.dispose();
  }
}

class GraffitiExplorerView extends StatelessWidget {
  /// True draws the × that closes the dialog.
  final bool inDialog;

  const GraffitiExplorerView({
    super.key,
    this.inDialog = false,
  });

  @override
  Widget build(BuildContext context) {
    return ViewModelBuilder<GraffitiExplorerViewModel>.reactive(
      viewModelBuilder: () => GraffitiExplorerViewModel(),
      builder: (context, viewModel, child) {
        final hasFilters =
            viewModel.fromDate != null || viewModel.toDate != null || viewModel.searchController.text.isNotEmpty;
        final phone = SailStyleValues.phoneLayout(context);

        return SailCard(
          title: 'Graffiti Explorer',
          subtitle: 'Browse blockchain graffiti and OP_RETURN data',
          error: viewModel.readError,
          widgetHeaderEnd: SailButton(
            label: 'New Graffiti',
            onPressed: () => newGraffitiDialog(context),
          ),
          withCloseButton: inDialog,
          child: LayoutBuilder(
            builder: (context, constraints) {
              // Calculate available height for the table (total height minus filter row and spacing)
              final filterHeight = SailStyleValues.phoneLayout(context) ? 124 : 60;
              final tableHeight = constraints.maxHeight.isFinite ? constraints.maxHeight - filterHeight : 500.0;

              final search = SailTextField(
                hintText: 'Search by message or txid...',
                controller: viewModel.searchController,
                prefixIcon: Padding(
                  padding: const EdgeInsets.only(left: 12, right: 8),
                  child: SailSVG.fromAsset(
                    SailSVGAsset.search,
                    width: 20,
                    height: 20,
                    color: context.sailTheme.colors.textTertiary,
                  ),
                ),
                prefixIconConstraints: const BoxConstraints(maxHeight: 20, maxWidth: 40),
              );
              final fromField = _DatePickerField(
                label: 'From',
                value: viewModel.fromDate,
                onChanged: viewModel.setFromDate,
                lastDate: viewModel.toDate ?? DateTime.now(),
                compact: phone,
              );
              final toField = _DatePickerField(
                label: 'To',
                value: viewModel.toDate,
                onChanged: viewModel.setToDate,
                firstDate: viewModel.fromDate,
                lastDate: DateTime.now(),
                compact: phone,
              );
              final clear = hasFilters
                  ? SailButton(
                      label: 'Clear',
                      variant: ButtonVariant.ghost,
                      onPressed: () async => viewModel.clearFilters(),
                    )
                  : null;

              return SailColumn(
                spacing: SailStyleValues.padding16,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (phone) ...[
                    search,
                    Wrap(
                      spacing: SailStyleValues.padding08,
                      runSpacing: SailStyleValues.padding08,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [fromField, toField, ?clear],
                    ),
                  ] else
                    SailRow(
                      spacing: SailStyleValues.padding16,
                      children: [
                        Expanded(flex: 2, child: search),
                        Expanded(child: fromField),
                        Expanded(child: toField),
                        ?clear,
                      ],
                    ),
                  SizedBox(
                    height: tableHeight,
                    child: GraffitiTable(
                      entries: viewModel.entries,
                      sortColumn: viewModel.sortColumn,
                      sortAscending: viewModel.sortAscending,
                      onSort: viewModel.onSort,
                    ),
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }

  Future<void> newGraffitiDialog(BuildContext context) async {
    await widgetDialog(
      context: context,
      title: 'New Graffiti',
      subtitle: 'Write whatever you want and broadcast it to the blockchain',
      child: const NewGraffitiView(),
    );
  }
}

class _DatePickerField extends StatelessWidget {
  final String label;
  final DateTime? value;
  final ValueChanged<DateTime?> onChanged;
  final DateTime? firstDate;
  final DateTime? lastDate;

  /// True takes the width of the date, with the icon first.
  final bool compact;

  const _DatePickerField({
    required this.label,
    required this.value,
    required this.onChanged,
    this.firstDate,
    this.lastDate,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final date = value;
    final text = date == null ? label : formatDay(date);

    return SailTappable(
      onTap: () async {
        final picked = await showSailDatePicker(
          context: context,
          initialDate: value ?? lastDate ?? DateTime.now(),
          firstDate: firstDate ?? DateTime(2009),
          lastDate: lastDate ?? DateTime.now(),
        );
        if (picked != null) {
          onChanged(picked);
        }
      },
      borderRadius: context.sailTheme.chrome.radius,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: theme.colors.backgroundSecondary,
          borderRadius: context.sailTheme.chrome.radius,
          border: Border.all(color: theme.colors.border),
        ),
        child: compact
            ? SailRow(
                spacing: SailStyleValues.padding08,
                children: [
                  SailSVG.fromAsset(SailSVGAsset.calendar, color: theme.colors.textTertiary, width: 12),
                  SailText.secondary12(
                    text,
                    color: value != null ? theme.colors.text : theme.colors.textTertiary,
                  ),
                ],
              )
            : SailRow(
                spacing: SailStyleValues.padding08,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  SailText.secondary12(
                    text,
                    color: value != null ? theme.colors.text : theme.colors.textTertiary,
                  ),
                  SailSVG.fromAsset(
                    SailSVGAsset.calendar,
                    width: 20,
                    height: 22,
                    color: theme.colors.textTertiary,
                  ),
                ],
              ),
      ),
    );
  }
}

class GraffitiExplorerViewModel extends BaseViewModel {
  static const searchDelay = Duration(milliseconds: 300);

  static const _sorts = {
    'time': OPReturnSort.OP_RETURN_SORT_TIME,
    'height': OPReturnSort.OP_RETURN_SORT_HEIGHT,
    'fee': OPReturnSort.OP_RETURN_SORT_FEE,
    'txid': OPReturnSort.OP_RETURN_SORT_TXID,
    'message': OPReturnSort.OP_RETURN_SORT_MESSAGE,
  };

  BitwindowRPC get _api => GetIt.I.get<BitwindowRPC>();
  final BlockchainProvider _blockchain = GetIt.I.get<BlockchainProvider>();
  final SyncProvider _sync = GetIt.I.get<SyncProvider>();
  final SyncedTipWatch _tip = SyncedTipWatch();
  final TextEditingController searchController = TextEditingController();

  String _sortColumn = 'time';
  bool _sortAscending = false;
  DateTime? _fromDate;
  DateTime? _toDate;

  String _search = '';
  Timer? _searchTimer;
  int _reads = 0;
  String? _pendingOpReturnState;

  /// The rows of the last read that worked, in the server order.
  List<OPReturn> entries = [];

  /// The error of the last read, or null when it worked.
  String? readError;

  /// True until the first read ends.
  bool loading = true;

  String get sortColumn => _sortColumn;
  bool get sortAscending => _sortAscending;
  DateTime? get fromDate => _fromDate;
  DateTime? get toDate => _toDate;

  GraffitiExplorerViewModel() {
    _blockchain.addListener(read);
    _blockchain.recentChanged.addListener(read);
    _sync.addListener(_onSyncChanged);
    searchController.addListener(_onSearchChanged);
    read();
  }

  void _onSyncChanged() {
    final info = _sync.bitwindowdSyncInfo;
    final previous = _pendingOpReturnState;
    _pendingOpReturnState = info?.pendingOpReturnState;
    if (_tip.moved(_sync, synced: info != null) || _pendingOpReturnState != previous) {
      read();
    }
  }

  ListOPReturnRequest get request => ListOPReturnRequest(
    search: _search,
    from: _fromDate == null ? null : Timestamp.fromDateTime(_dayStart(_fromDate!)),
    to: _toDate == null ? null : Timestamp.fromDateTime(_dayStart(_toDate!, plusDays: 1)),
    sort: _sorts[_sortColumn],
    ascending: _sortAscending,
  );

  static DateTime _dayStart(DateTime date, {int plusDays = 0}) => DateTime(date.year, date.month, date.day + plusDays);

  /// Reads the rows for the current filter. Only the newest read changes the rows.
  Future<void> read() async {
    final id = ++_reads;
    try {
      final rows = await _api.misc.listOPReturns(request);
      if (id != _reads) {
        return;
      }
      entries = rows;
      readError = null;
    } catch (e) {
      if (id != _reads) {
        return;
      }
      readError = e.toString();
    }
    loading = false;
    notifyListeners();
  }

  void _onSearchChanged() {
    final search = searchController.text.trim();
    if (search == _search) {
      return;
    }
    _search = search;
    _searchTimer?.cancel();
    _searchTimer = Timer(searchDelay, read);
    notifyListeners();
  }

  void setFromDate(DateTime? date) {
    _fromDate = date;
    read();
    notifyListeners();
  }

  void setToDate(DateTime? date) {
    _toDate = date;
    read();
    notifyListeners();
  }

  void clearFilters() {
    _fromDate = null;
    _toDate = null;
    _search = '';
    _searchTimer?.cancel();
    searchController.clear();
    read();
    notifyListeners();
  }

  void onSort(String column) {
    if (_sortColumn == column) {
      _sortAscending = !_sortAscending;
    } else {
      _sortColumn = column;
      _sortAscending = column != 'time';
    }
    read();
    notifyListeners();
  }

  @override
  void dispose() {
    _searchTimer?.cancel();
    _blockchain.removeListener(read);
    _blockchain.recentChanged.removeListener(read);
    _sync.removeListener(_onSyncChanged);
    searchController.removeListener(_onSearchChanged);
    searchController.dispose();
    super.dispose();
  }
}

class GraffitiTable extends StatelessWidget {
  static const columns = ['time', 'height', 'fee', 'txid', 'message'];

  final List<OPReturn> entries;
  final String sortColumn;
  final bool sortAscending;
  final void Function(String column) onSort;

  const GraffitiTable({
    super.key,
    required this.entries,
    required this.sortColumn,
    required this.sortAscending,
    required this.onSort,
  });

  static const _phoneTimeWidth = 140.0;
  static const _phoneHeightWidth = 76.0;

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final formatter = GetIt.I<FormatterProvider>();
    final phone = SailStyleValues.phoneLayout(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final phoneMessageWidth = max(
          defaultMinColumnWidth,
          constraints.maxWidth - _phoneTimeWidth - _phoneHeightWidth,
        );
        return ListenableBuilder(
          listenable: formatter,
          builder: (context, child) => SailTable(
            backgroundColor: theme.colors.backgroundSecondary,
            getRowId: (index) => entries[index].id.toString(),
            phoneColumns: const [0, 1, 4],
            headerBuilder: (context) => const [
              SailTableHeaderCell(name: 'Time'),
              SailTableHeaderCell(name: 'Height'),
              SailTableHeaderCell(name: 'Fee'),
              SailTableHeaderCell(name: 'TXID'),
              SailTableHeaderCell(name: 'Message'),
            ],
            rowBuilder: (context, row, selected) {
              final entry = entries[row];
              return [
                SailTableCell(
                  value: formatTime(entry.createTime.toDateTime()),
                  width: phone ? _phoneTimeWidth : null,
                ),
                SailTableCell(
                  value: entry.height == 0 ? '-' : entry.height.toString(),
                  width: phone ? _phoneHeightWidth : null,
                ),
                SailTableCell(value: entry.feeSats == 0 ? '-' : formatter.formatSats(entry.feeSats.toInt())),
                SailTableCell(value: shortenId(entry.txid), copyValue: entry.txid, monospace: true),
                SailTableCell(
                  value: entry.message,
                  width: phone ? phoneMessageWidth : null,
                  child: phone ? SailText.primary13(entry.message) : null,
                ),
              ];
            },
            rowCount: entries.length,
            emptyPlaceholder: 'No graffiti found',
            sortColumnIndex: columns.indexOf(sortColumn),
            sortAscending: sortAscending,
            onSort: (columnIndex, ascending) => onSort(columns[columnIndex]),
          ),
        );
      },
    );
  }
}

class FireplaceStatsView extends StatelessWidget {
  /// The age of the price and the failure of its last read. Read each second,
  /// so only the price card rebuilds for the age.
  final String Function() priceStatus;
  final String price;
  final String priceTitle;

  /// Null before the first good read and after a failed read, so the tiles show "-".
  final GetFireplaceStatsResponse? stats;

  /// The last read failed.
  final bool failed;
  final bool loading;

  const FireplaceStatsView({
    super.key,
    required this.priceStatus,
    required this.price,
    required this.priceTitle,
    required this.stats,
    this.failed = false,
    required this.loading,
  });

  String _value(Int64 Function(GetFireplaceStatsResponse s) read) {
    final current = stats;
    return current == null ? '-' : read(current).toString();
  }

  String _subtitle(String period) => failed ? 'Could not read the stats' : period;

  @override
  Widget build(BuildContext context) {
    List<Widget> cardList = [
      _EachSecond(
        builder: (context) => FireplaceStat(
          title: priceTitle,
          subtitle: priceStatus(),
          value: price,
          bitcoinAmount: true,
          icon: SailSVGAsset.dollarSign,
          loading: loading,
        ),
      ),
      FireplaceStat(
        title: 'New Transactions',
        value: _value((s) => s.transactionCount24h),
        subtitle: _subtitle('Last 24 Hours'),
        icon: SailSVGAsset.iconTransactions,
        loading: loading,
      ),
      FireplaceStat(
        title: 'New Coinnews',
        value: _value((s) => s.coinnewsCount7d),
        subtitle: _subtitle('Last 7 Days'),
        icon: SailSVGAsset.newspaper,
        loading: loading,
      ),
      FireplaceStat(
        title: 'Number of Blocks',
        value: _value((s) => s.blockCount24h),
        subtitle: _subtitle('Last 24 Hours'),
        icon: SailSVGAsset.blocks,
        loading: loading,
      ),
    ];

    if (SailStyleValues.phoneLayout(context)) {
      return SailStatList(children: cardList);
    }

    final theme = SailTheme.of(context);
    return DecoratedBox(
      key: const Key('FireplaceStrip'),
      decoration: theme.chrome.panel(theme.colors),
      child: Padding(
        padding: const EdgeInsets.all(SailStyleValues.padding16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [for (final card in cardList) Expanded(child: card)],
        ),
      ),
    );
  }
}

class _EachSecond extends StatefulWidget {
  final WidgetBuilder builder;

  const _EachSecond({required this.builder});

  @override
  State<_EachSecond> createState() => _EachSecondState();
}

class _EachSecondState extends State<_EachSecond> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (!Environment.isInTest) {
      _timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}
