import { type Article, type ArticleGroup, groupName, parseArticle } from '@/lib/learn';

const files = import.meta.glob<string>('../../../assets/articles/*/*.mdx', {
  query: '?raw',
  import: 'default',
  eager: true,
});

function groupArticles(): ArticleGroup[] {
  const folders = new Map<string, Article[]>();
  for (const key of Object.keys(files).sort()) {
    const [folder, name] = key.split('/').slice(-2);
    const article = parseArticle(files[key], `${folder}/${name}`);
    const articles = folders.get(folder) ?? [];
    folders.set(folder, article ? [...articles, article] : articles);
  }
  return [...folders]
    .filter(([, articles]) => articles.length > 0)
    .map(([folder, articles]) => ({ ...groupName(folder), articles }));
}

/** The article groups that BitWindow ships, read at build time. */
export const articleGroups: ArticleGroup[] = groupArticles();
