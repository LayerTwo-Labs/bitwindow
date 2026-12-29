import { describe, expect, it } from 'vitest';
import { pageInMode } from '@/lib/mode';
import { warmPaths } from '@/lib/nav';

describe('warmPaths', () => {
  it('loads nothing ahead in node mode', () => {
    expect(warmPaths('node')).toEqual([]);
  });

  it('loads every public page, the M4 Explorer and each Thunder tab ahead in public mode', () => {
    const paths = warmPaths('public');
    expect(paths).toContain('/');
    expect(paths).toContain('/send');
    expect(paths).toContain('/receive');
    expect(paths).toContain('/explorer');
    expect(paths).toContain('/learn');
    expect(paths).toContain('/chain?name=thunder');
    expect(paths).toContain('/chain?name=thunder&tab=activity');
    expect(paths).toContain('/chain?name=thunder&tab=more');
    expect(paths).toContain('/sidechains/withdrawal-admin');
    expect(paths).not.toContain('/chain');
    for (const path of paths.filter((p) => p !== '/sidechains/withdrawal-admin')) {
      expect(pageInMode(path.split('?')[0], 'public')).toBe(true);
    }
    expect(new Set(paths).size).toBe(paths.length);
  });
});
