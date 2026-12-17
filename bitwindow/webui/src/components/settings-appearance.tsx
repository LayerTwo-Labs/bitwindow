'use client';

import { useSyncExternalStore } from 'react';
import { CircleHalfIcon, MoonIcon, SunIcon } from '@/components/icons';
import { Select, SettingsGroup, SettingsRow } from '@/components/settings-ui';
import { IconButton } from '@/components/ui';
import {
  defaultAppearance,
  type FontChoice,
  nextTheme,
  readAppearance,
  storeAppearance,
  subscribeAppearance,
  type ThemeMode,
} from '@/lib/appearance';

const themeLabel: Record<ThemeMode, string> = { system: 'System theme', light: 'Light theme', dark: 'Dark theme' };

export function useAppearance() {
  return useSyncExternalStore(subscribeAppearance, readAppearance, () => defaultAppearance);
}

export function SettingsAppearance() {
  const appearance = useAppearance();
  const Icon = appearance.theme === 'system' ? CircleHalfIcon : appearance.theme === 'light' ? SunIcon : MoonIcon;
  return (
    <div className="flex flex-col gap-4">
      <SettingsGroup title="Theme">
        <SettingsRow
          label="Mode"
          description="Switch between light and dark"
          trailing={
            <IconButton
              label={themeLabel[appearance.theme]}
              className="h-9 w-9"
              onClick={() => storeAppearance({ ...appearance, theme: nextTheme(appearance.theme) })}
            >
              <Icon size={18} />
            </IconButton>
          }
        />
      </SettingsGroup>
      <SettingsGroup title="Text">
        <SettingsRow
          label="Font"
          trailing={
            <Select<FontChoice>
              label="Font"
              value={appearance.font}
              options={[
                { value: 'sans', label: 'Special Gothic' },
                { value: 'mono', label: 'IBM Plex Mono' },
              ]}
              onChange={(font) => storeAppearance({ ...appearance, font })}
            />
          }
        />
      </SettingsGroup>
    </div>
  );
}
