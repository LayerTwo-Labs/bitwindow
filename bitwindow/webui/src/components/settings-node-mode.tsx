'use client';

import { useQueryClient } from '@tanstack/react-query';
import { useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { ConfirmPanel } from '@/components/modern/ask';
import { Field } from '@/components/modern/field';
import { Panel } from '@/components/modern/page';
import { Button, FormError, SwitchRow } from '@/components/modern/parts';
import { useSettingsAsk } from '@/components/settings';
import { SettingsGroup, SettingsRow } from '@/components/settings-ui';
import { BitcoinConfService } from '@/gen/orchestrator/v1/bitcoin_conf_pb';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { NodeMode, WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { keys, useNetwork, useNodeMode, useWallets } from '@/lib/queries';
import { useClient } from '@/lib/rpc';
import {
  activeWalletNeedsCore,
  dataDirPrompt,
  fullModeNeedsDataDir,
  lightModeStopsCore,
  nodeModeConfirm,
  nodeModeDescription,
  usesEnforcer,
} from '@/lib/settings';

/** The text and the path field of the data directory step. */
export function DataDirFields({
  networkName,
  path,
  onPath,
  busy,
}: {
  networkName: string;
  path: string;
  onPath: (path: string) => void;
  busy: boolean;
}) {
  return (
    <>
      <p className="text-[16px] leading-[1.25] whitespace-pre-line">{dataDirPrompt(networkName)}</p>
      <div className="h-3" />
      <Field label="Data Directory" placeholder="/path/to/bitcoin-data" value={path} readOnly={busy} onChange={onPath} />
    </>
  );
}

type Chosen = { network: string; path: string };

/** Switches the node mode, with the data directory that full mode asks for first. */
function useNodeModeSwitch(remoteEnforcerAvailable: boolean) {
  const wallet = useClient(WalletManagerService);
  const conf = useClient(BitcoinConfService);
  const orchestrator = useClient(OrchestratorService);
  const queryClient = useQueryClient();
  /** Null when the switch is done. Else the data directory that full mode needs first. */
  return async (toFull: boolean, chosenDir: Chosen | null): Promise<Chosen | null> => {
    const next = toFull ? NodeMode.FULL : NodeMode.LIGHT;
    if (toFull) {
      if (chosenDir) {
        await conf.setBitcoinConfigDataDir({ dataDir: chosenDir.path.trim(), network: chosenDir.network });
      }
      const config = await conf.getBitcoinConfig({});
      if (fullModeNeedsDataDir(config)) {
        return { network: config.network, path: '' };
      }
    }
    await wallet.setNodeMode({ mode: next });
    if (usesEnforcer(next, remoteEnforcerAvailable)) {
      const config = toFull ? await conf.getBitcoinConfig({}) : null;
      if (!config?.mustSelectDatadir) {
        await orchestrator.startWithL1({ target: 'enforcer' });
      }
    }
    await queryClient.invalidateQueries({ queryKey: keys.nodeMode });
    return null;
  };
}

function DataDirPanel({
  start,
  networkName,
  run,
  onClose,
}: {
  start: Chosen;
  networkName: string;
  run: (dir: Chosen) => Promise<Chosen | null>;
  onClose: () => void;
}) {
  const [dir, setDir] = useState(start);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const submit = async () => {
    setBusy(true);
    setError(null);
    try {
      if ((await run(dir)) === null) {
        onClose();
        return;
      }
    } catch (err) {
      setError(errorText(err));
    }
    setBusy(false);
  };
  return (
    <Panel
      title="Configure Data Directory"
      onClose={onClose}
      busy={busy}
      footer={
        <>
          <FormError error={error} />
          <Button label="Continue" loading={busy} onClick={dir.path.trim() === '' ? null : () => void submit()} />
        </>
      }
    >
      <DataDirFields networkName={networkName} path={dir.path} onPath={(path) => setDir({ ...dir, path })} busy={busy} />
    </Panel>
  );
}

export function SettingsNodeMode() {
  const nodeMode = useNodeMode();
  const wallets = useWallets();
  const network = useNetwork();
  const ask = useSettingsAsk();
  const [error, setError] = useState<string | null>(null);
  const mode = nodeMode.data?.mode ?? NodeMode.UNSPECIFIED;
  const isFull = mode === NodeMode.FULL;
  const remote = nodeMode.data?.remoteEnforcerAvailable ?? false;
  const lightAvailable = nodeMode.data?.lightModeAvailable ?? true;
  const run = useNodeModeSwitch(remote);

  const switchTo = (toFull: boolean) => {
    if (!toFull && activeWalletNeedsCore(wallets.data?.wallets ?? [], wallets.data?.activeWalletId)) {
      setError(lightModeStopsCore);
      return;
    }
    setError(null);
    const confirm = nodeModeConfirm(toFull, remote);
    let needDir: Chosen | null = null;
    ask.ask(
      <ConfirmPanel
        title={confirm.title}
        text={confirm.text}
        action="Switch"
        onClose={ask.close}
        onConfirm={async () => {
          needDir = await run(toFull, null);
        }}
        onDone={() =>
          ask.ask(
            needDir && (
              <DataDirPanel start={needDir} networkName={network.name} run={(dir) => run(true, dir)} onClose={ask.close} />
            ),
          )
        }
      >
        <p className="text-[16px] leading-[1.25]">No wallet and no key is deleted.</p>
      </ConfirmPanel>,
    );
  };

  return (
    <SettingsGroup title="Node Mode" description={nodeModeDescription(remote)}>
      <SwitchRow
        title="Full Node"
        subtitle="Runs Bitcoin Core and the enforcer locally. Uses about 1 TB of disk."
        value={isFull}
        onChange={nodeMode.data && lightAvailable ? switchTo : null}
      />
      {!lightAvailable && (
        <SettingsRow
          label="Light Mode Is Unavailable Here"
          description="This network has no remote enforcer or Bitcoin wallet server, so it uses full mode."
        />
      )}
      {nodeMode.error && (
        <SettingsRow label="Could not switch" description={errorText(nodeMode.error)} descriptionTone="error" />
      )}
      {error && <SettingsRow label="Could not switch" description={error} descriptionTone="error" />}
    </SettingsGroup>
  );
}
