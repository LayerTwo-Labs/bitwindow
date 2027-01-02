import { type ReactNode, useEffect, useRef, useState, useSyncExternalStore } from 'react';
import { errorText } from '@/components/l1-overview';
import type { ModernIconName } from '@/components/modern/icon';
import { DonePanel, Panel } from '@/components/modern/page';
import { Button, Row, SumRow } from '@/components/modern/parts';
import { OtherUnit } from '@/components/modern/unit';
import { PasskeyLanding, SessionFailed, SetUpPasskeyWallet } from '@/components/passkey-landing';
import { l1Name, type Sidechain } from '@/lib/connect/active';
import { indexedDbGrants } from '@/lib/connect/grants';
import { ConnectHost } from '@/lib/connect/host';
import { type ConnectNetwork, type ConnectRequest, type ConnectResult, channel, errorCode, SiteError } from '@/lib/connect/protocol';
import { handleRequest, type Prompt } from '@/lib/connect/service';
import { vaultSiteAddresses } from '@/lib/connect/site-addresses';
import { shortId } from '@/lib/format';
import { gatewayUrl, publicMode } from '@/lib/mode';
import { useNetwork } from '@/lib/queries';
import { usePublicSession } from '@/lib/rpc';
import { forwardSend, forwardSimulate } from '@/lib/solana';
import { useMoney } from '@/lib/unit';
import type { PublicSession, PublicSessionState } from '@/lib/wallet/public-session';

/** How long the approve button stays off after the screen shows or the focus changes. */
export const armDelayMs = 500;

const signedOut = () => new SiteError(errorCode.disconnected, 'the wallet is signed out');

const l1Title = 'eCash';

/** The network of the server node, or undefined when Connect does not support it. */
async function connectNetwork(session: PublicSession): Promise<ConnectNetwork | undefined> {
  const network = await session.walletNetwork().catch(() => undefined);
  return network === 'signet' || network === 'ecash' ? network : undefined;
}

/** The /connect popup. It answers sites on signet and mainnet. */
export function ConnectPopup() {
  return publicMode ? <PublicConnect /> : <Refuse />;
}

/** Answers each request with 4900 and shows nothing. */
function Refuse() {
  useHost(async () => {
    throw signedOut();
  });
  return <main className="h-dvh bg-canvas" />;
}

function useHost(handle: (host: ConnectHost, origin: string, request: ConnectRequest) => Promise<ConnectResult>): ConnectHost | null {
  const handleRef = useRef(handle);
  handleRef.current = handle;
  const [host, setHost] = useState<ConnectHost | null>(null);
  useEffect(() => {
    const started: ConnectHost = new ConnectHost(window, (origin, request) => handleRef.current(started, origin, request));
    const stop = () => started.stop();
    started.start();
    setHost(started);
    window.addEventListener('pagehide', stop);
    return () => {
      window.removeEventListener('pagehide', stop);
      stop();
    };
  }, []);
  return host;
}

function settled(session: PublicSession): Promise<PublicSessionState> {
  return new Promise((resolve) => {
    const check = () => {
      const state = session.snapshot();
      if (state.status !== 'loading') {
        unsubscribe();
        resolve(state);
      }
    };
    const unsubscribe = session.subscribe(check);
    check();
  });
}

type Asked = { prompt: Prompt; resolve: (approved: boolean) => void; busy: boolean };

function PublicConnect() {
  const session = usePublicSession();
  const state = useSyncExternalStore(session.subscribe, session.snapshot, session.snapshot);
  const [supported, setSupported] = useState(false);
  const [asked, setAsked] = useState<Asked | null>(null);
  const [grants] = useState(() => indexedDbGrants());
  useEffect(() => {
    connectNetwork(session).then((network) => setSupported(network !== undefined));
  }, [session]);
  const host = useHost(async (current, origin, request) => {
    const network = await connectNetwork(session);
    if (network === undefined) {
      throw signedOut();
    }
    const open = await settled(session);
    if (open.status !== 'open') {
      throw signedOut();
    }
    try {
      return await handleRequest(
        {
          origin,
          network,
          walletId: open.walletId,
          wallet: open.wallet,
          grants,
          sites: vaultSiteAddresses(open.vault, open.walletId),
          solana: {
            simulate: (transaction, address) => forwardSimulate(gatewayUrl, transaction, address),
            send: (transaction) => forwardSend(gatewayUrl, transaction),
          },
          ask: (prompt) =>
            new Promise((resolve) => {
              window.focus();
              setAsked({
                prompt,
                busy: false,
                resolve: (approved) => {
                  setAsked((a) => (approved && a ? { ...a, busy: true } : null));
                  resolve(approved);
                },
              });
            }),
          onGrant: (grant) => current.emit({ channel, type: 'event', name: 'grantChanged', data: { chains: grant.chains } }),
        },
        request,
      );
    } finally {
      setAsked(null);
    }
  });
  const origin = useSyncExternalStore(
    (listener) => host?.subscribe(listener) ?? (() => {}),
    () => host?.origin(),
    () => undefined,
  );
  if (!supported || state.status === 'loading') {
    return <main className="h-dvh bg-canvas" />;
  }
  if (state.status === 'failed') {
    return <SessionFailed error={errorText(state.error)} />;
  }
  if (state.status === 'signedOut') {
    return <PasskeyLanding />;
  }
  if (state.status === 'noWallet') {
    return <SetUpPasskeyWallet />;
  }
  const walletName = state.vault.wallets().find((w) => w.id === state.walletId)?.view.name ?? '';
  return (
    <main className="flex h-dvh flex-col bg-surface">
      {asked && origin !== undefined && <Approve asked={asked} host={new URL(origin).host} walletName={walletName} />}
    </main>
  );
}

/** True after the screen shows and the window keeps the focus for armDelayMs. */
export function useArmed(key: unknown): boolean {
  const [armed, setArmed] = useState(false);
  // biome-ignore lint/correctness/useExhaustiveDependencies: each new key starts the delay again.
  useEffect(() => {
    let timer: ReturnType<typeof setTimeout> | undefined;
    const rearm = () => {
      setArmed(false);
      clearTimeout(timer);
      timer = setTimeout(() => setArmed(true), armDelayMs);
    };
    rearm();
    window.addEventListener('focus', rearm);
    window.addEventListener('blur', rearm);
    return () => {
      clearTimeout(timer);
      window.removeEventListener('focus', rearm);
      window.removeEventListener('blur', rearm);
    };
  }, [key]);
  return armed;
}

function InfoRow({ icon, title, subtitle, lines = 2 }: { icon: ModernIconName; title: string; subtitle: string; lines?: 2 | 'all' }) {
  const full = lines === 'all';
  return (
    <Row
      icon={icon}
      title={title}
      subtitle={full && subtitle !== '' ? <span className="whitespace-pre-wrap [overflow-wrap:anywhere]">{subtitle}</span> : subtitle}
      subtitleLines={lines}
      alignTop={full}
      trailing={null}
      onClick={null}
      dim={false}
    />
  );
}

function Heading({ children }: { children: ReactNode }) {
  return <h3 className="pt-4 pb-1 text-[16px] leading-[1.25] text-ink-2">{children}</h3>;
}

/** The approve screen of one prompt. */
export function Approve({ asked, host, walletName }: { asked: Asked; host: string; walletName: string }) {
  const armed = useArmed(asked.prompt);
  const reject = asked.busy ? null : () => asked.resolve(false);
  const buttons = (approveLabel: string, allowed = true) => (
    <div className="flex flex-col gap-2 pt-4">
      <Button label={approveLabel} loading={asked.busy} onClick={allowed && armed && !asked.busy ? () => asked.resolve(true) : null} />
      <Button label="Reject" secondary onClick={reject} />
    </div>
  );
  const { prompt } = asked;
  switch (prompt.kind) {
    case 'connect':
      return <ConnectSite l1={prompt.chains.includes(l1Name)} sidechains={prompt.sidechains ?? []} host={host} walletName={walletName} reject={reject} buttons={buttons('Connect')} />;
    case 'payment':
      return <ApprovePayment prompt={prompt} host={host} reject={reject} buttons={buttons('Pay')} />;
    case 'signIn':
      return (
        <Panel title="Sign In" onClose={reject} busy={asked.busy} footer={buttons('Sign In')}>
          <InfoRow icon="link" title="Requested By" subtitle={host} />
          <InfoRow icon="messageCircle" title="Statement" subtitle={prompt.statement} lines="all" />
          <InfoRow icon="fileText" title="Text to Sign" subtitle={prompt.text} lines="all" />
        </Panel>
      );
    case 'solanaTransaction':
      return <SignSolanaTransaction prompt={prompt} host={host} reject={reject} buttons={buttons('Sign', prompt.effect !== undefined)} />;
    case 'signMessage':
      return (
        <Panel title="Sign Message" onClose={reject} busy={asked.busy} footer={buttons('Sign')}>
          <InfoRow icon="arrowDownLeft" title="Address" subtitle={shortId(prompt.address, 10)} />
          <InfoRow icon="link" title="Requested By" subtitle={host} />
          <InfoRow icon="messageCircle" title="Message" subtitle={prompt.message} lines="all" />
        </Panel>
      );
  }
}

type Sheet = 'key' | 'addresses' | 'requests';

const sheets: Record<Sheet, { title: string; text: string }> = {
  key: {
    title: 'Unique Site ID Key',
    text: 'This site gets its own fixed ID key for your wallet. Each site has a different key, so sites cannot link you across sites.',
  },
  addresses: {
    title: 'Receive Addresses',
    text: 'This site can read receive addresses only for the listed chains, without asking each time. Each site gets its own addresses. They are never shared with other sites.',
  },
  requests: {
    title: 'Payments and Signatures',
    text: 'This site can ask for payments and signatures. Each request opens its own approval screen, and nothing moves without your tap. It can never see your seed or spend on its own.',
  },
};

function ConnectSite({
  l1,
  sidechains,
  host,
  walletName,
  reject,
  buttons,
}: {
  l1: boolean;
  sidechains: Sidechain[];
  host: string;
  walletName: string;
  reject: (() => void) | null;
  buttons: ReactNode;
}) {
  const [sheet, setSheet] = useState<Sheet | null>(null);
  if (sheet !== null) {
    return (
      <DonePanel title={sheets[sheet].title} onDone={() => setSheet(null)}>
        <p className="text-[16px] leading-[1.25]">{sheets[sheet].text}</p>
      </DonePanel>
    );
  }
  return (
    <Panel title="Connect Site" onClose={reject} busy={reject === null} footer={buttons}>
      <InfoRow icon="link" title="Site" subtitle={host} />
      <InfoRow icon="wallet" title="Wallet" subtitle={walletName} />
      <Heading>What This Site Can Do</Heading>
      <Row icon="key" title="Use a unique ID for this site" onClick={() => setSheet('key')} />
      <Row icon="arrowDownLeft" title="Read receive addresses for listed chains" onClick={() => setSheet('addresses')} />
      <Row icon="shield" title="Request payments and signatures for your approval" onClick={() => setSheet('requests')} />
      <Heading>Allowed Chains</Heading>
      {l1 && <InfoRow icon="coins" title={l1Title} subtitle="L1" />}
      {sidechains.map(({ title, slot }) => (
        <InfoRow key={slot} icon="coins" title={title} subtitle={`Slot ${slot}`} />
      ))}
    </Panel>
  );
}

function ApprovePayment({
  prompt,
  host,
  reject,
  buttons,
}: {
  prompt: Extract<Prompt, { kind: 'payment' }>;
  host: string;
  reject: (() => void) | null;
  buttons: ReactNode;
}) {
  const money = useMoney();
  const { ticker } = useNetwork();
  return (
    <Panel title="Approve Payment" onClose={reject} busy={reject === null} footer={buttons}>
      <div className="flex flex-col items-center gap-1 py-7">
        <div className="max-w-full truncate text-[40px] leading-[1.25] font-medium">{money.coin(prompt.amountSats)}</div>
        <OtherUnit sats={prompt.amountSats} ticker={ticker} />
      </div>
      <InfoRow icon="arrowUp" title="To" subtitle={shortId(prompt.to, 10)} />
      <InfoRow icon="link" title="Requested By" subtitle={host} />
      <InfoRow icon="coins" title="Chain" subtitle={prompt.sidechain?.title ?? l1Title} />
      <InfoRow icon="clock" title="Fee" subtitle={money.coin(prompt.feeSats)} />
      <div className="pt-3">
        <SumRow label="Total" value={money.coin(prompt.totalSats)} />
      </div>
    </Panel>
  );
}

function SignSolanaTransaction({
  prompt,
  host,
  reject,
  buttons,
}: {
  prompt: Extract<Prompt, { kind: 'solanaTransaction' }>;
  host: string;
  reject: (() => void) | null;
  buttons: ReactNode;
}) {
  const money = useMoney();
  const { effect } = prompt;
  return (
    <Panel title="Sign Transaction" onClose={reject} busy={reject === null} footer={buttons}>
      {effect === undefined ? (
        <p className="py-7 text-center text-[16px] leading-[1.25] text-negative">Could not simulate this transaction, so it cannot be signed.</p>
      ) : (
        <div className="flex flex-col items-center gap-1 py-7">
          <div className="max-w-full truncate text-[40px] leading-[1.25] font-medium">{money.coin(effect.changeSats)}</div>
          <p className="text-[16px] leading-[1.25] text-ink-2">Solana Balance Change</p>
        </div>
      )}
      <InfoRow icon="link" title="Requested By" subtitle={host} />
      <InfoRow icon="sun" title="Chain" subtitle="Solana" />
      {effect !== undefined && <InfoRow icon="clock" title="Fee" subtitle={money.coin(effect.feeSats)} />}
    </Panel>
  );
}
