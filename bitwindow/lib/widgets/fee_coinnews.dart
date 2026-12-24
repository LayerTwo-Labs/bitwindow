import 'dart:convert';

import 'package:bitwindow/env.dart';
import 'package:bitwindow/main.dart';
import 'package:bitwindow/pages/overview_page.dart';
import 'package:bitwindow/utils/compact_number.dart';
import 'package:bitwindow/providers/news_provider.dart';
import 'package:bitwindow/widgets/soft_forks_widget.dart';
import 'package:bitwindow/widgets/chain_activity.dart';
import 'package:bitwindow/widgets/coinnews.dart';
import 'package:bitwindow/widgets/drivechain_activity.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

const _headlineChars = 64;

String _truncateHeadline(String headline) {
  final characters = headline.characters;
  return characters.length > _headlineChars ? '${characters.take(_headlineChars)}...' : headline;
}

class FeeCoinNewsView extends ViewModelWidget<FeeCoinNewsViewModel> {
  const FeeCoinNewsView({super.key});

  @override
  Widget build(BuildContext context, FeeCoinNewsViewModel viewModel) {
    return SailCard(
      title: 'Coin News',
      titleTooltip: "On-chain news ranked by fee, within each topic's retention window",
      error: viewModel.readError,
      newWindow: SubWindowTypes.coinNews,
      widgetHeaderEnd: SailRowMenuButton(items: () => coinNewsMenuItems(context)),
      child: SailColumn(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 0,
        mainAxisSize: MainAxisSize.min,
        children: [
          SailRow(
            spacing: SailStyleValues.padding16,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            mainAxisSize: MainAxisSize.max,
            children: [
              if (viewModel.topics.isNotEmpty)
                Expanded(
                  child: TopicDropdown(
                    topics: viewModel.topics,
                    topic: viewModel.selectedTopic,
                    onChanged: viewModel.setTopic,
                  ),
                )
              else
                const SizedBox.shrink(),
              SailButton(
                label: 'Broadcast',
                onPressed: switch (viewModel.selectedTopic) {
                  final topic? when viewModel.topics.isNotEmpty => () => displayBroadcastNewsDialog(
                    context,
                    topic: topic,
                  ),
                  _ => null,
                },
              ),
            ],
          ),
          const SailSpacing(16),
          if (viewModel.noTopics)
            const NoNewsTopics()
          else
            FeeCoinNewsTable(
              entries: viewModel.entries,
              emptyText: viewModel.emptyText,
              loading: viewModel.loading,
              onArticleSelected: (news) => showCoinNewsArticle(context, news),
            ),
        ],
      ),
    );
  }
}

class FeeCoinNewsViewModel extends BaseViewModel {
  final NewsProvider _newsProvider = GetIt.I.get<NewsProvider>();
  final ClientSettings _settings = GetIt.I.get<ClientSettings>();

  String? _savedTopic;

  String? get selectedTopic => _newsProvider.topicOnChain(_savedTopic);

  FeeCoinNewsViewModel() {
    _newsProvider.addListener(notifyListeners);
    _loadTopic();
  }

  bool get loading => _newsProvider.loading;
  String? get readError => _newsProvider.readError;
  List<Topic> get topics => _newsProvider.topics;
  bool get noTopics => _newsProvider.noTopics;

  List<CoinNews> get entries {
    if (loading) {
      return [...dummyData];
    }

    return _newsProvider.currentNews.where((news) => news.topic == selectedTopic).toList();
  }

  String get emptyText => _newsProvider.noStoriesText([?selectedTopic]);

  Future<void> _loadTopic() async {
    if (Environment.isInTest) {
      return;
    }

    final loaded = (await _settings.getValue(FeeTopicSetting(_topicKey))).value;
    _savedTopic = loaded.isEmpty ? null : loaded;
    notifyListeners();
  }

  Future<void> setTopic(String topic) async {
    _savedTopic = topic;
    await _settings.setValue(FeeTopicSetting(_topicKey, newValue: topic));
    notifyListeners();
  }

  @override
  void dispose() {
    _newsProvider.removeListener(notifyListeners);
    super.dispose();
  }
}

class FeeCoinNewsLargeView extends ViewModelWidget<FeeCoinNewsLargeViewModel> {
  const FeeCoinNewsLargeView({super.key});

  @override
  Widget build(BuildContext context, FeeCoinNewsLargeViewModel viewModel) {
    final phone = SailStyleValues.phoneLayout(context);
    final cards = [
      _TopicCard(
        head: [
          SailText.primary15('Coin News', bold: true),
          const SizedBox(width: SailStyleValues.padding12),
          if (viewModel.topics.isNotEmpty)
            Expanded(
              child: TopicDropdown(
                topics: viewModel.topics,
                topic: viewModel.leftTopic,
                onChanged: viewModel.setLeftTopic,
                alignment: Alignment.centerRight,
              ),
            ),
        ],
        empty: viewModel.noTopics ? const NoNewsTopics() : null,
        readError: viewModel.readError,
        entries: viewModel.leftEntries,
        emptyText: viewModel.emptyTextFor(viewModel.leftTopic),
        loading: viewModel.loading,
      ),
      _TopicCard(
        head: [
          Expanded(
            child: viewModel.topics.isEmpty
                ? const SizedBox.shrink()
                : TopicDropdown(
                    topics: viewModel.topics,
                    topic: viewModel.rightTopic,
                    onChanged: viewModel.setRightTopic,
                  ),
          ),
          const SizedBox(width: SailStyleValues.padding12),
          SailButton(
            label: 'Broadcast News',
            variant: ButtonVariant.secondary,
            onPressed: viewModel.topics.isEmpty
                ? null
                : () => displayBroadcastNewsDialog(context, topic: viewModel.rightTopic),
            skipLoading: true,
          ),
          const SizedBox(width: SailStyleValues.padding08),
          SailRowMenuButton(items: () => coinNewsMenuItems(context)),
        ],
        empty: viewModel.noTopics ? const NoNewsTopics(withAction: false) : null,
        readError: viewModel.readError,
        entries: viewModel.rightEntries,
        emptyText: viewModel.emptyTextFor(viewModel.rightTopic),
        loading: viewModel.loading,
      ),
    ];
    if (phone) {
      return SailColumn(spacing: SailStyleValues.padding16, mainAxisSize: MainAxisSize.min, children: cards);
    }
    final density = context.sailTheme.chrome.density;
    // Classic spaces the cards like the homepage spaces its widgets.
    final gap = context.sailTheme.isClassic
        ? (density.homepageGap ?? SailStyleValues.padding12) / density.spacingScale
        : SailStyleValues.padding12;
    return SizedBox(
      height: _largeCardHeight,
      child: SailRow(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: gap,
        children: [for (final card in cards) Expanded(child: card)],
      ),
    );
  }
}

/// Both cards share one height, so their tables line up.
const double _largeCardHeight = 300;

/// The Classic grey of Coin News Fee and Time: the hint grey a fifth of the way to the card.
Color coinNewsFaint(SailColor colors) => Color.lerp(colors.textTertiary, colors.backgroundSecondary, 0.2)!;

/// The Classic window width that shows a full headline in both Coin News cards at [fontScale].
double coinNewsWindowWidth(double fontScale) => 240 + 1360 * fontScale;

/// One topic of the large Coin News widget: a card with its head over its stories.
class _TopicCard extends StatelessWidget {
  final List<Widget> head;

  /// Replaces the stories when not null.
  final Widget? empty;
  final String? readError;
  final List<CoinNews> entries;
  final String emptyText;
  final bool loading;

  /// Gives the topic label of a story. Null shows no topic column.
  final String Function(String topic)? topicLabel;

  const _TopicCard({
    required this.head,
    required this.empty,
    required this.readError,
    required this.entries,
    required this.emptyText,
    required this.loading,
    this.topicLabel,
  });

  @override
  Widget build(BuildContext context) {
    final phone = SailStyleValues.phoneLayout(context);
    final table =
        empty ??
        FeeCoinNewsTable(
          entries: entries,
          emptyText: emptyText,
          loading: loading,
          shrinkWrap: phone,
          topicLabel: topicLabel,
          stacked: !context.sailTheme.isClassic,
          onArticleSelected: (news) => showCoinNewsArticle(context, news),
        );
    return SailCard(
      child: SailColumn(
        spacing: modernCardHeadGap,
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: phone ? MainAxisSize.min : MainAxisSize.max,
        children: [
          SizedBox(height: 36, child: Row(children: head)),
          if (readError != null) NewsReadError(readError!),
          if (phone) table else Expanded(child: table),
        ],
      ),
    );
  }
}

class FeeCoinNewsLargeViewModel extends BaseViewModel {
  final NewsProvider _newsProvider = GetIt.I.get<NewsProvider>();
  final ClientSettings _settings = GetIt.I.get<ClientSettings>();

  String? _savedLeftTopic;
  String? _savedRightTopic;

  String get leftTopic => _newsProvider.topicOnChain(_savedLeftTopic) ?? '';
  String get rightTopic => _newsProvider.topicOnChain(_savedRightTopic, fallback: 1) ?? '';

  FeeCoinNewsLargeViewModel() {
    _newsProvider.addListener(notifyListeners);
    _loadTopics();
  }

  bool get loading => _newsProvider.loading;
  String? get readError => _newsProvider.readError;
  List<Topic> get topics => _newsProvider.topics;
  bool get noTopics => _newsProvider.noTopics;

  List<CoinNews> get leftEntries => _entriesFor(leftTopic);
  List<CoinNews> get rightEntries => _entriesFor(rightTopic);

  String emptyTextFor(String topic) => _newsProvider.noStoriesText([if (topic.isNotEmpty) topic]);

  List<CoinNews> _entriesFor(String topic) {
    if (loading) {
      return [...dummyData];
    }

    return _newsProvider.currentNews.where((news) => news.topic == topic).toList();
  }

  Future<void> _loadTopics() async {
    if (Environment.isInTest) {
      return;
    }

    final left = (await _settings.getValue(FeeTopicSetting(_leftKey))).value;
    final right = (await _settings.getValue(FeeTopicSetting(_rightKey))).value;

    _savedLeftTopic = left.isEmpty ? null : left;
    _savedRightTopic = right.isEmpty ? null : right;
    notifyListeners();
  }

  Future<void> setLeftTopic(String topic) async {
    _savedLeftTopic = topic;
    await _settings.setValue(FeeTopicSetting(_leftKey, newValue: topic));
    notifyListeners();
  }

  Future<void> setRightTopic(String topic) async {
    _savedRightTopic = topic;
    await _settings.setValue(FeeTopicSetting(_rightKey, newValue: topic));
    notifyListeners();
  }

  @override
  void dispose() {
    _newsProvider.removeListener(notifyListeners);
    super.dispose();
  }
}

/// The full Coin News widget: two topic cards in the classic look. In the modern look: the stories of
/// Your Topics next to Drivechain Activity, and Latest Chain Activity next to Soft forks.
class FeeCoinNewsFull extends StatelessWidget {
  const FeeCoinNewsFull({super.key});

  @override
  Widget build(BuildContext context) {
    if (SailTheme.of(context).chrome.folderTabs) {
      return ViewModelBuilder<FeeCoinNewsLargeViewModel>.reactive(
        viewModelBuilder: () => FeeCoinNewsLargeViewModel(),
        builder: (context, model, child) => const FeeCoinNewsLargeView(),
      );
    }
    final column = SailColumn(
      spacing: SailStyleValues.padding12,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        ViewModelBuilder<FeeCoinNewsTopicsViewModel>.reactive(
          viewModelBuilder: () => FeeCoinNewsTopicsViewModel(),
          builder: (context, model, child) => const FeeCoinNewsTopicsView(),
        ),
        if (SailStyleValues.phoneLayout(context)) ...[
          const ChainActivityCard(),
          const SoftForksWidget(),
        ] else
          SizedBox(
            height: _topicsCardHeight,
            child: SailRow(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: SailStyleValues.padding12,
              children: const [
                Expanded(child: ChainActivityCard()),
                Expanded(child: SoftForksWidget()),
              ],
            ),
          ),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) => constraints.hasBoundedHeight ? SingleChildScrollView(child: column) : column,
    );
  }
}

/// The homepage widgets that the full Coin News widget shows inside it in the modern look.
List<String> coinNewsCovers(BuildContext context, WidgetSize size) =>
    size == WidgetSize.full && !SailTheme.of(context).chrome.folderTabs
    ? const ['latest_transactions', 'latest_blocks', 'drivechain_activity', 'soft_forks']
    : const [];

/// The modern full Coin News widget: the stories of the selected topics, with a topic in each row,
/// next to Drivechain Activity.
class FeeCoinNewsTopicsView extends ViewModelWidget<FeeCoinNewsTopicsViewModel> {
  const FeeCoinNewsTopicsView({super.key});

  @override
  Widget build(BuildContext context, FeeCoinNewsTopicsViewModel viewModel) {
    final phone = SailStyleValues.phoneLayout(context);
    final selectedCount = viewModel.selectedTopics.length;
    final news = _TopicCard(
      head: [
        SailText.primary15('Coin News', bold: true),
        const Spacer(),
        if (viewModel.topics.isNotEmpty) ...[
          SailMultiSelectDropdown(
            key: const Key('coin_news_topics'),
            items: topicDropdownItems(viewModel.topics),
            selectedValues: viewModel.selectedTopics,
            onSelected: viewModel.toggleTopic,
            searchPlaceholder: 'Your Topics',
            selectedCountText: selectedCount == 1 ? '1 topic' : '$selectedCount topics',
            footer: [
              SailMenuItem(
                onSelected: () => displayCreateTopicDialog(context),
                child: SailText.primary12('Manage Topics'),
              ),
            ],
          ),
          const SizedBox(width: SailStyleValues.padding08),
        ],
        SailButton(
          label: 'Broadcast News',
          variant: ButtonVariant.secondary,
          onPressed: viewModel.topics.isEmpty
              ? null
              : () => displayBroadcastNewsDialog(context, topic: viewModel.broadcastTopic),
          skipLoading: true,
        ),
        const SizedBox(width: SailStyleValues.padding08),
        SailRowMenuButton(items: () => coinNewsMenuItems(context)),
      ],
      empty: viewModel.noTopics ? const NoNewsTopics() : null,
      readError: viewModel.readError,
      entries: viewModel.entries,
      emptyText: viewModel.emptyText,
      loading: viewModel.loading,
      topicLabel: viewModel.topicLabel,
    );
    const activity = DrivechainActivityCard();
    if (phone) {
      return SailColumn(
        spacing: SailStyleValues.padding16,
        mainAxisSize: MainAxisSize.min,
        children: [news, activity],
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) => SizedBox(
        height: constraints.hasBoundedHeight ? constraints.maxHeight : _topicsCardHeight,
        child: SailRow(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: SailStyleValues.padding12,
          children: [
            Expanded(child: news),
            const Expanded(child: activity),
          ],
        ),
      ),
    );
  }
}

/// The height of the modern cards when the page does not give one.
const double _topicsCardHeight = 440;

class FeeCoinNewsTopicsViewModel extends BaseViewModel {
  final NewsProvider _newsProvider = GetIt.I.get<NewsProvider>();
  final ClientSettings _settings = GetIt.I.get<ClientSettings>();

  /// The topics that the card does not show. A new topic shows.
  List<String> _hiddenTopics = [];

  FeeCoinNewsTopicsViewModel() {
    _newsProvider.addListener(notifyListeners);
    _loadTopics();
  }

  bool get loading => _newsProvider.loading;
  String? get readError => _newsProvider.readError;
  List<Topic> get topics => _newsProvider.topics;
  bool get noTopics => _newsProvider.noTopics;

  List<String> get selectedTopics => _newsProvider.shownTopics(_hiddenTopics);

  /// The topic for a new story: the one selected topic, or null when more topics are selected.
  String? get broadcastTopic => selectedTopics.length == 1 ? selectedTopics.single : null;

  List<CoinNews> get entries {
    if (loading) {
      return [...dummyData];
    }
    final selected = selectedTopics;
    return _newsProvider.currentNews.where((news) => selected.contains(news.topic)).toList();
  }

  String get emptyText => _newsProvider.noStoriesText(selectedTopics);

  String topicLabel(String topic) => _newsProvider.topicLabelOf(topic) ?? topic;

  Future<void> _loadTopics() async {
    if (Environment.isInTest) {
      return;
    }
    final saved = (await _settings.getValue(FeeTopicSetting(_topicsKey))).value;
    _hiddenTopics = decodeFeeTopics(saved);
    notifyListeners();
  }

  Future<void> toggleTopic(String topic) async {
    _hiddenTopics = toggleHidden(_hiddenTopics, topic);
    notifyListeners();
    await _settings.setValue(FeeTopicSetting(_topicsKey, newValue: jsonEncode(_hiddenTopics)));
  }

  @override
  void dispose() {
    _newsProvider.removeListener(notifyListeners);
    super.dispose();
  }
}

/// The hidden topics of the modern Coin News widget. No saved list, or a list that does not read, hides no topic.
List<String> decodeFeeTopics(String saved) {
  if (saved.isEmpty) {
    return [];
  }
  final decoded = jsonDecode(saved);
  return decoded is List ? decoded.whereType<String>().toList() : [];
}

class FeeCoinNewsTable extends StatelessWidget {
  final List<CoinNews> entries;

  /// The text in place of the stories when [entries] is empty.
  final String emptyText;
  final bool loading;
  final bool shrinkWrap;
  final void Function(CoinNews news)? onArticleSelected;

  /// Gives the topic label of a story. Null shows no topic column.
  final String Function(String topic)? topicLabel;

  /// Shows each story as a full-width headline over its topic and time, as on a phone.
  final bool stacked;

  const FeeCoinNewsTable({
    super.key,
    required this.entries,
    required this.emptyText,
    required this.loading,
    this.shrinkWrap = true,
    this.onArticleSelected,
    this.topicLabel,
    this.stacked = false,
  });

  @override
  Widget build(BuildContext context) {
    final formatter = GetIt.I<FormatterProvider>();
    final classic = context.sailTheme.isClassic;
    // Classic shows a story once a block holds it.
    final entries = classic ? this.entries.where((story) => !story.pending).toList() : this.entries;
    final faint = classic ? coinNewsFaint(context.sailTheme.colors) : null;

    if (stacked || SailStyleValues.phoneLayout(context)) {
      return SailSkeletonizer(
        description: 'Waiting for backend to boot and for it to load coin news..',
        enabled: loading,
        duration: const Duration(seconds: 3),
        child: ListenableBuilder(
          listenable: formatter,
          builder: (context, child) => _FeeStoryList(
            entries: entries,
            emptyText: emptyText,
            shrinkWrap: shrinkWrap,
            onArticleSelected: onArticleSelected,
            topicLabel: topicLabel,
          ),
        ),
      );
    }

    return SailSkeletonizer(
      description: 'Waiting for backend to boot and for it to load coin news..',
      enabled: loading,
      duration: const Duration(seconds: 3),
      child: ListenableBuilder(
        listenable: formatter,
        builder: (context, child) => SailTable(
          shrinkWrap: shrinkWrap,
          getRowId: (index) => index.toString(),
          phoneColumns: const [2, 1],
          headerBuilder: (context) => [
            SailTableHeaderCell(name: classic ? 'Fee' : 'Fees'),
            const SailTableHeaderCell(name: 'Time'),
            if (topicLabel != null) const SailTableHeaderCell(name: 'Topic'),
            SailTableHeaderCell(name: classic ? 'News' : 'Headline'),
          ],
          rowBuilder: (context, row, selected) {
            final entry = entries[row];
            return [
              SailTableCell(
                value: classic ? compactSats(entry.feeSats.toInt()) : formatter.formatSats(entry.feeSats.toInt()),
                hugContent: true,
                textColor: faint,
              ),
              SailTableCell(value: storyTime(entry, (time) => formatTime(time)), hugContent: true, textColor: faint),
              if (topicLabel case final label?)
                SailTableCell(
                  value: label(entry.topic),
                  hugContent: true,
                  leadingWidth: SailStyleValues.padding10 * 2,
                  child: SailBadge(label(entry.topic)),
                ),
              _headlineCell(_truncateHeadline(entry.headline)),
            ];
          },
          rowCount: entries.length,
          emptyPlaceholder: emptyText,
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
            return [
              SailMenuItem(
                onSelected: () {
                  final index = int.tryParse(rowId);
                  if (index != null && index < entries.length && onArticleSelected != null) {
                    onArticleSelected!(entries[index]);
                  }
                },
                child: SailText.primary12('Show Details'),
              ),
            ];
          },
        ),
      ),
    );
  }
}

/// A headline takes the width the other columns leave, so the row "…" stays in the card.
SailTableCell _headlineCell(String headline) => SailTableCell(
  value: headline,
  fill: true,
  child: SailText.primary13(headline, overflow: TextOverflow.ellipsis),
);

/// The phone form of [FeeCoinNewsTable]: one row per story, with the headline and time at the left and the fee at the right.
class _FeeStoryList extends StatelessWidget {
  final List<CoinNews> entries;
  final String emptyText;
  final bool shrinkWrap;
  final void Function(CoinNews news)? onArticleSelected;
  final String Function(String topic)? topicLabel;

  const _FeeStoryList({
    required this.entries,
    required this.emptyText,
    required this.shrinkWrap,
    required this.onArticleSelected,
    required this.topicLabel,
  });

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: SailStyleValues.padding16),
        child: Center(child: SailText.secondary13(emptyText, textAlign: TextAlign.center)),
      );
    }
    return ListView.builder(
      shrinkWrap: shrinkWrap,
      physics: shrinkWrap ? const NeverScrollableScrollPhysics() : null,
      padding: EdgeInsets.zero,
      itemCount: entries.length,
      itemBuilder: (context, i) => _FeeStoryRow(
        entry: entries[i],
        topicLabel: topicLabel,
        onTap: onArticleSelected == null ? null : () => onArticleSelected!(entries[i]),
      ),
    );
  }
}

class _FeeStoryRow extends StatelessWidget {
  final CoinNews entry;
  final VoidCallback? onTap;
  final String Function(String topic)? topicLabel;

  const _FeeStoryRow({required this.entry, required this.onTap, required this.topicLabel});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    return MouseRegion(
      cursor: onTap == null ? MouseCursor.defer : SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: theme.colors.divider)),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: SailStyleValues.padding08,
              vertical: SailStyleValues.padding10,
            ),
            child: SailRow(
              spacing: SailStyleValues.padding12,
              children: [
                Expanded(
                  child: SailColumn(
                    spacing: SailStyleValues.padding04,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SailText.primary13(_truncateHeadline(entry.headline), bold: true),
                      SailText.secondary12(
                        [
                          storyTime(entry, (time) => formatTime(time)),
                          ?topicLabel?.call(entry.topic),
                        ].join(' · '),
                      ),
                    ],
                  ),
                ),
                SailText.primary13(GetIt.I<FormatterProvider>().formatSats(entry.feeSats.toInt()), bold: true),
                if (onTap case final open? when !SailStyleValues.phoneLayout(context))
                  SailRowMenuButton(
                    filled: false,
                    items: () => [SailMenuItem(onSelected: open, child: SailText.primary12('Show Details'))],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

const _topicKey = 'fee_coin_news_topic';
const _leftKey = 'fee_coin_news_left_topic';
const _rightKey = 'fee_coin_news_right_topic';
const _topicsKey = 'fee_coin_news_hidden_topics';

class FeeTopicSetting extends SettingValue<String> {
  final String _key;

  FeeTopicSetting(this._key, {super.newValue});

  @override
  String get key => _key;

  @override
  String defaultValue() => '';

  @override
  String? fromJson(String jsonString) => jsonString;

  @override
  String toJson() => value;

  @override
  SettingValue<String> withValue([String? value]) => FeeTopicSetting(_key, newValue: value);
}
