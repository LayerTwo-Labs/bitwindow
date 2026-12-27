import 'dart:convert';

import 'package:bitwindow/utils/error_text.dart';
import 'package:bitwindow/widgets/modern_topics.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// A news topic in the export form {days}{identifier}Name.
class TopicLine {
  final int retentionDays;
  final String topic;
  final String name;

  const TopicLine({required this.retentionDays, required this.topic, required this.name});

  /// Why a line is not in the form {days}{identifier}Name.
  static const formatError = 'The URL must have the format {days}{identifier}Name.';

  static final _format = RegExp(r'^(\d+)\{([a-fA-F0-9]{8})\}(.+)$');

  /// Reads [line]. Throws a [FormatException] with the reason for the user.
  /// Any name is valid here: [creationError] has the rules for a new topic.
  static TopicLine parse(String line) {
    final match = _format.firstMatch(line.trim());
    final days = int.tryParse(match?.group(1) ?? '');
    if (match == null || days == null) {
      throw const FormatException(formatError);
    }
    return TopicLine(retentionDays: days, topic: match.group(2)!.toLowerCase(), name: match.group(3)!.trim());
  }

  /// The line, or null when [line] is not a valid topic.
  static TopicLine? tryParse(String line) {
    try {
      return parse(line);
    } on FormatException {
      return null;
    }
  }

  /// Why the app cannot create this topic, or null when it can.
  String? get creationError => topicError(topic: topic, name: name, retentionDays: retentionDays);

  String get days => retentionDays == 0 ? 'kept forever' : '$retentionDays days';
}

/// The longest name of a new topic. A topic of another app can have a longer name.
const topicNameCharacters = 20;

/// The longest name of a topic in UTF-8 bytes, as the server checks it.
const topicNameBytes = 64;

/// Why a new topic is not valid, or null when it is.
String? topicError({required String topic, required String name, required int? retentionDays}) {
  if (topic.length != 8) {
    return 'Header bytes must be exactly 8 hex characters';
  }
  if (!RegExp(r'^[0-9A-Fa-f]+$').hasMatch(topic)) {
    return 'Header bytes must contain only valid hex characters (0-9, A-F)';
  }
  if (name.trim().isEmpty) {
    return 'Enter a name';
  }
  if (name.characters.length > topicNameCharacters) {
    return 'Name must be $topicNameCharacters characters or less';
  }
  final bytes = utf8.encode(name).length;
  if (bytes > topicNameBytes) {
    return 'Name must be $topicNameBytes bytes or less. It is $bytes bytes now. An emoji takes 4 bytes or more.';
  }
  if (retentionDays == null || retentionDays < 0 || retentionDays > 255) {
    return 'Retention days must be between 0 and 255 (0 = infinite)';
  }
  return null;
}

/// A topic of an import. [where] names its line for the user.
typedef ImportLine = ({String where, TopicLine line});

/// A line that an import cannot add, with the reason for the user.
typedef RefusedLine = ({String where, String reason});

/// The topics of an import, sorted by what the app does with each.
class TopicImport {
  /// The topics on the chain that are not in Your Topics. They cost nothing.
  final List<({String where, Topic topic})> free;

  /// The topics that are not on the chain. Each one costs a fee.
  final List<ImportLine> toCreate;

  final List<RefusedLine> refused;

  /// The number of topics that are already in Your Topics.
  final int listed;

  const TopicImport._(this.free, this.toCreate, this.refused, this.listed);

  /// Sorts [lines]. A topic in more than one line counts one time.
  factory TopicImport.of(
    List<ImportLine> lines, {
    required bool Function(String topic) listed,
    required Topic? Function(String topic) onChain,
    List<RefusedLine> refused = const [],
  }) {
    final free = <({String where, Topic topic})>[];
    final toCreate = <ImportLine>[];
    final out = [...refused];
    final seen = <String>{};
    var listedCount = 0;
    for (final (:where, :line) in lines) {
      if (!seen.add(line.topic)) {
        continue;
      }
      if (listed(line.topic)) {
        listedCount++;
      } else if (onChain(line.topic) case final topic?) {
        free.add((where: where, topic: topic));
      } else if (line.creationError case final error?) {
        out.add((where: where, reason: error));
      } else {
        toCreate.add((where: where, line: line));
      }
    }
    return TopicImport._(free, toCreate, out, listedCount);
  }

  /// Reads each line of [text]. A line that is not a topic line is refused.
  factory TopicImport.fromText(
    String text, {
    required bool Function(String topic) listed,
    required Topic? Function(String topic) onChain,
  }) {
    final lines = <ImportLine>[];
    final refused = <RefusedLine>[];
    for (final (i, raw) in text.split('\n').indexed) {
      if (raw.trim().isEmpty) {
        continue;
      }
      try {
        final line = TopicLine.parse(raw);
        lines.add((where: 'Line ${i + 1} (${line.topic})', line: line));
      } on FormatException catch (e) {
        refused.add((where: 'Line ${i + 1}', reason: e.message));
      }
    }
    return TopicImport.of(lines, listed: listed, onChain: onChain, refused: refused);
  }
}

String refusedLineText(RefusedLine line) => '${line.where}: ${line.reason}';

/// The most refused lines that one list shows.
const refusedLinesShown = 3;

/// The first [refusedLinesShown] lines of [refused], and the count of the others.
List<String> refusedLineTexts(List<RefusedLine> refused) {
  final more = refused.length - refusedLinesShown;
  return [
    for (final line in refused.take(refusedLinesShown)) refusedLineText(line),
    if (more == 1) '1 more line failed.',
    if (more > 1) '$more more lines failed.',
  ];
}

/// A topic that is not on the chain, with the fee to create it.
typedef NewTopic = ({TopicLine line, NewsFeeEstimate? estimate, String? error});

/// Prices each topic in [lines].
Future<List<NewTopic>> priceNewTopics(List<TopicLine> lines) => Future.wait([
  for (final line in lines)
    estimateTopicFee(line).then(
      (estimate) => (line: line, estimate: estimate, error: null),
      onError: (Object e) => (line: line, estimate: null, error: errorText(e)),
    ),
]);

/// The fee that the wallet pays to create [line] on the chain.
Future<NewsFeeEstimate> estimateTopicFee(TopicLine line) => GetIt.I.get<BitwindowRPC>().misc.estimateNewsFee(
  NewsAction.NEWS_ACTION_TOPIC,
  topicName: line.name,
  retentionDays: line.retentionDays,
);

/// The sum of the fees of [topics], or null when one of them has no fee.
String? newTopicsFee(List<NewTopic> topics) {
  final fees = [for (final topic in topics) topic.estimate?.feeSats];
  return fees.contains(null)
      ? null
      : '≈ ${GetIt.I.get<FormatterProvider>().formatSats(fees.fold(0, (sum, fee) => sum + fee!.toInt()))}';
}

/// Says that [count] topics of an import are not new, or null when all are.
String? listedTopicsText(int count) => switch (count) {
  0 => null,
  1 => '1 topic is already in Your Topics.',
  _ => '$count topics are already in Your Topics.',
};

/// Lists [topics] with the fee of each, and the other lines of [import], and
/// asks before the app creates the topics.
Future<bool> confirmNewTopics(BuildContext context, List<NewTopic> topics, TopicImport import) async {
  if (!context.sailTheme.isClassic) {
    return confirmTopicsInPanel(context, topics, import);
  }
  final count = topics.length == 1 ? '1 Topic' : '${topics.length} Topics';
  final formatter = GetIt.I.get<FormatterProvider>();
  var confirmed = false;

  await showThemedDialog(
    context: context,
    builder: (context) => SailDialog(
      title: 'Create $count?',
      subtitle: 'These topics are not on the chain. Each one costs a fee.',
      maxWidth: 520,
      actions: [
        SailButton(label: 'Cancel', variant: ButtonVariant.ghost, onPressed: () async => Navigator.of(context).pop()),
        SailButton(
          label: 'Create $count',
          onPressed: () async {
            confirmed = true;
            Navigator.of(context).pop();
          },
        ),
      ],
      child: SailColumn(
        spacing: SailStyleValues.padding12,
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final topic in topics)
            if (topic.estimate case final estimate?)
              SailText.primary13(
                '${topic.line.name} (${topic.line.topic}), ${topic.line.days}  ·  ≈ ${formatter.formatSats(estimate.feeSats.toInt())}',
              )
            else
              SailText.primary13(
                '${topic.line.name} (${topic.line.topic}): ${topic.error}',
                color: context.sailTheme.colors.error,
              ),
          for (final free in import.free)
            SailText.primary13('${free.topic.name} (${free.topic.topic}) is on the chain. It costs nothing.'),
          for (final line in refusedLineTexts(import.refused))
            SailText.primary13(line, color: context.sailTheme.colors.error),
          SailText.secondary12(
            [
              'Network fee: ${newTopicsFee(topics) ?? 'unknown'}.',
              ?listedTopicsText(import.listed),
            ].join(' '),
          ),
        ],
      ),
    ),
  );

  return confirmed;
}
