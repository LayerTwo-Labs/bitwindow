'use client';

import { useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { copyLabel, useCopy } from '@/components/modern/copy';
import type { ModernIconName } from '@/components/modern/icon';
import { ListCard, Panel, ToolPage } from '@/components/modern/page';
import {
  Amount,
  CardError,
  Empty,
  FormError,
  Button as ModernButton,
  Card as ModernCard,
  Row,
  SwitchRow,
} from '@/components/modern/parts';
import { WalletManagerService, type WalletMetadata } from '@/gen/walletmanager/v1/walletmanager_pb';
import { slotIconName } from '@/lib/chain-icons';
import { publicMode } from '@/lib/mode';
import { useBinaries, useNetwork, useWallets } from '@/lib/queries';
import { useClient } from '@/lib/rpc';
import { type Starter, starterMnemonicText, startersOf } from '@/lib/sidechain-admin';
import { sidechainsOnNetwork } from '@/lib/sidechains';


/** Reads the starter wallet from WatchWalletData. */
async function readStarterWallet(wallet: ReturnType<typeof useClient<typeof WalletManagerService>>): Promise<WalletMetadata> {
  const abort = new AbortController();
  try {
    for await (const message of wallet.watchWalletData({}, { signal: abort.signal })) {
      const found = message.wallets.find((w) => w.isStarter) ?? message.wallets[0];
      if (!found) {
        throw new Error('No wallet');
      }
      return found;
    }
    throw new Error('The wallet stream ended with no data');
  } finally {
    abort.abort();
  }
}

const seedWarnings: { icon: ModernIconName; text: string }[] = [
  { icon: 'triangleAlert', text: 'Anyone with this seed phrase can steal ALL your funds' },
  { icon: 'eyeOff', text: 'Never share this seed phrase with anyone, ever' },
  { icon: 'eye', text: 'Make sure no cameras, phones, or observers can see your screen' },
  { icon: 'stop', text: 'Disable screen recording and screenshot tools' },
  { icon: 'lock', text: 'Be in a secure, private location before proceeding' },
];
const understoodRiskText = 'I understand that anyone with this seed phrase can steal my funds';
const verifiedPlaceText = 'I have verified this is a secure, private environment';
const seedPassphraseText =
  'This seed uses a passphrase. Keep the passphrase with these words. The words alone restore a different wallet.';

function starterIcon(s: Starter): ModernIconName {
  if (s.layer === 1) {
    return 'coins';
  }
  return s.layer === 2 && s.slot !== null ? slotIconName(s.slot) : 'wallet';
}

/** The seed phrases of the starter wallet, by layer. */
export function StartersPage() {
  const wallets = useWallets();
  const binaries = useBinaries();
  const network = useNetwork();
  const [loaded, setLoaded] = useState<WalletMetadata | null>(null);
  const [selected, setSelected] = useState<string | null>(null);
  const list = wallets.data?.wallets ?? [];
  const starterWallet = list.find((w) => w.isStarter) ?? list[0];
  const walletName = starterWallet ? starterWallet.name || starterWallet.id : null;
  const starters = startersOf(loaded ?? undefined, binaries.data ?? [], sidechainsOnNetwork(network.id)).filter(
    (s) => !publicMode || s.layer === null,
  );
  const has = (s: Starter) => !loaded || s.mnemonic !== null;
  const layers: { title: string; rows: Starter[] }[] = [
    { title: 'Master', rows: starters.filter((s) => s.layer === null) },
    { title: 'Layer 1', rows: starters.filter((s) => s.layer === 1) },
    { title: 'Layer 2', rows: starters.filter((s) => s.layer === 2) },
  ];
  const open = selected === null ? undefined : starters.find((s) => s.name === selected);
  return (
    <ToolPage
      title="Starters"
      panel={
        open && (
          <SeedPanel
            key={open.name}
            starter={open}
            wallet={loaded}
            onLoaded={setLoaded}
            onForget={() => setLoaded(null)}
            onClose={() => {
              setLoaded(null);
              setSelected(null);
            }}
          />
        )
      }
    >
      {publicMode && (
        <p className="text-[14px] leading-[1.25] text-ink-2">
          Your keys are backed up and encrypted with your passkey. Back up your seed words to not lose your money if you lose your passkey.
        </p>
      )}
      {wallets.error && (
        <ModernCard>
          <CardError error={errorText(wallets.error)} />
        </ModernCard>
      )}
      {layers
        .filter((layer) => layer.rows.length > 0)
        .map((layer) => (
          <ListCard
            key={layer.title}
            title={layer.title}
            trailing={
              layer.title === 'Master' && walletName ? (
                <span className="text-[14px] leading-[1.25] text-ink-2">{`Wallet: ${walletName}`}</span>
              ) : undefined
            }
            empty=""
          >
            {layer.rows.map((s) => (
              <Row
                key={s.name}
                icon={starterIcon(s)}
                title={s.name}
                subtitle={loaded ? starterMnemonicText(s, false) : '••••••••••••'}
                trailing={has(s) ? <Amount value="Reveal" /> : <span />}
                chevron={has(s)}
                onClick={has(s) ? () => setSelected(s.name) : null}
                dim={false}
              />
            ))}
          </ListCard>
        ))}
    </ToolPage>
  );
}

/** The warnings, then the words of one starter. The wallet loads at the first Reveal or Copy. */
function SeedPanel({
  starter,
  wallet,
  onLoaded,
  onForget,
  onClose,
}: {
  starter: Starter;
  wallet: WalletMetadata | null;
  onLoaded: (wallet: WalletMetadata) => void;
  /** Drops the loaded seeds. */
  onForget: () => void;
  onClose: () => void;
}) {
  const client = useClient(WalletManagerService);
  const binaries = useBinaries();
  const network = useNetwork();
  const [understood, setUnderstood] = useState(false);
  const [verified, setVerified] = useState(false);
  const [revealed, setRevealed] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const confirmed = understood && verified;

  const mnemonicOf = async (): Promise<string | null> => {
    let read = wallet;
    if (read === null) {
      read = await readStarterWallet(client);
      onLoaded(read);
    }
    return (
      startersOf(read, binaries.data ?? [], sidechainsOnNetwork(network.id)).find((s) => s.name === starter.name)
        ?.mnemonic ?? null
    );
  };
  const reveal = async () => {
    setBusy(true);
    setError(null);
    try {
      await mnemonicOf();
      setRevealed(true);
    } catch (err) {
      setError(errorText(err));
    }
    setBusy(false);
  };
  const { copy, copied } = useCopy(setError);
  const hide = () => {
    onForget();
    setRevealed(false);
    setUnderstood(false);
    setVerified(false);
  };

  if (wallet !== null && starter.mnemonic === null) {
    return (
      <Panel title={starter.name} onClose={onClose}>
        <Empty>No starter generated</Empty>
      </Panel>
    );
  }
  const shown = revealed && starter.mnemonic !== null;
  return (
    <Panel
      title={shown ? starter.name : `Reveal ${starter.name}`}
      onClose={onClose}
      busy={busy}
      footer={
        <div className="flex flex-col gap-3">
          <FormError error={error} />
          {shown ? (
            <ModernButton label="Hide" onClick={hide} />
          ) : (
            <ModernButton label="Reveal" loading={busy} onClick={confirmed ? () => void reveal() : null} />
          )}
          <ModernButton
            label={copyLabel(copied !== null, 'Copy')}
            icon={copied !== null ? 'check' : undefined}
            secondary
            onClick={confirmed ? () => copy(mnemonicOf()) : null}
          />
        </div>
      }
    >
      {shown ? (
        <p className="text-[20px] leading-[1.35] break-words select-text">{starter.mnemonic}</p>
      ) : (
        seedWarnings.map((w, i) => (
          <Row key={w.text} icon={w.icon} accent={i === 0} title={w.text} titleLines={3} trailing={<span />} onClick={null} dim={false} />
        ))
      )}
      {wallet !== null && starter.hasPassphrase && (
        <Row icon="key" accent title={seedPassphraseText} titleLines={6} trailing={<span />} onClick={null} dim={false} />
      )}
      {!shown && (
        <>
          <SwitchRow icon="check" title={understoodRiskText} value={understood} onChange={setUnderstood} />
          <SwitchRow icon="shield" title={verifiedPlaceText} value={verified} onChange={setVerified} />
        </>
      )}
    </Panel>
  );
}
