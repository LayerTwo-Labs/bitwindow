import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:bitwindow/env.dart';
import 'package:bitwindow/pages/overview_page.dart';
import 'package:bitwindow/providers/blockchain_provider.dart';
import 'package:bitwindow/providers/news_provider.dart';
import 'package:bitwindow/utils/error_text.dart';
import 'package:bitwindow/utils/explorer_url.dart';
import 'package:bitwindow/utils/web_link.dart';
import 'package:bitwindow/widgets/news_cost.dart';
import 'package:bitwindow/widgets/pagination.dart';
import 'package:collection/collection.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:get_it/get_it.dart';
import 'package:intl/intl.dart' show Intl;
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:sail_ui/sail_ui.dart';

/// The kinds of a story, by the number that the chain holds.
const storyKinds = {0: 'Link', 1: 'Text', 2: 'Ask', 3: 'Show', 4: 'Poll', 5: 'Job'};

/// The topic, the kind, the NSFW mark and the date of a story, in one line.
/// A link is the kind of a story with no choice, so it has no name here.
String storyMeta(CoinNews news, {required String? topicName, required String date, String separator = ' · '}) {
  final kind = news.subtype == 0 ? null : storyKinds[news.subtype];
  return [
    ?topicName,
    ?kind,
    if (news.nsfw) 'NSFW',
    date,
  ].join(separator);
}

/// The time of a story by [format], or "Pending" for a story in the mempool.
String storyTime(CoinNews news, String Function(DateTime time) format) =>
    news.pending ? 'Pending' : format(news.createTime.toDateTime());

/// A wider topic name ends in "…", so the open list stays in the window.
const double _topicItemWidth = 320;

List<SailDropdownItem<String>> topicDropdownItems(List<Topic> topics) {
  final names = <String>{};
  final repeatedNames = <String>{};
  for (final topic in topics) {
    if (!names.add(topic.name)) {
      repeatedNames.add(topic.name);
    }
  }
  SailDropdownItem<String> item(String id, String label) => SailDropdownItem<String>(
    value: id,
    label: label,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: _topicItemWidth),
      child: SailText.primary13(label, maxLines: 1, overflow: TextOverflow.ellipsis),
    ),
  );
  return [
    for (final topic in topics)
      item(
        topic.topic,
        [
          if (repeatedNames.contains(topic.name)) '${topic.topic} · ',
          topic.name,
          if (!topic.confirmed) ' (pending)',
        ].join(),
      ),
  ];
}

/// Selects one of [topics]. A long topic name ends in "…" at the width that the parent gives.
class TopicDropdown extends StatelessWidget {
  final List<Topic> topics;
  final String? topic;
  final Future<void> Function(String topic) onChanged;
  final Alignment alignment;

  const TopicDropdown({
    super.key,
    required this.topics,
    required this.topic,
    required this.onChanged,
    this.alignment = Alignment.centerLeft,
  });

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: alignment,
      heightFactor: 1,
      child: IntrinsicWidth(
        child: SailDropdownButton<String>(
          items: topicDropdownItems(topics),
          onChanged: (value) {
            if (value != null) {
              onChanged(value);
            }
          },
          value: topic,
          hint: 'Select topic',
        ),
      ),
    );
  }
}

/// The items of the "…" menu in the head of a Coin News card.
List<SailMenuEntity> coinNewsMenuItems(BuildContext context) => [
  SailMenuItem(
    onSelected: () => displayCreateTopicDialog(context),
    child: SailText.primary12('Manage Topics'),
  ),
  SailMenuItem(
    onSelected: () => displayGraffitiExplorerDialog(context),
    child: SailText.primary12('Graffiti Explorer'),
  ),
];

class CoinNewsView extends ViewModelWidget<CoinNewsViewModel> {
  const CoinNewsView({super.key});

  @override
  Widget build(BuildContext context, CoinNewsViewModel viewModel) {
    final selectedTopicCount = viewModel.selectedTopicIds.length;
    return SailCard(
      title: 'Coin News',
      titleTooltip: 'Stay up-to-date on the latest world developments',
      error: viewModel.readError,
      widgetHeaderEnd: SailRowMenuButton(items: () => coinNewsMenuItems(context)),
      child: SailRow(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: SailStyleValues.padding16,
        children: [
          Flexible(
            child: SailColumn(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.start,
              spacing: 0,
              mainAxisSize: MainAxisSize.min,
              children: [
                SailRow(
                  spacing: SailStyleValues.padding16,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  mainAxisSize: MainAxisSize.max,
                  children: [
                    Expanded(
                      child: SailTextField(hintText: 'Search coin news...', controller: viewModel.searchController),
                    ),
                    if (viewModel.topics.isNotEmpty)
                      SailMultiSelectDropdown(
                        selectedCountText: selectedTopicCount == 1 ? '1 topic' : '$selectedTopicCount topics',
                        items: topicDropdownItems(viewModel.topics),
                        selectedValues: viewModel.selectedTopicIds,
                        onSelected: viewModel.toggleTopic,
                        searchPlaceholder: 'Select topics..',
                      ),
                    SailButton(
                      label: 'Broadcast',
                      onPressed: viewModel.topics.isNotEmpty && viewModel.selectedTopicIds.isNotEmpty
                          ? () => displayBroadcastNewsDialog(context, topic: viewModel.broadcastTopic)
                          : null,
                    ),
                  ],
                ),
                const SailSpacing(16),
                if (viewModel.noTopics)
                  const NoNewsTopics()
                else ...[
                  CoinNewsTable(
                    entries: viewModel.paginatedEntries,
                    onSort: viewModel.sortEntries,
                    sortColumn: viewModel.sortColumn,
                    sortAscending: viewModel.sortAscending,
                    loading: viewModel.loading,
                    onArticleSelected: (news) => showCoinNewsArticle(context, news),
                  ),
                  const SizedBox(height: 16),
                  Pagination(
                    currentPage: viewModel.currentPage,
                    totalPages: viewModel.totalPages,
                    onPageChanged: viewModel.setPage,
                    pageSize: viewModel.pageSize,
                    pageSizeOptions: const [3, 5, 10, 20],
                    onPageSizeChanged: (val) => viewModel.setPageSize(val ?? viewModel.pageSize),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The failed read of the news, in red under a card header.
class NewsReadError extends StatelessWidget {
  final String message;

  const NewsReadError(this.message, {super.key});

  @override
  Widget build(BuildContext context) {
    return SailText.primary12(
      message,
      color: context.sailTheme.colors.error,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
  }
}

/// Height that fits four whole story rows per column.
const double _largeWidgetHeight = 387;

/// Height that fits four whole story rows in a stacked phone card.
const double _stackedStoriesHeight = 232;

class CoinNewsLargeView extends ViewModelWidget<CoinNewsLargeViewModel> {
  const CoinNewsLargeView({super.key});

  @override
  Widget build(BuildContext context, CoinNewsLargeViewModel viewModel) {
    if (SailStyleValues.phoneLayout(context)) {
      return SailColumn(
        spacing: SailStyleValues.padding16,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (topic, onChanged, left) in [
            (viewModel.leftTopic, viewModel.setLeftTopic, true),
            (viewModel.rightTopic, viewModel.setRightTopic, false),
          ])
            _LargeColumn(
              topic: topic,
              onTopicChanged: onChanged,
              entries: viewModel.entriesFor(topic),
              outdatedCount: viewModel.outdatedCountFor(topic),
              viewModel: viewModel,
              withTopicAction: left,
              stacked: true,
            ),
        ],
      );
    }
    return SizedBox(
      height: _largeWidgetHeight,
      child: SailRow(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: SailStyleValues.padding16,
        children: [
          Expanded(
            child: _LargeColumn(
              topic: viewModel.leftTopic,
              onTopicChanged: viewModel.setLeftTopic,
              entries: viewModel.entriesFor(viewModel.leftTopic),
              outdatedCount: viewModel.outdatedCountFor(viewModel.leftTopic),
              viewModel: viewModel,
              withTopicAction: true,
            ),
          ),
          Expanded(
            child: _LargeColumn(
              topic: viewModel.rightTopic,
              onTopicChanged: viewModel.setRightTopic,
              entries: viewModel.entriesFor(viewModel.rightTopic),
              outdatedCount: viewModel.outdatedCountFor(viewModel.rightTopic),
              viewModel: viewModel,
              withTopicAction: false,
            ),
          ),
        ],
      ),
    );
  }
}

class _LargeColumn extends StatelessWidget {
  final String topic;
  final Future<void> Function(String topic) onTopicChanged;
  final List<CoinNews> entries;
  final int outdatedCount;
  final CoinNewsLargeViewModel viewModel;

  /// True sizes the card to its stories, up to four rows, for the phone stack.
  final bool stacked;

  /// True puts the Manage Topics button in the card when there are no topics.
  final bool withTopicAction;

  const _LargeColumn({
    required this.topic,
    required this.onTopicChanged,
    required this.entries,
    required this.outdatedCount,
    required this.viewModel,
    required this.withTopicAction,
    this.stacked = false,
  });

  @override
  Widget build(BuildContext context) {
    return SailCard(
      child: SailColumn(
        spacing: SailStyleValues.padding12,
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: stacked ? MainAxisSize.min : MainAxisSize.max,
        children: [
          SailRow(
            children: [
              SailText.primary15('Coin News', bold: true),
              if (viewModel.topics.isNotEmpty)
                Expanded(
                  child: TopicDropdown(
                    topics: viewModel.topics,
                    topic: topic,
                    onChanged: onTopicChanged,
                    alignment: Alignment.centerRight,
                  ),
                ),
            ],
          ),
          if (viewModel.readError != null) NewsReadError(viewModel.readError!),
          if (stacked)
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: _stackedStoriesHeight),
              child: _body(context),
            )
          else
            Expanded(child: _body(context)),
          if (outdatedCount > 0 || viewModel.showOutdated) _outdatedLink(context),
        ],
      ),
    );
  }

  Widget _outdatedLink(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: SailButton(
        label: viewModel.showOutdated ? 'Hide Outdated' : 'Show Outdated',
        variant: ButtonVariant.link,
        small: true,
        onPressed: () async => viewModel.toggleOutdated(),
      ),
    );
  }

  Widget _body(BuildContext context) {
    if (viewModel.loading) {
      return Center(child: SailText.secondary12('Loading…'));
    }
    if (viewModel.noTopics) {
      return NoNewsTopics(withAction: withTopicAction);
    }
    if (entries.isEmpty) {
      return Center(
        child: SailColumn(
          spacing: SailStyleValues.padding04,
          mainAxisSize: MainAxisSize.min,
          children: [
            SailText.primary15('Nothing here yet', bold: true),
            SailText.secondary12('Broadcast a story to start the feed.'),
          ],
        ),
      );
    }
    return ListView.builder(
      shrinkWrap: stacked,
      padding: EdgeInsets.zero,
      itemCount: entries.length,
      itemBuilder: (context, i) => _LargeStoryRow(entry: entries[i], outdated: entries[i].outdated),
    );
  }
}

/// One ranked story: headline, then its origin.
class _LargeStoryRow extends StatefulWidget {
  final CoinNews entry;
  final bool outdated;

  const _LargeStoryRow({required this.entry, required this.outdated});

  @override
  State<_LargeStoryRow> createState() => _LargeStoryRowState();
}

class _LargeStoryRowState extends State<_LargeStoryRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final date = storyTime(widget.entry, (time) => time.toLocal().toIso8601String().substring(0, 10));
    final topicName = GetIt.I.get<NewsProvider>().topicName(widget.entry.topic);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: () => showCoinNewsArticle(context, widget.entry),
        child: Opacity(
          opacity: widget.outdated ? 0.5 : 1,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: _hovered ? theme.colors.backgroundSecondary : SailColorScheme.transparent,
              border: Border(bottom: BorderSide(color: theme.colors.divider)),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: SailStyleValues.padding08,
                vertical: SailStyleValues.padding10,
              ),
              child: SailColumn(
                spacing: SailStyleValues.padding04,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SailText.primary13(widget.entry.headline, bold: true),
                  SailText.secondary12(storyMeta(widget.entry, topicName: topicName, date: date)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class CoinNewsLargeViewModel extends BaseViewModel {
  final NewsProvider _newsProvider = GetIt.I.get<NewsProvider>();
  final ClientSettings _settings = GetIt.I.get<ClientSettings>();
  late final Future<void> _topicsLoaded;

  String? _savedLeftTopic;
  String? _savedRightTopic;

  String get leftTopic => _newsProvider.topicOnChain(_savedLeftTopic) ?? '';
  String get rightTopic => _newsProvider.topicOnChain(_savedRightTopic, fallback: 1) ?? '';

  /// Stories past their topic's retention are hidden until the user asks.
  bool showOutdated = false;

  CoinNewsLargeViewModel() {
    _newsProvider.addListener(notifyListeners);
    _topicsLoaded = _loadTopics();
  }

  bool get loading => _newsProvider.loading;
  String? get readError => _newsProvider.readError;
  List<Topic> get topics => _newsProvider.topics;
  bool get noTopics => _newsProvider.noTopics;

  Future<void> _loadTopics() async {
    final config = (await _settings.getValue(SelectedTopicsSetting())).value;
    _savedLeftTopic = config.leftTopic;
    _savedRightTopic = config.rightTopic;
    notifyListeners();
  }

  Future<void> setLeftTopic(String topic) async {
    await _topicsLoaded;
    _savedLeftTopic = topic;
    await _settings.mergeValue(SelectedTopicsSetting(), (config) => config.copyWith(leftTopic: topic));
    notifyListeners();
  }

  Future<void> setRightTopic(String topic) async {
    await _topicsLoaded;
    _savedRightTopic = topic;
    await _settings.mergeValue(SelectedTopicsSetting(), (config) => config.copyWith(rightTopic: topic));
    notifyListeners();
  }

  void toggleOutdated() {
    showOutdated = !showOutdated;
    notifyListeners();
  }

  int outdatedCountFor(String topic) {
    return _allFor(topic).where((news) => news.outdated).length;
  }

  List<CoinNews> entriesFor(String topic) {
    return _allFor(topic).where((news) => showOutdated || !news.outdated).toList();
  }

  List<CoinNews> _allFor(String topic) {
    if (loading) {
      return [...dummyData];
    }
    return _newsProvider.news.where((news) => news.topic == topic).toList();
  }

  @override
  void dispose() {
    _newsProvider.removeListener(notifyListeners);
    super.dispose();
  }
}

class CoinNewsViewModel extends BaseViewModel {
  BitwindowRPC get bitwindowd => GetIt.I.get<BitwindowRPC>();

  final NewsProvider _newsProvider = GetIt.I.get<NewsProvider>();
  final ClientSettings _settings = GetIt.I.get<ClientSettings>();
  final TextEditingController searchController = TextEditingController();

  // Pagination state
  int _currentPage = 1;
  int pageSize = 5;

  /// The selected page, kept inside the pages that the filtered entries fill.
  int get currentPage => _currentPage.clamp(1, totalPages);

  // Sorting state
  bool _sortAscending = false;
  String _sortColumn = 'date';

  String get sortColumn => _sortColumn;
  bool get sortAscending => _sortAscending;

  // Selected article for side panel
  CoinNews? selectedArticle;
  String? selectedRowId;

  void selectArticle(CoinNews news) {
    // Find the index in paginatedEntries for row highlighting
    final index = paginatedEntries.indexOf(news);
    selectedRowId = index >= 0 ? index.toString() : null;
    selectedArticle = news;
    notifyListeners();
  }

  void clearSelection() {
    selectedArticle = null;
    selectedRowId = null;
    notifyListeners();
  }

  bool get loading => _newsProvider.loading;
  String? get readError => _newsProvider.readError;

  double get coinnewsHeight {
    switch (pageSize) {
      case 3:
        return 289;
      case 5:
        return 337;
      case 10:
        return 457;
      case 20:
        return 553;
      default:
        return 400;
    }
  }

  List<CoinNews> get entries {
    if (loading) {
      // if loading, add dummy date for the skeletonizer to render things properly
      return [
        CoinNews(
          topic: 'bitcoin',
          headline: 'Bitcoin price hits new all-time high',
          content: 'Bitcoin price hits new all-time high',
          createTime: Timestamp.fromDateTime(DateTime.now()),
        ),
        CoinNews(
          topic: 'bitcoin',
          headline: 'Bitcoin price hits new all-time high',
          content: 'Bitcoin price hits new all-time high',
          createTime: Timestamp.fromDateTime(DateTime.now()),
        ),
        CoinNews(
          topic: 'drivechain',
          headline: 'Drivechain upgrade successfully completed',
          content:
              'The long-awaited Drivechain upgrade has been successfully implemented, bringing bitcoin to the masses.',
          createTime: Timestamp.fromDateTime(DateTime.now().subtract(const Duration(hours: 2))),
        ),
        CoinNews(
          topic: 'defi',
          headline: 'New DeFi protocol launches with 100M TVL',
          content: 'A revolutionary DeFi protocol has launched, offering innovative yield farming strategies and cross-layer (using drivechain!!) liquidity solutions.',
          createTime: Timestamp.fromDateTime(DateTime.now().subtract(const Duration(hours: 4))),
        ),
        CoinNews(
          topic: 'bitcoin',
          headline: 'Major financial institution announces Bitcoin ETF',
          content: 'A leading financial institution has filed for a spot Bitcoin ETF, potentially opening the door for institutional investors to gain direct exposure to Bitcoin.',
          createTime: Timestamp.fromDateTime(DateTime.now().subtract(const Duration(hours: 6))),
        ),
      ];
    }

    final selectedTopics = selectedTopicIds;
    final filteredEntries = _newsProvider.currentNews
        .where(
          (news) =>
              selectedTopics.contains(news.topic) &&
              (searchController.text.isEmpty ||
                  news.headline.toLowerCase().contains(searchController.text.toLowerCase()) ||
                  news.content.toLowerCase().contains(searchController.text.toLowerCase())),
        )
        .toList();

    // A stable sort keeps the fee rank of the server between equal values.
    mergeSort(
      filteredEntries,
      compare: (a, b) {
        final result = switch (_sortColumn) {
          'topic' => _topicLabel(a).compareTo(_topicLabel(b)),
          'title' => a.headline.toLowerCase().compareTo(b.headline.toLowerCase()),
          'readtime' => readTimeMinutes(a.content).compareTo(readTimeMinutes(b.content)),
          'fee' => a.feeSats.compareTo(b.feeSats),
          _ => a.createTime.toDateTime().compareTo(b.createTime.toDateTime()),
        };
        return _sortAscending ? result : -result;
      },
    );

    return filteredEntries;
  }

  String _topicLabel(CoinNews news) => (_newsProvider.topicName(news.topic) ?? news.topic).toLowerCase();

  List<CoinNews> get paginatedEntries {
    final start = (currentPage - 1) * pageSize;
    final end = (start + pageSize).clamp(0, entries.length);
    return entries.sublist(start, end);
  }

  int get totalPages => (entries.length / pageSize).ceil().clamp(1, 9999);

  void setPage(int page) {
    _currentPage = page;
    notifyListeners();
  }

  void setPageSize(int size) async {
    pageSize = size;
    _currentPage = 1;

    // Persist the page size
    final setting = PageSizeSetting(newValue: size);
    await _settings.setValue(setting);

    notifyListeners();
  }

  List<Topic> get topics => _newsProvider.topics;
  bool get noTopics => _newsProvider.noTopics;

  List<String>? _selectedTopicIds = [];
  List<String> get selectedTopicIds => _newsProvider.topicsOnChain(_selectedTopicIds);

  /// The topic for a new story: the one selected topic, or null when more topics are selected.
  String? get broadcastTopic => selectedTopicIds.length == 1 ? selectedTopicIds.single : null;

  CoinNewsViewModel() {
    _newsProvider.addListener(notifyListeners);
    _loadSelectedTopics();
    _loadPageSize();
    searchController.addListener(notifyListeners);
  }

  Future<void> _loadSelectedTopics() async {
    if (Environment.isInTest) {
      return;
    }

    final setting = await _settings.getValue(SelectedTopicsSetting());
    _selectedTopicIds = setting.value.selectedTopics;
    notifyListeners();
  }

  Future<void> _loadPageSize() async {
    if (Environment.isInTest) {
      return;
    }

    final setting = PageSizeSetting();
    final loadedSetting = await _settings.getValue(setting);
    pageSize = loadedSetting.value;
    notifyListeners();
  }

  Future<void> setSelectedTopics(List<String> topicIds) async {
    _selectedTopicIds = topicIds;

    await _settings.mergeValue(SelectedTopicsSetting(), (config) => config.copyWith(selectedTopics: topicIds));

    notifyListeners();
  }

  Future<void> toggleTopic(String topicId) async {
    final newSelection = List<String>.of(selectedTopicIds);
    if (newSelection.contains(topicId)) {
      newSelection.remove(topicId);
    } else {
      newSelection.add(topicId);
    }
    await setSelectedTopics(newSelection);
  }

  void sortEntries(String column) {
    if (_sortColumn == column) {
      _sortAscending = !_sortAscending;
    } else {
      _sortColumn = column;
      // Default to descending for date column, ascending for others
      _sortAscending = column != 'date';
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _newsProvider.removeListener(notifyListeners);
    searchController.removeListener(notifyListeners);
    searchController.dispose();
    super.dispose();
  }
}

List<CoinNews> get dummyData => [
  // if loading, add dummy date for the skeletonizer to render things properly
  CoinNews(
    topic: 'bitcoin',
    headline: 'Bitcoin price hits new all-time high',
    content: 'Bitcoin price hits new all-time high',
    createTime: Timestamp.fromDateTime(DateTime.now()),
  ),
  CoinNews(
    topic: 'bitcoin',
    headline: 'Bitcoin price hits new all-time high',
    content: 'Bitcoin price hits new all-time high',
    createTime: Timestamp.fromDateTime(DateTime.now()),
  ),
  CoinNews(
    topic: 'drivechain',
    headline: 'Drivechain upgrade successfully completed',
    content: 'The long-awaited Drivechain upgrade has been successfully implemented, bringing bitcoin to the masses.',
    createTime: Timestamp.fromDateTime(DateTime.now().subtract(const Duration(hours: 2))),
  ),
  CoinNews(
    topic: 'defi',
    headline: 'New DeFi protocol launches with 100M TVL',
    content: 'A revolutionary DeFi protocol has launched, offering innovative yield farming strategies and cross-layer (using drivechain!!) liquidity solutions.',
    createTime: Timestamp.fromDateTime(DateTime.now().subtract(const Duration(hours: 4))),
  ),
  CoinNews(
    topic: 'bitcoin',
    headline: 'Major financial institution announces Bitcoin ETF',
    content: 'A leading financial institution has filed for a spot Bitcoin ETF, potentially opening the door for institutional investors to gain direct exposure to Bitcoin.',
    createTime: Timestamp.fromDateTime(DateTime.now().subtract(const Duration(hours: 6))),
  ),
];

class TopicsConfigData {
  final List<String>? selectedTopics;
  final String? leftTopic;
  final String? rightTopic;

  TopicsConfigData({this.selectedTopics, this.leftTopic, this.rightTopic});

  Map<String, dynamic> toMap() {
    return {'selectedTopics': selectedTopics, 'leftTopic': leftTopic, 'rightTopic': rightTopic};
  }

  factory TopicsConfigData.fromMap(Map<String, dynamic> map) {
    return TopicsConfigData(
      selectedTopics: map['selectedTopics'] == null ? null : List<String>.from(map['selectedTopics']),
      leftTopic: map['leftTopic'] as String?,
      rightTopic: map['rightTopic'] as String?,
    );
  }

  TopicsConfigData copyWith({List<String>? selectedTopics, String? leftTopic, String? rightTopic}) {
    return TopicsConfigData(
      selectedTopics: selectedTopics ?? this.selectedTopics,
      leftTopic: leftTopic ?? this.leftTopic,
      rightTopic: rightTopic ?? this.rightTopic,
    );
  }
}

class SelectedTopicsSetting extends SettingValue<TopicsConfigData> {
  @override
  String get key => 'selected_topics_config';

  SelectedTopicsSetting({super.newValue});

  @override
  TopicsConfigData defaultValue() => TopicsConfigData();

  @override
  TopicsConfigData? fromJson(String jsonString) {
    try {
      final Map<String, dynamic> decoded = json.decode(jsonString);
      return TopicsConfigData.fromMap(decoded);
    } catch (e) {
      return null;
    }
  }

  @override
  String toJson() {
    return json.encode(value.toMap());
  }

  @override
  SettingValue<TopicsConfigData> withValue([TopicsConfigData? value]) {
    return SelectedTopicsSetting(newValue: value);
  }
}

class PageSizeSetting extends SettingValue<int> {
  @override
  String get key => 'coin_news_page_size';

  PageSizeSetting({super.newValue});

  @override
  int defaultValue() => 3; // Default to 3 items per page

  @override
  int? fromJson(String jsonString) {
    try {
      return int.parse(jsonString);
    } catch (e) {
      return null;
    }
  }

  @override
  String toJson() {
    return value.toString();
  }

  @override
  SettingValue<int> withValue([int? value]) {
    return PageSizeSetting(newValue: value);
  }
}

class CoinNewsEntry extends StatefulWidget {
  final CoinNews entry;

  const CoinNewsEntry({required this.entry, super.key});

  @override
  State<CoinNewsEntry> createState() => _CoinNewsEntryState();
}

class _CoinNewsEntryState extends State<CoinNewsEntry> {
  bool isHovered = false;

  String _getInitials(String topic) {
    final name = GetIt.I.get<NewsProvider>().topicName(topic);
    if (name == null || name.isEmpty) {
      return '';
    }
    final words = name.split(' ');
    if (words.length >= 2) {
      return (words[0][0] + words[1][0]).toUpperCase();
    }
    return words[0].substring(0, min(2, words[0].length)).toUpperCase();
  }

  String _formatDate(DateTime date) {
    final now = DateTime.now();
    final difference = now.difference(date);

    if (difference.inSeconds < 60) {
      return '${difference.inSeconds}s';
    } else if (difference.inMinutes < 60) {
      return '${difference.inMinutes}m';
    } else if (difference.inHours < 24) {
      return '${difference.inHours}h';
    } else if (difference.inDays < 7) {
      return '${difference.inDays}d';
    } else if (difference.inDays < 30) {
      return '${(difference.inDays / 7).floor()}w';
    }

    final months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    if (date.year != now.year) {
      return "${months[date.month - 1]} '${date.year.toString().substring(2)}";
    }
    return '${date.day} ${months[date.month - 1]}';
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => isHovered = true),
      onExit: (_) => setState(() => isHovered = false),
      child: GestureDetector(
        onTap: () {
          final article = Article(title: widget.entry.headline, markdown: widget.entry.content, filename: '');
          showArticleDetails(context, article, 'Coin News');
        },
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: isHovered ? context.sailTheme.colors.backgroundSecondary : SailColorScheme.transparent,
            borderRadius: context.sailTheme.chrome.radius,
          ),
          child: SailRow(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: SailStyleValues.padding16,
            children: [
              SailColumn(
                spacing: SailStyleValues.padding04,
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: context.sailTheme.colors.backgroundSecondary,
                    ),
                    child: Center(
                      child: SailText.primary12(
                        _getInitials(widget.entry.topic),
                        color: context.sailTheme.colors.textSecondary,
                      ),
                    ),
                  ),
                  Center(
                    child: SailText.secondary12(
                      storyTime(widget.entry, _formatDate),
                      color: context.sailTheme.colors.textTertiary,
                    ),
                  ),
                ],
              ),
              Expanded(
                child: SailColumn(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: SailStyleValues.padding04,
                  children: [
                    SailText.primary15(widget.entry.headline, bold: true),
                    SailText.secondary12(
                      widget.entry.content.replaceAll('\n', ' '),
                      color: context.sailTheme.colors.textSecondary,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class CoinNewsTable extends StatelessWidget {
  final List<CoinNews> entries;
  final Function(String) onSort;

  /// The column the entries are sorted by, and its direction.
  final String? sortColumn;
  final bool sortAscending;
  final bool loading;
  final bool shrinkWrap;
  final bool condensed;
  final void Function(CoinNews news)? onArticleSelected;
  final String? selectedRowId;

  const CoinNewsTable({
    super.key,
    required this.entries,
    required this.onSort,
    this.sortColumn,
    this.sortAscending = false,
    required this.loading,
    this.shrinkWrap = true,
    this.condensed = false,
    this.onArticleSelected,
    this.selectedRowId,
  });

  static const _columns = ['date', 'topic', 'title', 'readtime'];
  static const _condensedColumns = ['date', 'fee', 'title'];
  static const _phoneDateWidth = 72.0;
  static const _phoneReadTimeWidth = 88.0;

  @override
  Widget build(BuildContext context) {
    final formatter = GetIt.I<FormatterProvider>();
    final phone = SailStyleValues.phoneLayout(context) && !condensed;

    return SailSkeletonizer(
      description: 'Waiting for backend to boot and for it to load coin news..',
      enabled: loading,
      duration: const Duration(seconds: 3),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final phoneTitleWidth = max(
            defaultMinColumnWidth,
            constraints.maxWidth - _phoneDateWidth - _phoneReadTimeWidth,
          );
          final columns = condensed ? _condensedColumns : _columns;
          return ListenableBuilder(
            listenable: formatter,
            builder: (context, child) => SailTable(
              shrinkWrap: shrinkWrap,
              selectedRowId: selectedRowId,
              sortColumnIndex: columns.contains(sortColumn) ? columns.indexOf(sortColumn!) : null,
              sortAscending: sortAscending,
              getRowId: (index) => index.toString(),
              phoneColumns: condensed ? null : const [0, 2, 3],
              headerBuilder: (context) => [
                if (condensed) ...[
                  const SailTableHeaderCell(name: 'Date'),
                  const SailTableHeaderCell(name: 'Fee'),
                  const SailTableHeaderCell(name: 'Title'),
                ] else ...[
                  const SailTableHeaderCell(name: 'Date'),
                  const SailTableHeaderCell(name: 'Topic'),
                  const SailTableHeaderCell(name: 'Title'),
                  const SailTableHeaderCell(name: 'Read time'),
                ],
              ],
              rowBuilder: (context, row, selected) {
                final entry = entries[row];
                final topicName = GetIt.I.get<NewsProvider>().topicName(entry.topic);

                return [
                  if (condensed) ...[
                    SailTableCell(value: storyTime(entry, formatDate)),
                    SailTableCell(value: formatter.formatSats(entry.feeSats.toInt())),
                    SailTableCell(value: entry.headline),
                  ] else ...[
                    SailTableCell(
                      value: phone
                          ? storyTime(
                              entry,
                              (time) => cachedDateFormat('MMM d', Intl.getCurrentLocale()).format(time.toLocal()),
                            )
                          : storyTime(entry, formatDate),
                      width: phone ? _phoneDateWidth : null,
                    ),
                    SailTableCell(value: topicName ?? ''),
                    SailTableCell(
                      value: entry.headline,
                      width: phone ? phoneTitleWidth : null,
                      child: phone ? SailText.primary13(entry.headline) : null,
                    ),
                    SailTableCell(
                      value: expectedReadTime(entry.content),
                      width: phone ? _phoneReadTimeWidth : null,
                    ),
                  ],
                ];
              },
              rowCount: entries.length,
              emptyPlaceholder: 'No news articles yet',
              drawGrid: true,
              onSort: (columnIndex, ascending) => onSort(columns[columnIndex]),
              onRowTap: (rowId) {
                if (onArticleSelected == null) {
                  return;
                }
                final index = int.tryParse(rowId);
                if (index != null && index < entries.length) {
                  onArticleSelected!(entries[index]);
                }
              },
              contextMenuItems: (rowId) {
                final index = int.tryParse(rowId);
                final news = index != null && index < entries.length ? entries[index] : null;
                return [
                  SailMenuItem(
                    onSelected: () {
                      if (news != null && onArticleSelected != null) {
                        onArticleSelected!(news);
                      }
                    },
                    child: SailText.primary12('Show Details'),
                  ),
                  // The indexer does not always report the on-chain position.
                  if (news != null && news.txid.isNotEmpty)
                    SailMenuItem(
                      onSelected: () async {
                        final network = GetIt.I.get<BitcoinConfProvider>().network;
                        await openUrl(Uri.parse(mempoolTxUrl(news.txid, network)));
                      },
                      child: SailText.primary12('View on chain'),
                    ),
                ];
              },
            ),
          );
        },
      ),
    );
  }
}

/// Opens [news] as a panel at the right edge of the window; a phone shows it as a bottom sheet.
void showCoinNewsArticle(BuildContext context, CoinNews news) {
  if (SailStyleValues.phoneLayout(context)) {
    unawaited(
      showSailSheet(
        context: context,
        side: SailSheetSide.bottom,
        size: MediaQuery.of(context).size.height * 0.95,
        builder: (context) => CoinNewsArticlePanel(news: news, onClose: () async => Navigator.of(context).pop()),
      ),
    );
    return;
  }
  unawaited(
    showSailSidePanel(
      context,
      (context, close) => SizedBox(
        width: SailSidePanel.width,
        child: CoinNewsArticlePanel(news: news, onClose: close),
      ),
    ),
  );
}

class CoinNewsArticlePanel extends StatefulWidget {
  final CoinNews news;
  final Future<void> Function() onClose;

  const CoinNewsArticlePanel({super.key, required this.news, required this.onClose});

  @override
  State<CoinNewsArticlePanel> createState() => _CoinNewsArticlePanelState();
}

class _CoinNewsArticlePanelState extends State<CoinNewsArticlePanel> {
  BitwindowRPC get api => GetIt.I.get<BitwindowRPC>();
  NewsProvider get _newsProvider => GetIt.I.get<NewsProvider>();
  final BlockchainProvider _blockchain = GetIt.I.get<BlockchainProvider>();
  final FormatterProvider _formatter = GetIt.I.get<FormatterProvider>();

  List<Comment> _comments = [];
  bool _loading = true;
  bool _posting = false;
  String? _loadError;
  String? _postError;
  String? _replyTo; // item_id being replied to; null = top-level
  int _reads = 0;
  final TextEditingController _controller = TextEditingController();

  /// The newest read of the story. A story in the mempool gets its block time and item ID from a later read.
  late CoinNews _story = _newest() ?? widget.news;

  String get _itemId => _story.itemId;

  @override
  void initState() {
    super.initState();
    _newsProvider.addListener(_onNews);
    _blockchain.addListener(_load);
    _blockchain.recentChanged.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    _newsProvider.removeListener(_onNews);
    _blockchain.removeListener(_load);
    _blockchain.recentChanged.removeListener(_load);
    _controller.dispose();
    super.dispose();
  }

  CoinNews? _newest() {
    final txid = widget.news.txid;
    if (txid.isEmpty) {
      return null;
    }
    return _newsProvider.news.firstWhereOrNull((n) => n.txid == txid && n.vout == widget.news.vout);
  }

  void _onNews() {
    final story = _newest();
    if (story == null || story == _story) {
      return;
    }
    final itemChanged = story.itemId != _itemId;
    setState(() => _story = story);
    if (itemChanged) {
      unawaited(_load());
    }
  }

  /// Reads the thread. Only the newest read changes the panel.
  Future<void> _load() async {
    final read = ++_reads;
    if (_itemId.isEmpty) {
      setState(() {
        _comments = [];
        _replyTo = null;
        _loadError = null;
        _loading = false;
      });
      return;
    }
    List<Comment>? comments;
    String? error;
    try {
      final response = await api.misc.listComments(_itemId);
      comments = response.comments;
      error = response.indexerError.isEmpty ? null : errorText('could not list comments: ${response.indexerError}');
    } catch (e) {
      error = errorText(e);
    }
    if (!mounted || read != _reads) {
      return;
    }
    setState(() {
      _comments = comments ?? _comments;
      _loadError = error;
      _loading = false;
    });
  }

  Future<void> _post() async {
    final body = _controller.text.trim();
    if (body.isEmpty || _posting) {
      return;
    }
    if (!await NewsCost.confirmFirstComment(context, body: body)) {
      return;
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _posting = true;
      _postError = null;
    });
    try {
      await api.misc.commentNews(_replyTo ?? _itemId, body, feeSats: _story.feeSats.toInt());
      if (!mounted) {
        return;
      }
      _controller.clear();
      setState(() => _replyTo = null);
      await _load();
    } catch (e) {
      if (!mounted) {
        return;
      }
      setState(() => _postError = errorText(e));
    } finally {
      if (mounted) {
        setState(() => _posting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = SailTheme.of(context);
    final opposite = current.isLightMode() ? SailThemeData.darkTheme : SailThemeData.lightTheme;

    return SailTheme(
      data: opposite(current.colors.primary, current.dense, current.font, current.style),
      child: Builder(
        builder: (context) {
          final theme = SailTheme.of(context);

          return DecoratedBox(
            decoration: theme.chrome.panel(theme.colors),
            child: Padding(
              padding: const EdgeInsets.all(SailStyleValues.padding16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: SelectionArea(
                      child: SingleChildScrollView(
                        child: SailColumn(
                          spacing: SailStyleValues.padding12,
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _head(context),
                            if (_story.url.isNotEmpty) _link(context),
                            if (_story.content.isNotEmpty) _body(context),
                            Container(height: 1, color: theme.colors.divider),
                            ListenableBuilder(
                              listenable: _formatter,
                              builder: (context, _) => _commentsThread(context),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (_itemId.isNotEmpty) _composerFooter(context),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _head(BuildContext context) {
    final theme = SailTheme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: SailColumn(
            spacing: SailStyleValues.padding04,
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SailText.primary18(_story.headline, bold: true),
              ListenableBuilder(
                listenable: _newsProvider,
                builder: (context, _) => SailText.secondary12(
                  storyMeta(
                    _story,
                    topicName: _newsProvider.topicName(_story.topic),
                    date: storyTime(_story, formatDate),
                    separator: '  ·  ',
                  ),
                  color: theme.colors.textSecondary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: SailStyleValues.padding08),
        SailIconBoxButton(icon: SailSVGAsset.x, tooltip: 'Close', onPressed: widget.onClose),
      ],
    );
  }

  Widget _link(BuildContext context) {
    return _StoryLink(text: _story.url, link: webLink(_story.url));
  }

  Widget _body(BuildContext context) {
    final theme = SailTheme.of(context);
    final text = SailStyleValues.fourteen.copyWith(color: theme.colors.text, fontFamily: theme.chrome.textFamily());
    return MarkdownBody(
      data: _story.content,
      styleSheet: MarkdownStyleSheet(
        p: text,
        a: text.copyWith(color: theme.colors.info),
        h1: SailStyleValues.eighteen.copyWith(color: theme.colors.text, fontFamily: theme.chrome.textFamily()),
        h2: SailStyleValues.sixteen.copyWith(color: theme.colors.text, fontFamily: theme.chrome.textFamily()),
        h3: text.copyWith(fontWeight: SailStyleValues.boldWeight),
        listBullet: text,
        blockquoteDecoration: BoxDecoration(
          color: theme.colors.backgroundSecondary,
          borderRadius: theme.chrome.radius,
        ),
        codeblockDecoration: BoxDecoration(
          color: theme.colors.backgroundSecondary,
          borderRadius: theme.chrome.radius,
        ),
        code: SailStyleValues.thirteen.copyWith(
          color: theme.colors.text,
          fontFamily: SailFonts.mono,
          backgroundColor: theme.colors.backgroundSecondary,
        ),
        codeblockPadding: const EdgeInsets.all(SailStyleValues.padding12),
      ),
      sizedImageBuilder: (image) => _StoryLink(
        text: (image.alt ?? '').isEmpty ? image.uri.toString() : image.alt!,
        link: webLink(image.uri.toString()),
      ),
      onTapLink: (_, href, _) async {
        final link = href == null ? null : webLink(href);
        if (link == null) {
          return;
        }
        await openUrl(link);
      },
    );
  }

  /// The comment thread (spec §7). Replies nest under their parent;
  /// siblings are ordered by fee, highest first.
  Widget _commentsThread(BuildContext context) {
    final theme = SailTheme.of(context);
    final roots = _comments.where((c) => c.parentId == _itemId).toList();

    return SailColumn(
      spacing: SailStyleValues.padding12,
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SailText.primary15('Comments (${_comments.length})', bold: true),
        if (_loadError != null) SailText.secondary12(_loadError!, color: theme.colors.error),
        if (_itemId.isEmpty)
          SailText.secondary12('Comments open when the story is in a block.')
        else if (_loading)
          SailText.secondary12('Loading comments…')
        else if (roots.isEmpty && _loadError == null)
          SailText.secondary12('No comments yet. Be the first.')
        else
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [for (final root in roots) ..._commentTree(context, root, depth: 0)],
          ),
      ],
    );
  }

  /// Deeper replies keep this indent, so a long thread stays readable in the panel.
  static const _maxIndent = 5;

  List<Widget> _commentTree(BuildContext context, Comment comment, {required int depth}) => [
    Padding(
      padding: EdgeInsets.only(left: SailStyleValues.padding16 * min(depth, _maxIndent)),
      child: _commentTile(context, comment),
    ),
    for (final reply in _comments.where((c) => c.parentId == comment.itemId))
      ..._commentTree(context, reply, depth: depth + 1),
  ];

  Widget _commentTile(BuildContext context, Comment comment) {
    final theme = SailTheme.of(context);
    final meta = [
      _shortAuthor(comment.author),
      comment.pending ? 'Pending' : formatDate(comment.createTime.toDateTime()),
      // The server sends 0 for a fee that it does not know.
      if (comment.feeSats > 0) _formatter.formatSats(comment.feeSats.toInt()),
    ].join('  ·  ');
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: theme.colors.divider)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: SailStyleValues.padding08),
        child: SailColumn(
          spacing: SailStyleValues.padding04,
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SailText.secondary12(meta, color: theme.colors.textSecondary),
            SailText.primary13(comment.body, overflow: TextOverflow.visible),
            if (comment.url.isNotEmpty) SailText.secondary12(comment.url, color: theme.colors.textSecondary),
            // A reply in a block before its parent is not valid, so it waits for the block of the parent.
            if (!comment.pending)
              _TextAction(
                label: _replyTo == comment.itemId ? 'Cancel reply' : 'Reply',
                onTap: () => setState(() => _replyTo = _replyTo == comment.itemId ? null : comment.itemId),
              ),
          ],
        ),
      ),
    );
  }

  String _shortAuthor(String author) => author.length > 10 ? '${author.substring(0, 10)}…' : author;

  /// Pinned composer at the bottom of the panel so posting the first
  /// comment never requires scrolling past the article. Tapping a
  /// comment's Reply re-targets this same box; otherwise it posts a
  /// top-level comment.
  Widget _composerFooter(BuildContext context) {
    final theme = SailTheme.of(context);
    final replyParent = _comments.firstWhereOrNull((c) => c.itemId == _replyTo);

    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: theme.colors.divider)),
      ),
      child: Padding(
        padding: const EdgeInsets.only(top: SailStyleValues.padding12),
        child: SailColumn(
          spacing: SailStyleValues.padding08,
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (replyParent != null)
              Row(
                children: [
                  Expanded(
                    child: SailText.secondary12(
                      'Replying to ${_shortAuthor(replyParent.author)}',
                      color: theme.colors.textTertiary,
                    ),
                  ),
                  _TextAction(label: 'Cancel', onTap: () => setState(() => _replyTo = null)),
                ],
              ),
            SailTextField(hintText: _replyTo != null ? 'Write a reply…' : 'Add a comment…', controller: _controller),
            if (_postError != null) SailText.secondary12(_postError!, color: theme.colors.error),
            NewsCostTooltip(
              action: NewsAction.NEWS_ACTION_COMMENT,
              body: _controller,
              child: SailButton(label: 'Comment', loading: _posting, onPressed: () async => _post()),
            ),
          ],
        ),
      ),
    );
  }
}

/// A link of a story. A null [link] shows [text] with no action.
class _StoryLink extends StatelessWidget {
  final String text;
  final Uri? link;

  const _StoryLink({required this.text, required this.link});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    final link = this.link;
    if (link == null) {
      return SailText.secondary12(text, color: theme.colors.textSecondary);
    }
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: () async => openUrl(link),
        child: SailText.secondary12(text, color: theme.colors.info),
      ),
    );
  }
}

/// A short action as a text link, under a comment or next to a line.
class _TextAction extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const _TextAction({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    return SailTappable(
      onTap: () async => onTap(),
      borderRadius: theme.chrome.radiusSmall,
      child: SailText.primary12(label, bold: true, color: theme.colors.info),
    );
  }
}

/// The body of a Coin News card, in place of its stories, when the user subscribes to no topic.
class NoNewsTopics extends StatelessWidget {
  /// True adds the button that opens the subscriptions.
  final bool withAction;

  const NoNewsTopics({super.key, this.withAction = true});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: SailStyleValues.padding16),
      child: Center(
        child: SailColumn(
          spacing: SailStyleValues.padding10,
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            SailText.secondary13('No news topics'),
            if (withAction) const ManageTopicsButton(),
          ],
        ),
      ),
    );
  }
}

class ManageTopicsButton extends StatelessWidget {
  const ManageTopicsButton({super.key});

  @override
  Widget build(BuildContext context) {
    return SailButton(
      label: 'Manage Topics',
      variant: ButtonVariant.secondary,
      skipLoading: true,
      onPressed: () => displayCreateTopicDialog(context),
    );
  }
}
