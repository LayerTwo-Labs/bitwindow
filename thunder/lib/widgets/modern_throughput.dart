import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:thunder/pages/throughput_page.dart';

/// One topic of the throughput of Thunder, with its explanation beside it.
class ThroughputView extends StatelessWidget {
  final ThroughputTopic topic;

  const ThroughputView({super.key, required this.topic});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final beside = !SailStyleValues.phoneLayout(context) && constraints.maxWidth >= ModernColumns.twoColumnWidth;
      final explanation = _Explanation(topic);
      return ModernToolPage(
        title: 'Throughput',
        tabs: ModernPillTabs(
          labels: ThroughputPage.labels,
          selected: throughputView.value,
          onChanged: (i) => throughputView.value = i,
          onCard: false,
        ),
        side: beside ? explanation : null,
        children: (context) => [
          ModernCard(
            title: topic.factsTitle,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (topic.failure case final failure?) ModernCardError(failure),
                for (final (label, value) in topic.facts) _Fact(label, value),
              ],
            ),
          ),
          if (topic.steps.isNotEmpty)
            ModernCard(
              title: topic.tableTitle,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [for (final step in topic.steps) _Step(step)],
              ),
            ),
          if (!beside) explanation,
        ],
      );
    },
  );
}

/// How the topic works, how it helps, and where to read more.
class _Explanation extends StatelessWidget {
  final ThroughputTopic topic;

  const _Explanation(this.topic);

  @override
  Widget build(BuildContext context) => ModernCard(
    title: 'How It Works',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ModernText(topic.how, maxLines: 20),
        const SizedBox(height: 8),
        const ModernGroupTitle('How This Helps Scaling'),
        ModernText(topic.helps, maxLines: 20),
        const SizedBox(height: 8),
        const ModernGroupTitle('Read More'),
        ModernRow(
          icon: SailSVGAsset.externalLink,
          title: topic.source.$1,
          titleLines: 2,
          onTap: () => openUrl(Uri.parse(topic.source.$2)),
        ),
      ],
    ),
  );
}

/// A grey label and a value that can take more lines.
class _Fact extends StatelessWidget {
  final String label;
  final String value;

  const _Fact(this.label, this.value);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 16,
      children: [
        Expanded(flex: 2, child: ModernText(label, maxLines: 3, color: SailTheme.of(context).colors.textSecondary)),
        Expanded(flex: 3, child: ModernText(value, maxLines: 4, align: TextAlign.end)),
      ],
    ),
  );
}

class _Step extends StatelessWidget {
  final ThroughputStep step;

  const _Step(this.step);

  @override
  Widget build(BuildContext context) {
    final grey = SailTheme.of(context).colors.textSecondary;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        spacing: 16,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ModernText(step.title, maxLines: 2),
                ModernText(step.detail, size: 14, maxLines: 3, color: grey),
              ],
            ),
          ),
          if (step.value.isNotEmpty)
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                ModernText(step.value),
                ModernText(step.valueDetail, size: 14, color: grey),
              ],
            ),
        ],
      ),
    );
  }
}
