import 'dart:async';

import 'package:bitwindow/providers/news_provider.dart';
import 'package:bitwindow/utils/explorer_url.dart';
import 'package:bitwindow/utils/web_link.dart';
import 'package:bitwindow/widgets/coinnews.dart';
import 'package:bitwindow/widgets/coinnews_window.dart';
import 'package:bitwindow/widgets/modern_news_fee.dart';
import 'package:bitwindow/widgets/news_story_model.dart';
import 'package:bitwindow/widgets/v2_details.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// Opens [story] with its comments.
Future<void> showStoryPanel(BuildContext context, CoinNews story) =>
    showStoryPanelOf(context, storyKey(story), read: ReadStories());

/// Opens the story of [key] and adds it to [read].
Future<void> showStoryPanelOf(BuildContext context, String key, {required ReadStories read}) async {
  unawaited(read.add(key));
  await ModernColumns.show(
    context,
    id: 'story_$key',
    phonePage: true,
    (context, close) => ModernPanelStack(
      home: (_) => StoryPanel(storyKey: key, close: close),
    ),
  );
}

/// One story from the news list, by its [storyKey].
class StoryPanel extends StatelessWidget {
  final String storyKey;
  final Future<void> Function() close;

  const StoryPanel({super.key, required this.storyKey, required this.close});

  @override
  Widget build(BuildContext context) {
    final news = GetIt.I.get<NewsProvider>();
    return ListenableBuilder(
      listenable: news,
      builder: (context, _) => switch (findStory(news.news, storyKey)) {
        final story? => _Story(story: story, topic: news.topicLabelOf(story.topic), close: close),
        null => ModernPanel(
          title: 'Story',
          close: close,
          children: [ModernEmpty(news.loading ? 'Loading…' : 'This story is not in the news list.')],
        ),
      },
    );
  }
}

class _Story extends StatefulWidget {
  final CoinNews story;
  final String? topic;
  final Future<void> Function() close;

  const _Story({required this.story, required this.topic, required this.close});

  @override
  State<_Story> createState() => _StoryState();
}

class _StoryState extends State<_Story> {
  late final _model = StoryViewModel(widget.story)..addListener(_changed);
  final _focus = FocusNode();

  @override
  void didUpdateWidget(_Story old) {
    super.didUpdateWidget(old);
    _model.story = widget.story;
  }

  @override
  void dispose() {
    _model.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  void _react(ReactionTarget target, [String? emoji]) => ModernPanelStack.of(context).push(
    (_) => _ReactPanel(
      target: target,
      emoji: emoji ?? reactionEmoji.first,
      close: widget.close,
      onSent: _model.load,
    ),
  );

  void _reply(Comment comment) {
    _model.setReplyTo(comment);
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final story = widget.story;
    final colors = SailTheme.of(context).colors;
    final link = webLink(story.url);
    final error = _model.refusal ?? _model.postError;
    return ModernPanel(
      title: 'Story',
      close: widget.close,
      locked: _model.isBusy,
      footer: !_model.canComment && link == null
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (error != null) ModernFormError(error),
                if (_model.canComment)
                  ModernButton('Comment', loading: _model.isBusy, onPressed: _model.canPost ? _model.post : null),
                if (_model.canComment && link != null) const SizedBox(height: 12),
                if (link != null)
                  ModernButton('Open Link', secondary: true, onPressed: () => openStoryLink(context, link)),
              ],
            ),
      children: [
        ModernText(story.headline, size: 22, maxLines: 8),
        const SizedBox(height: 4),
        ModernText(
          storyMeta(story, topicName: widget.topic, date: storyTime(story, formatTime)),
          size: 14,
          maxLines: 3,
          color: colors.textSecondary,
        ),
        const SizedBox(height: 8),
        if (story.content.isNotEmpty && story.content.trim() != story.url.trim())
          ModernText(story.content, maxLines: 1000),
        if (story.url.isNotEmpty) ModernText(story.url, size: 14, maxLines: 8, color: colors.textSecondary),
        ModernSumRow('Fee', formatSatoshis(story.feeSats.toInt())),
        if (story.txid.isNotEmpty)
          ModernSumRow(
            'Transaction',
            shortId(story.txid),
            chevron: false,
            onTap: () => openUrl(Uri.parse(mempoolTxUrl(story.txid, GetIt.I.get<BitcoinConfProvider>().network))),
          ),
        if (_model.canComment) ...[
          const SizedBox(height: 4),
          _Reactions(
            reactions: story.reactions,
            onReact: (emoji) => _react(storyTarget(story), emoji),
            withAdd: true,
          ),
        ],
        ModernGroupTitle('Comments (${_model.comments.length})'),
        if (!_model.canComment) const ModernEmpty('Comments open when the story is in a block.'),
        if (_model.loadError case final error?) ModernCardError(error),
        for (final (:comment, :depth) in _model.comments)
          _CommentRow(
            comment: comment,
            depth: depth,
            onReply: _model.canAnswer(comment) ? () => _reply(comment) : null,
            onReact: _model.canAnswer(comment) ? (emoji) => _react(commentTarget(comment), emoji) : null,
          ),
        if (_model.canComment) ...[
          const SizedBox(height: 8),
          if (_model.replyTo case final parent?)
            Row(
              children: [
                Expanded(
                  child: ModernText('Reply to the comment of ${formatSatoshis(parent.feeSats.toInt())}', size: 14),
                ),
                ModernLink('Cancel', onTap: () async => _model.setReplyTo(null)),
              ],
            ),
          ModernField(
            key: const ValueKey('story_comment'),
            controller: _model.body,
            focusNode: _focus,
            hint: 'Comment',
            lines: 2,
            detail: _model.length == 0 ? null : '${_model.length} / ${story.maxCommentChars}',
          ),
          NewsFeeRow(
            controller: _model.fee,
            unit: activeTicker.subunit,
            inputFormatters: [ThousandSpacerInputFormatter()],
          ),
        ],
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
    final grey = SailTheme.of(context).colors.textSecondary;
    final link = webLink(comment.url);
    final (fee, unit) = splitAmountUnit(formatSatoshis(comment.feeSats.toInt()));
    return Padding(
      padding: EdgeInsets.only(left: replyIndent(depth), top: 9, bottom: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          ModernIconCircle(icon: SailSVGAsset.messageCircle, accent: comment.pending),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (comment.replyQuote.isNotEmpty)
                  ModernText('> ${comment.replyQuote}', size: 14, maxLines: 6, color: grey),
                if (comment.body.isNotEmpty) ModernText(comment.body, maxLines: 1000),
                if (link != null)
                  ModernLink(link.toString(), onTap: () => openStoryLink(context, link))
                else if (comment.url.isNotEmpty)
                  ModernText(comment.url, size: 14, maxLines: 4, color: grey),
                Row(
                  children: [
                    Flexible(
                      child: ModernText(
                        comment.pending ? 'Pending' : formatTime(comment.createTime.toDateTime()),
                        size: 14,
                        color: grey,
                      ),
                    ),
                    if (onReply case final reply?) _Answer('Reply', onTap: reply),
                    if (onReact case final react?) _Answer('React', onTap: () => react(null)),
                  ],
                ),
                if (comment.reactions.isNotEmpty) _Reactions(reactions: comment.reactions, onReact: onReact),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              ModernText(fee),
              ModernText(unit ?? '', size: 14, color: grey),
            ],
          ),
        ],
      ),
    );
  }
}

/// " · Reply" on the second line of a comment.
class _Answer extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const _Answer(this.label, {required this.onTap});

  @override
  Widget build(BuildContext context) {
    final grey = SailTheme.of(context).colors.textSecondary;
    return SelectionContainer.disabled(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ModernText(' · ', size: 14, color: grey),
          Semantics(
            button: true,
            child: SailTappable(
              onTap: () async => onTap(),
              borderRadius: BorderRadius.circular(6),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: ModernText(label, size: 14, color: grey),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The total of each emoji. A tap adds to that emoji.
class _Reactions extends StatelessWidget {
  final List<Reaction> reactions;
  final ValueChanged<String?>? onReact;

  /// Adds a pill for a new emoji.
  final bool withAdd;

  const _Reactions({required this.reactions, required this.onReact, this.withAdd = false});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final reaction in reactions)
          _Pill(
            '${reaction.emoji} ${formatSatoshis(reaction.feeSats.toInt())}',
            onTap: onReact == null ? null : () => onReact!(reaction.emoji),
          ),
        if (withAdd) _Pill('Add a Reaction', onTap: onReact == null ? null : () => onReact!(null)),
      ],
    ),
  );
}

class _Pill extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;

  const _Pill(this.label, {required this.onTap});

  @override
  Widget build(BuildContext context) => SelectionContainer.disabled(
    child: SailTappable(
      onTap: onTap == null ? null : () async => onTap!(),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: SailTheme.of(context).colors.background,
          borderRadius: BorderRadius.circular(16),
        ),
        child: ModernText(label, size: 14),
      ),
    ),
  );
}

/// Adds the fee of a new reaction to the total of one emoji.
class _ReactPanel extends StatelessWidget {
  final ReactionTarget target;
  final String emoji;
  final Future<void> Function() close;
  final Future<void> Function() onSent;

  const _ReactPanel({required this.target, required this.emoji, required this.close, required this.onSent});

  Future<void> _send(BuildContext context, ReactionViewModel model) async {
    if (await model.send() && context.mounted) {
      await ModernPanelStack.of(context).pop();
      await onSent();
    }
  }

  @override
  Widget build(BuildContext context) => ViewModelBuilder<ReactionViewModel>.reactive(
    viewModelBuilder: () => ReactionViewModel(target, emoji: emoji),
    builder: (context, model, _) => ModernPanel(
      title: 'React',
      close: close,
      locked: model.isBusy,
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (model.sendError case final error?) ModernFormError(error),
          ModernButton('Send', loading: model.isBusy, onPressed: () => _send(context, model)),
        ],
      ),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: ModernPillTabs(
            labels: reactionEmoji,
            selected: reactionEmoji.indexOf(model.emoji),
            onChanged: (i) => model.setEmoji(reactionEmoji[i]),
          ),
        ),
        const SizedBox(height: 8),
        NewsFeeRow(
          controller: model.fee,
          unit: activeTicker.subunit,
          inputFormatters: [ThousandSpacerInputFormatter()],
        ),
        ModernSumRow('Total', model.totals),
      ],
    ),
  );
}
