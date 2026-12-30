import { describe, expect, it } from 'vitest';
import { walletAvatarBackground, walletGradientFromId } from '@/lib/wallet-gradient';

describe('walletAvatarBackground', () => {
  it('turns the saved gradient into CSS', () => {
    const json = JSON.stringify({ colors: ['ff0000', '#00ff00'], stops: [0, 1], center_x: 0, center_y: -1, radius: 0.5 });
    expect(walletAvatarBackground(json, 'w1', 40)).toBe('radial-gradient(circle 20px at 50% 0%, #ff0000 0%, #00ff00 100%)');
  });

  it('gives a wallet with no valid saved gradient the same gradient from its id each time', () => {
    const derived = walletAvatarBackground('', 'w1', 40);
    expect(derived).toMatch(/^radial-gradient\(circle [\d.]+px at [\d.]+% [\d.]+%, #[0-9A-F]{6} 0%, #[0-9A-F]{6} 40%, #[0-9A-F]{6} 100%\)$/);
    for (const bad of ['', '{"colors":[]}', 'not json', '{"picture_path":"a.png"}']) {
      expect(walletAvatarBackground(bad, 'w1', 40)).toBe(derived);
    }
    expect(walletGradientFromId('w1')).toEqual(walletGradientFromId('w1'));
    expect(walletAvatarBackground('', 'w2', 40)).not.toBe(derived);
  });
});
