import 'dart:async';

import 'package:bitwindow/providers/blockchain_provider.dart';
import 'package:bitwindow/providers/news_provider.dart';
import 'package:bitwindow/utils/error_text.dart';
import 'package:bitwindow/widgets/news_send.dart';
import 'package:collection/collection.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// The emoji that a reaction can carry.
const reactionEmoji = ['👍', '👎', '💯', '😂', '🔥'];

/// A comment with its level under the story.
typedef ThreadEntry = ({Comment comment, int depth});

/// The comments of story [rootId] as a thread: each reply under its parent, siblings by fee, the highest first.
/// A comment whose parent is not in [comments] starts its own thread.
List<ThreadEntry> commentThread(String rootId, List<Comment> comments) {
  final ids = comments.map((c) => c.itemId).toSet();
  final replies = groupBy(comments, (Comment c) => ids.contains(c.parentId) ? c.parentId : rootId);
  final out = <ThreadEntry>[];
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

/// How far a reply at level [depth] moves in.
double replyIndent(int depth) => 24.0 * depth.clamp(0, _maxReplyIndent);

/// The comments of a story, and the form that adds one.
class StoryViewModel extends BaseViewModel {
  final _blockchain = GetIt.I.get<BlockchainProvider>();
  final _news = GetIt.I.get<NewsProvider>();
  MiscAPI get _api => GetIt.I.get<BitwindowRPC>().misc;

  CoinNews _story;

  final body = TextEditingController();
  late final fee = TextEditingController(text: formatWithThousandSpacers(_story.feeSats));

  List<ThreadEntry> comments = const [];

  /// The comment that the form replies to, or null for a comment on the story.
  Comment? replyTo;
  String? loadError;
  String? postError;
  int _reads = 0;

  StoryViewModel(this._story) {
    body.addListener(notifyListeners);
    fee.addListener(notifyListeners);
    _blockchain.addListener(load);
    _blockchain.recentChanged.addListener(load);
    _news.indexState.addListener(load);
    unawaited(load());
  }

  CoinNews get story => _story;

  /// Takes a new read of the story. A story that got its block reads its comments.
  set story(CoinNews value) {
    final moved = value.itemId != _story.itemId;
    _story = value;
    if (moved) {
      replyTo = null;
      unawaited(load());
    }
  }

  bool get canComment => _story.itemId.isNotEmpty;

  Future<void> load() async {
    final read = ++_reads;
    if (!canComment) {
      comments = const [];
      loadError = null;
      notifyListeners();
      return;
    }
    String? error;
    var next = comments;
    try {
      final response = await _api.listComments(_story.itemId);
      next = commentThread(_story.itemId, response.comments);
      error = response.indexerError.isEmpty ? null : errorText(response.indexerError);
    } catch (e) {
      error = errorText(e);
    }
    if (disposed || read != _reads) {
      return;
    }
    comments = next;
    loadError = error;
    notifyListeners();
  }

  int? get _feeSats => ThousandSpacerInputFormatter.parse(fee.text);

  /// The number of characters in the comment.
  int get length => body.text.trim().runes.length;

  bool get tooLong => length > _story.maxCommentChars;

  /// Why the comment cannot go out, or null when it can or is empty.
  String? get refusal {
    if (body.text.trim().isEmpty) {
      return null;
    }
    final min = _story.feeSats.toInt();
    if ((_feeSats ?? -1) < min) {
      return 'The fee must be ${formatSatoshis(min)} or more.';
    }
    return tooLong ? 'The comment is longer than the story.' : null;
  }

  bool get canPost => body.text.trim().isNotEmpty && refusal == null;

  /// True for a comment in a block. A comment without one has no item to point at yet.
  bool canAnswer(Comment comment) => !comment.pending && comment.itemId.isNotEmpty;

  void setReplyTo(Comment? comment) {
    replyTo = comment;
    postError = null;
    notifyListeners();
  }

  Future<void> post() async {
    final feeSats = _feeSats;
    if (feeSats == null || !canPost) {
      return;
    }
    postError = null;
    setBusy(true);
    try {
      final text = body.text.trim();
      final parent = replyTo;
      await sendNews(
        () => _api.commentNews(
          parent?.itemId ?? _story.itemId,
          text,
          feeSats: feeSats,
          rootId: parent == null ? null : _story.itemId,
        ),
        shown: () => !disposed,
        done: 'Comment Posted',
        detail: text,
      );
      if (disposed) {
        return;
      }
      body.clear();
      replyTo = null;
      await load();
    } catch (e) {
      postError = errorText(e);
    } finally {
      setBusy(false);
    }
  }

  @override
  void dispose() {
    _blockchain.removeListener(load);
    _blockchain.recentChanged.removeListener(load);
    _news.indexState.removeListener(load);
    body.dispose();
    fee.dispose();
    super.dispose();
  }
}

/// The item that a reaction goes on, and its name in the notification.
typedef ReactionTarget = ({String itemId, List<Reaction> reactions, String subject});

ReactionTarget storyTarget(CoinNews story) =>
    (itemId: story.itemId, reactions: story.reactions, subject: '"${story.headline}"');

ReactionTarget commentTarget(Comment comment) => (
  itemId: comment.itemId,
  reactions: comment.reactions,
  subject: 'the comment of ${formatSatoshis(comment.feeSats.toInt())}',
);

/// The form that adds the fee of a new reaction to the total of one emoji.
class ReactionViewModel extends BaseViewModel {
  MiscAPI get _api => GetIt.I.get<BitwindowRPC>().misc;

  ReactionTarget target;
  String emoji;
  final fee = TextEditingController();
  String? sendError;
  String? _estimateError;

  ReactionViewModel(this.target, {required this.emoji}) {
    fee.addListener(notifyListeners);
    unawaited(_estimate());
  }

  Future<void> _estimate() async {
    try {
      final estimate = await _api.estimateNewsFee(NewsAction.NEWS_ACTION_REACTION, emoji: emoji);
      if (!disposed && fee.text.isEmpty) {
        fee.text = formatWithThousandSpacers(estimate.feeSats);
      }
    } catch (e) {
      sendError = _estimateError = errorText(e);
      notifyListeners();
    }
  }

  void setEmoji(String value) {
    emoji = value;
    notifyListeners();
  }

  int get _total => target.reactions.firstWhereOrNull((r) => r.emoji == emoji)?.feeSats.toInt() ?? 0;

  /// The fee of this reaction.
  String get feeTotal => formatSatoshis(ThousandSpacerInputFormatter.parse(fee.text) ?? 0);

  /// The total of the emoji before and after this reaction.
  String get totals =>
      '$emoji ${formatSatoshis(_total)} → '
      '${formatSatoshis(_total + (ThousandSpacerInputFormatter.parse(fee.text) ?? 0))}';

  /// Sends the reaction. Returns true when it went out.
  Future<bool> send() async {
    final sats = ThousandSpacerInputFormatter.parse(fee.text);
    if (sats == null || sats <= 0) {
      sendError = (fee.text.trim().isEmpty ? _estimateError : null) ?? 'The fee must be more than zero.';
      notifyListeners();
      return false;
    }
    setBusy(true);
    try {
      final sent = emoji;
      await sendNews(
        () => _api.reactNews(target.itemId, sent, feeSats: sats),
        shown: () => !disposed,
        done: 'Reaction Sent',
        detail: '$sent ${formatSatoshis(sats)} on ${target.subject}',
      );
      return true;
    } catch (e) {
      sendError = errorText(e);
      return false;
    } finally {
      setBusy(false);
    }
  }

  @override
  void dispose() {
    fee.dispose();
    super.dispose();
  }
}
