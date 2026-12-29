import { afterEach, describe, expect, it, vi } from 'vitest';

afterEach(() => {
  vi.unstubAllGlobals();
  vi.resetModules();
  document.body.innerHTML = '';
});

async function load() {
  return (await import('@/lib/haptic')).haptic;
}

describe('haptic', () => {
  it('vibrates for 10 ms where the browser can vibrate', async () => {
    const vibrate = vi.fn(() => true);
    vi.stubGlobal('navigator', { ...navigator, vibrate });
    const haptic = await load();
    haptic();
    expect(vibrate).toHaveBeenCalledWith(10);
    expect(document.querySelector('input[switch]')).toBeNull();
  });

  it('clicks one hidden switch label where the browser cannot vibrate', async () => {
    vi.stubGlobal('navigator', { ...navigator, vibrate: undefined });
    const haptic = await load();
    const clicks = vi.fn();
    document.addEventListener('click', clicks);
    haptic();
    haptic();
    document.removeEventListener('click', clicks);
    const labels = document.querySelectorAll('label');
    expect(labels).toHaveLength(1);
    const input = labels[0].querySelector('input');
    expect(input?.type).toBe('checkbox');
    expect(input?.hasAttribute('switch')).toBe(true);
    expect(clicks.mock.calls.some(([e]) => (e as Event).target === labels[0])).toBe(true);
  });
});
