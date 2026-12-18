'use client';

import { useQuery, useQueryClient } from '@tanstack/react-query';
import { type ReactNode, useState } from 'react';
import { type Column, DataTable } from '@/components/data-table';
import { Dialog } from '@/components/dialog';
import { errorText } from '@/components/l1-overview';
import { Button, FieldLabel, InlineError, TextInput } from '@/components/ui';
import { useWalletPassword } from '@/components/wallet-password';
import {
  DrivechainService,
  type ListSidechainsResponse_Sidechain,
  type SidechainProposal,
} from '@/gen/drivechain/v1/drivechain_pb';
import { keys } from '@/lib/queries';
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

const activeColumns: Column<ListSidechainsResponse_Sidechain>[] = [
  { key: 'slot', label: '#', width: '44px', cell: (s) => s.slot, sort: (s) => s.slot },
  { key: 'active', label: 'Active', width: '56px', cell: () => 'Yes' },
  { key: 'name', label: 'Name', width: 'minmax(120px,1fr)', cell: (s) => s.title, sort: (s) => s.title },
  {
    key: 'chaintipTxid',
    label: 'CTIP TxID',
    width: 'minmax(160px,2fr)',
    cell: (s) => <span className="font-mono text-[12px]">{s.chaintipTxid === '' ? 'N/A' : s.chaintipTxid}</span>,
    sort: (s) => s.chaintipTxid,
  },
];

function proposalColumns(activeSlots: Set<number>): Column<SidechainProposal>[] {
  const replacement = (p: SidechainProposal) => activeSlots.has(p.slot);
  return [
    { key: 'voteCount', label: 'Vote', width: '48px', cell: (p) => p.voteCount, sort: (p) => p.voteCount },
    { key: 'slot', label: 'SC #', width: '48px', cell: (p) => p.slot, sort: (p) => p.slot },
    {
      key: 'replacement',
      label: 'Replacement',
      width: '96px',
      cell: (p) => (replacement(p) ? 'Yes' : 'No'),
      sort: (p) => (replacement(p) ? 1 : 0),
    },
    { key: 'title', label: 'Title', width: 'minmax(100px,1fr)', cell: (p) => p.title, sort: (p) => p.title },
    {
      key: 'description',
      label: 'Description',
      width: 'minmax(120px,1fr)',
      cell: (p) => p.description,
      sort: (p) => p.description,
    },
    { key: 'age', label: 'Age', width: '48px', cell: (p) => p.proposalAge, sort: (p) => p.proposalAge },
    { key: 'height', label: 'Height', width: '60px', cell: (p) => p.proposalHeight, sort: (p) => p.proposalHeight },
    {
      key: 'hash',
      label: 'Hash',
      width: 'minmax(140px,1fr)',
      cell: (p) => <span className="font-mono text-[12px]">{p.dataHash}</span>,
      sort: (p) => p.dataHash,
    },
  ];
}

/** Sidechain Activation: the active sidechains, the pending proposals, and the way to propose one. */
export function ActivationDialog({
  active,
  onClose,
}: {
  active: ListSidechainsResponse_Sidechain[];
  onClose: () => void;
}) {
  const proposals = useProposals();
  const [proposing, setProposing] = useState(false);
  const [message, setMessage] = useState<string | null>(null);
  const activeSlots = new Set(active.map((s) => s.slot));
  const section = (title: string, table: ReactNode) => (
    <div className="flex min-h-[220px] min-w-0 flex-1 flex-col gap-2">
      <div className="text-[12px] font-semibold">{title}</div>
      <div className="flex min-h-0 flex-1 flex-col overflow-hidden rounded-control border border-line">{table}</div>
    </div>
  );
  return (
    <>
      <Dialog
        title="Sidechain Activation"
        className="h-[min(720px,calc(100dvh-32px))] w-[1100px]"
        onClose={onClose}
        onSubmit={() => setProposing(true)}
      >
        <div className="flex min-h-0 flex-1 flex-col gap-3 md:flex-row">
          {section(
            'Escrow Status (Active Sidechains)',
            <DataTable
              label="Active sidechains"
              columns={activeColumns}
              rows={active}
              rowId={(s) => `${s.slot}`}
              empty="No active sidechains"
              initialSort={{ column: 'slot', ascending: true }}
            />,
          )}
          {section(
            'Pending Sidechain Proposals',
            proposals.error ? (
              <div className="p-3">
                <InlineError>{errorText(proposals.error)}</InlineError>
              </div>
            ) : (
              <DataTable
                label="Pending sidechain proposals"
                columns={proposalColumns(activeSlots)}
                rows={proposals.data ?? []}
                rowId={(p) => `${p.slot}:${p.dataHash}`}
                empty={proposals.isPending ? '' : 'No pending sidechain proposals'}
                initialSort={{ column: 'slot', ascending: true }}
              />
            ),
          )}
        </div>
        {message && <p className="text-[13px] text-ink-2">{message}</p>}
        <Button type="submit" className="w-full">
          Propose New Sidechain
        </Button>
      </Dialog>
      {proposing && (
        <ProposeDialog
          proposals={proposals.data ?? []}
          onClose={() => setProposing(false)}
          onProposed={(text) => {
            setMessage(text);
            setProposing(false);
          }}
        />
      )}
    </>
  );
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

type Field = 'slot' | 'title' | 'description' | 'version' | 'hashid1' | 'hashid2';

/** The form that proposes a sidechain in a slot. */
export function ProposeDialog({
  proposals,
  onClose,
  onProposed,
}: {
  proposals: SidechainProposal[];
  onClose: () => void;
  onProposed: (message: string) => void;
}) {
  const drivechain = useBitwindowdClient(DrivechainService);
  const queryClient = useQueryClient();
  const walletPassword = useWalletPassword('propose-password');
  const [values, setValues] = useState<Record<Field, string>>({
    slot: '',
    title: '',
    description: '',
    version: '',
    hashid1: '',
    hashid2: '',
  });
  const [touched, setTouched] = useState<Set<Field>>(new Set());
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [info, setInfo] = useState(false);

  const errors: Record<Field, string | null> = {
    slot: proposalSlotError(values.slot, proposals),
    title: proposalTitleError(values.title),
    description: null,
    version: proposalVersionError(values.version),
    hashid1: proposalHashError(values.hashid1, 256),
    hashid2: proposalHashError(values.hashid2, 160),
  };
  const set = (field: Field, value: string) => {
    setValues({ ...values, [field]: value });
    setTouched(new Set(touched).add(field));
    setError(null);
  };
  const shownError = (field: Field) => (touched.has(field) ? errors[field] : null);

  const submit = async () => {
    setTouched(new Set(Object.keys(values) as Field[]));
    if (Object.values(errors).some((e) => e !== null)) {
      return;
    }
    const options = walletPassword.take();
    setBusy(true);
    setError(null);
    try {
      const res = await drivechain.proposeSidechain(
        {
          slot: Number(values.slot),
          title: values.title,
          description: values.description,
          version: values.version === '' ? 0 : Number(values.version),
          hashid1: values.hashid1,
          hashid2: values.hashid2,
        },
        options,
      );
      await queryClient.invalidateQueries({ queryKey: keys.proposals });
      onProposed(res.message);
    } catch (err) {
      setError(`Failed to propose sidechain: ${errorText(err)}`);
      setBusy(false);
    }
  };

  const field = (name: Field, label: string, placeholder: string, inputMode?: 'numeric') => (
    <div className="min-w-0 flex-1">
      <FieldLabel htmlFor={`propose-${name}`}>{label}</FieldLabel>
      <TextInput
        id={`propose-${name}`}
        placeholder={placeholder}
        inputMode={inputMode}
        value={values[name]}
        onChange={(e) => set(name, e.target.value.trim())}
      />
      <InlineError>{shownError(name)}</InlineError>
    </div>
  );

  return (
    <>
      <Dialog
        title="Propose Sidechain"
        className="w-[720px]"
        onClose={onClose}
        onSubmit={() => void submit()}
        closable={!busy}
      >
        <div className="text-[12px] font-semibold">Required</div>
        <div className="flex flex-col gap-4 rounded-control border border-line p-3 sm:flex-row">
          {field('slot', 'Slot #', '0-255', 'numeric')}
          <div className="min-w-0 flex-1">
            <FieldLabel htmlFor="propose-title">Title</FieldLabel>
            <TextInput
              id="propose-title"
              placeholder="Sidechain title"
              value={values.title}
              onChange={(e) => set('title', e.target.value)}
            />
            <InlineError>{shownError('title')}</InlineError>
          </div>
        </div>
        <div className="flex items-center gap-2">
          <div className="text-[12px] font-semibold">Optional (but recommended)</div>
          <Button variant="ghost" className="h-7 px-2 text-[12px]" onClick={() => setInfo(true)}>
            Read more
          </Button>
        </div>
        <div className="flex flex-col gap-4 rounded-control border border-line p-3">
          <div>
            <FieldLabel htmlFor="propose-description">Description</FieldLabel>
            <textarea
              id="propose-description"
              rows={5}
              placeholder="Sidechain description"
              value={values.description}
              onChange={(e) => set('description', e.target.value)}
              className="w-full resize-none rounded-control bg-sunken px-4 py-2 text-[16px] text-ink outline-none focus:outline-2 focus:outline-offset-1 focus:outline-accent/60 sm:text-[14px]"
            />
          </div>
          {field('version', 'Version', '0', 'numeric')}
          {field('hashid1', 'Release tarball hash (256 bits)', 'Gitian build tarball hash (Linux x86-64)')}
          {field('hashid2', 'Build commit hash (160 bits)', 'Gitian build commit hash')}
          {walletPassword.field}
          <InlineError>{error}</InlineError>
          <Button type="submit" busy={busy} className="w-full">
            Propose Sidechain
          </Button>
        </div>
      </Dialog>
      {info && (
        <Dialog title="Read more" className="w-[640px]" onClose={() => setInfo(false)} onSubmit={() => setInfo(false)}>
          <p className="text-[12px] break-words whitespace-pre-wrap">{readMore}</p>
        </Dialog>
      )}
    </>
  );
}
