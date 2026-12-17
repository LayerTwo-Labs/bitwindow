'use client';

import { useQueryClient } from '@tanstack/react-query';
import { useState } from 'react';
import { Dialog } from '@/components/dialog';
import { errorText } from '@/components/l1-overview';
import { SettingsGroup, SettingsRow, Toggle } from '@/components/settings-ui';
import { Button, FieldLabel, InlineError, TextInput } from '@/components/ui';
import { WalletPasswordField, withWalletPassword } from '@/components/wallet-password';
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
import { isWrongPassword } from '@/lib/wallet-setup';

const submitClass = 'h-[52px] w-full rounded-full text-[16px]';

/** The path field and Continue of the data directory step. */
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
      <p className="text-[13px] whitespace-pre-line text-ink-2">{dataDirPrompt(networkName)}</p>
      <div>
        <FieldLabel htmlFor="data-dir">Data directory</FieldLabel>
        <TextInput id="data-dir" value={path} readOnly={busy} onChange={(e) => onPath(e.target.value)} />
      </div>
    </>
  );
}

function SwitchModeDialog({
  toFull,
  remoteEnforcerAvailable,
  onClose,
  onFailed,
}: {
  toFull: boolean;
  remoteEnforcerAvailable: boolean;
  onClose: () => void;
  onFailed: (message: string) => void;
}) {
  const wallet = useClient(WalletManagerService);
  const conf = useClient(BitcoinConfService);
  const orchestrator = useClient(OrchestratorService);
  const queryClient = useQueryClient();
  const network = useNetwork();
  const [password, setPassword] = useState('');
  const [dataDir, setDataDir] = useState<{ network: string; path: string } | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const confirm = nodeModeConfirm(toFull, remoteEnforcerAvailable);
  const next = toFull ? NodeMode.FULL : NodeMode.LIGHT;

  const run = async (opts: { headers?: Record<string, string> }, chosenDir: { network: string; path: string } | null) => {
    if (toFull) {
      if (chosenDir) {
        await conf.setBitcoinConfigDataDir({ dataDir: chosenDir.path.trim(), network: chosenDir.network }, opts);
      }
      const config = await conf.getBitcoinConfig({}, opts);
      if (fullModeNeedsDataDir(config)) {
        return { network: config.network, path: '' };
      }
    }
    await wallet.setNodeMode({ mode: next }, opts);
    if (usesEnforcer(next, remoteEnforcerAvailable)) {
      const config = toFull ? await conf.getBitcoinConfig({}, opts) : null;
      if (!config?.mustSelectDatadir) {
        await orchestrator.startWithL1({ target: 'enforcer' }, opts);
      }
    }
    return null;
  };

  const submit = async () => {
    if (busy) {
      return;
    }
    const opts = withWalletPassword(password);
    setBusy(true);
    setError(null);
    try {
      const needDir = await run(opts, dataDir);
      if (needDir) {
        setDataDir(needDir);
        setBusy(false);
        return;
      }
    } catch (err) {
      setBusy(false);
      if (isWrongPassword(err)) {
        setPassword('');
        setDataDir(null);
        setError('Incorrect password');
        return;
      }
      if (dataDir) {
        setError(errorText(err));
        return;
      }
      onClose();
      onFailed(errorText(err));
      return;
    }
    await queryClient.invalidateQueries({ queryKey: keys.nodeMode });
    onClose();
  };

  if (dataDir) {
    return (
      <Dialog title="Configure Data Directory" onClose={onClose} onSubmit={() => void submit()} closable={!busy} className="w-[440px]">
        <DataDirFields networkName={network.name} path={dataDir.path} onPath={(path) => setDataDir({ ...dataDir, path })} busy={busy} />
        <InlineError>{error}</InlineError>
        <Button type="submit" busy={busy} disabled={dataDir.path.trim() === ''} className={submitClass}>
          Continue
        </Button>
      </Dialog>
    );
  }

  return (
    <Dialog title={confirm.title} onClose={onClose} onSubmit={() => void submit()} closable={!busy}>
      <p className="text-[13px] text-ink-2">{confirm.text}</p>
      <p className="text-[13px] text-ink-2">No wallet and no key is deleted.</p>
      <WalletPasswordField id="node-mode-password" value={password} onChange={setPassword} autoFocus readOnly={busy} />
      <InlineError>{error}</InlineError>
      <Button type="submit" busy={busy} className={submitClass}>
        Switch
      </Button>
    </Dialog>
  );
}

export function SettingsNodeMode() {
  const nodeMode = useNodeMode();
  const wallets = useWallets();
  const [error, setError] = useState<string | null>(null);
  const [dialog, setDialog] = useState<{ toFull: boolean } | null>(null);
  const mode = nodeMode.data?.mode ?? NodeMode.UNSPECIFIED;
  const isFull = mode === NodeMode.FULL;
  const remote = nodeMode.data?.remoteEnforcerAvailable ?? false;
  const lightAvailable = nodeMode.data?.lightModeAvailable ?? true;

  const switchTo = (toFull: boolean) => {
    if (!toFull && activeWalletNeedsCore(wallets.data?.wallets ?? [], wallets.data?.activeWalletId)) {
      setError(lightModeStopsCore);
      return;
    }
    setError(null);
    setDialog({ toFull });
  };

  return (
    <div className="flex flex-col gap-4">
      <SettingsGroup title="Node mode" description={nodeModeDescription(remote)}>
        <SettingsRow
          label="Full mode"
          description="Runs Bitcoin Core and the enforcer locally. Uses about 1 TB of disk."
          trailing={
            <Toggle
              label="Full mode"
              checked={isFull}
              disabled={!nodeMode.data || !lightAvailable || dialog !== null}
              onChange={switchTo}
            />
          }
        />
        {!lightAvailable && (
          <SettingsRow
            label="Light mode is unavailable here"
            description="This network has no remote enforcer or Bitcoin wallet server, so it uses full mode."
          />
        )}
        {nodeMode.error && (
          <SettingsRow label="Could not switch" description={errorText(nodeMode.error)} descriptionTone="error" />
        )}
        {error && <SettingsRow label="Could not switch" description={error} descriptionTone="error" />}
      </SettingsGroup>
      {dialog && (
        <SwitchModeDialog
          toFull={dialog.toFull}
          remoteEnforcerAvailable={remote}
          onClose={() => setDialog(null)}
          onFailed={setError}
        />
      )}
    </div>
  );
}
