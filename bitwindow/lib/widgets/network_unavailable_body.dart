import 'package:flutter/widgets.dart';
import 'package:sail_ui/sail_ui.dart';

/// Why a page is not available on this network, with titled sections.
typedef NetworkNotice = ({String heading, String intro, List<(String, String)> sections});

/// The page [title] on a network that does not serve it, in the modern look.
class ModernUnavailablePage extends StatelessWidget {
  final String title;
  final NetworkNotice notice;

  const ModernUnavailablePage({super.key, required this.title, required this.notice});

  @override
  Widget build(BuildContext context) => ModernPushedPage(
    child: ModernToolPage(title: title, children: (context) => networkNoticeCards(context, notice)),
  );
}

/// The heading and the intro of [notice] on one card, then a card for each section.
List<Widget> networkNoticeCards(BuildContext context, NetworkNotice notice) => [
  ModernCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        ModernText(notice.heading, size: 18, bold: true, maxLines: 3),
        ModernText(
          'Not available on this network',
          maxLines: 2,
          color: SailTheme.of(context).colors.textSecondary,
        ),
        ModernText(notice.intro, maxLines: 20),
      ],
    ),
  ),
  for (final (title, body) in notice.sections) ModernCard(title: title, child: ModernText(body, maxLines: 20)),
];

/// The text a page shows on a network that does not serve it: a heading, an intro, then titled sections.
class NetworkUnavailableBody extends StatelessWidget {
  final String heading;
  final String intro;
  final List<(String, String)> sections;

  const NetworkUnavailableBody({super.key, required this.heading, required this.intro, required this.sections});

  @override
  Widget build(BuildContext context) {
    final phone = SailStyleValues.phoneLayout(context);
    final sectionGap = SailSpacing(phone ? SailStyleValues.padding12 : SailStyleValues.padding20);
    final titleGap = SailSpacing(phone ? SailStyleValues.padding04 : SailStyleValues.padding08);

    return Padding(
      padding: phone
          ? const EdgeInsets.only(top: SailStyleValues.padding04)
          : const EdgeInsets.all(SailStyleValues.padding20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          phone ? SailText.primary16(heading, bold: true) : SailText.primary20(heading),
          sectionGap,
          SailText.secondary13(intro),
          for (final (title, body) in sections) ...[
            sectionGap,
            phone ? SailText.primary13(title, bold: true) : SailText.primary15(title),
            titleGap,
            SailText.secondary13(body),
          ],
        ],
      ),
    );
  }
}
