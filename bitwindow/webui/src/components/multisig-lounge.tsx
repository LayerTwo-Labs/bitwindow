'use client';

import { timestampDate } from '@bufbuild/protobuf/wkt';
import { useQueryClient } from '@tanstack/react-query';
import { type ReactNode, useState } from 'react';
import { type Column, DataTable } from '@/components/data-table';
import { Dialog } from '@/components/dialog';
import { errorText } from '@/components/l1-overview';
import {
  CombineBroadcastDialog,
  CreateGroupDialog,
  CreateTransactionDialog,
  FundGroupDialog,
  GetKeyDialog,
  ImportPsbtDialog,
  ImportTxidDialog,
  SignDialog,
  VoidDraftDialog,
} from '@/components/multisig-dialogs';
import {
  Button,
  Card,
  copyText,
  DetailGroup,
  DetailLine,
  DotsMenu,
  InlineError,
  SidePanel,
  StackedDetail,
  StatusCell,
  StatusChip,
} from '@/components/ui';
import type { MultisigGroup, MultisigTransaction } from '@/gen/multisig/v1/multisig_pb';
import { TxStatus, TxType } from '@/gen/multisig/v1/multisig_pb';
import { MultisigLoungeService } from '@/gen/multisiglounge/v1/multisiglounge_pb';
import { downloadFile } from '@/lib/csv';
import { formatCoin } from '@/lib/format';
import {
  canSign,
  formatStamp,
  isDraft,
  keyOwner,
  offersSign,
  psbtExport,
  recipientLines,
  sats,
  shortHash,
  signatureCount,
  signatureProgress,
  sortTransactions,
  statusName,
  statusTone,
  typeName,
} from '@/lib/multisig';
import { type GroupView, useMultisig } from '@/lib/multisig-queries';
import { usePhone } from '@/lib/phone';
import { keys, useNetwork } from '@/lib/queries';
import { useClient } from '@/lib/rpc';
import type { Ticker } from '@/lib/ticker';

type Panel = { kind: 'group' | 'tx'; id: string } | null;

type Open =
  | { kind: 'create' }
  | { kind: 'importTxid' }
  | { kind: 'getKey' }
  | { kind: 'fund'; groupId: string | null }
  | { kind: 'createTx'; groupId: string | null }
  | { kind: 'importPsbt' }
  | { kind: 'combine' }
  | { kind: 'sign'; txId: string }
  | { kind: 'void'; txId: string }
  | { kind: 'view'; txId: string }
  | null;

const unknownGroup = (id: string) => ({ id, name: 'Unknown', m: 0, n: 0, keys: [] }) as unknown as MultisigGroup;

export function MultisigLoungePage() {
  const state = useMultisig();
  const network = useNetwork();
  const phone = usePhone();
  const queryClient = useQueryClient();
  const lounge = useClient(MultisigLoungeService);
  const [panel, setPanel] = useState<Panel>(null);
  const [open, setOpen] = useState<Open>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [exportError, setExportError] = useState<string | null>(null);
  const ticker = network.ticker;
  const coin = (value: bigint) => formatCoin(value, ticker.symbol);

  if (state.error) {
    return (
      <div className="flex flex-1 flex-col items-center justify-center gap-4 text-center">
        <div className="text-[13px] font-semibold">Error loading multisig data</div>
        <div className="text-[12px] break-all text-ink-2">{errorText(state.error)}</div>
        <Button onClick={() => void state.refetch()}>Retry</Button>
      </div>
    );
  }

  const loading = state.isPending;
  const groups = state.data?.groups ?? [];
  const transactions = sortTransactions(state.data?.transactions ?? []);
  const groupError = state.data?.missing.join('\n') || null;
  const viewOf = (id: string) => groups.find((g) => g.group.id === id);
  const groupOf = (tx: MultisigTransaction) => viewOf(tx.groupId)?.group ?? unknownGroup(tx.groupId);
  const rows = transactions.filter((tx) => viewOf(tx.groupId));
  const funded = groups.filter((g) => g.balanceSats > 0n);
  const panelGroup = panel?.kind === 'group' ? viewOf(panel.id) : undefined;
  const panelTx = panel?.kind === 'tx' ? rows.find((t) => t.id === panel.id) : undefined;
  const refresh = () => queryClient.invalidateQueries({ queryKey: keys.l1 });
  const findTx = (id: string) => rows.find((t) => t.id === id);

  const copyTxid = (txid: string) => {
    copyText(txid).then(
      () => setNotice('TXID copied to clipboard'),
      (err: unknown) => setNotice(errorText(err)),
    );
  };

  const exportPsbt = async (tx: MultisigTransaction, psbt: string, owner: string, signed: boolean, initial = false) => {
    setExportError(null);
    if (psbt === '') {
      setExportError('PSBT data is empty');
      return;
    }
    try {
      const res = await lounge.validatePsbt({ psbtBase64: psbt, requiredSigs: 0 });
      if (res.error) {
        setExportError(`Invalid PSBT format: ${res.error}`);
        return;
      }
      const file = psbtExport(tx, psbt, owner, signed, initial, new Date());
      downloadFile(file.name, file.json, 'application/json');
      setNotice(`PSBT exported successfully to ${file.name}`);
    } catch (err) {
      setExportError(`Failed to export PSBT: ${errorText(err)}`);
    }
  };

  const groupMenu = (view: GroupView) => [
    { label: 'Fund This Group', onSelect: () => setOpen({ kind: 'fund', groupId: view.group.id }) },
    ...(view.group.txid ? [{ label: 'Copy TXID', onSelect: () => copyTxid(view.group.txid) }] : []),
    { label: 'Show Details', onSelect: () => setPanel({ kind: 'group', id: view.group.id }) },
  ];

  const txMenu = (tx: MultisigTransaction) => {
    const group = groupOf(tx);
    return [
      ...(offersSign(tx, group) ? [{ label: 'Sign', onSelect: () => setOpen({ kind: 'sign', txId: tx.id }) }] : []),
      ...(tx.status === TxStatus.READY_FOR_BROADCAST
        ? [{ label: 'Broadcast', onSelect: () => setOpen({ kind: 'combine' }) }]
        : []),
      { label: 'Show Details', onSelect: () => setPanel({ kind: 'tx', id: tx.id }) },
      ...(isDraft(tx) ? [{ label: 'Void Draft', onSelect: () => setOpen({ kind: 'void', txId: tx.id }) }] : []),
    ];
  };

  const groupTools = [
    ...(groups.length > 0 ? [{ label: 'Fund Group', onSelect: () => setOpen({ kind: 'fund', groupId: null }) }] : []),
    { label: 'Import from TXID', onSelect: () => setOpen({ kind: 'importTxid' }) },
    { label: 'Get Key', onSelect: () => setOpen({ kind: 'getKey' }) },
  ];
  const txTools = [
    { label: 'Import PSBT', onSelect: () => setOpen({ kind: 'importPsbt' }) },
    { label: 'Combine & Broadcast', onSelect: () => setOpen({ kind: 'combine' }) },
  ];

  const groupTable = (
    <GroupsTable
      groups={groups}
      ticker={ticker}
      loading={loading}
      phone={phone}
      selected={panelGroup?.group.id ?? null}
      onSelect={(v) => setPanel(panelGroup?.group.id === v.group.id ? null : { kind: 'group', id: v.group.id })}
      menu={groupMenu}
    />
  );
  const txTable = (
    <TransactionsTable
      rows={rows}
      groupOf={groupOf}
      ticker={ticker}
      loading={loading}
      phone={phone}
      selected={panelTx?.id ?? null}
      onSelect={(tx) => setPanel(panelTx?.id === tx.id ? null : { kind: 'tx', id: tx.id })}
      menu={txMenu}
      onAction={(tx, action) =>
        setOpen(action === 'view' ? { kind: 'view', txId: tx.id } : action === 'sign' ? { kind: 'sign', txId: tx.id } : { kind: 'combine' })
      }
    />
  );

  const panelView = panelGroup ? (
    <GroupPanel
      view={panelGroup}
      ticker={ticker}
      onClose={() => setPanel(null)}
      onFund={() => setOpen({ kind: 'fund', groupId: panelGroup.group.id })}
      onCreateTx={() => setOpen({ kind: 'createTx', groupId: panelGroup.group.id })}
      onCopyTxid={copyTxid}
      error={groupError}
    />
  ) : panelTx ? (
    <TransactionPanel
      tx={panelTx}
      group={groupOf(panelTx)}
      coin={coin}
      error={exportError}
      onClose={() => setPanel(null)}
      onSign={() => setOpen({ kind: 'sign', txId: panelTx.id })}
      onBroadcast={() => setOpen({ kind: 'combine' })}
      onVoid={() => setOpen({ kind: 'void', txId: panelTx.id })}
      onExport={(psbt, owner, signed, initial) => void exportPsbt(panelTx, psbt, owner, signed, initial)}
    />
  ) : null;

  const noticeLine = notice && (
    <div role="status" className="shrink-0 text-[13px] text-ink-2">
      {notice}
    </div>
  );

  const createButton = (
    <Button onClick={() => setOpen({ kind: 'create' })}>Create New Group</Button>
  );
  const createTxButton = (
    <Button disabled={funded.length === 0} onClick={() => setOpen({ kind: 'createTx', groupId: null })}>
      Create Transaction
    </Button>
  );

  return (
    <>
      {phone ? (
        panelView ?? (
          <div className="flex flex-col gap-4">
            {noticeLine}
            <LoungeCard title="Multisig Groups" subtitle={`${groups.length} group(s)`}>
              {groupTable}
            </LoungeCard>
            <LoungeCard title="Group Tools" subtitle="Manage multisig groups" error={groupError}>
              <div className="grid grid-cols-2 gap-2 px-4 pb-4">
                {createButton}
                <Button variant="secondary" disabled={groups.length === 0} onClick={() => setOpen({ kind: 'fund', groupId: null })}>
                  Fund Group
                </Button>
                <Button variant="secondary" onClick={() => setOpen({ kind: 'importTxid' })}>
                  Import from TXID
                </Button>
                <Button variant="secondary" onClick={() => setOpen({ kind: 'getKey' })}>
                  Get Key
                </Button>
              </div>
            </LoungeCard>
            <LoungeCard title="Multisig Transactions" subtitle={`${rows.length} transaction(s)`}>
              {txTable}
            </LoungeCard>
            <LoungeCard title="Transaction Tools" subtitle="Create and manage transactions">
              <div className="grid grid-cols-2 gap-2 px-4 pb-4">
                <div className="col-span-2 grid">{createTxButton}</div>
                <Button variant="secondary" onClick={() => setOpen({ kind: 'importPsbt' })}>
                  Import PSBT
                </Button>
                <Button variant="secondary" onClick={() => setOpen({ kind: 'combine' })}>
                  Combine & Broadcast
                </Button>
              </div>
            </LoungeCard>
          </div>
        )
      ) : (
        <div className="flex min-h-0 flex-1 flex-col gap-3 md:flex-row">
          <div className="flex min-h-0 min-w-0 flex-1 flex-col gap-3">
            {noticeLine}
            <LoungeCard
              title="Multisig Groups"
              subtitle={`${groups.length} group(s)`}
              error={groupError}
              end={
                <>
                  {createButton}
                  <DotsMenu label="Group tools" items={groupTools} />
                </>
              }
              fill
            >
              {groupTable}
            </LoungeCard>
            <LoungeCard
              title="Multisig Transactions"
              subtitle={`${rows.length} transaction(s)`}
              end={
                <>
                  {createTxButton}
                  <DotsMenu label="Transaction tools" items={txTools} />
                </>
              }
              fill
            >
              {txTable}
            </LoungeCard>
          </div>
          {panelView}
        </div>
      )}
      {open?.kind === 'create' && (
        <CreateGroupDialog groups={groups.map((g) => g.group)} onClose={() => setOpen(null)} onDone={() => void refresh()} />
      )}
      {open?.kind === 'importTxid' && (
        <ImportTxidDialog
          onClose={() => setOpen(null)}
          onDone={(name) => {
            setNotice(`Successfully imported multisig: ${name}`);
            void refresh();
          }}
        />
      )}
      {open?.kind === 'getKey' && <GetKeyDialog onClose={() => setOpen(null)} onDone={(text) => setNotice(text)} />}
      {open?.kind === 'fund' && (
        <FundGroupDialog
          groups={open.groupId ? groups.filter((g) => g.group.id === open.groupId) : groups}
          coin={coin}
          onClose={() => {
            setOpen(null);
            void refresh();
          }}
        />
      )}
      {open?.kind === 'createTx' && (
        <CreateTransactionDialog
          groups={open.groupId ? groups.filter((g) => g.group.id === open.groupId) : funded}
          single={open.groupId !== null}
          transactions={state.data?.transactions ?? []}
          ticker={ticker}
          onClose={() => setOpen(null)}
          onDone={() => void refresh()}
        />
      )}
      {open?.kind === 'importPsbt' && (
        <ImportPsbtDialog
          groups={groups}
          coin={coin}
          onClose={() => setOpen(null)}
          onDone={(text) => {
            setNotice(text);
            void refresh();
          }}
        />
      )}
      {open?.kind === 'combine' && (
        <CombineBroadcastDialog
          transactions={rows}
          groups={groups.map((g) => g.group)}
          coin={coin}
          onReload={() => void refresh()}
          onClose={() => setOpen(null)}
          onDone={(txid) => {
            setNotice(`Transaction broadcast: ${txid}`);
            void refresh();
          }}
        />
      )}
      {open?.kind === 'sign' && findTx(open.txId) && (
        <SignDialog
          tx={findTx(open.txId) as MultisigTransaction}
          group={groupOf(findTx(open.txId) as MultisigTransaction)}
          groups={groups.map((g) => g.group)}
          coin={coin}
          onClose={() => setOpen(null)}
          onDone={(text) => {
            setNotice(text);
            void refresh();
          }}
        />
      )}
      {open?.kind === 'void' && findTx(open.txId) && (
        <VoidDraftDialog
          tx={findTx(open.txId) as MultisigTransaction}
          coin={coin}
          onClose={() => setOpen(null)}
          onDone={() => void refresh()}
        />
      )}
      {open?.kind === 'view' && findTx(open.txId) && (
        <TransactionDetailsDialog
          tx={findTx(open.txId) as MultisigTransaction}
          group={groupOf(findTx(open.txId) as MultisigTransaction)}
          coin={coin}
          error={exportError}
          onClose={() => setOpen(null)}
          onVoid={() => setOpen({ kind: 'void', txId: open.txId })}
          onExport={(psbt, owner, signed, initial) =>
            void exportPsbt(findTx(open.txId) as MultisigTransaction, psbt, owner, signed, initial)
          }
        />
      )}
    </>
  );
}

function LoungeCard({
  title,
  subtitle,
  end,
  error,
  fill,
  children,
}: {
  title: string;
  subtitle: string;
  end?: ReactNode;
  error?: string | null;
  fill?: boolean;
  children: ReactNode;
}) {
  return (
    <Card className={fill ? 'flex min-h-0 min-w-0 flex-1 flex-col' : 'flex min-w-0 flex-col'}>
      <div className="flex flex-wrap items-center gap-2 px-4 pt-[14px] pb-[10px]">
        <div className="flex min-w-0 flex-1 flex-col">
          <h2 className="truncate text-[16px] font-semibold">{title}</h2>
          <p className="text-[12px] text-ink-2">{subtitle}</p>
        </div>
        {end}
      </div>
      {error && (
        <div className="px-4 pb-2 whitespace-pre-line">
          <InlineError>{error}</InlineError>
        </div>
      )}
      {children}
    </Card>
  );
}

function GroupsTable({
  groups,
  ticker,
  loading,
  phone,
  selected,
  onSelect,
  menu,
}: {
  groups: GroupView[];
  ticker: Ticker;
  loading: boolean;
  phone: boolean;
  selected: string | null;
  onSelect: (view: GroupView) => void;
  menu: (view: GroupView) => { label: string; onSelect: () => void }[];
}) {
  const all: Column<GroupView>[] = [
    { key: 'name', label: 'Name', width: 'minmax(120px,1fr)', cell: (v) => v.group.name, sort: (v) => v.group.name },
    { key: 'id', label: 'ID', width: '80px', cell: (v) => v.group.id.toUpperCase() },
    { key: 'required', label: 'Keys Required', width: '100px', cell: (v) => v.group.m, sort: (v) => v.group.m },
    { key: 'total', label: 'Total Keys', width: '80px', cell: (v) => v.group.n, sort: (v) => v.group.n },
    { key: 'type', label: 'Type', width: '50px', cell: () => 'xPub' },
    { key: 'utxos', label: 'UTXOs', width: '60px', cell: (v) => v.utxos, sort: (v) => v.utxos },
    {
      key: 'txid',
      label: 'TXID (If Broadcasted)',
      width: '150px',
      cell: (v) => (v.group.txid ? shortHash(v.group.txid) : '-'),
    },
    {
      key: 'balance',
      label: `Balance (${ticker.symbol})`,
      width: '140px',
      right: true,
      cell: (v) => formatCoin(v.balanceSats),
      sort: (v) => Number(v.balanceSats),
    },
    {
      key: 'pending',
      label: `Pending (${ticker.symbol})`,
      width: '140px',
      right: true,
      cell: (v) => formatCoin(v.pendingSats),
      sort: (v) => Number(v.pendingSats),
    },
  ];
  const columns = phone ? [all[0], { ...all[7], width: '1fr' }, all[4]] : all;
  return (
    <DataTable
      label="Multisig Groups"
      columns={columns}
      rows={groups}
      rowId={(v) => v.group.id}
      empty={loading ? 'Loading multisig groups...' : 'No multisig groups yet'}
      initialSort={{ column: 'name', ascending: true }}
      selected={selected}
      onSelect={onSelect}
      menu={phone ? undefined : menu}
      className={phone ? 'flex-none overflow-x-hidden' : undefined}
    />
  );
}

function TransactionsTable({
  rows,
  groupOf,
  ticker,
  loading,
  phone,
  selected,
  onSelect,
  menu,
  onAction,
}: {
  rows: MultisigTransaction[];
  groupOf: (tx: MultisigTransaction) => MultisigGroup;
  ticker: Ticker;
  loading: boolean;
  phone: boolean;
  selected: string | null;
  onSelect: (tx: MultisigTransaction) => void;
  menu: (tx: MultisigTransaction) => { label: string; onSelect: () => void }[];
  onAction: (tx: MultisigTransaction, action: 'sign' | 'broadcast' | 'view') => void;
}) {
  const all: Column<MultisigTransaction>[] = [
    {
      key: 'group',
      label: 'Group',
      width: 'minmax(100px,1fr)',
      cell: (tx) => groupOf(tx).name,
      sort: (tx) => groupOf(tx).name,
    },
    { key: 'id', label: 'MuSIG ID', width: '100px', cell: (tx) => shortHash(tx.id) },
    {
      key: 'status',
      label: 'Status',
      width: '170px',
      cell: (tx) => <StatusCell tone={statusTone(tx.status)} label={statusName[tx.status]} />,
      sort: (tx) => tx.status,
    },
    {
      key: 'signatures',
      label: 'Signatures',
      width: '80px',
      cell: (tx) => (tx.type === TxType.DEPOSIT ? '-' : signatureProgress(tx, groupOf(tx).m)),
      sort: signatureCount,
    },
    { key: 'type', label: 'Type', width: '90px', cell: (tx) => typeName(tx.type), sort: (tx) => tx.type },
    { key: 'txid', label: 'TXID', width: '100px', cell: (tx) => (tx.txid ? shortHash(tx.txid) : '-') },
    {
      key: 'confirmations',
      label: 'Confirmations',
      width: '100px',
      cell: (tx) => (tx.confirmations > 0 ? tx.confirmations : '-'),
      sort: (tx) => tx.confirmations,
    },
    {
      key: 'amount',
      label: `Amount (${ticker.symbol})`,
      width: '140px',
      right: true,
      cell: (tx) => formatCoin(sats(tx.amount)),
      sort: (tx) => tx.amount,
    },
  ];
  const action: Column<MultisigTransaction> = {
    key: 'action',
    label: 'Action',
    width: '92px',
    cell: (tx) => {
      const run = (kind: 'sign' | 'broadcast' | 'view') => (e: { stopPropagation: () => void }) => {
        e.stopPropagation();
        onAction(tx, kind);
      };
      if (offersSign(tx, groupOf(tx))) {
        return (
          <Button className="h-8 w-full px-2" onClick={run('sign')}>
            Sign
          </Button>
        );
      }
      if (tx.status === TxStatus.READY_FOR_BROADCAST) {
        return (
          <Button variant="secondary" className="h-8 w-full px-2" onClick={run('broadcast')}>
            Broadcast
          </Button>
        );
      }
      return (
        <Button variant="secondary" className="h-8 w-full px-2" onClick={run('view')}>
          View
        </Button>
      );
    },
  };
  const columns = phone ? [all[0], { ...all[7], width: '1fr' }, action] : all;
  return (
    <DataTable
      label="Multisig Transactions"
      columns={columns}
      rows={rows}
      rowId={(tx) => tx.id}
      empty={loading ? 'Loading multisig transactions...' : 'No transactions yet'}
      selected={phone ? undefined : selected}
      onSelect={phone ? undefined : onSelect}
      menu={phone ? undefined : menu}
      className={phone ? 'flex-none overflow-x-hidden' : undefined}
    />
  );
}

function GroupPanel({
  view,
  ticker,
  error,
  onClose,
  onFund,
  onCreateTx,
  onCopyTxid,
}: {
  view: GroupView;
  ticker: Ticker;
  error: string | null;
  onClose: () => void;
  onFund: () => void;
  onCreateTx: () => void;
  onCopyTxid: (txid: string) => void;
}) {
  const { group } = view;
  const items = [
    ...(view.balanceSats > 0n ? [{ label: 'Create Transaction', onSelect: onCreateTx }] : []),
    ...(group.txid ? [{ label: 'Copy TXID', onSelect: () => onCopyTxid(group.txid) }] : []),
  ];
  return (
    <SidePanel title={group.name} actions={items.length > 0 && <DotsMenu label="Group menu" items={items} />} onClose={onClose}>
      <div className="flex flex-col">
        <div className="text-[28px] leading-[36px] font-semibold break-all">{formatCoin(view.balanceSats)}</div>
        <div className="text-[12px] text-ink-2">Balance ({ticker.symbol})</div>
      </div>
      <Button onClick={onFund}>Fund This Group</Button>
      <InlineError>{error}</InlineError>
      <DetailGroup title="Details">
        <DetailLine label="Name" value={group.name} />
        <DetailLine label="ID" value={group.id.toUpperCase()} />
        <DetailLine label={`Balance (${ticker.symbol})`} value={formatCoin(view.balanceSats)} />
        <DetailLine label={`Pending (${ticker.symbol})`} value={formatCoin(view.pendingSats)} />
        <DetailLine label="UTXOs" value={view.utxos} />
        <DetailLine label="Total Keys" value={group.n} />
        <DetailLine label="Keys Required" value={group.m} />
        <DetailLine label="Type" value="xPub" />
        {group.txid && <StackedDetail label="TXID (If Broadcasted)" value={group.txid} />}
      </DetailGroup>
    </SidePanel>
  );
}

type ExportFn = (psbt: string, owner: string, signed: boolean, initial: boolean) => void;

function TransactionLines({ tx, group, coin }: { tx: MultisigTransaction; group: MultisigGroup; coin: (s: bigint) => string }) {
  return (
    <DetailGroup>
      <DetailLine label="Status:" value={statusName[tx.status]} />
      <DetailLine label="Group:" value={group.name} />
      <DetailLine label="Amount:" value={coin(sats(tx.amount))} />
      <DetailLine label="Fee:" value={coin(sats(tx.fee))} />
      {recipientLines(tx, coin).map(([label, value]) =>
        label === 'Destination:' ? (
          <StackedDetail key={label} label={label} value={value} />
        ) : (
          <DetailLine key={label} label={label} value={value} />
        ),
      )}
      {tx.created && <DetailLine label="Created:" value={formatStamp(timestampDate(tx.created))} />}
      {tx.txid && <StackedDetail label="Transaction ID:" value={tx.txid} />}
      {tx.confirmations > 0 && <DetailLine label="Confirmations:" value={tx.confirmations} />}
      {tx.broadcastTime && <DetailLine label="Broadcasted:" value={formatStamp(timestampDate(tx.broadcastTime))} />}
    </DetailGroup>
  );
}

function SigningLines({ tx, group }: { tx: MultisigTransaction; group: MultisigGroup }) {
  return (
    <DetailGroup title="Signing Status:">
      <DetailLine label="Required signatures:" value={tx.requiredSignatures} />
      <DetailLine label="Current signatures:" value={signatureCount(tx)} />
      {tx.keyPsbts.map((k) => (
        <DetailLine key={k.keyId} label={keyOwner(group, k.keyId)} value={k.isSigned ? 'Signed' : 'Pending'} />
      ))}
    </DetailGroup>
  );
}

function ExportLines({ tx, group, onExport }: { tx: MultisigTransaction; group: MultisigGroup; onExport: ExportFn }) {
  const row = (key: string, label: string, state: string, onClick: (() => void) | null) => (
    <div key={key} className="flex items-center gap-3 text-[13px] leading-4">
      <div className="min-w-0 flex-1 break-words text-ink-2">{label}</div>
      <div className="font-semibold">{state}</div>
      <Button variant="ghost" className="h-7 px-2" disabled={!onClick} onClick={onClick ?? undefined}>
        Export
      </Button>
    </div>
  );
  return (
    <DetailGroup title="Export PSBTs:">
      {row('initial', 'Initial PSBT (unsigned)', 'Unsigned', () => onExport(tx.initialPsbt, 'Initial', false, true))}
      {tx.keyPsbts.map((k) => {
        const owner = keyOwner(group, k.keyId);
        return row(
          k.keyId,
          `${owner} PSBT`,
          k.isSigned ? 'Signed' : 'Unsigned',
          k.psbt ? () => onExport(k.psbt, owner, k.isSigned, false) : null,
        );
      })}
    </DetailGroup>
  );
}

function TransactionPanel({
  tx,
  group,
  coin,
  error,
  onClose,
  onSign,
  onBroadcast,
  onVoid,
  onExport,
}: {
  tx: MultisigTransaction;
  group: MultisigGroup;
  coin: (s: bigint) => string;
  error: string | null;
  onClose: () => void;
  onSign: () => void;
  onBroadcast: () => void;
  onVoid: () => void;
  onExport: ExportFn;
}) {
  const items = [
    { label: 'Export Initial PSBT', onSelect: () => onExport(tx.initialPsbt, 'Initial', false, true) },
    ...tx.keyPsbts
      .filter((k) => k.psbt)
      .map((k) => {
        const owner = keyOwner(group, k.keyId);
        return { label: `Export ${owner} PSBT`, onSelect: () => onExport(k.psbt, owner, k.isSigned, false) };
      }),
    ...(isDraft(tx) ? [{ label: 'Void Draft', onSelect: onVoid }] : []),
  ];
  return (
    <SidePanel title="Transaction Details" actions={<DotsMenu label="Transaction menu" items={items} />} onClose={onClose}>
      <div className="flex flex-col">
        <div className="text-[28px] leading-[36px] font-semibold break-all">{coin(sats(tx.amount))}</div>
        <div className="text-[12px] break-all text-ink-2">ID: {tx.id}</div>
      </div>
      <StatusChip tone={statusTone(tx.status)} label={statusName[tx.status]} />
      {canSign(tx, group) ? (
        <Button onClick={onSign}>Sign</Button>
      ) : (
        tx.status === TxStatus.READY_FOR_BROADCAST && <Button onClick={onBroadcast}>Broadcast</Button>
      )}
      <InlineError>{error}</InlineError>
      <TransactionLines tx={tx} group={group} coin={coin} />
      <SigningLines tx={tx} group={group} />
      <DetailGroup title="Export PSBTs:">
        <DetailLine label="Initial PSBT (unsigned)" value="Unsigned" />
        {tx.keyPsbts.map((k) => (
          <DetailLine key={k.keyId} label={`${keyOwner(group, k.keyId)} PSBT`} value={k.isSigned ? 'Signed' : 'Unsigned'} />
        ))}
      </DetailGroup>
    </SidePanel>
  );
}

function TransactionDetailsDialog({
  tx,
  group,
  coin,
  error,
  onClose,
  onVoid,
  onExport,
}: {
  tx: MultisigTransaction;
  group: MultisigGroup;
  coin: (s: bigint) => string;
  error: string | null;
  onClose: () => void;
  onVoid: () => void;
  onExport: ExportFn;
}) {
  return (
    <Dialog title="Transaction Details" subtitle={`ID: ${tx.id}`} onClose={onClose} onSubmit={onClose}>
      <StatusChip tone={statusTone(tx.status)} label={statusName[tx.status]} />
      <TransactionLines tx={tx} group={group} coin={coin} />
      <SigningLines tx={tx} group={group} />
      <ExportLines tx={tx} group={group} onExport={onExport} />
      <InlineError>{error}</InlineError>
      <div className="flex gap-2">
        {isDraft(tx) && (
          <Button variant="danger" onClick={onVoid}>
            Void Draft
          </Button>
        )}
        <Button type="submit" variant="secondary">
          Close
        </Button>
      </div>
    </Dialog>
  );
}
