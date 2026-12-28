'use client';

import { useQuery, useQueryClient } from '@tanstack/react-query';
import { type ReactNode, useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { Field, FieldButton, FieldPair, Fields } from '@/components/modern/field';
import { ListCard, type MenuItem, Panel, ToolPage } from '@/components/modern/page';
import {
  Amount,
  BigValue,
  Button as ModernButton,
  CardError,
  GroupTitle,
  RoundButton,
  Row,
  ValueRow,
} from '@/components/modern/parts';
import { TransactionDialog } from '@/components/transaction-dialog';
import { copyText, Menu, } from '@/components/ui';
import {
  DrivechainService,
  type ListSidechainsResponse_Sidechain,
  type SidechainProposal,
} from '@/gen/drivechain/v1/drivechain_pb';
import { slotIconName } from '@/lib/chain-icons';
import { groupThousands, shortId } from '@/lib/format';
import { notifications } from '@/lib/notifications';
import { keys, useSlots } from '@/lib/queries';
import { useBitwindowdClient } from '@/lib/rpc';
import {
  proposalHashError,
  proposalSlotError,
  proposalTitleError,
  proposalVersionError,
} from '@/lib/sidechain-admin';

export function useProposals() {
  const drivechain = useBitwindowdClient(DrivechainService);
  return useQuery({
    queryKey: keys.proposals,
    queryFn: async () => (await drivechain.listSidechainProposals({})).proposals,
  });
}

const readMore = `These fields are optional but highly recommended.

Description:
Brief description of the sidechain's purpose and where to find more information.

Release tarball hash:
Hash of the original gitian software build of this sidechain.
Use the sha256sum utility to generate this hash, or copy the hash when it is printed to the console after gitian builds complete.

Example:
sha256sum Drivechain-12.0.21.00-x86_64-linux-gnu.tar.gz

Result:
fd9637e427f1e967cc658bfe1a836d537346ce3a6dd0746878129bb5bc646680  Drivechain-12-0.21.00-x86_64-linux-gnu.tar.gz

Build commit hash (160 bits):
If the software was developed using git, the build commit hash should match the commit hash of the first sidechain release.
To verify it later, you can look up this commit in the repository history.

These help users find the sidechain full node software. Only this software can filter out invalid withdrawals.`;

type Sort<C extends string> = { column: C; ascending: boolean };

type ProposalColumn = 'voteCount' | 'slot' | 'replacement' | 'title' | 'description' | 'age' | 'height' | 'hash';
type ActiveColumn = 'slot' | 'name' | 'chaintipTxid';

const proposalSortLabels: Record<ProposalColumn, string> = {
  voteCount: 'Vote',
  slot: 'SC #',
  replacement: 'Replacement',
  title: 'Title',
  description: 'Description',
  age: 'Age',
  height: 'Height',
  hash: 'Hash',
};
const activeSortLabels: Record<ActiveColumn, string> = { slot: '#', name: 'Name', chaintipTxid: 'CTIP TxID' };

function proposalValue(column: ProposalColumn, p: SidechainProposal, replacement: boolean): string | number {
  switch (column) {
    case 'voteCount':
      return p.voteCount;
    case 'replacement':
      return replacement ? 1 : 0;
    case 'title':
      return p.title;
    case 'description':
      return p.description;
    case 'age':
      return p.proposalAge;
    case 'height':
      return p.proposalHeight;
    case 'hash':
      return p.dataHash;
    default:
      return p.slot;
  }
}

function activeValue(column: ActiveColumn, s: ListSidechainsResponse_Sidechain): string | number {
  return column === 'name' ? s.title : column === 'chaintipTxid' ? s.chaintipTxid : s.slot;
}

function compare(a: string | number, b: string | number): number {
  return typeof a === 'number' && typeof b === 'number' ? a - b : String(a).localeCompare(String(b));
}

function sortItems<C extends string>(labels: Record<C, string>, sort: Sort<C>, onSort: (sort: Sort<C>) => void): MenuItem[] {
  return (Object.keys(labels) as C[]).map((column) => ({
    label: column === sort.column ? `Sort by ${labels[column]} ${sort.ascending ? '↑' : '↓'}` : `Sort by ${labels[column]}`,
    checked: column === sort.column,
    onSelect: () => onSort({ column, ascending: column === sort.column ? !sort.ascending : true }),
  }));
}

function SortButton({ items }: { items: MenuItem[] }) {
  return <Menu items={items} trigger={(open) => <FieldButton icon="menu" label="Sort" onClick={open} />} />;
}

function votesText(p: SidechainProposal): string {
  const votes = groupThousands(p.voteCount);
  return p.activationThreshold === 0 ? votes : `${votes} of ${groupThousands(p.activationThreshold)}`;
}

type Shown =
  | { kind: 'proposal'; proposal: SidechainProposal }
  | { kind: 'active'; sidechain: ListSidechainsResponse_Sidechain }
  | { kind: 'propose'; help: boolean };

/** The Sidechain Activation page: the proposals that wait for votes, and the active sidechains. */
export function SidechainActivationPage() {
  const proposals = useProposals();
  const slots = useSlots();
  const [shown, setShown] = useState<Shown | null>(null);
  const [chaintip, setChaintip] = useState<string | null>(null);
  const [proposalSort, setProposalSort] = useState<Sort<ProposalColumn>>({ column: 'slot', ascending: true });
  const [activeSort, setActiveSort] = useState<Sort<ActiveColumn>>({ column: 'slot', ascending: true });
  const active = [...(slots.data?.values() ?? [])];
  const activeSlots = new Set(active.map((s) => s.slot));
  const replaces = (p: SidechainProposal) => activeSlots.has(p.slot);
  const direction = (ascending: boolean) => (ascending ? 1 : -1);
  const pending = [...(proposals.data ?? [])].sort(
    (a, b) =>
      direction(proposalSort.ascending) *
      compare(proposalValue(proposalSort.column, a, replaces(a)), proposalValue(proposalSort.column, b, replaces(b))),
  );
  const activeRows = active.sort(
    (a, b) => direction(activeSort.ascending) * compare(activeValue(activeSort.column, a), activeValue(activeSort.column, b)),
  );
  const close = () => setShown(null);
  const panel =
    shown?.kind === 'proposal' ? (
      <ProposalPanel proposal={shown.proposal} replacement={replaces(shown.proposal)} onClose={close} />
    ) : shown?.kind === 'active' ? (
      <ActivePanel sidechain={shown.sidechain} onClose={close} onChaintip={setChaintip} />
    ) : shown?.kind === 'propose' ? (
      <ProposePanel
        proposals={proposals.data ?? []}
        help={shown.help}
        onHelp={(help) => setShown({ kind: 'propose', help })}
        onClose={close}
      />
    ) : undefined;
  return (
    <ToolPage
      title="Sidechain Activation"
      actions={
        <RoundButton icon="plus" label="Propose New Sidechain" onClick={() => setShown({ kind: 'propose', help: false })} />
      }
      panel={panel}
      phonePage={shown?.kind === 'propose'}
    >
      <ListCard
        title="Pending Sidechain Proposals"
        trailing={<SortButton items={sortItems(proposalSortLabels, proposalSort, setProposalSort)} />}
        error={proposals.error ? errorText(proposals.error) : null}
        loading={proposals.isPending ? 'Loading proposals' : null}
        empty="No pending sidechain proposals"
      >
        {pending.map((p) => (
          <Row
            key={`${p.slot}:${p.dataHash}`}
            icon="boxes"
            title={p.title}
            subtitle={[`Slot ${p.slot}`, ...(replaces(p) ? ['Replacement'] : []), `${groupThousands(p.proposalAge)} blocks`].join(' · ')}
            trailing={<Amount value={votesText(p)} detail="votes" />}
            chevron
            onClick={() => setShown({ kind: 'proposal', proposal: p })}
          />
        ))}
      </ListCard>
      <ListCard
        title="Active Sidechains"
        trailing={<SortButton items={sortItems(activeSortLabels, activeSort, setActiveSort)} />}
        error={slots.error ? errorText(slots.error) : null}
        loading={slots.isPending ? 'Loading sidechains' : null}
        empty="No active sidechains"
      >
        {activeRows.map((s) => (
          <Row
            key={s.slot}
            icon={slotIconName(s.slot)}
            title={s.title}
            subtitle={`Slot ${s.slot} · CTIP ${s.chaintipTxid === '' ? 'N/A' : shortId(s.chaintipTxid)}`}
            trailing={<Amount value="Active" />}
            chevron
            onClick={() => setShown({ kind: 'active', sidechain: s })}
          />
        ))}
      </ListCard>
      {chaintip && <TransactionDialog txid={chaintip} onClose={() => setChaintip(null)} />}
    </ToolPage>
  );
}

/** A grey label and a value that a tap copies. */
function copyRow(label: string, value: string): ReactNode {
  return <ValueRow label={label} value={shortId(value)} title={value} onClick={() => void copyText(value)} />;
}

function ProposalPanel({
  proposal,
  replacement,
  onClose,
}: {
  proposal: SidechainProposal;
  replacement: boolean;
  onClose: () => void;
}) {
  return (
    <Panel title={proposal.title} onClose={onClose}>
      <BigValue value={votesText(proposal)} detail="votes" />
      <ValueRow label="Slot" value={`${proposal.slot}`} />
      <ValueRow label="Replacement" value={replacement ? 'Yes' : 'No'} />
      <ValueRow label="Age" value={`${groupThousands(proposal.proposalAge)} blocks`} />
      <ValueRow label="Height" value={groupThousands(proposal.proposalHeight)} />
      {proposal.dataHash !== '' && copyRow('Hash', proposal.dataHash)}
      {proposal.description !== '' && (
        <>
          <GroupTitle>Description</GroupTitle>
          <p className="text-[16px] leading-[1.25] break-words whitespace-pre-wrap">{proposal.description}</p>
        </>
      )}
    </Panel>
  );
}

function ActivePanel({
  sidechain,
  onClose,
  onChaintip,
}: {
  sidechain: ListSidechainsResponse_Sidechain;
  onClose: () => void;
  onChaintip: (txid: string) => void;
}) {
  const txid = sidechain.chaintipTxid;
  return (
    <Panel
      title={sidechain.title}
      onClose={onClose}
      footer={
        txid === '' ? undefined : (
          <ModernButton label="Show Chaintip Transaction" secondary onClick={() => onChaintip(txid)} />
        )
      }
    >
      <ValueRow label="Slot" value={`${sidechain.slot}`} />
      <ValueRow label="Active" value="Yes" />
      {txid === '' ? <ValueRow label="CTIP TxID" value="N/A" /> : copyRow('CTIP TxID', txid)}
    </Panel>
  );
}

type ProposeField = 'slot' | 'version' | 'title' | 'description' | 'hashid1' | 'hashid2';

/** The form for a new sidechain proposal, and its Optional help. */
function ProposePanel({
  proposals,
  help,
  onHelp,
  onClose,
}: {
  proposals: SidechainProposal[];
  help: boolean;
  onHelp: (help: boolean) => void;
  onClose: () => void;
}) {
  const drivechain = useBitwindowdClient(DrivechainService);
  const queryClient = useQueryClient();
  const [values, setValues] = useState<Record<ProposeField, string>>({
    slot: '',
    version: '',
    title: '',
    description: '',
    hashid1: '',
    hashid2: '',
  });
  const [checked, setChecked] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const errors: Record<ProposeField, string | null> = {
    slot: proposalSlotError(values.slot, proposals),
    version: proposalVersionError(values.version),
    title: proposalTitleError(values.title),
    description: null,
    hashid1: proposalHashError(values.hashid1, 256),
    hashid2: proposalHashError(values.hashid2, 160),
  };
  // A field shows its error after the first press of the button, or once it holds a value.
  const shownError = (name: ProposeField) => (checked || values[name] !== '' ? errors[name] : null);

  const submit = async () => {
    setChecked(true);
    if (Object.values(errors).some((e) => e !== null)) {
      return;
    }
    setBusy(true);
    setError(null);
    try {
      const res = await drivechain.proposeSidechain({
        slot: Number(values.slot),
        title: values.title,
        description: values.description,
        version: values.version === '' ? 0 : Number(values.version),
        hashid1: values.hashid1,
        hashid2: values.hashid2,
      });
      await queryClient.invalidateQueries({ queryKey: keys.proposals });
      notifications.add({ title: res.message, content: '', kind: 'success' });
      onClose();
    } catch (err) {
      setError(`Failed to propose sidechain: ${errorText(err)}`);
      setBusy(false);
    }
  };

  if (help) {
    return (
      <Panel title="Optional" onClose={onClose} onBack={() => onHelp(false)}>
        <p className="text-[14px] leading-[1.25] break-words whitespace-pre-wrap">{readMore}</p>
      </Panel>
    );
  }
  const field = (name: ProposeField, label: string, placeholder: string, more: { numeric?: boolean; lines?: number } = {}) => (
    <Field
      label={label}
      placeholder={placeholder}
      value={values[name]}
      inputMode={more.numeric ? 'numeric' : undefined}
      lines={more.lines}
      error={shownError(name)}
      onChange={(value) => {
        setValues({ ...values, [name]: name === 'title' || name === 'description' ? value : value.trim() });
        setError(null);
      }}
    />
  );
  return (
    <Panel
      title="Propose New Sidechain"
      onClose={onClose}
      busy={busy}
      footer={
        <div className="flex flex-col gap-2">
          <CardError error={error} />
          <ModernButton label="Propose Sidechain" loading={busy} onClick={() => void submit()} />
        </div>
      }
    >
      <Fields>
        <FieldPair>
          {field('slot', 'Slot', '0-255', { numeric: true })}
          {field('version', 'Version', '0', { numeric: true })}
        </FieldPair>
        {field('title', 'Title', 'Sidechain title')}
        {field('description', 'Description', 'Sidechain description', { lines: 3 })}
      </Fields>
      <GroupTitle>Optional</GroupTitle>
      <Row icon="info" title="Read More" onClick={() => onHelp(true)} />
      <div className="mt-2">
        <Fields>
          {field('hashid1', 'Release Tarball Hash (256 Bits)', 'Gitian build tarball hash')}
          {field('hashid2', 'Build Commit Hash (160 Bits)', 'Gitian build commit hash')}
        </Fields>
      </div>
    </Panel>
  );
}
