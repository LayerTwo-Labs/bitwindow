'use client';

import { ValueRow } from '@/components/modern/parts';
import { SettingsGroup } from '@/components/settings-ui';
import { useAppBuild } from '@/lib/app-build';

/** The build of this app. */
export function SettingsAbout() {
  const build = useAppBuild();
  return (
    <SettingsGroup title="Build">
      <ValueRow label="Application" value={build.application} />
      <ValueRow label="Version" value={build.version} />
      <ValueRow label="Build Date" value={build.buildDate} />
      <ValueRow label="Commit" value={build.commit} />
    </SettingsGroup>
  );
}
