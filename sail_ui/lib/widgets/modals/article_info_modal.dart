import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:sail_ui/sail_ui.dart';

void showArticleDetails(
  BuildContext context,
  Article article,
  String groupTitle,
) {
  final theme = SailTheme.of(context);
  if (!theme.isClassic) {
    unawaited(
      ModernColumns.show(
        context,
        (context, close) => ModernPanel(title: groupTitle, close: close, children: [ArticleBody(article)]),
      ),
    );
    return;
  }

  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: theme.colors.backgroundSecondary,
    useSafeArea: true,
    constraints: BoxConstraints(
      maxHeight: MediaQuery.of(context).size.height * 0.9,
      maxWidth: 700,
    ),
    builder: (context) {
      return SelectionArea(
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.only(
                left: SailStyleValues.padding20,
                right: SailStyleValues.padding20,
                top: SailStyleValues.padding20,
                bottom: SailStyleValues.padding10,
              ),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: theme.colors.background, width: 1),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const SizedBox(width: 80), // Balance the header
                  Expanded(
                    child: Center(
                      child: SailText.primary15(groupTitle, bold: true),
                    ),
                  ),
                  SizedBox(
                    width: 80, // Match left spacing
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: SailButton(
                        label: 'Done',
                        variant: ButtonVariant.ghost,
                        onPressed: () async => Navigator.of(context).pop(),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            // Content
            Expanded(
              child: SingleChildScrollView(
                child: SailColumn(
                  spacing: 0,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Content below image - with padding
                    SailPadding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: SailStyleValues.padding20,
                        vertical: SailStyleValues.padding20,
                      ),
                      child: SailColumn(
                        spacing: 0,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ArticleBody(article),
                          const SailSpacing(SailStyleValues.padding40),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// The author, the title and the text of an article.
class ArticleBody extends StatelessWidget {
  final Article article;

  const ArticleBody(this.article, {super.key});

  @override
  Widget build(BuildContext context) {
    final theme = SailTheme.of(context);
    TextStyle style(TextStyle base) =>
        base.copyWith(color: theme.colors.text, fontFamily: theme.isClassic ? null : theme.chrome.textFamily());
    return SailColumn(
      spacing: 0,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Author (if present)
        if (article.author != null) ...[
          Row(
            children: [
              if (article.authorImage != null)
                Container(
                  width: 40,
                  height: 40,
                  margin: const EdgeInsets.only(
                    right: SailStyleValues.padding12,
                  ),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    image: DecorationImage(
                      image: AssetImage(article.authorImage!),
                      fit: BoxFit.cover,
                      alignment: Alignment.topCenter,
                    ),
                  ),
                ),
              SailText.secondary13(article.author!),
            ],
          ),
          SailSpacing(SailStyleValues.padding16),
        ],
        // Title
        if (theme.isClassic)
          SailText.primary24(article.title, bold: true)
        else
          ModernText(article.title, size: 24, bold: true, maxLines: 10),
        SailSpacing(SailStyleValues.padding20),
        // Content
        MarkdownBody(
          data: article.markdown,
          styleSheet: MarkdownStyleSheet(
            p: style(SailStyleValues.fifteen),
            h1: style(SailStyleValues.twentyFour),
            h2: style(SailStyleValues.twentyFour),
            h3: style(SailStyleValues.twenty),
            listBullet: style(SailStyleValues.fifteen),
            listBulletPadding: const EdgeInsets.only(
              bottom: 20,
            ),
            pPadding: const EdgeInsets.only(bottom: 20),
            h1Padding: const EdgeInsets.only(
              top: SailStyleValues.padding16,
              bottom: 0,
            ),
            h2Padding: const EdgeInsets.only(
              top: SailStyleValues.padding16,
              bottom: 0,
            ),
            h3Padding: const EdgeInsets.only(
              top: SailStyleValues.padding16,
              bottom: 0,
            ),
            blockquoteDecoration: BoxDecoration(
              color: Colors.transparent,
              borderRadius: context.sailTheme.chrome.radius,
            ),
            codeblockDecoration: BoxDecoration(
              color: SailColorScheme.blackLighter,
              borderRadius: context.sailTheme.chrome.radius,
            ),
            code: SailStyleValues.thirteen.copyWith(
              color: SailColorScheme.white,
              fontFamily: SailFonts.mono,
            ),
            codeblockPadding: const EdgeInsets.all(16),
          ),
          onTapLink: (_, href, _) async {
            if (href == null) {
              return;
            }
            await openUrl(Uri.parse(href));
          },
        ),
      ],
    );
  }
}

/// Minutes to read [text] at 200 words a minute, at least 1.
int readTimeMinutes(String text) {
  final words = RegExp(r'\S+').allMatches(text).length;
  final minutes = (words / 200).ceil();
  return minutes < 1 ? 1 : minutes;
}

String expectedReadTime(String markdown) => compactDuration(Duration(minutes: readTimeMinutes(markdown)));

class Article {
  final String title;
  final String markdown;
  final String filename;
  final String? background;
  final String? author;
  final String? authorImage;

  Article({
    required this.title,
    required this.markdown,
    required this.filename,
    this.background,
    this.author,
    this.authorImage,
  });
}

class ArticleGroup {
  final String title;
  final String subtitle;
  final List<Article> articles;

  ArticleGroup({
    required this.title,
    required this.subtitle,
    required this.articles,
  });
}
