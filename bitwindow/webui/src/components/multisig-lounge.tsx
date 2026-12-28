'use client';

import { create } from '@bufbuild/protobuf';
import { timestampDate } from '@bufbuild/protobuf/wkt';
import { useQueryClient } from '@tanstack/react-query';
import { useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { Labelled } from '@/components/modern/field';
import { Icon, type ModernIconName } from '@/components/modern/icon';
import { ListCard, type MenuItem, Panel, ToolPage } from '@/components/modern/page';
import {
  Action,
  ActionRow,
  Address,
  Amount,
  BigValue,
  Button,
  Card,
  CardError,
  ChoiceRow,
  Empty,
  FactRow,
  FormError,
  GroupTitle,
  Link,
  Note,
  Row,
  ValueRow,
} from '@/components/modern/parts';
import {
  copyValue,
  FundGroupPanel,
  GetKeyPanel,
  ImportPsbtPanel,
  ImportTxidPanel,
  MultisigSpendPanel,
  NewGroupPanel,
  SpendPanel,
  toast,
} from '@/components/multisig-forms';
import { type MultisigGroup, MultisigGroupSchema, type MultisigTransaction, TxStatus, TxType } from '@/gen/multisig/v1/multisig_pb';
import { MultisigLoungeService } from '@/gen/multisiglounge/v1/multisiglounge_pb';
import { downloadFile } from '@/lib/csv';
import { middleEllipsis } from '@/lib/explorer';
import { formatCoin, formatTime, shortId } from '@/lib/format';
import {
  canSign,
  type GroupSort,
  groupData,
  groupLine,
  groupSortLabels,
  isDraft,
  keyOwner,
  keyStatus,
  psbtExport,
  recipientLines,
  sats,
  signatureCount,
  signaturesText,
  sortGroups,
  sortTransactions,
  statusLabel,
  type TransactionSort,
  transactionSortLabels,
  txStatusText,
  txWaits,
  typeName,
  walletKeys,
} from '@/lib/multisig';
import {
  cleanupPsbt,
  type GroupView,
  recordPsbt,
  storedTransaction,
  updateStatus,
  useMultisig,
  useMultisigClients,
} from '@/lib/multisig-queries';
import { keys, useNetwork, useWallets } from '@/lib/queries';
import { useClient } from '@/lib/rpc';
import type { Ticker } from '@/lib/ticker';

type Open =
  | { kind: 'new' }
  | { kind: 'fund' }
  | { kind: 'spend' }
  | { kind: 'key' }
  | { kind: 'group'; id: string }
  | { kind: 'tx'; id: string }
  | { kind: 'importTxid' }
  | { kind: 'importPsbt' }
  | { kind: 'combine' }
  | null;

type ExportFn = (psbt: string, owner: string, signed: boolean, initial: boolean) => void;

const unknownGroup = (id: string) => create(MultisigGroupSchema, { id, name: 'Unknown' });

const groupColumns = Object.keys(groupSortLabels).filter((c): c is GroupSort => c in groupSortLabels);
const transactionColumns = Object.keys(transactionSortLabels).filter((c): c is TransactionSort => c in transactionSortLabels);

function sortLabel(what: string, label: string, selected: boolean, ascending: boolean): string {
  return selected ? `Sort ${what} by ${label} ${ascending ? '↑' : '↓'}` : `Sort ${what} by ${label}`;
}

function statusIcon(tx: MultisigTransaction): ModernIconName {
  if (tx.status === TxStatus.CONFIRMED || tx.status === TxStatus.COMPLETED) {
    return 'check';
  }
  if (tx.status === TxStatus.VOIDED) {
    return 'x';
  }
  if (tx.type === TxType.DEPOSIT) {
    return 'arrowDown';
  }
  if (tx.status === TxStatus.NEEDS_SIGNATURES || tx.status === TxStatus.AWAITING_SIGNED_PSBTS) {
    return 'iconPen';
  }
  return 'arrowUp';
}

const ready = (tx: MultisigTransaction) =>
  tx.status === TxStatus.READY_TO_COMBINE || tx.status === TxStatus.READY_FOR_BROADCAST;

export function MultisigLoungePage() {
  const state = useMultisig();
  const network = useNetwork();
  const queryClient = useQueryClient();
  const lounge = useClient(MultisigLoungeService);
  const [open, setOpen] = useState<Open>(null);
  const [groupSort, setGroupSort] = useState<GroupSort>('name');
  const [groupsUp, setGroupsUp] = useState(true);
  const [txSort, setTxSort] = useState<TransactionSort>('date');
  const [txsUp, setTxsUp] = useState(false);
  const [exportError, setExportError] = useState<string | null>(null);
  const ticker = network.ticker;

  const refresh = () => void queryClient.invalidateQueries({ queryKey: keys.l1 });
  const close = () => setOpen(null);
  const toggle = (next: { kind: 'group' | 'tx'; id: string }) => {
    setExportError(null);
    setOpen(open?.kind === next.kind && open.id === next.id ? null : next);
  };

  const filter: MenuItem[] = [
    ...groupColumns.map((c) => ({
      label: sortLabel('Groups', groupSortLabels[c], c === groupSort, groupsUp),
      onSelect: () => {
        setGroupsUp(c !== groupSort || !groupsUp);
        setGroupSort(c);
      },
    })),
    ...transactionColumns.map((c) => ({
      label: sortLabel('Transactions', transactionSortLabels[c], c === txSort, txsUp),
      onSelect: () => {
        setTxsUp(c !== txSort || !txsUp);
        setTxSort(c);
      },
    })),
  ];

  if (state.error) {
    return (
      <ToolPage title="Multisig Lounge" filter={filter}>
        <Card title="Error Loading Multisig Data" trailing={<Link label="Retry" onClick={() => void state.refetch()} />}>
          <CardError error={errorText(state.error)} />
        </Card>
      </ToolPage>
    );
  }

  const loading = state.isPending;
  const views = state.data?.groups ?? [];
  const allTxs = state.data?.transactions ?? [];
  const groups = sortGroups(views, groupSort, groupsUp);
  const viewOf = (id: string) => views.find((g) => g.group.id === id);
  const groupOf = (tx: MultisigTransaction) => viewOf(tx.groupId)?.group ?? unknownGroup(tx.groupId);
  const rows = sortTransactions(
    allTxs.filter((tx) => viewOf(tx.groupId)),
    txSort,
    txsUp,
  );
  const groupError = state.data?.missing.join('\n') || null;

  const exportPsbt = async (tx: MultisigTransaction, psbt: string, owner: string, signed: boolean, initial: boolean) => {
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
      toast(`PSBT exported successfully to ${file.name}`, 'success');
    } catch (err) {
      setExportError(`Failed to export PSBT: ${errorText(err)}`);
    }
  };

  const openView = open?.kind === 'group' ? viewOf(open.id) : undefined;
  const openTx = open?.kind === 'tx' ? rows.find((t) => t.id === open.id) : undefined;
  const panel =
    open?.kind === 'new' ? (
      <NewGroupPanel groups={views.map((g) => g.group)} onClose={close} onDone={refresh} />
    ) : open?.kind === 'fund' ? (
      <FundGroupPanel
        groups={views}
        group={null}
        onClose={() => {
          close();
          refresh();
        }}
      />
    ) : open?.kind === 'spend' ? (
      <MultisigSpendPanel groups={views} transactions={allTxs} onClose={close} onDone={refresh} />
    ) : open?.kind === 'key' ? (
      <GetKeyPanel onClose={close} />
    ) : open?.kind === 'importTxid' ? (
      <ImportTxidPanel onClose={close} onDone={refresh} />
    ) : open?.kind === 'importPsbt' ? (
      <ImportPsbtPanel groups={views} onClose={close} onDone={refresh} />
    ) : open?.kind === 'combine' ? (
      <CombineBroadcastPanel
        transactions={rows}
        groups={views.map((g) => g.group)}
        transactionId={null}
        ticker={ticker}
        onClose={close}
        onDone={close}
        onRefresh={refresh}
      />
    ) : open?.kind === 'group' ? (
      openView ? (
        <GroupPanel key={openView.group.id} view={openView} transactions={allTxs} ticker={ticker} onClose={close} onRefresh={refresh} />
      ) : (
        <Panel title="Group" onClose={close}>
          <Empty>Not in this wallet</Empty>
        </Panel>
      )
    ) : open?.kind === 'tx' ? (
      openTx ? (
        <TransactionPanel
          key={openTx.id}
          tx={openTx}
          group={groupOf(openTx)}
          rows={rows}
          groups={views.map((g) => g.group)}
          ticker={ticker}
          exportError={exportError}
          onExport={(psbt, owner, signed, initial) => void exportPsbt(openTx, psbt, owner, signed, initial)}
          onClose={close}
          onRefresh={refresh}
        />
      ) : (
        <Panel title="Transaction" onClose={close}>
          <Empty>Not in this wallet</Empty>
        </Panel>
      )
    ) : null;

  return (
    <ToolPage title="Multisig Lounge" filter={filter} panel={panel} phonePage>
      <ActionRow>
        <Action icon="plus" label="New Group" onClick={() => setOpen({ kind: 'new' })} />
        <Action icon="arrowDown" label="Fund" onClick={views.length === 0 ? null : () => setOpen({ kind: 'fund' })} />
        <Action
          icon="arrowUp"
          label="Spend"
          onClick={views.some((v) => v.balanceSats > 0n) ? () => setOpen({ kind: 'spend' }) : null}
        />
        <Action icon="shield" label="Get Key" onClick={() => setOpen({ kind: 'key' })} />
      </ActionRow>
      <ListCard
        title="Groups"
        error={groupError}
        loading={loading && groups.length === 0 ? 'Loading multisig groups...' : null}
        empty="No multisig groups yet"
      >
        {groups.map((v) => (
          <Row
            key={v.group.id}
            icon="shield"
            accent={v.pendingSats !== 0n}
            title={v.group.name}
            subtitle={[groupLine(v.group.m, v.group.n, v.utxos), ...(v.pendingSats !== 0n ? ['Pending'] : [])].join(' · ')}
            trailing={<Amount value={formatCoin(v.balanceSats)} detail={ticker.symbol} />}
            chevron
            onClick={() => toggle({ kind: 'group', id: v.group.id })}
          />
        ))}
      </ListCard>
      <ListCard
        title="Transactions"
        loading={loading && rows.length === 0 ? 'Loading multisig transactions...' : null}
        empty="No transactions yet"
      >
        {rows.map((tx) => (
          <Row
            key={tx.id}
            icon={statusIcon(tx)}
            accent={txWaits(tx.status)}
            title={groupOf(tx).name}
            subtitle={txStatusText(tx)}
            trailing={<Amount value={formatCoin(sats(tx.amount))} detail={ticker.symbol} />}
            chevron
            onClick={() => toggle({ kind: 'tx', id: tx.id })}
          />
        ))}
      </ListCard>
      <Card title="Other Actions">
        <Row
          icon="qrCode"
          title="Import from TXID"
          subtitle="Get a group that a transaction stores"
          onClick={() => setOpen({ kind: 'importTxid' })}
        />
        <Row icon="arrowDown" title="Import PSBT" onClick={() => setOpen({ kind: 'importPsbt' })} />
        <Row icon="layers" title="Combine & Broadcast" onClick={() => setOpen({ kind: 'combine' })} />
      </Card>
    </ToolPage>
  );
}

/** One group: its balance, its details, and the steps that fund it and spend from it. */
function GroupPanel({
  view,
  transactions,
  ticker,
  onClose,
  onRefresh,
}: {
  view: GroupView;
  transactions: MultisigTransaction[];
  ticker: Ticker;
  onClose: () => void;
  onRefresh: () => void;
}) {
  const [step, setStep] = useState<'home' | 'fund' | 'spend'>('home');
  const home = () => setStep('home');
  const { group } = view;
  if (step === 'fund') {
    return (
      <FundGroupPanel
        groups={[view]}
        group={group}
        onClose={() => {
          onClose();
          onRefresh();
        }}
        onBack={home}
      />
    );
  }
  if (step === 'spend') {
    return (
      <SpendPanel
        view={view}
        transactions={transactions}
        onClose={onClose}
        onBack={home}
        onDone={() => {
          onRefresh();
          home();
        }}
      />
    );
  }
  const id = group.id.toUpperCase();
  return (
    <Panel title={group.name} onClose={onClose} footer={<Button label="Fund This Group" onClick={() => setStep('fund')} />}>
      <BigValue value={formatCoin(view.balanceSats, ticker.symbol)} detail={groupLine(group.m, group.n, view.utxos)} />
      <ValueRow label="Pending" value={formatCoin(view.pendingSats, ticker.symbol)} />
      <ValueRow label="ID" value={id} onClick={() => copyValue('ID', id)} />
      <ValueRow label="Type" value="xPub" />
      {group.txid !== '' && <ValueRow label="TXID" value={shortId(group.txid, 6)} onClick={() => copyValue('TXID', group.txid)} />}
      <GroupTitle>Keys</GroupTitle>
      {group.keys.map((key) => (
        <FactRow key={key.xpub} icon="shield" title={key.owner} subtitle={key.isWallet ? 'Wallet key' : 'External key'} />
      ))}
      <GroupTitle>Other Actions</GroupTitle>
      <Row icon="arrowUp" title="Create Transaction" onClick={view.balanceSats > 0n ? () => setStep('spend') : null} />
    </Panel>
  );
}

/** One transaction: its amount, its signatures, and the steps that sign, export and broadcast it. */
function TransactionPanel({
  tx,
  group,
  rows,
  groups,
  ticker,
  exportError,
  onExport,
  onClose,
  onRefresh,
}: {
  tx: MultisigTransaction;
  group: MultisigGroup;
  rows: MultisigTransaction[];
  groups: MultisigGroup[];
  ticker: Ticker;
  exportError: string | null;
  onExport: ExportFn;
  onClose: () => void;
  onRefresh: () => void;
}) {
  const clients = useMultisigClients();
  const [step, setStep] = useState<'home' | 'sign' | 'export' | 'combine'>('home');
  const [error, setError] = useState<string | null>(null);
  const [voiding, setVoiding] = useState(false);
  const coin = (value: bigint) => formatCoin(value, ticker.symbol);
  const home = () => setStep('home');

  if (step === 'sign') {
    return <SignStep tx={tx} group={group} groups={groups} ticker={ticker} onBack={home} onRefresh={onRefresh} />;
  }
  if (step === 'export') {
    return (
      <Panel title="Export PSBTs" onClose={onClose} onBack={home} footer={exportError ? <FormError error={exportError} /> : undefined}>
        <Row
          icon="fileText"
          title="Initial PSBT"
          subtitle="Unsigned"
          trailing={<Icon name="download" size={16} />}
          onClick={() => onExport(tx.initialPsbt, 'Initial', false, true)}
        />
        {tx.keyPsbts.map((k) => {
          const owner = keyOwner(group, k.keyId);
          return (
            <Row
              key={k.keyId}
              icon="fileText"
              title={`${owner} PSBT`}
              subtitle={k.isSigned ? 'Signed' : 'Unsigned'}
              trailing={<Icon name="download" size={16} />}
              onClick={k.psbt ? () => onExport(k.psbt, owner, k.isSigned, false) : null}
            />
          );
        })}
      </Panel>
    );
  }
  if (step === 'combine') {
    return (
      <CombineBroadcastPanel
        transactions={rows}
        groups={groups}
        transactionId={tx.id}
        ticker={ticker}
        onClose={onClose}
        onBack={home}
        onDone={home}
        onRefresh={onRefresh}
      />
    );
  }

  const voidDraft = async () => {
    setError(null);
    setVoiding(true);
    try {
      await updateStatus(clients, tx.id, TxStatus.VOIDED);
      onRefresh();
    } catch (err) {
      setError(`Failed to void draft: ${errorText(err)}`);
    } finally {
      setVoiding(false);
    }
  };

  const signs = canSign(tx, group);
  const signed = signatureCount(tx);
  const menu: MenuItem[] = [
    { label: 'Copy ID', onSelect: () => copyValue('ID', tx.id) },
    ...(tx.txid ? [{ label: 'Copy TXID', onSelect: () => copyValue('TXID', tx.txid) }] : []),
  ];
  return (
    <Panel
      title={group.name}
      onClose={onClose}
      busy={voiding}
      menu={menu}
      footer={
        signs || ready(tx) || error ? (
          <>
            <FormError error={error} />
            {signs ? (
              <Button label="Sign" onClick={() => setStep('sign')} />
            ) : (
              ready(tx) && (
                <Button
                  label={tx.status === TxStatus.READY_TO_COMBINE ? 'Combine & Broadcast' : 'Broadcast'}
                  onClick={() => setStep('combine')}
                />
              )
            )}
          </>
        ) : undefined
      }
    >
      <BigValue value={coin(sats(tx.amount))} detail={txStatusText(tx)} />
      {tx.payees.length < 2 ? (
        <ValueRow label="To" value={middleEllipsis(tx.destination, 8)} onClick={() => copyValue('Address', tx.destination)} />
      ) : (
        recipientLines(tx, coin).map(([label, value]) => <ValueRow key={label} label={label} value={value} />)
      )}
      <ValueRow label="Fee" value={coin(sats(tx.fee))} />
      {tx.created && <ValueRow label="Created" value={formatTime(timestampDate(tx.created))} />}
      {tx.broadcastTime && <ValueRow label="Broadcasted" value={formatTime(timestampDate(tx.broadcastTime))} />}
      {tx.confirmations > 0 && <ValueRow label="Confirmations" value={tx.confirmations} />}
      {tx.txid !== '' && (
        <ValueRow label="Transaction ID" value={shortId(tx.txid, 6)} onClick={() => copyValue('TXID', tx.txid)} />
      )}
      <ValueRow label="ID" value={tx.id} onClick={() => copyValue('ID', tx.id)} />
      <ValueRow label="Type" value={typeName(tx.type)} />
      {tx.keyPsbts.length > 0 && (
        <>
          <GroupTitle>Signatures</GroupTitle>
          {tx.keyPsbts.map((k) => (
            <FactRow
              key={k.keyId}
              icon={k.isSigned ? 'check' : signed < tx.requiredSignatures ? 'iconPen' : 'shield'}
              title={keyOwner(group, k.keyId)}
              subtitle={k.isSigned ? 'Signed' : signed < tx.requiredSignatures ? 'Waits for a signature' : 'Not necessary'}
            />
          ))}
        </>
      )}
      <GroupTitle>Other Actions</GroupTitle>
      <Row icon="externalLink" title="Export PSBTs" onClick={() => setStep('export')} />
      {isDraft(tx) && <Row icon="trash" title="Void Draft" onClick={voiding ? null : () => void voidDraft()} />}
    </Panel>
  );
}

/** The review of a transaction before the keys of this wallet sign it. */
function SignStep({
  tx,
  group,
  groups,
  ticker,
  onBack,
  onRefresh,
}: {
  tx: MultisigTransaction;
  group: MultisigGroup;
  groups: MultisigGroup[];
  ticker: Ticker;
  onBack: () => void;
  onRefresh: () => void;
}) {
  const clients = useMultisigClients();
  const walletId = useWallets().data?.activeWalletId ?? '';
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const own = walletKeys(group);
  const unsigned = own.filter((k) => !tx.keyPsbts.some((kp) => kp.keyId === k.xpub && kp.isSigned));

  const sign = async () => {
    setBusy(true);
    setError(null);
    try {
      const before = signatureCount(tx);
      if (own.length === 0) {
        throw new Error('No wallet keys found in group');
      }
      if (!tx.keyPsbts.some((kp) => !kp.isSigned && kp.psbt !== '' && own.some((k) => k.xpub === kp.keyId))) {
        setError('No unsigned PSBTs available to sign');
        return;
      }
      if (!walletId) {
        throw new Error('No active wallet');
      }
      const res = await clients.lounge
        .signTransaction({ psbtBase64: tx.initialPsbt, group: groupData(group), walletId })
        .catch((err: unknown) => {
          throw new Error(`Multisig PSBT signing failed: ${errorText(err)}`);
        });
      await recordPsbt(clients, tx.id, res.psbtBase64, groups);
      const after = await storedTransaction(clients, tx.id);
      const count = after ? signatureCount(after) : 0;
      if (count <= before) {
        toast('Failed to add signatures to transaction', 'error');
      } else {
        toast(
          res.isComplete
            ? 'Transaction signed and completed successfully!'
            : `Transaction signed successfully (${count}/${group.m} signatures)`,
          'success',
        );
      }
      onRefresh();
      onBack();
    } catch (err) {
      setError(`Failed to sign transaction: ${errorText(err)}`);
    } finally {
      setBusy(false);
    }
  };

  return (
    <Panel
      title="Sign Transaction Preview"
      onClose={onBack}
      busy={busy}
      footer={
        <>
          <FormError error={error} />
          <Button label="Sign Transaction" loading={busy} onClick={busy || unsigned.length === 0 ? null : () => void sign()} />
        </>
      }
    >
      <BigValue value={formatCoin(sats(tx.amount), ticker.symbol)} detail={group.name} />
      <Labelled label="Destination">
        <Address address={tx.destination} />
      </Labelled>
      <div className="h-2" />
      <ValueRow label="Fee" value={formatCoin(sats(tx.fee), ticker.symbol)} />
      <ValueRow label="Transaction ID" value={shortId(tx.id)} />
      <ValueRow label="Current Signatures" value={`${signatureCount(tx)}/${group.m}`} />
      <ValueRow label="Wallet Keys Available" value={unsigned.length} />
      {unsigned.length > 0 && <ValueRow label="Keys to Be Signed" value={unsigned.map((k) => k.owner).join(', ')} />}
      <GroupTitle>Key Status</GroupTitle>
      {group.keys.map((key) => {
        const status = keyStatus(tx, key);
        return (
          <FactRow
            key={key.xpub}
            icon={status.tone === 'success' ? 'check' : 'iconPen'}
            title={key.owner}
            subtitle={key.isWallet ? `Wallet key · ${status.label[0].toLowerCase()}${status.label.slice(1)}` : status.label}
          />
        );
      })}
    </Panel>
  );
}

/** Combines the PSBTs of a signed transaction and broadcasts it. */
function CombineBroadcastPanel({
  transactions,
  groups,
  transactionId,
  ticker,
  onClose,
  onBack,
  onDone,
  onRefresh,
}: {
  transactions: MultisigTransaction[];
  groups: MultisigGroup[];
  /** Null selects the first transaction that is ready. */
  transactionId: string | null;
  ticker: Ticker;
  onClose: () => void;
  onBack?: () => void;
  onDone: () => void;
  onRefresh: () => void;
}) {
  const clients = useMultisigClients();
  const eligible = transactions.filter(ready);
  const [selectedId, setSelectedId] = useState<string | null>(transactionId);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const selected = eligible.find((t) => t.id === selectedId) ?? eligible[0];
  const groupOf = (tx: MultisigTransaction) => groups.find((g) => g.id === tx.groupId);
  const coin = (value: bigint) => formatCoin(value, ticker.symbol);

  const run = async () => {
    if (!selected) {
      return;
    }
    setBusy(true);
    setError(null);
    try {
      const group = groupOf(selected);
      if (!group) {
        throw new Error('Group not found');
      }
      const signed = [...new Set(selected.keyPsbts.filter((k) => k.isSigned && k.psbt !== '').map((k) => k.psbt))];
      if (signed.length === 0) {
        throw new Error('No signed PSBTs found');
      }
      if (signatureCount(selected) < group.m) {
        throw new Error(`Insufficient signatures: ${signatureCount(selected)}/${group.m} required`);
      }
      const res = await clients.lounge.combineAndBroadcast({ psbts: signed, group: groupData(group) });
      await updateStatus(clients, selected.id, TxStatus.BROADCASTED, { txid: res.txid, broadcastTime: new Date() });
      await cleanupPsbt(clients, selected.id, groups);
      toast(`Transaction broadcast: ${res.txid}`, 'success');
      onRefresh();
      onDone();
    } catch (err) {
      setError(errorText(err));
    } finally {
      setBusy(false);
    }
  };

  return (
    <Panel
      title="Combine & Broadcast"
      onClose={onClose}
      onBack={onBack}
      busy={busy}
      menu={[{ label: 'Refresh Transactions', onSelect: onRefresh }]}
      footer={
        <>
          <FormError error={error} />
          {selected && (
            <Button
              label={selected.status === TxStatus.READY_TO_COMBINE ? 'Combine & Broadcast' : 'Broadcast'}
              loading={busy}
              onClick={busy ? null : () => void run()}
            />
          )}
        </>
      }
    >
      {!selected ? (
        <>
          <Empty>No transactions ready for processing found.</Empty>
          <Note>Complete signing for transactions before processing.</Note>
        </>
      ) : (
        <>
          {eligible.length > 1 ? (
            <>
              <GroupTitle>{`Available Transactions (${eligible.length})`}</GroupTitle>
              {eligible.map((tx) => (
                <ChoiceRow
                  key={tx.id}
                  icon="arrowUp"
                  title={groupOf(tx)?.name ?? 'Unknown'}
                  subtitle={`${coin(sats(tx.amount))} · ${tx.id}`}
                  selected={tx.id === selected.id}
                  onClick={() => setSelectedId(tx.id)}
                />
              ))}
              <GroupTitle>Transaction Details</GroupTitle>
            </>
          ) : (
            <>
              <BigValue value={coin(sats(selected.amount))} detail={groupOf(selected)?.name ?? 'Unknown'} />
              <ValueRow label="ID" value={selected.id} />
            </>
          )}
          <ValueRow label="Signatures" value={signaturesText(selected).replace(' signatures', '')} />
          <ValueRow label="Status" value={statusLabel[selected.status]} />
          <div className="py-2">
            <Labelled label="Destination">
              <Address address={selected.destination} />
            </Labelled>
          </div>
        </>
      )}
    </Panel>
  );
}
