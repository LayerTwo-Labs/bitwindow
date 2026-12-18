import { readdirSync, readFileSync } from 'node:fs';
import path from 'node:path';
import { type ArticleGroup, defaultBackground, groupName, parseArticle } from '@/lib/learn';

const articlesDir = path.join(process.cwd(), '..', 'assets', 'articles');
const imagesDir = path.join(articlesDir, 'images');
const defaultBackgroundFile = path.join(process.cwd(), '..', '..', 'sail_ui', 'assets', 'pngs', defaultBackground);

/** Reads the article groups that BitWindow ships, at build time. */
export function loadArticleGroups(): ArticleGroup[] {
  const folders = readdirSync(articlesDir, { withFileTypes: true })
    .filter((e) => e.isDirectory() && e.name !== 'images')
    .map((e) => e.name)
    .sort();
  return folders
    .map((folder) => ({
      ...groupName(folder),
      articles: readdirSync(path.join(articlesDir, folder))
        .filter((f) => f.endsWith('.mdx'))
        .sort()
        .flatMap((f) => parseArticle(readFileSync(path.join(articlesDir, folder, f), 'utf8'), `${folder}/${f}`) ?? []),
    }))
    .filter((g) => g.articles.length > 0);
}

/** The picture files the article pages show. */
export function articleImageFiles(): string[] {
  return [...readdirSync(imagesDir).filter((f) => f.endsWith('.png')), defaultBackground];
}

export function readArticleImage(file: string): Buffer {
  return readFileSync(file === defaultBackground ? defaultBackgroundFile : path.join(imagesDir, path.basename(file)));
}
