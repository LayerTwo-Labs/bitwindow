import { describe, expect, it } from 'vitest';
import { pathTreeLines, splitPath } from '@/lib/path-tree';

describe('path tree', () => {
  it('splits a path from its root', () => {
    expect(splitPath('/tmp/a/debug.log')).toEqual(['/', 'tmp', 'a', 'debug.log']);
    expect(splitPath('C:\\Users\\a.log')).toEqual(['C:\\', 'Users', 'a.log']);
  });

  it('shows each folder once, its children sorted by name', () => {
    const lines = pathTreeLines([
      { path: '/tmp/app/bitwindow/bitwindow.log', isDirectory: false },
      { path: '/tmp/app/Ecash/regtest/debug.log', isDirectory: false },
      { path: '/tmp/app/cache', isDirectory: true },
    ]).map((l) => l.text);
    expect(lines).toEqual([
      '└── /',
      '    └── tmp/',
      '        └── app/',
      '            ├── Ecash/',
      '            │   └── regtest/',
      '            │       └── debug.log',
      '            ├── bitwindow/',
      '            │   └── bitwindow.log',
      '            └── cache/',
    ]);
  });

  it('marks a Windows folder with a backslash', () => {
    expect(pathTreeLines([{ path: 'C:\\data\\logs', isDirectory: true }]).map((l) => l.text)).toEqual([
      '└── C:\\',
      '    └── data\\',
      '        └── logs\\',
    ]);
  });

  it('hides the children of a collapsed folder and keeps the folder line', () => {
    const lines = pathTreeLines(
      [
        { path: '/tmp/app/Ecash/regtest/debug.log', isDirectory: false },
        { path: '/tmp/app/cache', isDirectory: true },
      ],
      new Set(['/tmp/app/Ecash']),
    );
    expect(lines.map((l) => [l.text, l.hasChildren])).toEqual([
      ['└── /', true],
      ['    └── tmp/', true],
      ['        └── app/', true],
      ['            ├── Ecash/', true],
      ['            └── cache/', false],
    ]);
  });
});
