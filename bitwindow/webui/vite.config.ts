import { execSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { readdirSync, readFileSync } from 'node:fs';
import path from 'node:path';
import { defineConfig, loadEnv, type Plugin } from 'vite';
import { appearanceBootScript } from './src/lib/appearance.ts';
import { learnImagesPath } from './src/lib/learn-assets.ts';
import { articleImageFiles, readArticleImage } from './src/lib/learn-files.ts';
import { rootTitle, routePath } from './src/lib/route-table.ts';

const assetsDir = 'assets';

const git = (args: string) => execSync(`git ${args}`, { encoding: 'utf8' }).trim();

function buildEnv(mode: string): Record<string, string | undefined> {
  const pubspec = readFileSync(path.join(process.cwd(), '..', 'pubspec.yaml'), 'utf8');
  const version = /^version: (.+)$/m.exec(pubspec)?.[1].trim() ?? '';
  const env = loadEnv(mode, process.cwd(), 'NEXT_PUBLIC_');
  return {
    NEXT_PUBLIC_BITWINDOW_MODE: env.NEXT_PUBLIC_BITWINDOW_MODE,
    NEXT_PUBLIC_GATEWAY_URL: env.NEXT_PUBLIC_GATEWAY_URL,
    NEXT_PUBLIC_BITWINDOW_CHAINS: env.NEXT_PUBLIC_BITWINDOW_CHAINS,
    NEXT_PUBLIC_APP_NAME: 'bitwindow',
    NEXT_PUBLIC_APP_VERSION: `v${version} (${git('rev-parse --short HEAD')})`,
    NEXT_PUBLIC_BUILD_DATE: new Date().toISOString().replace(/\.\d{3}Z$/, 'Z'),
    NEXT_PUBLIC_COMMIT: git('rev-parse HEAD'),
  };
}

/** Sets the saved theme and font before the first paint, from a file: the CSP allows no inline script. */
function appearanceScript(): Plugin {
  const hash = createHash('sha256').update(appearanceBootScript).digest('hex').slice(0, 10);
  const fileName = `${assetsDir}/appearance-${hash}.js`;
  return {
    name: 'appearance-script',
    configureServer(server) {
      server.middlewares.use(`/${fileName}`, (_req, res) => {
        res.setHeader('Content-Type', 'text/javascript');
        res.end(appearanceBootScript);
      });
    },
    transformIndexHtml: () => [{ tag: 'script', attrs: { src: `/${fileName}` }, injectTo: 'head' }],
    generateBundle() {
      this.emitFile({ type: 'asset', fileName, source: appearanceBootScript });
    },
  };
}

/** Serves and writes the article pictures at their fixed paths. */
function learnImages(): Plugin {
  return {
    name: 'learn-images',
    configureServer(server) {
      server.middlewares.use(learnImagesPath, (req, res, next) => {
        const file = decodeURIComponent((req.url ?? '').replace(/^\/|\?.*$/g, ''));
        if (!articleImageFiles().includes(file)) {
          next();
          return;
        }
        res.setHeader('Content-Type', 'image/png');
        res.end(readArticleImage(file));
      });
    },
    generateBundle() {
      for (const file of articleImageFiles()) {
        this.emitFile({
          type: 'asset',
          fileName: `${learnImagesPath.slice(1)}/${file}`,
          source: readArticleImage(file),
        });
      }
    },
  };
}

const escapeHtml = (text: string) => text.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');

/** Writes 404.html and a copy of index.html for each page, such as send.html, with the title of the page. */
function pageFiles(): Plugin {
  return {
    name: 'page-files',
    generateBundle: {
      order: 'post',
      handler(_options, bundle) {
        const index = bundle['index.html'];
        if (!index || index.type !== 'asset' || typeof index.source !== 'string') {
          throw new Error('the bundle has no index.html');
        }
        const shell = index.source;
        const rootTag = `<title>${rootTitle}</title>`;
        if (!shell.includes(rootTag)) {
          throw new Error(`index.html has no ${rootTag}`);
        }
        this.emitFile({ type: 'asset', fileName: '404.html', source: shell });
        const files = readdirSync('src/app', { recursive: true, encoding: 'utf8' }).filter(
          (f) => path.basename(f) === 'page.tsx',
        );
        for (const file of files) {
          const route = routePath(`/src/app/${file.split(path.sep).join('/')}`);
          if (route === '/') {
            continue;
          }
          const source = readFileSync(path.join('src/app', file), 'utf8');
          const title = /^export const title = '([^'\\]+)';$/m.exec(source)?.[1] ?? rootTitle;
          if (title === rootTitle && /\bexport const title\b/.test(source)) {
            throw new Error(`src/app/${file}: write the title as a plain string`);
          }
          this.emitFile({
            type: 'asset',
            fileName: `${route.slice(1)}.html`,
            source: shell.replace(rootTag, `<title>${escapeHtml(title)}</title>`),
          });
        }
      },
    },
  };
}

export default defineConfig(({ mode }) => ({
  define: Object.fromEntries(
    Object.entries(buildEnv(mode)).map(([name, value]) => [
      `process.env.${name}`,
      value === undefined ? 'undefined' : JSON.stringify(value),
    ]),
  ),
  resolve: { alias: { '@': path.resolve(import.meta.dirname, 'src') } },
  oxc: { jsx: { runtime: 'automatic' } },
  plugins: [appearanceScript(), learnImages(), pageFiles()],
  server: { fs: { allow: ['../..'] } },
  worker: { format: 'es' },
  build: {
    outDir: 'out',
    emptyOutDir: true,
    assetsDir,
    assetsInlineLimit: 0,
    sourcemap: false,
    target: 'es2022',
    chunkSizeWarningLimit: 1024,
    rolldownOptions: {
      onwarn(warning, warn) {
        if (warning.code !== 'MODULE_LEVEL_DIRECTIVE') {
          warn(warning);
        }
      },
    },
  },
}));
