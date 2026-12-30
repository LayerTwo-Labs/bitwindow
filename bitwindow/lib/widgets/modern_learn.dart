import 'package:bitwindow/pages/learn_page.dart';
import 'package:bitwindow/pages/root_page.dart';
import 'package:flutter/material.dart';
import 'package:sail_ui/sail_ui.dart';
import 'package:sail_ui/widgets/core/cover_image.dart';

/// The articles in groups, then the crypto tools.
class ModernLearnPage extends StatelessWidget {
  static const _tools = {
    'Hash Calculator': SailSVGAsset.badgeCheck,
    'Merkle Tree': SailSVGAsset.layers,
    'Converter': SailSVGAsset.arrowRightLeft,
    'HD Wallet Explorer': SailSVGAsset.wallet,
  };

  const ModernLearnPage({super.key});

  @override
  Widget build(BuildContext context) => ViewModelBuilder<LearnPageViewModel>.reactive(
    viewModelBuilder: LearnPageViewModel.new,
    builder: (context, model, _) => ModernToolPage(
      title: LearnPage.learnSubtabLabel,
      children: (_) => [
        for (final group in model.groups)
          if (group.articles.isNotEmpty)
            ModernListSliver(
              title: group.title,
              top: group.subtitle.isEmpty
                  ? null
                  : Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: ModernText(
                        group.subtitle,
                        size: 14,
                        color: SailTheme.of(context).colors.textSecondary,
                        maxLines: 2,
                      ),
                    ),
              emptyText: '',
              itemCount: group.articles.length,
              itemBuilder: (_, i) => _ArticleRow(group: group.title, article: group.articles[i]),
            ),
        ModernCard(
          title: 'Tools',
          child: Column(
            children: [
              for (final MapEntry(key: label, value: icon) in _tools.entries)
                ModernRow(icon: icon, title: label, onTap: () async => LearnPage.openSubtab(label)),
              ModernRow(
                icon: SailSVGAsset.iconInfo,
                title: 'Decode Transaction',
                onTap: () async => openWalletSubtab('Decode Transaction'),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _ArticleRow extends StatelessWidget {
  final String group;
  final Article article;

  const _ArticleRow({required this.group, required this.article});

  @override
  Widget build(BuildContext context) => ModernRow(
    leading: ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox.square(
        dimension: 44,
        child: CoverImage(
          article.background == null
              ? AssetImage(SailPNGAsset.articleBeginner.toAssetPath(), package: 'sail_ui')
              : AssetImage(article.background!),
        ),
      ),
    ),
    title: article.title,
    titleLines: 2,
    subtitle: 'Read time: ${expectedReadTime(article.markdown)}',
    onTap: () => ModernColumns.show(
      context,
      id: 'article_${article.filename}',
      phonePage: true,
      (_, close) => ModernPanel(
        title: group,
        close: close,
        children: [SelectionArea(child: ArticleBody(article))],
      ),
    ),
  );
}
