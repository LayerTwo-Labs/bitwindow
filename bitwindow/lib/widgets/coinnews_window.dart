import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:bitwindow/pages/overview_page.dart';
import 'package:bitwindow/providers/news_provider.dart';
import 'package:bitwindow/utils/explorer_url.dart';
import 'package:bitwindow/utils/web_link.dart';
import 'package:bitwindow/widgets/coinnews.dart';
import 'package:bitwindow/widgets/fee_coinnews.dart';
import 'package:bitwindow/widgets/modern_news.dart';
import 'package:bitwindow/widgets/news_story_model.dart';
import 'package:collection/collection.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

TextStyle _text(BuildContext context, {double size = 13, bool bold = false, Color? color, bool underline = false}) {
  final theme = SailTheme.of(context);
  final ink = color ?? theme.colors.text;
  return SailStyleValues.thirteen.copyWith(
    fontFamily: theme.chrome.textFamily(),
    fontSize: size,
    fontWeight: bold ? SailStyleValues.boldWeight : null,
    color: ink,
    decoration: underline ? TextDecoration.underline : null,
    decorationColor: ink,
  );
}

/// The ids of the stories that the user opened.
class ReadStoriesSetting extends SettingValue<List<String>> {
  ReadStoriesSetting({super.newValue});

  /// The most ids the setting keeps; the oldest go first.
  static const limit = 1000;

  @override
  String get key => 'coin_news_read_stories';

  @override
  List<String> defaultValue() => const [];

  @override
  List<String>? fromJson(String jsonString) => (jsonDecode(jsonString) as List).cast<String>();

  @override
  String toJson() => jsonEncode(value);

  @override
  SettingValue<List<String>> withValue([List<String>? value]) => ReadStoriesSetting(newValue: value);
}

/// The stories that the user opened, in this window and before it.
class ReadStories extends ChangeNotifier {
  final _settings = GetIt.I.get<ClientSettings>();
  List<String> _keys = const [];

  bool contains(CoinNews news) => _keys.contains(storyKey(news));

  Future<void> load() async {
    _keys = (await _settings.getValue(ReadStoriesSetting())).value;
    notifyListeners();
  }

  /// Adds the story of [key].
  Future<void> add(String key) async {
    await load();
    if (_keys.contains(key)) {
      return;
    }
    final keys = [..._keys, key];
    _keys = keys.sublist(max(0, keys.length - ReadStoriesSetting.limit));
    notifyListeners();
    await _settings.setValue(ReadStoriesSetting(newValue: _keys));
  }
}

/// True once the user turns off the warning before a story link opens.
class LinkWarningOffSetting extends SettingValue<bool> {
  LinkWarningOffSetting({super.newValue});

  @override
  String get key => 'coin_news_link_warning_off';

  @override
  bool defaultValue() => false;

  @override
  bool? fromJson(String jsonString) => jsonString == 'true';

  @override
  String toJson() => value.toString();

  @override
  SettingValue<bool> withValue([bool? value]) => LinkWarningOffSetting(newValue: value);
}

/// The key of [news] in the window arguments and the read list: its outpoint, which its block does not change.
String storyKey(CoinNews news) => news.txid.isNotEmpty ? '${news.txid}:${news.vout}' : news.itemId;

/// The story of [news] with the [storyKey] or the item id [key].
CoinNews? findStory(List<CoinNews> news, String key) =>
    news.firstWhereOrNull((story) => story.itemId == key || storyKey(story) == key);

/// Coin News in its own window: the stories of one topic, highest fee first, and one story with its comments.
class CoinNewsWindow extends StatelessWidget {
  /// The story to open first, by [storyKey].
  final String? story;

  const CoinNewsWindow({super.key, this.story});

  @override
  Widget build(BuildContext context) =>
      SailTheme.of(context).isClassic ? _ClassicNewsWindow(story: story) : CoinNewsPage(story: story);
}

class _ClassicNewsWindow extends StatefulWidget {
  final String? story;

  const _ClassicNewsWindow({required this.story});

  @override
  State<_ClassicNewsWindow> createState() => _ClassicNewsWindowState();
}

class _ClassicNewsWindowState extends State<_ClassicNewsWindow> {
  final _settings = GetIt.I.get<ClientSettings>();
  final _topicSetting = FeeTopicSetting('coin_news_window_topic');
  NewsProvider get _news => GetIt.I.get<NewsProvider>();

  String? _topic;
  String? _open;
  final _read = ReadStories();

  @override
  void initState() {
    super.initState();
    _read.addListener(_changed);
    _open = widget.story;
    _news.addListener(_changed);
    unawaited(_load());
  }

  @override
  void dispose() {
    _news.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _load() async {
    final topic = (await _settings.getValue(_topicSetting)).value;
    await _read.load();
    if (!mounted) {
      return;
    }
    setState(() => _topic = topic.isEmpty ? null : topic);
    if (_open case final open?) {
      await _read.add(open);
    }
  }

  Future<void> _openStory(CoinNews news) async {
    setState(() => _open = storyKey(news));
    await _read.add(storyKey(news));
  }

  Future<void> _pickTopic(String? topic) async {
    if (topic == null) {
      return;
    }
    setState(() => _topic = topic);
    await _settings.setValue(_topicSetting.withValue(topic));
  }

  @override
  Widget build(BuildContext context) {
    final open = _open;
    final story = open == null ? null : findStory(_news.news, open);
    final theme = SailTheme.of(context);
    return ColoredBox(
      color: theme.colors.background,
      child: Padding(
        padding: EdgeInsets.all(theme.chrome.density.pagePadding),
        child: open == null
            ? _FeedPage(
                topics: _news.topics,
                topic: _currentTopic(),
                stories: _stories(),
                emptyText: _news.noStoriesText([?_currentTopic()?.topic]),
                read: _read,
                error: _news.readError,
                onTopic: _pickTopic,
                onStory: _openStory,
              )
            : story == null
            ? _MissingStory(onBack: () => setState(() => _open = null))
            : CoinNewsStoryPage(
                key: ValueKey(open),
                story: story,
                topicName: _news.topicLabelOf(story.topic),
                onBack: () => setState(() => _open = null),
              ),
      ),
    );
  }

  Topic? _currentTopic() {
    final topics = _news.topics;
    return topics.firstWhereOrNull((t) => t.topic == _topic) ?? topics.firstOrNull;
  }

  List<CoinNews> _stories() {
    final topic = _currentTopic();
    if (topic == null) {
      return const [];
    }
    return _news.currentNews.where((n) => n.topic == topic.topic).toList();
  }
}

class _FeedPage extends StatelessWidget {
  final List<Topic> topics;
  final Topic? topic;
  final List<CoinNews> stories;
  final String emptyText;
  final ReadStories read;
  final String? error;
  final Future<void> Function(String?) onTopic;
  final Future<void> Function(CoinNews) onStory;

  const _FeedPage({
    required this.topics,
    required this.topic,
    required this.stories,
    required this.emptyText,
    required this.read,
    required this.error,
    required this.onTopic,
    required this.onStory,
  });

  @override
  Widget build(BuildContext context) {
    final topic = this.topic;
    final error = this.error;
    final days = topic?.retentionDays ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Toolbar(
          children: [
            SailText.primary13('Topic:'),
            SizedBox(
              width: 200,
              child: SailDropdownButton<String>(
                value: topic?.topic,
                hint: 'No topic',
                items: topicDropdownItems(topics),
                onChanged: (value) => unawaited(onTopic(value)),
              ),
            ),
            const Spacer(),
            SailButton(
              label: 'Broadcast…',
              variant: ButtonVariant.secondary,
              skipLoading: true,
              onPressed: () => displayBroadcastNewsDialog(context, topic: topic?.topic),
            ),
          ],
        ),
        Expanded(
          child: _Paper(
            children: [
              Row(
                children: [
                  Expanded(
                    child: SailText.primary15(topic == null ? 'Coin News' : topicLabel(topic, topics), bold: true),
                  ),
                  SailText.secondary12('sorted by fee'),
                ],
              ),
              const SailSeparator(),
              if (error != null) SailInlineError(error),
              if (stories.isEmpty && error == null) SailText.secondary13(emptyText),
              for (final story in stories)
                _FeedRow(story: story, read: read.contains(story), onTap: () => onStory(story)),
            ],
          ),
        ),
        _StatusBar(
          cells: [
            '${stories.length} ${stories.length == 1 ? 'story' : 'stories'}',
            days == 0 ? 'All Stories' : 'Last $days ${days == 1 ? 'Day' : 'Days'}',
          ],
        ),
      ],
    );
  }
}

class _FeedRow extends StatelessWidget {
  final CoinNews story;
  final bool read;
  final Future<void> Function() onTap;

  const _FeedRow({required this.story, required this.read, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = SailTheme.of(context).colors;
    final domain = webLink(story.url)?.host;
    final color = read ? colors.textSecondary : colors.linkButtonText;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 150,
          child: SailText.primary13(formatSatoshis(story.feeSats.toInt()), monospace: true, textAlign: TextAlign.right),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text.rich(
                TextSpan(
                  children: [
                    WidgetSpan(
                      child: MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: GestureDetector(
                          onTap: () => unawaited(onTap()),
                          child: Text(story.headline, style: _text(context, color: color, underline: true)),
                        ),
                      ),
                    ),
                    if (domain != null)
                      TextSpan(
                        text: '  ($domain)',
                        style: _text(context, color: colors.textSecondary),
                      ),
                  ],
                ),
              ),
              SailText.secondary12(storyMeta(story, topicName: null, date: storyTime(story, formatTime))),
            ],
          ),
        ),
      ],
    );
  }
}

class _MissingStory extends StatelessWidget {
  final VoidCallback onBack;

  const _MissingStory({required this.onBack});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Toolbar(children: [_BackButton(onBack: onBack)]),
        Expanded(
          child: _Paper(children: [SailText.primary13('This story is not in the news list.')]),
        ),
      ],
    );
  }
}

/// One story with its reactions and comments, and a form to comment.
class CoinNewsStoryPage extends StatefulWidget {
  final CoinNews story;
  final String? topicName;
  final VoidCallback onBack;

  const CoinNewsStoryPage({super.key, required this.story, required this.topicName, required this.onBack});

  @override
  State<CoinNewsStoryPage> createState() => _CoinNewsStoryPageState();
}

class _CoinNewsStoryPageState extends State<CoinNewsStoryPage> {
  late final _model = StoryViewModel(widget.story)..addListener(_changed);

  /// The item that the reaction form is open on, its first emoji, and the count of the request that opened it.
  ({String itemId, String emoji, int request})? _reacting;
  int _reactRequests = 0;

  @override
  void didUpdateWidget(CoinNewsStoryPage old) {
    super.didUpdateWidget(old);
    _model.story = widget.story;
  }

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  VoidCallback? _replyAction(Comment comment) => _model.canAnswer(comment) ? () => _model.setReplyTo(comment) : null;

  Future<void> _react([String? emoji]) async {
    _openReaction(widget.story.itemId, emoji);
  }

  ValueChanged<String?>? _reactToComment(Comment comment) =>
      _model.canAnswer(comment) ? (emoji) => _openReaction(comment.itemId, emoji) : null;

  /// Each request opens a new form, so a tap on a total always selects that emoji.
  void _openReaction(String itemId, String? emoji) => setState(
    () => _reacting = (itemId: itemId, emoji: emoji ?? reactionEmoji.first, request: ++_reactRequests),
  );

  void _closeReaction() => setState(() => _reacting = null);

  /// The reaction form for [comment] when it is open on that comment.
  Widget? _commentReactionForm(Comment comment, int depth) {
    final reacting = _reacting;
    if (reacting == null || reacting.itemId != comment.itemId) {
      return null;
    }
    return Padding(
      padding: EdgeInsets.only(left: replyIndent(depth)),
      child: ReactionForm.comment(
        key: ValueKey(reacting.request),
        comment: comment,
        emoji: reacting.emoji,
        onClose: _closeReaction,
        onSent: () async {
          _closeReaction();
          await _model.load();
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final story = widget.story;
    final loadError = _model.loadError;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Toolbar(children: [_BackButton(onBack: widget.onBack)]),
        Expanded(
          child: _Paper(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: SailStyleValues.padding04,
                children: [
                  SailSelectableText(story.headline, style: _text(context, size: 18, bold: true)),
                  _meta(context),
                  ?_link(context),
                ],
              ),
              if (story.content.isNotEmpty && story.content.trim() != story.url.trim())
                SailSelectableText(story.content),
              if (_model.canComment) _reactions(),
              if (_reacting case (:final itemId, :final emoji, :final request) when itemId == story.itemId)
                ReactionForm(
                  key: ValueKey(request),
                  story: story,
                  emoji: emoji,
                  onClose: _closeReaction,
                  onSent: () async => _closeReaction(),
                ),
              const SailSeparator(),
              Row(
                children: [
                  Expanded(child: SailText.primary13('Comments (${_model.comments.length})', bold: true)),
                  SailText.secondary12('sorted by fee'),
                ],
              ),
              if (!_model.canComment) SailText.secondary13('Comments open when the story is in a block.'),
              if (loadError != null) SailInlineError(loadError),
              for (final entry in _model.comments) ...[
                _CommentRow(
                  comment: entry.comment,
                  depth: entry.depth,
                  onReply: _replyAction(entry.comment),
                  onReact: _reactToComment(entry.comment),
                ),
                ?_commentReactionForm(entry.comment, entry.depth),
              ],
            ],
          ),
        ),
        if (_model.canComment)
          Padding(
            padding: const EdgeInsets.only(top: SailStyleValues.padding08),
            child: _composer(story),
          ),
        _StatusBar(
          cells: [
            'Fee: ${formatSatoshis(story.feeSats.toInt())} or more',
            '${story.maxCommentChars} characters or less',
          ],
        ),
      ],
    );
  }

  Widget _meta(BuildContext context) {
    final story = widget.story;
    return Text.rich(
      TextSpan(
        style: _text(context, size: 12, color: SailTheme.of(context).colors.textSecondary),
        children: [
          TextSpan(
            text:
                '${formatSatoshis(story.feeSats.toInt())} · '
                '${storyMeta(story, topicName: widget.topicName, date: storyTime(story, formatTime))}',
          ),
          if (story.txid.length > 8) ...[
            const TextSpan(text: ' · txid '),
            WidgetSpan(
              child: _Link(
                text: '${story.txid.substring(0, 4)}…${story.txid.substring(story.txid.length - 4)}',
                size: 12,
                onTap: () => openUrl(Uri.parse(mempoolTxUrl(story.txid, GetIt.I.get<BitcoinConfProvider>().network))),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget? _link(BuildContext context) {
    final story = widget.story;
    final link = webLink(story.url);
    if (link == null) {
      if (story.url.isEmpty) {
        return null;
      }
      return SailSelectableText(
        story.url,
        style: _text(context, color: SailTheme.of(context).colors.textSecondary),
      );
    }
    return _Link(text: link.toString(), onTap: () => openStoryLink(context, link));
  }

  Widget _reactions() => Wrap(
    spacing: 6,
    runSpacing: 6,
    children: [
      for (final r in widget.story.reactions)
        SailButton(
          label: '${r.emoji} ${formatSatoshis(r.feeSats.toInt())}',
          variant: ButtonVariant.secondary,
          skipLoading: true,
          onPressed: () => _react(r.emoji),
        ),
      SailButton(label: '+', variant: ButtonVariant.secondary, skipLoading: true, onPressed: _react),
    ],
  );

  Widget _composer(CoinNews story) {
    final refusal = _model.refusal;
    final postError = _model.postError;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        if (_model.replyTo case final parent?)
          Row(
            spacing: 8,
            children: [
              Flexible(child: SailText.primary13('Reply to the comment of ${formatSatoshis(parent.feeSats.toInt())}')),
              _Link(text: 'Cancel', onTap: () async => _model.setReplyTo(null)),
            ],
          ),
        SailTextField(controller: _model.body, hintText: 'Comment', minLines: 3, maxLines: 3),
        Row(
          spacing: 6,
          children: [
            SailText.primary13('Fee:'),
            SizedBox(
              width: 120,
              child: SailTextField(
                controller: _model.fee,
                hintText: '',
                inputFormatters: [ThousandSpacerInputFormatter()],
              ),
            ),
            SailText.primary13(activeTicker.subunit),
            const Spacer(),
            SailText.primary13('${_model.length} / ${story.maxCommentChars}', bold: _model.tooLong),
            SailButton(
              label: 'Comment',
              loading: _model.isBusy,
              disabled: !_model.canPost,
              onPressed: _model.post,
            ),
          ],
        ),
        if (refusal != null) SailInlineError(refusal),
        if (postError != null) SailInlineError(postError),
      ],
    );
  }
}

class _CommentRow extends StatelessWidget {
  final Comment comment;
  final int depth;
  final VoidCallback? onReply;
  final ValueChanged<String?>? onReact;

  const _CommentRow({required this.comment, required this.depth, required this.onReply, required this.onReact});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(left: replyIndent(depth)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 150,
            child: SailText.primary13(
              formatSatoshis(comment.feeSats.toInt()),
              monospace: true,
              textAlign: TextAlign.right,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  spacing: 6,
                  children: [
                    SailText.secondary12(comment.pending ? 'Pending' : formatTime(comment.createTime.toDateTime())),
                    ..._commentActions(onReply, onReact, size: 12),
                  ],
                ),
                ..._commentText(context, comment),
                ?_commentReactions(comment, onReact),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The Reply and React links of a comment, each when the comment takes it.
List<Widget> _commentActions(VoidCallback? onReply, ValueChanged<String?>? onReact, {required double size}) => [
  if (onReply != null) _Link(text: 'Reply', size: size, onTap: () async => onReply()),
  if (onReact != null) _Link(text: 'React', size: size, onTap: () async => onReact(null)),
];

/// The total of each emoji on [comment]. A tap adds to that emoji.
Widget? _commentReactions(Comment comment, ValueChanged<String?>? onReact) {
  if (comment.reactions.isEmpty) {
    return null;
  }
  return Padding(
    padding: const EdgeInsets.only(top: 4),
    child: Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final r in comment.reactions)
          SailButton(
            label: '${r.emoji} ${formatSatoshis(r.feeSats.toInt())}',
            variant: ButtonVariant.secondary,
            small: true,
            skipLoading: true,
            disabled: onReact == null,
            onPressed: () async => onReact?.call(r.emoji),
          ),
      ],
    ),
  );
}

/// The quote, the body and the link of [comment], each when it has one.
List<Widget> _commentText(BuildContext context, Comment comment) {
  final colors = SailTheme.of(context).colors;
  final link = webLink(comment.url);
  return [
    if (comment.replyQuote.isNotEmpty)
      SailSelectableText(
        '> ${comment.replyQuote}',
        style: _text(context, color: colors.textSecondary),
      ),
    if (comment.body.isNotEmpty) SailSelectableText(comment.body),
    if (link != null)
      _Link(text: link.toString(), onTap: () => openStoryLink(context, link))
    else if (comment.url.isNotEmpty)
      SailSelectableText(
        comment.url,
        style: _text(context, color: colors.textSecondary),
      ),
  ];
}

/// Adds the fee of a new reaction to the total of one emoji on a story or a comment.
class ReactionForm extends StatefulWidget {
  final ReactionTarget target;
  final String emoji;
  final VoidCallback onClose;
  final Future<void> Function() onSent;

  ReactionForm({super.key, required CoinNews story, required this.emoji, required this.onClose, required this.onSent})
    : target = storyTarget(story);

  ReactionForm.comment({
    super.key,
    required Comment comment,
    required this.emoji,
    required this.onClose,
    required this.onSent,
  }) : target = commentTarget(comment);

  @override
  State<ReactionForm> createState() => _ReactionFormState();
}

class _ReactionFormState extends State<ReactionForm> {
  late final _model = ReactionViewModel(widget.target, emoji: widget.emoji)..addListener(_changed);

  void _changed() => setState(() {});

  @override
  void didUpdateWidget(ReactionForm old) {
    super.didUpdateWidget(old);
    _model.target = widget.target;
  }

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (await _model.send() && mounted) {
      await widget.onSent();
    }
  }

  @override
  Widget build(BuildContext context) {
    final error = _model.sendError;
    return Column(
      key: const Key('reaction_form'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        Row(
          spacing: 4,
          children: [
            for (final emoji in reactionEmoji)
              SailButton(
                label: emoji,
                variant: emoji == _model.emoji ? ButtonVariant.primary : ButtonVariant.secondary,
                small: true,
                skipLoading: true,
                onPressed: () async => _model.setEmoji(emoji),
              ),
          ],
        ),
        Row(
          spacing: 8,
          children: [
            SailText.primary13('Fee', bold: true),
            SizedBox(
              width: 160,
              child: SailTextField(
                controller: _model.fee,
                hintText: '',
                suffix: activeTicker.subunit,
                inputFormatters: [ThousandSpacerInputFormatter()],
              ),
            ),
            Flexible(
              child: SailText.primary13(_model.totals, bold: true),
            ),
            SailButton(label: 'Send', onPressed: _send),
            SailButton(
              label: 'Cancel',
              variant: ButtonVariant.secondary,
              skipLoading: true,
              onPressed: () async => widget.onClose(),
            ),
          ],
        ),
        if (error != null) SailInlineError(error),
      ],
    );
  }
}

/// Opens [link] from a story. The first time, a warning shows the full address.
Future<void> openStoryLink(BuildContext context, Uri link) async {
  final settings = GetIt.I.get<ClientSettings>();
  if ((await settings.getValue(LinkWarningOffSetting())).value) {
    await openUrl(link);
    return;
  }
  if (!context.mounted) {
    return;
  }
  final open = context.sailTheme.isClassic
      ? await showThemedDialog<bool>(
          context: context,
          builder: (_) => LinkWarningDialog(link: link),
        )
      : await askInPanel<bool>(context, (_, done) => LinkWarningDialog(link: link, done: done));
  if (open == true) {
    await openUrl(link);
  }
}

/// Asks before a story link opens, and shows the full address.
class LinkWarningDialog extends StatefulWidget {
  final Uri link;

  /// Closes the Modern panel with the answer. Null in the Classic dialog.
  final ModernAnswer<bool>? done;

  const LinkWarningDialog({super.key, required this.link, this.done});

  @override
  State<LinkWarningDialog> createState() => _LinkWarningDialogState();
}

class _LinkWarningDialogState extends State<LinkWarningDialog> {
  bool _off = false;

  Future<void> _close(bool open) async {
    if (open && _off) {
      await GetIt.I.get<ClientSettings>().setValue(LinkWarningOffSetting(newValue: true));
    }
    if (widget.done case final done?) {
      await done(open);
    } else if (mounted) {
      Navigator.of(context).pop(open);
    }
  }

  static const _title = 'Open Link?';
  static const _from = 'You clicked a link from a random crypto user.';
  static const _advice = 'Read the address. Open it only if you trust it.';
  static const _never = 'Do Not Warn Me Again';

  Widget _panel(BuildContext context) => ModernPanel(
    key: const ValueKey('link_warning_panel'),
    title: _title,
    close: () => _close(false),
    footer: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        ModernButton('Cancel', onPressed: () => _close(false)),
        ModernButton('Open Link', secondary: true, onPressed: () => _close(true)),
      ],
    ),
    children: [
      const ModernText(_from, bold: true, maxLines: 3),
      const SizedBox(height: 4),
      const ModernText(_advice, maxLines: 3),
      const SizedBox(height: 16),
      SelectionArea(child: ModernText(widget.link.toString(), maxLines: 40)),
      const SizedBox(height: 8),
      ModernSwitchRow(title: _never, value: _off, onChanged: (value) => setState(() => _off = value)),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    if (widget.done != null) {
      return _panel(context);
    }
    return SailDialogFrame(
      child: SailCard(
        title: _title,
        width: 460,
        withCloseButton: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 14,
              children: [
                SailSVG.fromAsset(SailSVGAsset.triangleAlert, width: 32, color: theme.colors.warning),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 6,
                    children: [
                      SailText.primary13(_from, bold: true),
                      SailText.primary13(_advice),
                    ],
                  ),
                ),
              ],
            ),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(SailStyleValues.padding08),
              decoration: BoxDecoration(color: theme.colors.formField, borderRadius: theme.chrome.radius),
              child: SailSelectableText(widget.link.toString(), monospace: true),
            ),
            SailCheckbox(
              value: _off,
              label: _never,
              onChanged: (value) => setState(() => _off = value),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              spacing: 6,
              children: [
                SailButton(
                  label: 'Open Link',
                  variant: ButtonVariant.secondary,
                  skipLoading: true,
                  onPressed: () => _close(true),
                ),
                SailButton(label: 'Cancel', skipLoading: true, onPressed: () => _close(false)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Toolbar extends StatelessWidget {
  final List<Widget> children;

  const _Toolbar({required this.children});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: SailStyleValues.padding08),
      child: Row(spacing: SailStyleValues.padding08, children: children),
    );
  }
}

class _BackButton extends StatelessWidget {
  final VoidCallback onBack;

  const _BackButton({required this.onBack});

  @override
  Widget build(BuildContext context) {
    return SailButton(
      label: '< Back',
      variant: ButtonVariant.secondary,
      skipLoading: true,
      onPressed: () async => onBack(),
    );
  }
}

/// The page of the window: a card that scrolls.
class _Paper extends StatelessWidget {
  final List<Widget> children;

  const _Paper({required this.children});

  @override
  Widget build(BuildContext context) {
    return SailCard(
      padding: false,
      child: SizedBox.expand(
        child: SingleChildScrollView(
          padding: EdgeInsets.all(SailTheme.of(context).chrome.density.cardPadding),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: SailStyleValues.padding12,
            children: children,
          ),
        ),
      ),
    );
  }
}

class _StatusBar extends StatelessWidget {
  final List<String> cells;

  const _StatusBar({required this.cells});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: SailStyleValues.padding08),
      child: Row(
        spacing: SailStyleValues.padding16,
        children: [for (final cell in cells) SailText.secondary12(cell)],
      ),
    );
  }
}

class _Link extends StatelessWidget {
  final String text;
  final double size;
  final Future<void> Function() onTap;

  const _Link({required this.text, required this.onTap, this.size = 13});

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: () => unawaited(onTap()),
        child: Text(
          text,
          style: _text(context, size: size, color: SailTheme.of(context).colors.linkButtonText, underline: true),
        ),
      ),
    );
  }
}
