'use client';

import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { SettingsGroup, SettingsRow, Toggle } from '@/components/settings-ui';
import { InlineError } from '@/components/ui';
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
    <div className="flex flex-col gap-4">
      <SettingsGroup title="Developer options">
        <SettingsRow
          label="Paranoid mode"
          description={paranoidModeText}
          trailing={
            <Toggle
              label="Paranoid mode"
              checked={paranoid.data?.enabled ?? false}
              disabled={!paranoid.data}
              onChange={(on) => void set(on)}
            />
          }
        >
          <InlineError>{error ?? (paranoid.error ? errorText(paranoid.error) : null)}</InlineError>
        </SettingsRow>
      </SettingsGroup>
    </div>
  );
}
