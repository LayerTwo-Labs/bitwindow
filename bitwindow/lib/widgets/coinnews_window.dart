import 'dart:async';
import 'dart:convert';

import 'package:bitwindow/pages/overview_page.dart';
import 'package:bitwindow/providers/blockchain_provider.dart';
import 'package:bitwindow/providers/news_provider.dart';
import 'package:bitwindow/utils/error_text.dart';
import 'package:bitwindow/utils/explorer_url.dart';
import 'package:bitwindow/utils/web_link.dart';
import 'package:bitwindow/widgets/coinnews.dart';
import 'package:bitwindow/widgets/fee_coinnews.dart';
import 'package:bitwindow/widgets/news_send.dart';
import 'package:collection/collection.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:intl/intl.dart';
import 'package:sail_ui/sail_ui.dart';

/// The emoji that a reaction can carry.
const reactionEmoji = ['👍', '👎', '💯', '😂', '🔥'];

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

String _time(DateTime time) => DateFormat('yyyy-MM-dd HH:mm').format(time.toLocal());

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

/// The comments of story [rootId] as a thread: each reply under its parent, siblings by fee, the highest first.
/// A comment whose parent is not in [comments] starts its own thread.
List<({Comment comment, int depth})> commentThread(String rootId, List<Comment> comments) {
  final ids = comments.map((c) => c.itemId).toSet();
  final replies = groupBy(comments, (Comment c) => ids.contains(c.parentId) ? c.parentId : rootId);
  final out = <({Comment comment, int depth})>[];
  void add(String parent, int depth) {
    for (final comment in (replies[parent] ?? const <Comment>[]).sorted((a, b) => b.feeSats.compareTo(a.feeSats))) {
      out.add((comment: comment, depth: depth));
      add(comment.itemId, depth + 1);
    }
  }

  add(rootId, 0);
  return out;
}

/// The most levels that a reply moves in, so a deep thread keeps its text width.
const _maxReplyIndent = 4;

/// Coin News in its own window: the stories of one topic, highest fee first, and one story with its comments.
class CoinNewsWindow extends StatefulWidget {
  /// The story to open first, by [storyKey].
  final String? story;

  const CoinNewsWindow({super.key, this.story});

  @override
  State<CoinNewsWindow> createState() => _CoinNewsWindowState();
}

class _CoinNewsWindowState extends State<CoinNewsWindow> {
  final _settings = GetIt.I.get<ClientSettings>();
  final _topicSetting = FeeTopicSetting('coin_news_window_topic');
  NewsProvider get _news => GetIt.I.get<NewsProvider>();

  String? _topic;
  String? _open;
  List<String> _read = const [];

  @override
  void initState() {
    super.initState();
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
    final read = (await _settings.getValue(ReadStoriesSetting())).value;
    if (!mounted) {
      return;
    }
    setState(() {
      _topic = topic.isEmpty ? null : topic;
      _read = read;
    });
    final open = _open;
    if (open != null) {
      await _markRead(open);
    }
  }

  Future<void> _markRead(String key) async {
    if (_read.contains(key)) {
      return;
    }
    final read = [..._read, key];
    final kept = read.sublist(read.length > ReadStoriesSetting.limit ? read.length - ReadStoriesSetting.limit : 0);
    setState(() => _read = kept);
    await _settings.setValue(ReadStoriesSetting(newValue: kept));
  }

  Future<void> _openStory(CoinNews news) async {
    setState(() => _open = storyKey(news));
    await _markRead(storyKey(news));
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
    final story = open == null
        ? null
        : _news.news.firstWhereOrNull((n) => n.itemId == open || (n.txid.isNotEmpty && '${n.txid}:${n.vout}' == open));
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
  final List<String> read;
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
                _FeedRow(story: story, read: read.contains(storyKey(story)), onTap: () => onStory(story)),
            ],
          ),
        ),
        _StatusBar(
          cells: [
            '${stories.length} ${stories.length == 1 ? 'story' : 'stories'}',
            days == 0 ? 'All stories' : 'Last $days ${days == 1 ? 'day' : 'days'}',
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
              SailText.secondary12(storyMeta(story, topicName: null, date: storyTime(story, _time))),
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
  MiscAPI get _api => GetIt.I.get<BitwindowRPC>().misc;
  final _blockchain = GetIt.I.get<BlockchainProvider>();
  final _news = GetIt.I.get<NewsProvider>();

  final _body = TextEditingController();
  late final _fee = TextEditingController(text: '${widget.story.feeSats}');

  List<({Comment comment, int depth})> _comments = const [];

  /// The comment that the form replies to, or null for a comment on the story.
  Comment? _replyTo;
  String? _loadError;
  String? _postError;
  bool _posting = false;
  int _reads = 0;

  @override
  void initState() {
    super.initState();
    _body.addListener(_changed);
    _fee.addListener(_changed);
    _blockchain.addListener(_reload);
    _blockchain.recentChanged.addListener(_reload);
    _news.indexState.addListener(_reload);
    _reload();
  }

  @override
  void didUpdateWidget(CoinNewsStoryPage old) {
    super.didUpdateWidget(old);
    if (old.story.itemId != widget.story.itemId) {
      _replyTo = null;
      _reload();
    }
  }

  @override
  void dispose() {
    _blockchain.removeListener(_reload);
    _blockchain.recentChanged.removeListener(_reload);
    _news.indexState.removeListener(_reload);
    _body.dispose();
    _fee.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  void _reload() => unawaited(_loadComments());

  Future<void> _loadComments() async {
    final read = ++_reads;
    if (widget.story.itemId.isEmpty) {
      setState(() {
        _comments = const [];
        _loadError = null;
      });
      return;
    }
    String? error;
    var comments = _comments;
    try {
      final response = await _api.listComments(widget.story.itemId);
      comments = commentThread(widget.story.itemId, response.comments);
      error = response.indexerError.isEmpty ? null : errorText(response.indexerError);
    } catch (e) {
      error = errorText(e);
    }
    if (!mounted || read != _reads) {
      return;
    }
    setState(() {
      _comments = comments;
      _loadError = error;
    });
  }

  int? get _feeSats => int.tryParse(_fee.text.trim());

  int get _length => _body.text.trim().runes.length;

  /// Why the comment cannot go out, or null when it can.
  String? get _refusal {
    final fee = _feeSats;
    final min = widget.story.feeSats.toInt();
    if (fee == null || fee < min) {
      return 'The fee must be ${formatSatoshis(min)} or more.';
    }
    if (_length > widget.story.maxCommentChars) {
      return 'The comment is longer than the story.';
    }
    return null;
  }

  Future<void> _post() async {
    final fee = _feeSats;
    if (fee == null || _refusal != null) {
      return;
    }
    setState(() {
      _posting = true;
      _postError = null;
    });
    try {
      final body = _body.text.trim();
      await sendNews(
        () => _api.commentNews(
          _replyTo?.itemId ?? widget.story.itemId,
          body,
          feeSats: fee,
          rootId: _replyTo == null ? null : widget.story.itemId,
        ),
        shown: () => mounted,
        done: 'Comment posted',
        detail: body,
      );
      if (!mounted) {
        return;
      }
      _body.clear();
      setState(() => _replyTo = null);
      await _loadComments();
    } catch (e) {
      if (mounted) {
        setState(() => _postError = errorText(e));
      }
    } finally {
      if (mounted) {
        setState(() => _posting = false);
      }
    }
  }

  /// Sets the form to reply to [comment]. Null for a comment with no block: its reply has no parent to point at yet.
  VoidCallback? _replyAction(Comment comment) {
    if (comment.pending || comment.itemId.isEmpty) {
      return null;
    }
    return () => setState(() {
      _replyTo = comment;
      _postError = null;
    });
  }

  Future<void> _react([String? emoji]) async {
    await showThemedDialog(
      context: context,
      builder: (_) => ReactionDialog(story: widget.story, emoji: emoji ?? reactionEmoji.first),
    );
  }

  /// Opens the reaction dialog for [comment]. Null for a comment with no block: a reaction has no item to point at yet.
  ValueChanged<String?>? _reactToComment(Comment comment) {
    if (comment.pending || comment.itemId.isEmpty) {
      return null;
    }
    return (emoji) async {
      final sent = await showThemedDialog<bool>(
        context: context,
        builder: (_) => ReactionDialog.comment(comment: comment, emoji: emoji ?? reactionEmoji.first),
      );
      if (sent == true && mounted) {
        await _loadComments();
      }
    };
  }

  @override
  Widget build(BuildContext context) {
    final story = widget.story;
    final canComment = story.itemId.isNotEmpty;
    final loadError = _loadError;
    final modern = SailTheme.of(context).style == SailThemeStyle.bitwindowV2;

    final storyChildren = [
      SailSelectableText(story.headline, style: _text(context, size: modern ? 22 : 18, bold: true)),
      _meta(context, size: modern ? 13 : 12),
      ?_link(context, modern: modern),
      if (story.content.isNotEmpty && story.content.trim() != story.url.trim())
        SailSelectableText(story.content, style: modern ? _text(context, size: 15) : null),
      if (canComment) _reactions(modern: modern),
      const SailSeparator(),
      Row(
        children: [
          Expanded(
            child: modern
                ? SailText.primary15('Comments (${_comments.length})', bold: true)
                : SailText.primary13('Comments (${_comments.length})', bold: true),
          ),
          SailText.secondary12('sorted by fee'),
        ],
      ),
      if (!canComment) SailText.secondary13('Comments open when the story is in a block.'),
      if (loadError != null) SailInlineError(loadError),
      if (modern)
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, entry) in _comments.indexed)
              _ModernCommentRow(
                comment: entry.comment,
                depth: entry.depth,
                divided: i > 0,
                onReply: _replyAction(entry.comment),
                onReact: _reactToComment(entry.comment),
              ),
          ],
        )
      else
        for (final entry in _comments)
          _CommentRow(
            comment: entry.comment,
            depth: entry.depth,
            onReply: _replyAction(entry.comment),
            onReact: _reactToComment(entry.comment),
          ),
    ];

    if (modern) {
      final theme = SailTheme.of(context);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Toolbar(children: [_BackButton(onBack: widget.onBack)]),
          Expanded(
            child: SailCard(
              padding: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 28),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: SailStyleValues.padding16,
                        children: storyChildren,
                      ),
                    ),
                  ),
                  if (canComment)
                    DecoratedBox(
                      key: const Key('coin_news_composer'),
                      decoration: BoxDecoration(
                        color: theme.colors.backgroundSecondary,
                        border: Border(top: BorderSide(color: theme.colors.border)),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: SailStyleValues.padding16),
                        child: _composer(story, modern: true),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Toolbar(children: [_BackButton(onBack: widget.onBack)]),
        Expanded(child: _Paper(children: storyChildren)),
        if (canComment)
          Padding(
            padding: const EdgeInsets.only(top: SailStyleValues.padding08),
            child: _composer(story, modern: false),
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

  Widget _meta(BuildContext context, {required double size}) {
    final story = widget.story;
    return Text.rich(
      TextSpan(
        style: _text(context, size: size, color: SailTheme.of(context).colors.textSecondary),
        children: [
          TextSpan(
            text:
                '${formatSatoshis(story.feeSats.toInt())} · '
                '${storyMeta(story, topicName: widget.topicName, date: storyTime(story, _time))}',
          ),
          if (story.txid.length > 8) ...[
            const TextSpan(text: ' · txid '),
            WidgetSpan(
              child: _Link(
                text: '${story.txid.substring(0, 4)}…${story.txid.substring(story.txid.length - 4)}',
                size: size,
                onTap: () => openUrl(Uri.parse(mempoolTxUrl(story.txid, GetIt.I.get<BitcoinConfProvider>().network))),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget? _link(BuildContext context, {required bool modern}) {
    final story = widget.story;
    final link = webLink(story.url);
    final colors = SailTheme.of(context).colors;
    if (link == null) {
      if (story.url.isEmpty) {
        return null;
      }
      return SailSelectableText(story.url, style: _text(context, color: colors.textSecondary));
    }
    final text = _Link(text: link.toString(), size: modern ? 14 : 13, onTap: () => openStoryLink(context, link));
    if (!modern) {
      return text;
    }
    return Row(
      spacing: 6,
      children: [
        SailSVG.icon(SailSVGAsset.externalLink, width: 14, height: 14, color: colors.linkButtonText),
        Flexible(child: text),
      ],
    );
  }

  Widget _reactions({required bool modern}) {
    final variant = modern ? ButtonVariant.outline : ButtonVariant.secondary;
    return Wrap(
      spacing: modern ? 8 : 6,
      runSpacing: modern ? 8 : 6,
      children: [
        for (final r in widget.story.reactions)
          SailButton(
            label: '${r.emoji} ${formatSatoshis(r.feeSats.toInt())}',
            variant: variant,
            skipLoading: true,
            onPressed: () => _react(r.emoji),
          ),
        if (modern)
          SailButton(
            label: 'Add a reaction',
            icon: SailSVGAsset.plus,
            variant: variant,
            skipLoading: true,
            onPressed: _react,
          )
        else
          SailButton(label: '+', variant: variant, skipLoading: true, onPressed: _react),
      ],
    );
  }

  Widget _composer(CoinNews story, {required bool modern}) {
    final refusal = _body.text.trim().isEmpty ? null : _refusal;
    final postError = _postError;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: modern ? 10 : 6,
      children: [
        if (_replyTo case final parent?)
          Row(
            spacing: 8,
            children: [
              Flexible(child: SailText.primary13('Reply to the comment of ${formatSatoshis(parent.feeSats.toInt())}')),
              _Link(text: 'Cancel', onTap: () async => setState(() => _replyTo = null)),
            ],
          ),
        SailTextField(controller: _body, hintText: 'Comment', minLines: 3, maxLines: 3),
        Row(
          spacing: modern ? 10 : 6,
          children: [
            if (modern) SailText.primary13('Fee', bold: true) else SailText.primary13('Fee:'),
            SizedBox(
              width: modern ? 160 : 120,
              child: SailTextField(
                controller: _fee,
                hintText: '',
                textFieldType: TextFieldType.number,
                suffix: modern ? activeTicker.subunit : null,
              ),
            ),
            if (!modern) SailText.primary13(activeTicker.subunit),
            const Spacer(),
            if (modern)
              SailText.secondary12('$_length / ${story.maxCommentChars}', bold: _length > story.maxCommentChars)
            else
              SailText.primary13('$_length / ${story.maxCommentChars}', bold: _length > story.maxCommentChars),
            SailButton(
              label: 'Comment',
              loading: _posting,
              disabled: _body.text.trim().isEmpty || refusal != null,
              onPressed: _post,
            ),
          ],
        ),
        if (refusal != null) SailInlineError(refusal),
        if (postError != null) SailInlineError(postError),
      ],
    );
  }
}

/// One comment in the modern look: the fee and date on one line, the text under it.
class _ModernCommentRow extends StatelessWidget {
  final Comment comment;
  final int depth;
  final bool divided;
  final VoidCallback? onReply;
  final ValueChanged<String?>? onReact;

  const _ModernCommentRow({
    required this.comment,
    required this.depth,
    required this.divided,
    required this.onReply,
    required this.onReact,
  });

  @override
  Widget build(BuildContext context) {
    final colors = SailTheme.of(context).colors;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: divided ? Border(top: BorderSide(color: colors.divider)) : null,
      ),
      child: Padding(
        padding: EdgeInsets.only(
          left: _replyIndent(depth),
          top: SailStyleValues.padding12,
          bottom: SailStyleValues.padding12,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 4,
          children: [
            Row(
              spacing: 6,
              children: [
                Text.rich(
                  TextSpan(
                    style: _text(context, size: 12, color: colors.textSecondary),
                    children: [
                      TextSpan(
                        text: formatSatoshis(comment.feeSats.toInt()),
                        style: _text(context, size: 12, bold: true),
                      ),
                      TextSpan(text: ' · ${comment.pending ? 'Pending' : _time(comment.createTime.toDateTime())}'),
                    ],
                  ),
                ),
                ..._commentActions(onReply, onReact, size: 12),
              ],
            ),
            ..._commentText(context, comment, size: 14, modern: true),
            ?_commentReactions(comment, onReact, modern: true),
          ],
        ),
      ),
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
      padding: EdgeInsets.only(left: _replyIndent(depth)),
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
                    SailText.secondary12(comment.pending ? 'Pending' : _time(comment.createTime.toDateTime())),
                    ..._commentActions(onReply, onReact, size: 12),
                  ],
                ),
                ..._commentText(context, comment, size: 13, modern: false),
                ?_commentReactions(comment, onReact, modern: false),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

double _replyIndent(int depth) => 24.0 * depth.clamp(0, _maxReplyIndent);

/// The Reply and React links of a comment, each when the comment takes it.
List<Widget> _commentActions(VoidCallback? onReply, ValueChanged<String?>? onReact, {required double size}) => [
  if (onReply != null) _Link(text: 'Reply', size: size, onTap: () async => onReply()),
  if (onReact != null) _Link(text: 'React', size: size, onTap: () async => onReact(null)),
];

/// The total of each emoji on [comment]. A tap adds to that emoji.
Widget? _commentReactions(Comment comment, ValueChanged<String?>? onReact, {required bool modern}) {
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
            variant: modern ? ButtonVariant.outline : ButtonVariant.secondary,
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
List<Widget> _commentText(BuildContext context, Comment comment, {required double size, required bool modern}) {
  final colors = SailTheme.of(context).colors;
  final link = webLink(comment.url);
  return [
    if (comment.replyQuote.isNotEmpty)
      SailSelectableText(
        '> ${comment.replyQuote}',
        style: _text(context, size: size, color: colors.textSecondary),
      ),
    if (comment.body.isNotEmpty) SailSelectableText(comment.body, style: modern ? _text(context, size: size) : null),
    if (link != null)
      _Link(text: link.toString(), size: size, onTap: () => openStoryLink(context, link))
    else if (comment.url.isNotEmpty)
      SailSelectableText(
        comment.url,
        style: _text(context, size: size, color: colors.textSecondary),
      ),
  ];
}

/// Adds the fee of a new reaction to the total of one emoji on a story or a comment. It pops true after a send.
class ReactionDialog extends StatefulWidget {
  final String itemId;
  final List<Reaction> reactions;

  /// What the reaction is on, as the notification names it.
  final String subject;
  final String emoji;

  ReactionDialog({super.key, required CoinNews story, required this.emoji})
    : itemId = story.itemId,
      reactions = story.reactions,
      subject = '"${story.headline}"';

  ReactionDialog.comment({super.key, required Comment comment, required this.emoji})
    : itemId = comment.itemId,
      reactions = comment.reactions,
      subject = 'the comment of ${formatSatoshis(comment.feeSats.toInt())}';

  @override
  State<ReactionDialog> createState() => _ReactionDialogState();
}

class _ReactionDialogState extends State<ReactionDialog> {
  MiscAPI get _api => GetIt.I.get<BitwindowRPC>().misc;

  late String _emoji = widget.emoji;
  final _fee = TextEditingController();
  String? _error;
  String? _estimateError;

  @override
  void initState() {
    super.initState();
    _fee.addListener(() => setState(() {}));
    unawaited(_estimate());
  }

  @override
  void dispose() {
    _fee.dispose();
    super.dispose();
  }

  Future<void> _estimate() async {
    try {
      final estimate = await _api.estimateNewsFee(NewsAction.NEWS_ACTION_REACTION, emoji: _emoji);
      if (mounted && _fee.text.isEmpty) {
        _fee.text = '${estimate.feeSats}';
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = _estimateError = errorText(e));
      }
    }
  }

  int get _total => widget.reactions.firstWhereOrNull((r) => r.emoji == _emoji)?.feeSats.toInt() ?? 0;

  Future<void> _send() async {
    final fee = int.tryParse(_fee.text.trim());
    if (fee == null || fee <= 0) {
      final estimateFailed = _fee.text.trim().isEmpty ? _estimateError : null;
      setState(() => _error = estimateFailed ?? 'The fee must be more than zero.');
      return;
    }
    try {
      final emoji = _emoji;
      await sendNews(
        () => _api.reactNews(widget.itemId, emoji, feeSats: fee),
        shown: () => mounted,
        done: 'Reaction sent',
        detail: '$emoji ${formatSatoshis(fee)} on ${widget.subject}',
      );
      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = errorText(e));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final fee = int.tryParse(_fee.text.trim()) ?? 0;
    final error = _error;
    return SailDialogFrame(
      child: SailCard(
        title: 'Add a reaction',
        width: 360,
        withCloseButton: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            Table(
              columnWidths: const {0: IntrinsicColumnWidth()},
              defaultVerticalAlignment: TableCellVerticalAlignment.middle,
              children: [
                _dialogRow(
                  SailText.primary13('Reaction:'),
                  Row(
                    spacing: 4,
                    children: [
                      for (final emoji in reactionEmoji)
                        SailButton(
                          label: emoji,
                          variant: emoji == _emoji ? ButtonVariant.primary : ButtonVariant.secondary,
                          skipLoading: true,
                          onPressed: () async => setState(() => _emoji = emoji),
                        ),
                    ],
                  ),
                ),
                _dialogRow(
                  SailText.primary13('Fee:'),
                  Row(
                    spacing: 4,
                    children: [
                      SizedBox(
                        width: 120,
                        child: SailTextField(controller: _fee, hintText: '', textFieldType: TextFieldType.number),
                      ),
                      SailText.primary13(activeTicker.subunit),
                    ],
                  ),
                ),
                _dialogRow(
                  const SizedBox.shrink(),
                  SailText.primary13(
                    '$_emoji ${formatSatoshis(_total)} → ${formatSatoshis(_total + fee)}',
                    bold: true,
                  ),
                  bottom: 0,
                ),
              ],
            ),
            if (error != null) SailInlineError(error),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              spacing: 6,
              children: [
                SailButton(label: 'Send', onPressed: _send),
                SailButton(
                  label: 'Cancel',
                  variant: ButtonVariant.secondary,
                  skipLoading: true,
                  onPressed: () async => Navigator.of(context).pop(),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

TableRow _dialogRow(Widget label, Widget value, {double bottom = 12}) => TableRow(
  children: [
    Padding(
      padding: EdgeInsets.only(right: 8, bottom: bottom),
      child: label,
    ),
    Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: value,
    ),
  ],
);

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
  final open = await showThemedDialog<bool>(
    context: context,
    builder: (_) => LinkWarningDialog(link: link),
  );
  if (open == true) {
    await openUrl(link);
  }
}

/// Asks before a story link opens, and shows the full address.
class LinkWarningDialog extends StatefulWidget {
  final Uri link;

  const LinkWarningDialog({super.key, required this.link});

  @override
  State<LinkWarningDialog> createState() => _LinkWarningDialogState();
}

class _LinkWarningDialogState extends State<LinkWarningDialog> {
  bool _off = false;

  Future<void> _close(bool open) async {
    if (open && _off) {
      await GetIt.I.get<ClientSettings>().setValue(LinkWarningOffSetting(newValue: true));
    }
    if (mounted) {
      Navigator.of(context).pop(open);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    return SailDialogFrame(
      child: SailCard(
        title: 'Open link?',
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
                      SailText.primary13('You clicked a link from a random crypto user.', bold: true),
                      SailText.primary13('Read the address. Open it only if you trust it.'),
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
              label: 'Do not warn me again',
              onChanged: (value) => setState(() => _off = value),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              spacing: 6,
              children: [
                SailButton(
                  label: 'Open link',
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
    if (SailTheme.of(context).style == SailThemeStyle.bitwindowV2) {
      return SailButton(
        label: 'Back',
        icon: SailSVGAsset.chevronLeft,
        variant: ButtonVariant.ghost,
        skipLoading: true,
        onPressed: () async => onBack(),
      );
    }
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
