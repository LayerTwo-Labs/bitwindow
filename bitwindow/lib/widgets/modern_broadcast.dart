import 'dart:convert';

import 'package:bitwindow/pages/overview_page.dart';
import 'package:bitwindow/widgets/coinnews.dart';
import 'package:bitwindow/widgets/headline_highlight_text_field.dart';
import 'package:bitwindow/widgets/modern_news_fee.dart';
import 'package:bitwindow/widgets/modern_topics.dart';
import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';

/// Opens Broadcast News on [topic], or on the topic of the last broadcast when [topic] is null.
Future<void> showBroadcastNewsPanel(BuildContext context, {String? topic}) => ModernColumns.show(
  context,
  id: 'broadcast_news',
  toggle: false,
  phonePage: true,
  (context, close) => ModernPanelStack(
    home: (_) => BroadcastNewsPanel(topic: topic, close: close),
  ),
);

/// Writes a story on a topic and broadcasts it.
class BroadcastNewsPanel extends StatelessWidget {
  final String? topic;
  final Future<void> Function() close;

  const BroadcastNewsPanel({super.key, this.topic, required this.close});

  void _manageTopics(BuildContext context) => ModernPanelStack.of(context).push((_) => TopicsPanel(close: close));

  @override
  Widget build(BuildContext context) => ViewModelBuilder<BroadcastNewsViewModel>.reactive(
    viewModelBuilder: () => BroadcastNewsViewModel(topic: topic),
    builder: (context, model, _) {
      final message = model.messageController.text;
      final headlineBytes = utf8.encode(message.substring(0, headlineEndIndex(message))).length;
      final error = model.broadcastError ?? model.inputError ?? model.fee.error;
      return ModernPanel(
        title: 'Broadcast News',
        close: close,
        locked: model.isBusy,
        menuItems: () => [
          SailMenuItem(
            onSelected: () => ModernPanelStack.of(context).push((_) => _HelpPanel(close: close)),
            child: SailText.primary12('Help'),
          ),
        ],
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (error != null) ModernFormError(error),
            ModernButton(
              'Broadcast',
              loading: model.isBusy,
              onPressed: model.canBroadcast ? () => model.broadcastNews(context, close: close) : null,
            ),
          ],
        ),
        children: [
          if (model.topicReadError case final error?) ModernCardError(error),
          if (model.noTopics)
            ModernFactRow(
              icon: SailSVGAsset.layers,
              title: 'No news topics',
              trailing: ModernLink('Manage Topics', onTap: () async => _manageTopics(context)),
            )
          else
            _TopicRow(model: model, onManage: () => _manageTopics(context)),
          const SizedBox(height: 4),
          ModernFields(
            children: [
              ModernField(
                key: const ValueKey('broadcast_message'),
                controller: model.messageController,
                label: 'Message',
                lines: 5,
                detail: 'Headline: $headlineBytes/$headlineMaxBytes bytes',
              ),
              ModernField(
                key: const ValueKey('broadcast_link'),
                controller: model.urlController,
                label: 'Link',
                hint: 'https://',
                keyboardType: TextInputType.url,
              ),
              ModernSelect<int>(
                label: 'Kind',
                options: storyKinds,
                selected: model.subtype,
                onChanged: model.setSubtype,
              ),
            ],
          ),
          const SizedBox(height: 4),
          ModernSwitchRow(title: 'NSFW', value: model.nsfw, onChanged: model.setNsfw),
          NewsFeeRow.quote(controller: model.feeController, unit: model.feeUnit, quote: model.fee),
          const ModernNote('The first 64 bytes, or the first line, are the headline.'),
        ],
      );
    },
  );
}

class _TopicRow extends StatelessWidget {
  final BroadcastNewsViewModel model;
  final VoidCallback onManage;

  const _TopicRow({required this.model, required this.onManage});

  @override
  Widget build(BuildContext context) {
    final topic = model.topic;
    final names = topicNames(model.topics);
    return Builder(
      builder: (context) => ModernRow(
        key: const ValueKey('broadcast_topic'),
        icon: SailSVGAsset.layers,
        title: names[topic?.topic] ?? 'Select a Topic',
        subtitle: 'Topic',
        trailing: SailSVG.fromAsset(
          SailSVGAsset.chevronDown,
          width: 14,
          height: 14,
          color: SailTheme.of(context).colors.textSecondary,
        ),
        onTap: () => openRowMenu(context, [
          for (final MapEntry(:key, value: name) in names.entries)
            SailMenuItem(
              onSelected: () => model.setTopic(key),
              child: SailText.primary13(name, bold: key == topic?.topic),
            ),
          SailMenuItem(onSelected: onManage, child: SailText.primary13('Manage Topics')),
        ]),
      ),
    );
  }
}

class _HelpPanel extends StatelessWidget {
  final Future<void> Function() close;

  const _HelpPanel({required this.close});

  @override
  Widget build(BuildContext context) => ModernPanel(
    title: 'News Help',
    close: close,
    children: const [ModernText(newsHelpText, maxLines: 40)],
  );
}
