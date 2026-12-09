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

const _paper = Color(0xffffffff);
const _ink = Color(0xff000000);
const _linkBlue = Color(0xff0000ee);
const _readGrey = Color(0xff808080);
const _metaGrey = Color(0xff404040);

TextStyle _text({double size = 14, bool bold = false, Color color = _ink, bool underline = false}) => TextStyle(
  fontFamily: SailFonts.mono,
  fontSize: size,
  height: 1.45,
  fontWeight: bold ? FontWeight.bold : FontWeight.normal,
  color: color,
  decoration: underline ? TextDecoration.underline : null,
  decorationColor: color,
);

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

/// Gives [child] the Windows 95 look, whatever the theme of the app.
class Win95 extends StatelessWidget {
  final Widget child;

  const Win95({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    return SailTheme(
      data: SailThemeData.lightTheme(theme.colors.primary, theme.dense, theme.font, SailThemeStyle.win95),
      child: child,
    );
  }
}

/// The key of [news] in the window arguments and the read list: its outpoint, which its block does not change.
String storyKey(CoinNews news) => news.txid.isNotEmpty ? '${news.txid}:${news.vout}' : news.itemId;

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
    return Win95(
      child: Builder(
        builder: (context) => ColoredBox(
          color: SailTheme.of(context).colors.background,
          child: Padding(
            padding: const EdgeInsets.all(4),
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
                    child: Text(
                      topic == null ? 'Coin News' : topicLabel(topic, topics),
                      style: _text(size: 18, bold: true),
                    ),
                  ),
                  Text('sorted by fee', style: _text(size: 12, color: _readGrey)),
                ],
              ),
              const SizedBox(height: 1, child: ColoredBox(color: _ink)),
              if (error != null) Text(error, style: _text(size: 12)),
              if (stories.isEmpty && error == null) Text(emptyText, style: _text(size: 13)),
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
    final domain = webLink(story.url)?.host;
    final color = read ? _readGrey : _linkBlue;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 150,
          child: Text(formatSatoshis(story.feeSats.toInt()), style: _text(), textAlign: TextAlign.right),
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
                          child: Text(story.headline, style: _text(color: color, underline: true)),
                        ),
                      ),
                    ),
                    if (domain != null)
                      TextSpan(
                        text: '  ($domain)',
                        style: _text(color: _readGrey),
                      ),
                  ],
                ),
              ),
              Text(storyTime(story, _time), style: _text(size: 12, color: _metaGrey)),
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
          child: _Paper(children: [Text('This story is not in the news list.', style: _text())]),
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

  List<Comment> _comments = const [];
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
      comments = response.comments.sorted((a, b) => b.feeSats.compareTo(a.feeSats));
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
        () => _api.commentNews(widget.story.itemId, body, feeSats: fee),
        shown: () => mounted,
        done: 'Comment posted',
        detail: body,
      );
      if (!mounted) {
        return;
      }
      _body.clear();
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

  Future<void> _react([String? emoji]) async {
    await showThemedDialog(
      context: context,
      builder: (_) => Win95(
        child: ReactionDialog(story: widget.story, emoji: emoji ?? reactionEmoji.first),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final story = widget.story;
    final link = webLink(story.url);
    final canComment = story.itemId.isNotEmpty;
    final refusal = _body.text.trim().isEmpty ? null : _refusal;
    final postError = _postError;
    final loadError = _loadError;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Toolbar(children: [_BackButton(onBack: widget.onBack)]),
        Expanded(
          child: _Paper(
            children: [
              SailSelectableText(story.headline, style: _text(size: 20, bold: true)),
              Text.rich(
                TextSpan(
                  style: _text(size: 12, color: _metaGrey),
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
                          size: 12,
                          onTap: () =>
                              openUrl(Uri.parse(mempoolTxUrl(story.txid, GetIt.I.get<BitcoinConfProvider>().network))),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (link != null)
                _Link(text: link.toString(), onTap: () => openStoryLink(context, link))
              else if (story.url.isNotEmpty)
                SailSelectableText(story.url, style: _text(color: _metaGrey)),
              if (story.content.isNotEmpty) SailSelectableText(story.content, style: _text()),
              if (canComment)
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final r in story.reactions)
                      SailButton(
                        label: '${r.emoji} ${formatSatoshis(r.feeSats.toInt())}',
                        variant: ButtonVariant.secondary,
                        skipLoading: true,
                        onPressed: () => _react(r.emoji),
                      ),
                    SailButton(label: '+', variant: ButtonVariant.secondary, skipLoading: true, onPressed: _react),
                  ],
                ),
              const SizedBox(height: 1, child: ColoredBox(color: _ink)),
              Row(
                children: [
                  Expanded(child: Text('Comments (${_comments.length})', style: _text(bold: true))),
                  Text('sorted by fee', style: _text(size: 12, color: _readGrey)),
                ],
              ),
              if (!canComment) Text('Comments open when the story is in a block.', style: _text(size: 13)),
              if (loadError != null) Text(loadError, style: _text(size: 12)),
              for (final comment in _comments) _CommentRow(comment: comment),
            ],
          ),
        ),
        if (canComment)
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 6, 2, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 6,
              children: [
                SailTextField(controller: _body, hintText: 'Comment', minLines: 3, maxLines: 3),
                Row(
                  spacing: 6,
                  children: [
                    SailText.primary13('Fee:'),
                    SizedBox(
                      width: 120,
                      child: SailTextField(controller: _fee, hintText: '', textFieldType: TextFieldType.number),
                    ),
                    SailText.primary13(activeTicker.subunit),
                    const Spacer(),
                    SailText.primary13('$_length / ${story.maxCommentChars}', bold: _length > story.maxCommentChars),
                    SailButton(
                      label: 'Comment',
                      loading: _posting,
                      disabled: _body.text.trim().isEmpty || refusal != null,
                      onPressed: _post,
                    ),
                  ],
                ),
                if (refusal != null) SailText.primary13(refusal, bold: true),
                if (postError != null) SailText.primary13(postError, bold: true),
              ],
            ),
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
}

class _CommentRow extends StatelessWidget {
  final Comment comment;

  const _CommentRow({required this.comment});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 150,
          child: Text(formatSatoshis(comment.feeSats.toInt()), style: _text(), textAlign: TextAlign.right),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                comment.pending ? 'Pending' : _time(comment.createTime.toDateTime()),
                style: _text(size: 12, color: _metaGrey),
              ),
              SailSelectableText(comment.body, style: _text()),
            ],
          ),
        ),
      ],
    );
  }
}

/// Adds the fee of a new reaction to the total of one emoji on [story].
class ReactionDialog extends StatefulWidget {
  final CoinNews story;
  final String emoji;

  const ReactionDialog({super.key, required this.story, required this.emoji});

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

  int get _total => widget.story.reactions.firstWhereOrNull((r) => r.emoji == _emoji)?.feeSats.toInt() ?? 0;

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
        () => _api.reactNews(widget.story.itemId, emoji, feeSats: fee),
        shown: () => mounted,
        done: 'Reaction sent',
        detail: '$emoji ${formatSatoshis(fee)} on "${widget.story.headline}"',
      );
      if (mounted) {
        Navigator.of(context).pop();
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
            Row(
              spacing: 4,
              children: [
                SizedBox(width: 72, child: SailText.primary13('Reaction:')),
                for (final emoji in reactionEmoji)
                  SailButton(
                    label: emoji,
                    variant: emoji == _emoji ? ButtonVariant.primary : ButtonVariant.secondary,
                    skipLoading: true,
                    onPressed: () async => setState(() => _emoji = emoji),
                  ),
              ],
            ),
            Row(
              spacing: 4,
              children: [
                SizedBox(width: 72, child: SailText.primary13('Fee:')),
                SizedBox(
                  width: 120,
                  child: SailTextField(controller: _fee, hintText: '', textFieldType: TextFieldType.number),
                ),
                SailText.primary13(activeTicker.subunit),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(left: 76),
              child: Text(
                '$_emoji ${formatSatoshis(_total)} → ${formatSatoshis(_total + fee)}',
                style: _text(bold: true),
              ),
            ),
            if (error != null) SailText.primary13(error, bold: true),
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
    builder: (_) => Win95(child: LinkWarningDialog(link: link)),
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
                SailSVG.fromAsset(SailSVGAsset.triangleAlert, width: 32, color: _ink),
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
            _Sunken(child: SailSelectableText(widget.link.toString(), style: _text(size: 13))),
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
      padding: const EdgeInsets.fromLTRB(2, 2, 2, 6),
      child: Row(spacing: 6, children: children),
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

/// The white page of the window, in a sunken frame.
class _Paper extends StatelessWidget {
  final List<Widget> children;

  const _Paper({required this.children});

  @override
  Widget build(BuildContext context) {
    return _Sunken(
      padding: EdgeInsets.zero,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 12, children: children),
      ),
    );
  }
}

class _Sunken extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;

  const _Sunken({required this.child, this.padding = const EdgeInsets.symmetric(horizontal: 6, vertical: 4)});

  @override
  Widget build(BuildContext context) {
    final bevel = SailTheme.of(context).chrome.bevel;
    return DecoratedBox(
      decoration: BoxDecoration(color: _paper, border: bevel?.sunken),
      child: Padding(padding: padding, child: child),
    );
  }
}

class _StatusBar extends StatelessWidget {
  final List<String> cells;

  const _StatusBar({required this.cells});

  @override
  Widget build(BuildContext context) {
    final bevel = SailTheme.of(context).chrome.bevel;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        spacing: 2,
        children: [
          for (final (i, cell) in cells.indexed)
            _grow(
              i == cells.length - 1,
              DecoratedBox(
                decoration: BoxDecoration(border: bevel?.sunken),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                  child: SailText.primary12(cell),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _grow(bool last, Widget child) => last ? Expanded(child: child) : child;
}

class _Link extends StatelessWidget {
  final String text;
  final double size;
  final Future<void> Function() onTap;

  const _Link({required this.text, required this.onTap, this.size = 14});

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: () => unawaited(onTap()),
        child: Text(
          text,
          style: _text(size: size, color: _linkBlue, underline: true),
        ),
      ),
    );
  }
}
