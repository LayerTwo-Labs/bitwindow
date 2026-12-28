'use client';

import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { CardError, SwitchRow } from '@/components/modern/parts';
import { SettingsGroup } from '@/components/settings-ui';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { useClient } from '@/lib/rpc';
import { paranoidModeText } from '@/lib/settings';

const paranoidKey = ['settings', 'paranoidMode'];

export function SettingsAdvanced() {
  const orchestrator = useClient(OrchestratorService);
  const queryClient = useQueryClient();
  const paranoid = useQuery({ queryKey: paranoidKey, queryFn: () => orchestrator.getParanoidMode({}) });
  const [error, setError] = useState<string | null>(null);
  const set = async (enabled: boolean) => {
    setError(null);
    try {
      await orchestrator.setParanoidMode({ enabled });
    } catch (err) {
      setError(errorText(err));
      return;
    }
    await queryClient.invalidateQueries({ queryKey: paranoidKey });
  };
  return (
    <SettingsGroup title="Developer Options">
      <SwitchRow
        title="Paranoid Mode"
        subtitle={paranoidModeText}
        value={paranoid.data?.enabled ?? false}
        onChange={paranoid.data ? (on) => void set(on) : null}
      />
      <CardError error={error ?? (paranoid.error ? errorText(paranoid.error) : null)} />
    </SettingsGroup>
  );
}
