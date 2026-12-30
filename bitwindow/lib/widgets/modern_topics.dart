import 'dart:async';

import 'package:bitwindow/pages/explorer/load_transaction_dialog.dart';
import 'package:bitwindow/pages/overview_page.dart';
import 'package:bitwindow/providers/news_provider.dart';
import 'package:bitwindow/widgets/coinnews.dart';
import 'package:bitwindow/widgets/modern_news_fee.dart';
import 'package:bitwindow/widgets/news_topics.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:sail_ui/sail_ui.dart';

/// Opens the news topics of the user.
Future<void> showTopicsPanel(BuildContext context) => ModernColumns.show(
  context,
  id: 'news_topics',
  toggle: false,
  phonePage: true,
  (context, close) => ModernPanelStack(home: (_) => TopicsPanel(close: close)),
);

/// The topics that the user reads, and the other topics on the chain. It stands in a [ModernPanelStack].
class TopicsPanel extends StatelessWidget {
  final Future<void> Function() close;

  const TopicsPanel({super.key, required this.close});

  @override
  Widget build(BuildContext context) => ViewModelBuilder<ManageNewsSubscriptionsViewModel>.reactive(
    viewModelBuilder: ManageNewsSubscriptionsViewModel.new,
    builder: (context, model, _) {
      final others = model.otherTopics;
      void push(Widget Function(ManageNewsSubscriptionsViewModel model, Future<void> Function() close) panel) =>
          ModernPanelStack.of(context).push(
            (_) => ListenableBuilder(listenable: model, builder: (_, _) => panel(model, close)),
          );
      SailMenuItem item(String label, Future<void> Function(BuildContext context) action) => SailMenuItem(
        onSelected: () => unawaited(action(context)),
        child: SailText.primary12(label),
      );
      return ModernPanel(
        title: 'Topics',
        close: close,
        menuItems: () => [
          item('Import', model.importTopics),
          item('Export', model.exportTopics),
          item('Restore Defaults', model.restoreDefaults),
        ],
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            ModernButton(
              'Create Topic',
              onPressed: () async => push((model, close) => _CreateTopicPanel(model: model, close: close)),
            ),
            ModernButton(
              'Add by URL',
              secondary: true,
              onPressed: () async => push((model, close) => _AddTopicPanel(model: model, close: close)),
            ),
          ],
        ),
        children: [
          if (model.topicReadError case final error?) ModernCardError(error),
          if (model.importError case final error?) ModernFormError(error),
          if (model.topics.isEmpty) const ModernEmpty('No topics subscribed'),
          for (final topic in model.topics)
            ModernRow(
              key: ValueKey('topic_${topic.topic}'),
              icon: SailSVGAsset.layers,
              accent: !topic.confirmed,
              title: topicLabel(topic, model.topics),
              subtitle: '${topic.topic} · ${topic.confirmed ? retentionText(topic.retentionDays) : 'Pending'}',
              onTap: () async => push((model, close) => _TopicPanel(topic: topic, model: model, close: close)),
            ),
          if (others.isNotEmpty) ...[
            const ModernGroupTitle('Other Topics on the Chain'),
            if (model.subscribeError case final error?) ModernCardError(error),
            for (final topic in others)
              ModernFactRow(
                key: ValueKey('topic_${topic.topic}'),
                icon: SailSVGAsset.layers,
                title: topicNames(others)[topic.topic]!,
                subtitle: topic.topic,
                trailing: ModernLink('Subscribe', onTap: () => model.subscribe(context, topic)),
              ),
          ],
        ],
      );
    },
  );
}

/// One topic of the user.
class _TopicPanel extends StatelessWidget {
  final Topic topic;
  final ManageNewsSubscriptionsViewModel model;
  final Future<void> Function() close;

  const _TopicPanel({required this.topic, required this.model, required this.close});

  Future<void> _leave(BuildContext context) async {
    await model.leave(topic);
    if (model.topicActionError == null && context.mounted) {
      await ModernPanelStack.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) => ModernPanel(
    title: topic.name,
    close: close,
    footer: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (model.topicActionError case final error?) ModernFormError(error),
        ModernButton('Leave', secondary: true, onPressed: () => _leave(context)),
      ],
    ),
    children: [
      ModernValueRow('Identifier', topic.topic, onTap: () => copyValue(context, 'Identifier', topic.topic)),
      ModernValueRow('Retention', retentionText(topic.retentionDays)),
      ModernValueRow('Status', topic.confirmed ? 'Confirmed' : 'Pending'),
      if (topic.txid.isNotEmpty) ...[
        ModernValueRow(
          'Transaction',
          shortId(topic.txid),
          onTap: () => copyValue(context, 'Transaction ID', topic.txid),
        ),
        const ModernGroupTitle('Other Actions'),
        ModernRow(
          icon: SailSVGAsset.arrowRightLeft,
          title: 'Show Transaction',
          onTap: () => showLoadTransactionDialog(context, txid: topic.txid),
        ),
      ],
    ],
  );
}

/// Adds a topic by its URL. A topic that is not on the chain costs a fee.
class _AddTopicPanel extends StatelessWidget {
  final ManageNewsSubscriptionsViewModel model;
  final Future<void> Function() close;

  const _AddTopicPanel({required this.model, required this.close});

  String? get _state {
    if (model.listedTopic case final topic?) {
      return '${topic.name} (${topic.topic}) is already in Your Topics. It costs nothing.';
    }
    if (model.chainTopic case final topic?) {
      return '${topic.name} (${topic.topic}) is on the chain. Add subscribes to it at no cost.';
    }
    final line = model.urlError == null ? model.urlTopic : null;
    return line == null ? null : 'No topic ${line.topic} is on the chain. Add creates it.';
  }

  Future<void> _add(BuildContext context) async {
    await model.addFromUrl(context);
    if (model.urlController.text.isEmpty && context.mounted) {
      await ModernPanelStack.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final error = model.subscribeError ?? model.urlError ?? model.subscribeFee.error;
    return ModernPanel(
      title: 'Add by URL',
      close: close,
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (error != null) ModernFormError(error),
          _SendButton('Add', onPressed: model.canAdd && model.urlError == null ? () => _add(context) : null),
        ],
      ),
      children: [
        ModernField(
          key: const ValueKey('topic_url'),
          controller: model.urlController,
          label: 'Topic URL',
          hint: '7{a1a1a1a1}US Weekly',
          detail: _state,
          trailing: ModernFieldButton(
            icon: SailSVGAsset.clipboardPaste,
            tooltip: 'Paste',
            onTap: model.pasteUrl,
          ),
        ),
        _FeeLine(quoteText(model.subscribeFee)),
        const ModernNote(
          'URL format: {days}{identifier}Name\n'
          'Example: 7{a1a1a1a1}US Weekly means a topic named "US Weekly" with identifier a1a1a1a1 and 7 day retention',
        ),
      ],
    );
  }
}

/// Creates a topic on the chain.
class _CreateTopicPanel extends StatelessWidget {
  final ManageNewsSubscriptionsViewModel model;
  final Future<void> Function() close;

  const _CreateTopicPanel({required this.model, required this.close});

  Future<void> _create(BuildContext context) async {
    await model.createTopic(context);
    if (model.nameController.text.isEmpty && context.mounted) {
      await ModernPanelStack.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final note = model.existingTopicNote('');
    final error = model.createTopicError ?? (note == null ? model.createInputError ?? model.createFee.error : null);
    return ModernPanel(
      title: 'Create Topic',
      close: close,
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (error != null) ModernFormError(error),
          _SendButton(
            'Create Topic',
            onPressed: model.canCreate && model.createInputError == null ? () => _create(context) : null,
          ),
        ],
      ),
      children: [
        ModernFields(
          children: [
            ModernField(
              key: const ValueKey('topic_name'),
              controller: model.nameController,
              label: 'Title',
              hint: 'US Weekly',
            ),
            ModernField(
              key: const ValueKey('topic_id'),
              controller: model.identifierController,
              label: 'Header Bytes (8 Hex Characters)',
              hint: 'A1A1A1A1',
              detail: note,
            ),
            ModernField(
              key: const ValueKey('topic_days'),
              controller: model.retentionDaysController,
              label: 'Retention Days (0 = Infinite, Max 255)',
              hint: '7',
              keyboardType: TextInputType.number,
            ),
          ],
        ),
        _FeeLine(quoteText(model.createFee)),
      ],
    );
  }
}

/// Lists the topics of an import with the fee of each, and asks before the app creates them.
Future<bool> confirmTopicsInPanel(BuildContext context, List<NewTopic> topics, TopicImport import) {
  final answer = Completer<bool>();
  ModernPanelStack.of(context).push((_) => _ImportPanel(topics: topics, import: import, answer: answer));
  return answer.future;
}

class _ImportPanel extends StatefulWidget {
  final List<NewTopic> topics;
  final TopicImport import;
  final Completer<bool> answer;

  const _ImportPanel({required this.topics, required this.import, required this.answer});

  @override
  State<_ImportPanel> createState() => _ImportPanelState();
}

class _ImportPanelState extends State<_ImportPanel> {
  @override
  void dispose() {
    if (!widget.answer.isCompleted) {
      widget.answer.complete(false);
    }
    super.dispose();
  }

  Future<void> _create() async {
    widget.answer.complete(true);
    await ModernPanelStack.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final formatter = GetIt.I.get<FormatterProvider>();
    final count = widget.topics.length == 1 ? '1 Topic' : '${widget.topics.length} Topics';
    final import = widget.import;
    return ModernPanel(
      title: 'Create $count?',
      close: ModernPanelStack.of(context).pop,
      footer: ModernButton('Create $count', onPressed: _create),
      children: [
        const ModernText('These topics are not on the chain. Each one costs a fee.', maxLines: 3),
        const SizedBox(height: 8),
        for (final (:line, :estimate, :error) in widget.topics)
          ModernFactRow(
            icon: SailSVGAsset.layers,
            title: line.name,
            subtitle: '${line.topic} · ${line.days}',
            detail: error == null
                ? null
                : ModernText(error, size: 14, maxLines: 4, color: SailTheme.of(context).colors.error),
            trailing: estimate == null ? null : ModernText('≈ ${formatter.formatSats(estimate.feeSats.toInt())}'),
          ),
        for (final (where: _, :topic) in import.free)
          ModernFactRow(
            icon: SailSVGAsset.layers,
            title: topic.name,
            subtitle: '${topic.topic} · On the chain, no fee',
          ),
        if (import.refused.isNotEmpty) ModernFormError(refusedLineTexts(import.refused).join('\n')),
        if (listedTopicsText(import.listed) case final text?) ModernNote(text),
        ModernSumRow('Network Fee', newTopicsFee(widget.topics) ?? 'Unknown'),
      ],
    );
  }
}

/// The network fee of a new topic. Nothing while [value] is null.
class _FeeLine extends StatelessWidget {
  final String? value;

  const _FeeLine(this.value);

  @override
  Widget build(BuildContext context) => switch (value) {
    final value? => Padding(padding: const EdgeInsets.only(top: 8), child: ModernValueRow('Network Fee', value)),
    null => const SizedBox.shrink(),
  };
}

/// A main button that spins while its action runs.
class _SendButton extends StatefulWidget {
  final String label;
  final Future<void> Function()? onPressed;

  const _SendButton(this.label, {required this.onPressed});

  @override
  State<_SendButton> createState() => _SendButtonState();
}

class _SendButtonState extends State<_SendButton> {
  bool _sending = false;

  Future<void> _send() async {
    setState(() => _sending = true);
    await widget.onPressed!();
    if (mounted) {
      setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) =>
      ModernButton(widget.label, loading: _sending, onPressed: widget.onPressed == null ? null : _send);
}
