/** A file or a folder of a list of paths. */
export type PathEntry = { path: string; isDirectory: boolean };

/** One line of a path tree, such as "    └── debug.log". A line with children can fold them away. */
export type TreeLine = { key: string; text: string; hasChildren: boolean };

type TreeNode = { name: string; full: string; directory: boolean; children: Map<string, TreeNode> };

function separatorOf(path: string): string {
  return /^[A-Za-z]:\\/.test(path) ? '\\' : '/';
}

/** The parts of a path, the root first, such as ["/", "tmp", "debug.log"]. */
export function splitPath(path: string): string[] {
  const sep = separatorOf(path);
  const parts = path.split(sep).filter((part) => part !== '');
  if (sep === '/' && path.startsWith('/')) {
    return ['/', ...parts];
  }
  if (sep === '\\' && parts.length > 0) {
    parts[0] = `${parts[0]}\\`;
  }
  return parts;
}

function byName(a: TreeNode, b: TreeNode): number {
  return a.name < b.name ? -1 : a.name > b.name ? 1 : 0;
}

/** The lines that show the paths as a tree, each folder once, its children sorted by name. A collapsed key hides its children. */
export function pathTreeLines(entries: PathEntry[], collapsed: ReadonlySet<string> = new Set()): TreeLine[] {
  const root: TreeNode = { name: '', full: '', directory: true, children: new Map() };
  for (const entry of entries) {
    const sep = separatorOf(entry.path);
    const parts = splitPath(entry.path);
    let current = root;
    parts.forEach((part, i) => {
      const last = i === parts.length - 1;
      const full = current.full === '' ? part : current.full.endsWith(sep) ? current.full + part : current.full + sep + part;
      let child = current.children.get(part);
      if (!child) {
        child = { name: part, full, directory: !last || entry.isDirectory, children: new Map() };
        current.children.set(part, child);
      } else if (!last) {
        child.directory = true;
      }
      current = child;
    });
  }
  const lines: TreeLine[] = [];
  const walk = (node: TreeNode, prefix: string) => {
    const children = [...node.children.values()].sort(byName);
    children.forEach((child, i) => {
      const last = i === children.length - 1;
      const sep = separatorOf(child.full);
      const mark = child.directory && !child.name.endsWith(sep) ? sep : '';
      const hasChildren = child.children.size > 0;
      lines.push({ key: child.full, text: `${prefix}${last ? '└── ' : '├── '}${child.name}${mark}`, hasChildren });
      if (!collapsed.has(child.full)) {
        walk(child, `${prefix}${last ? '    ' : '│   '}`);
      }
    });
  };
  walk(root, '');
  return lines;
}
