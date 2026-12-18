'use client';

import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { PasswordConfirmDialog, SettingsGroup, SettingsRow, Toggle } from '@/components/settings-ui';
import { InlineError } from '@/components/ui';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { useClient } from '@/lib/rpc';
import { paranoidModeText } from '@/lib/settings';

const paranoidKey = ['settings', 'paranoidMode'];

export function SettingsAdvanced() {
  const orchestrator = useClient(OrchestratorService);
  const queryClient = useQueryClient();
  const paranoid = useQuery({ queryKey: paranoidKey, queryFn: () => orchestrator.getParanoidMode({}) });
  const [target, setTarget] = useState<boolean | null>(null);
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
              onChange={setTarget}
            />
          }
        >
          {paranoid.error && <InlineError>{errorText(paranoid.error)}</InlineError>}
        </SettingsRow>
      </SettingsGroup>
      {target !== null && (
        <PasswordConfirmDialog
          title="Paranoid mode"
          action={target ? 'Turn on' : 'Turn off'}
          onConfirm={async (opts) => {
            await orchestrator.setParanoidMode({ enabled: target }, opts);
            await queryClient.invalidateQueries({ queryKey: paranoidKey });
          }}
          onClose={() => setTarget(null)}
        />
      )}
    </div>
  );
}
