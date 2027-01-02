import 'dart:async';

import 'package:bitwindow/main.dart';
import 'package:bitwindow/pages/overview_page.dart';
import 'package:bitwindow/pages/root_page.dart';
import 'package:bitwindow/pages/wallet/wallet_page.dart';
import 'package:bitwindow/providers/news_provider.dart';
import 'package:bitwindow/widgets/coinnews.dart';
import 'package:bitwindow/widgets/coinnews_window.dart';
import 'package:bitwindow/widgets/fee_coinnews.dart';
import 'package:bitwindow/widgets/modern_broadcast.dart';
import 'package:bitwindow/widgets/modern_receipt.dart';
import 'package:bitwindow/widgets/modern_story.dart';
import 'package:collection/collection.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// "12 min ago", "6 h ago", then the day.
String storyAge(CoinNews news, {DateTime? now}) => storyTime(news, (time) {
  final age = (now ?? DateTime.now()).difference(time.toLocal());
  return switch (age) {
    _ when age.inMinutes < 1 => 'Now',
    _ when age.inMinutes < 60 => '${age.inMinutes} min ago',
    _ when age.inHours < 24 => '${age.inHours} h ago',
    _ => eventTime(time, now: now),
  };
});

/// The most lines of a story text, which shows in full.
const storyMaxLines = 1000;

/// The heading and the newest stories of the topics of the user.
class CoinNewsSection extends StatelessWidget {
  /// The narrowest section that shows three stories in one row.
  static const double threeColumns = 700;

  const CoinNewsSection({super.key});

  @override
  Widget build(BuildContext context) => ViewModelBuilder<FeeCoinNewsTopicsViewModel>.reactive(
    viewModelBuilder: () => FeeCoinNewsTopicsViewModel(),
    builder: (context, model, _) {
      final stories = model.entries;
      return Column(
        key: const ValueKey('home_news'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ModernSectionHead(
            'Coin News',
            actions: [
              ModernLink(
                'Broadcast News',
                onTap: model.topics.isEmpty
                    ? null
                    : () => displayBroadcastNewsDialog(context, topic: model.broadcastTopic),
              ),
              ModernLink.seeAll(
                onTap: () async => openWalletSubtab(WalletPage.coinNewsSubtabLabel),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (model.readError case final error?) ModernCardError(error),
          if (model.noTopics)
            const ModernCard(child: NoNewsTopics())
          else if (stories.isEmpty)
            ModernCard(child: ModernEmpty(model.emptyText))
          else
            SailSkeletonizer(
              enabled: model.loading,
              description: 'Waiting for backend to boot and for it to load coin news..',
              duration: const Duration(seconds: 3),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final columns = constraints.maxWidth >= threeColumns ? 3 : 2;
                  return ModernCardGrid(
                    columns: columns,
                    minCardWidth: 160,
                    children: [
                      for (final story in stories.take(columns))
                        StoryCard(story: story, topic: model.topicLabel(story.topic)),
                    ],
                  );
                },
              ),
            ),
        ],
      );
    },
  );
}

/// The first letter of a topic in a grey circle. [pending] fills it with the accent colour.
class _TopicLetter extends StatelessWidget {
  final String topic;
  final bool pending;

  const _TopicLetter(this.topic, {this.pending = false});

  @override
  Widget build(BuildContext context) {
    final colors = SailTheme.of(context).colors;
    return Container(
      width: 36,
      height: 36,
      alignment: Alignment.center,
      decoration: BoxDecoration(shape: BoxShape.circle, color: pending ? colors.orange : colors.background),
      child: ModernText(
        topic.isEmpty ? '' : topic.characters.first.toUpperCase(),
        size: 15,
        bold: true,
        color: pending ? SailColorScheme.white : null,
      ),
    );
  }
}

/// One story: its topic, its age and its headline.
class StoryCard extends StatelessWidget {
  final CoinNews story;
  final String topic;

  const StoryCard({super.key, required this.story, required this.topic});

  @override
  Widget build(BuildContext context) {
    final colors = SailTheme.of(context).colors;
    return ModernCard(
      padding: EdgeInsets.zero,
      child: SelectionContainer.disabled(
        child: SailTappable(
          onTap: () async => showCoinNewsArticle(context, story),
          borderRadius: BorderRadius.circular(modernCardRadius),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 12,
              children: [
                Row(
                  spacing: 10,
                  children: [
                    _TopicLetter(topic, pending: story.pending),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ModernText(topic, size: 15, bold: true),
                          EachMinute(
                            builder: (_) => ModernText(storyAge(story), size: 13, color: colors.textSecondary),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                ModernText(storyText(story), maxLines: storyMaxLines),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Every current story of the topics that the user shows, with a search and a tab for each topic.
class CoinNewsPage extends StatefulWidget {
  /// The story to open first, by [storyKey].
  final String? story;

  /// Null uses the way back of the page around it.
  final Future<void> Function()? onBack;

  const CoinNewsPage({super.key, this.story, this.onBack});

  @override
  State<CoinNewsPage> createState() => _CoinNewsPageState();
}

class _CoinNewsPageState extends State<CoinNewsPage> {
  final _settings = GetIt.I.get<ClientSettings>();
  final _topicSetting = FeeTopicSetting('coin_news_window_topic');
  final _search = TextEditingController();
  final _read = ReadStories();
  late final FeeCoinNewsTopicsViewModel _model = FeeCoinNewsTopicsViewModel();

  /// The topic of the selected tab. Null shows every topic.
  String? _topic;
  BuildContext? _page;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.story case final story? when _page != null) {
        _open(_page!, story);
      }
    });
  }

  @override
  void dispose() {
    _model.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final topic = (await _settings.getValue(_topicSetting)).value;
    await _read.load();
    if (mounted && topic.isNotEmpty) {
      setState(() => _topic = topic);
    }
  }

  void _open(BuildContext context, String key) => unawaited(showStoryPanelOf(context, key, read: _read));

  Future<void> _pickTopic(String? topic) async {
    setState(() => _topic = topic);
    await _settings.setValue(_topicSetting.withValue(topic ?? ''));
  }

  List<CoinNews> _stories(String? topic) {
    final query = _search.text.trim().toLowerCase();
    return [
      for (final story in _model.entries)
        if ((topic == null || story.topic == topic) &&
            '${story.headline}\n${story.content}\n${story.url}'.toLowerCase().contains(query))
          story,
    ];
  }

  /// "Last 7 days", when each of [topics] keeps its stories for the same time.
  String? _period(Iterable<Topic> topics) {
    final days = {for (final topic in topics) topic.retentionDays};
    return days.length != 1 || days.single <= 0
        ? null
        : days.single == 1
        ? 'Last Day'
        : 'Last ${days.single} Days';
  }

  List<SailMenuEntity> _menu(BuildContext context) => [
    for (final MapEntry(:key, value: name) in topicNames(_model.topics).entries)
      SailMenuItem(
        onSelected: () => unawaited(_model.toggleTopic(key)),
        child: SailText.primary12(_model.selectedTopics.contains(key) ? 'Hide $name' : 'Show $name'),
      ),
    ...coinNewsMenuItems(context),
    if (ModernBack.of(context) != null)
      SailMenuItem(
        onSelected: () => GetIt.I.get<WindowProvider>().open(SubWindowTypes.coinNews),
        child: SailText.primary12('Open in a New Window'),
      ),
  ];

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_model, _search, _read, GetIt.I.get<FormatterProvider>()]),
    builder: (context, _) {
      final shown = _model.topics.where((topic) => _model.selectedTopics.contains(topic.topic)).toList();
      final topic = shown.firstWhereOrNull((topic) => topic.topic == _topic);
      final stories = _stories(topic?.topic);
      final period = _period(topic == null ? shown : [topic]);
      return ModernToolPage(
        title: 'Coin News',
        onBack: widget.onBack,
        search: ModernSearch(_search, 'Search coin news...'),
        menuItems: _menu,
        actions: (context) => [
          ModernRoundButton(
            icon: SailSVGAsset.plus,
            tooltip: 'Broadcast News',
            onTap: _model.topics.isEmpty
                ? null
                : () => showBroadcastNewsPanel(context, topic: topic?.topic ?? _model.broadcastTopic),
          ),
        ],
        tabs: shown.isEmpty
            ? null
            : ModernPillTabs(
                onCard: false,
                labels: ['All', for (final topic in shown) topicLabel(topic, _model.topics)],
                selected: topic == null ? 0 : shown.indexOf(topic) + 1,
                onChanged: (i) => unawaited(_pickTopic(i == 0 ? null : shown[i - 1].topic)),
              ),
        children: (context) {
          _page = context;
          return [
            if (_model.noTopics) ...[
              if (_model.readError case final error?) ModernCardError(error),
              const ModernCard(child: NoNewsTopics()),
            ] else
              ModernListSliver(
                title: topic == null ? 'All Stories' : topicLabel(topic, _model.topics),
                trailing: period == null ? null : ModernText(period, size: 14),
                error: _model.readError,
                loadingText: _model.loading ? 'Waiting for backend to boot and for it to load coin news..' : null,
                emptyText: GetIt.I.get<NewsProvider>().noStoriesText([
                  for (final topic in topic == null ? shown : [topic]) topic.topic,
                ], search: _search.text.trim()),
                itemCount: stories.length,
                itemBuilder: (context, i) => _StoryRow(
                  story: stories[i],
                  topic: _model.topicLabel(stories[i].topic),
                  read: _read.contains(stories[i]),
                  onTap: () async => _open(context, storyKey(stories[i])),
                ),
              ),
          ];
        },
      );
    },
  );
}

class _StoryRow extends StatelessWidget {
  final CoinNews story;
  final String topic;

  /// The user opened the story before.
  final bool read;
  final Future<void> Function() onTap;

  const _StoryRow({required this.story, required this.topic, required this.read, required this.onTap});

  @override
  Widget build(BuildContext context) => EachMinute(
    builder: (_) => ModernRow(
      key: ValueKey('story_${storyKey(story)}'),
      leading: _TopicLetter(topic, pending: story.pending),
      alignTop: true,
      title: storyText(story),
      titleLines: storyMaxLines,
      titleColor: read ? SailTheme.of(context).colors.textSecondary : null,
      subtitle: storyLine(story, topicName: topic, age: storyAge(story)),
      trailing: const SizedBox.shrink(),
      onTap: onTap,
    ),
  );
}
