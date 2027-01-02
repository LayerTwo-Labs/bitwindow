import 'dart:async';

import 'package:bitwindow/providers/news_provider.dart';
import 'package:bitwindow/utils/explorer_url.dart';
import 'package:bitwindow/utils/web_link.dart';
import 'package:bitwindow/widgets/coinnews.dart';
import 'package:bitwindow/widgets/coinnews_window.dart';
import 'package:bitwindow/widgets/modern_news_fee.dart';
import 'package:bitwindow/widgets/news_story_model.dart';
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
    if (widget.story.feeSats != old.story.feeSats) {
      _model.fee.text = formatWithThousandSpacers(widget.story.feeSats);
    }
  }

  @override
  void dispose() {
    _model.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  void _react(ReactionTarget target, [String? emoji]) {
    Widget panel(Future<void> Function() close, Future<void> Function() back) => _ReactPanel(
      target: target,
      emoji: emoji ?? reactionEmoji.first,
      close: close,
      back: back,
      onSent: _model.load,
    );
    if (SailStyleValues.phoneLayout(context)) {
      unawaited(showSailSidePanel(context, (context, close) => panel(close, close)));
      return;
    }
    final stack = ModernPanelStack.of(context);
    stack.push((_) => panel(widget.close, stack.pop));
  }

  void _reply(Comment comment) {
    _model.setReplyTo(comment);
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final story = widget.story;
    final colors = SailTheme.of(context).colors;
    final link = webLink(story.url);
    final topic = widget.topic ?? story.topic;
    final (:headline, :body) = splitHeadline(storyText(story));
    final meta = ModernText(
      storyMeta(story, topicName: null, date: storyTime(story, formatTime)),
      size: 13,
      color: colors.textSecondary,
    );
    return ModernPanel(
      title: 'Story',
      close: widget.close,
      locked: _model.isBusy,
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: _ActionPill(
              reactions: story.reactions,
              comments: _model.comments.length,
              onReact: _model.canComment ? () => _react(storyTarget(story)) : null,
              onOpen: link == null ? null : () => openStoryLink(context, link),
            ),
          ),
          if (_model.canComment) ...[
            const SizedBox(height: 16),
            _Composer(model: _model, focus: _focus),
          ],
        ],
      ),
      children: [
        const SizedBox(height: 12),
        _ArticleText(headline, size: 26, height: 1.2, bold: true),
        const SizedBox(height: 16),
        Row(
          spacing: 10,
          children: [
            _SeedAvatar(seed: story.topic, letter: topic.isEmpty ? '' : topic.characters.first.toUpperCase()),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ModernText(topic, size: 14, bold: true),
                  if (story.txid.isEmpty)
                    meta
                  else
                    SelectionContainer.disabled(
                      child: SailTappable(
                        key: const ValueKey('story_transaction'),
                        onTap: () async =>
                            openUrl(Uri.parse(mempoolTxUrl(story.txid, GetIt.I.get<BitcoinConfProvider>().network))),
                        child: meta,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Container(height: 1, color: colors.border),
        if (body.isNotEmpty) ...[
          const SizedBox(height: 16),
          _ArticleText(body, size: 17, height: 1.5),
        ],
        const SizedBox(height: 24),
        _Band(
          child: Padding(
            padding: const EdgeInsets.only(top: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 20,
              children: [
                ModernText('Comments (${_model.comments.length})', size: 22, bold: true),
                if (!_model.canComment) const ModernEmpty('Comments open when the story is in a block.'),
                if (_model.loadError case final error?) ModernCardError(error),
                for (final (:comment, :depth) in _model.comments)
                  _CommentRow(
                    comment: comment,
                    depth: depth,
                    onReply: _model.canAnswer(comment) ? () => _reply(comment) : null,
                    onReact: _model.canAnswer(comment) ? (emoji) => _react(commentTarget(comment), emoji) : null,
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Text of the story that the user can select, in the interface font.
class _ArticleText extends StatelessWidget {
  final String text;
  final double size;
  final double height;
  final bool bold;

  const _ArticleText(this.text, {required this.size, required this.height, this.bold = false});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    return Text(
      text,
      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 2),
      style: TextStyle(
        fontSize: size,
        height: height,
        fontWeight: bold ? SailStyleValues.boldWeight : SailStyleValues.regularWeight,
        color: theme.colors.text,
        fontFamily: theme.chrome.textFamily(),
      ),
    );
  }
}

/// A line of the page colour over [child], across the full width of the panel.
class _Band extends StatelessWidget {
  final Widget child;

  const _Band({required this.child});

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      Padding(padding: const EdgeInsets.only(top: 8), child: child),
      Positioned(
        top: 0,
        left: -20,
        right: -20,
        height: 8,
        child: ColoredBox(color: SailTheme.of(context).colors.background),
      ),
    ],
  );
}

/// A round avatar with the wallet gradient that [seed] always gives, with an optional [letter].
class _SeedAvatar extends StatelessWidget {
  final String seed;
  final String letter;

  const _SeedAvatar({required this.seed, this.letter = ''});

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 32,
    height: 32,
    child: Stack(
      alignment: Alignment.center,
      children: [
        WalletBlobAvatar(gradient: WalletGradient.fromWalletId(seed), size: 32),
        if (letter.isNotEmpty) ModernText(letter, size: 14, bold: true, color: SailColorScheme.white),
      ],
    ),
  );
}

/// The comment field of a story: the avatar of the active wallet, the text and the send button.
class _Composer extends StatelessWidget {
  final StoryViewModel model;
  final FocusNode focus;

  const _Composer({required this.model, required this.focus});

  @override
  Widget build(BuildContext context) {
    final colors = SailTheme.of(context).colors;
    final wallet = GetIt.I.get<WalletReaderProvider>().activeWallet;
    final error = model.refusal ?? model.postError;
    final post = model.canPost && !model.isBusy ? model.post : null;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 6,
            children: [
              if (model.replyTo case final parent?)
                Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: ModernText(
                        'Reply to the comment of ${formatSatoshis(parent.feeSats.toInt())}',
                        size: 14,
                      ),
                    ),
                    ModernLink('Cancel', onTap: () async => model.setReplyTo(null)),
                  ],
                ),
              Row(
                spacing: 8,
                children: [
                  if (wallet == null)
                    const SizedBox(width: 32)
                  else
                    WalletBlobAvatar(gradient: wallet.gradient, size: 32),
                  Expanded(
                    child: ModernField(
                      key: const ValueKey('story_comment'),
                      controller: model.body,
                      focusNode: focus,
                      hint: 'Comment',
                      round: true,
                      onSubmitted: post == null ? null : (_) => unawaited(post()),
                    ),
                  ),
                  _SendButton(loading: model.isBusy, onTap: post),
                ],
              ),
              if (error != null) ModernFormError(error),
              ModernText(
                'Fee ${formatSatoshis(model.story.feeSats.toInt())}',
                size: 13,
                color: colors.textSecondary,
                align: TextAlign.end,
              ),
            ],
          ),
        ),
        Positioned(
          top: 0,
          left: -20,
          right: -20,
          height: 1,
          child: ColoredBox(color: colors.border),
        ),
      ],
    );
  }
}

class _SendButton extends StatelessWidget {
  final bool loading;
  final Future<void> Function()? onTap;

  const _SendButton({required this.loading, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = SailTheme.of(context).colors;
    return Semantics(
      button: true,
      label: 'Comment',
      child: Opacity(
        opacity: onTap == null && !loading ? 0.45 : 1,
        child: SailTappable(
          key: const ValueKey('story_send'),
          onTap: onTap,
          borderRadius: BorderRadius.circular(22),
          child: Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(shape: BoxShape.circle, color: colors.text),
            child: loading
                ? SizedBox(width: 20, height: 20, child: LoadingIndicator(color: colors.backgroundSecondary))
                : SailSVG.fromAsset(SailSVGAsset.arrowUp, width: 20, height: 20, color: colors.backgroundSecondary),
          ),
        ),
      ),
    );
  }
}

/// The reaction total, the comment count and the link of a story.
class _ActionPill extends StatelessWidget {
  final List<Reaction> reactions;
  final int comments;
  final VoidCallback? onReact;
  final VoidCallback? onOpen;

  const _ActionPill({required this.reactions, required this.comments, required this.onReact, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final colors = SailTheme.of(context).colors;
    final total = reactions.fold(0, (sum, r) => sum + r.feeSats.toInt());
    final top = reactions.fold<Reaction?>(null, (best, r) => best != null && best.feeSats >= r.feeSats ? best : r);
    Widget icon(SailSVGAsset asset) => SailSVG.fromAsset(asset, width: 20, height: 20, color: colors.text);
    Widget tap(VoidCallback? onTap, Widget child, {Key? key}) => SailTappable(
      key: key,
      onTap: onTap == null ? null : () async => onTap(),
      borderRadius: BorderRadius.circular(8),
      child: child,
    );
    return SelectionContainer.disabled(
      child: Container(
        key: const ValueKey('story_actions'),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        decoration: BoxDecoration(color: colors.background, borderRadius: BorderRadius.circular(24)),
        child: Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 20,
          runSpacing: 8,
          children: [
            tap(
              onReact,
              ModernText('${top?.emoji ?? reactionEmoji.first} ${formatSatoshis(total)}', size: 14),
              key: const ValueKey('story_react'),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [icon(SailSVGAsset.messageCircle), ModernText('$comments', size: 14)],
            ),
            if (onOpen != null)
              tap(
                onOpen,
                Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 6,
                  children: [icon(SailSVGAsset.externalLink), const ModernText('Open Link', size: 14)],
                ),
              ),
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
    final grey = SailTheme.of(context).colors.textSecondary;
    final link = webLink(comment.url);
    return Padding(
      padding: EdgeInsets.only(left: replyIndent(depth)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Row(
            spacing: 10,
            children: [
              _SeedAvatar(seed: comment.author.isNotEmpty ? comment.author : comment.itemId),
              if (comment.author.isNotEmpty) ModernText(shortId(comment.author), size: 14, bold: true),
              Flexible(
                child: ModernText(
                  comment.pending ? 'Pending' : formatTime(comment.createTime.toDateTime()),
                  size: 13,
                  color: grey,
                ),
              ),
            ],
          ),
          if (comment.replyQuote.isNotEmpty) ModernText('> ${comment.replyQuote}', size: 14, maxLines: 6, color: grey),
          if (comment.body.isNotEmpty) _ArticleText(comment.body, size: 16, height: 1.4),
          if (link != null)
            ModernLink(link.toString(), onTap: () => openStoryLink(context, link))
          else if (comment.url.isNotEmpty)
            ModernText(comment.url, size: 14, maxLines: 4, color: grey),
          if (comment.reactions.isNotEmpty || onReact != null || onReply != null)
            Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final reaction in comment.reactions)
                  _Pill(
                    '${reaction.emoji} ${formatSatoshis(reaction.feeSats.toInt())}',
                    onTap: onReact == null ? null : () => onReact!(reaction.emoji),
                  ),
                if (onReact case final react?) _Answer('React', onTap: () => react(null)),
                if (onReply case final reply?) _Answer('Reply', onTap: reply),
              ],
            ),
        ],
      ),
    );
  }
}

/// "Reply" under a comment.
class _Answer extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const _Answer(this.label, {required this.onTap});

  @override
  Widget build(BuildContext context) => SelectionContainer.disabled(
    child: Semantics(
      button: true,
      child: SailTappable(
        onTap: () async => onTap(),
        borderRadius: BorderRadius.circular(6),
        child: ModernText(label, size: 14, color: SailTheme.of(context).colors.textSecondary),
      ),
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

  /// Returns to the story.
  final Future<void> Function() back;
  final Future<void> Function() onSent;

  const _ReactPanel({
    required this.target,
    required this.emoji,
    required this.close,
    required this.back,
    required this.onSent,
  });

  Future<void> _send(ReactionViewModel model) async {
    if (await model.send() && !model.disposed) {
      await back();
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
          ModernButton('Send', loading: model.isBusy, onPressed: () => _send(model)),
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
        ModernSumRow('Total', model.feeTotal),
      ],
    ),
  );
}
