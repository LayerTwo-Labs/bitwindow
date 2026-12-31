import { readdirSync, readFileSync } from 'node:fs';
import path from 'node:path';
import { defaultBackground } from './learn-assets.ts';

const imagesDir = path.join(process.cwd(), '..', 'assets', 'articles', 'images');
const defaultBackgroundFile = path.join(process.cwd(), '..', '..', 'sail_ui', 'assets', 'pngs', defaultBackground);

/** The picture files the article pages show. */
export function articleImageFiles(): string[] {
  return [...readdirSync(imagesDir).filter((f) => f.endsWith('.png')), defaultBackground];
}

export function readArticleImage(file: string): Buffer {
  return readFileSync(file === defaultBackground ? defaultBackgroundFile : path.join(imagesDir, path.basename(file)));
}
