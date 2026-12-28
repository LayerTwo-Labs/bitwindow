'use client';

import { useSyncExternalStore } from 'react';
import { Select } from '@/components/modern/field';
import { SettingsGroup } from '@/components/settings-ui';
import {
  defaultAppearance,
  type FontChoice,
  readAppearance,
  storeAppearance,
  subscribeAppearance,
  type ThemeMode,
} from '@/lib/appearance';
import { useNetwork } from '@/lib/queries';
import { type CoinUnit, storeUnit, useCoinUnit } from '@/lib/unit';

export function useAppearance() {
  return useSyncExternalStore(subscribeAppearance, readAppearance, () => defaultAppearance);
}

const modes: { value: ThemeMode; label: string }[] = [
  { value: 'light', label: 'Light' },
  { value: 'dark', label: 'Dark' },
  { value: 'system', label: 'System' },
];

const fonts: { value: FontChoice; label: string }[] = [
  { value: 'sans', label: 'Special Gothic' },
  { value: 'mono', label: 'IBM Plex Mono' },
];

export function SettingsAppearance() {
  const appearance = useAppearance();
  const { ticker } = useNetwork();
  const unit = useCoinUnit();
  return (
    <>
      <SettingsGroup title="Theme">
        <div className="py-2">
          <Select<ThemeMode>
            label="Mode"
            detail="Switch between light and dark"
            options={modes}
            selected={appearance.theme}
            onChange={(theme) => storeAppearance({ ...appearance, theme })}
          />
        </div>
      </SettingsGroup>
      <SettingsGroup title="Text">
        <div className="py-2">
          <Select<FontChoice>
            label="Font"
            options={fonts}
            selected={appearance.font}
            onChange={(font) => storeAppearance({ ...appearance, font })}
          />
        </div>
      </SettingsGroup>
      <SettingsGroup title="Amounts">
        <div className="py-2">
          <Select<CoinUnit>
            label="Unit"
            detail="How the app shows amounts"
            options={[
              { value: 'coin', label: ticker.symbol },
              { value: 'subunit', label: ticker.subunitLabel },
            ]}
            selected={unit}
            onChange={storeUnit}
          />
        </div>
      </SettingsGroup>
    </>
  );
}
