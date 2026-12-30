'use client';

import { useQuery } from '@tanstack/react-query';
import { useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { CopyLink } from '@/components/modern/copy';
import { Panel } from '@/components/modern/page';
import {
  Amount,
  BigValue,
  Button,
  CardError,
  Empty,
  FormError,
  GroupTitle,
  Row,
  SkeletonRows,
  shortOutput,
  ValueRow,
} from '@/components/modern/parts';
import { CoinAmount } from '@/components/modern/unit';
import { TransactionDiagram } from '@/components/transaction-diagram';
import { TxidRow } from '@/components/txid-row';
import { copyText } from '@/components/ui';
import { type TransactionInput, type TransactionOutput, WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import {
  decodedFeeRateText,
  decodedFeeText,
  decodedSizeLines,
  decodedTotalInputText,
  decodeErrorText,
  inputAmountText,
  middleEllipsis,
  signedInputsText,
} from '@/lib/explorer';
import { shortId } from '@/lib/format';
import { useClient } from '@/lib/rpc';
import { fieldBytes, type ParsedTransaction, parseTransactionHex, TxParseError } from '@/lib/tx-bytes';
import { opReturnText } from '@/lib/tx-diagram';
import { useMoney } from '@/lib/unit';

type Step =
  | { kind: 'inputs' }
  | { kind: 'outputs' }
  | { kind: 'bytes' }
  | { kind: 'diagram' }
  | { kind: 'input'; input: TransactionInput }
  | { kind: 'output'; output: TransactionOutput };

/** One transaction: its money, facts, inputs, outputs and bytes. blockHash names its block when the caller knows it. */
export function TransactionPanel({
  txid,
  blockHash = '',
  onClose,
  onBack,
}: {
  txid: string;
  blockHash?: string;
  onClose: () => void;
  onBack?: () => void;
}) {
  const wallet = useClient(WalletManagerService);
  const { coin, ticker } = useMoney();
  const [steps, setSteps] = useState<Step[]>([]);
  const decoded = useQuery({
    queryKey: ['l1', 'decode', txid, blockHash],
    queryFn: () => wallet.decodeTransaction({ input: txid, blockHash }),
  });
  const push = (step: Step) => setSteps([...steps, step]);
  const pop = () => setSteps(steps.slice(0, -1));
  const tx = decoded.data;
  const step = steps[steps.length - 1];
  const copyRow = (label: string, value: string) => (
    <ValueRow label={label} value={value} onClick={() => void copyText(value)} />
  );

  if (tx && step?.kind === 'input') {
    const input = step.input;
    const previous = `${input.prevTxid}:${input.prevVout}`;
    return (
      <Panel title={`Input ${input.index}`} onClose={onClose} onBack={pop}>
        <BigValue value={input.isCoinbase ? 'N/A' : inputAmountText(input, coin)} />
        {input.address && copyRow('Address', input.address)}
        {!input.isCoinbase && copyRow('Previous Output', previous)}
        <ValueRow label="Sequence" value={`${input.sequence}`} />
      </Panel>
    );
  }
  if (tx && step?.kind === 'output') {
    const output = step.output;
    return (
      <Panel title={`Output ${output.index}`} onClose={onClose} onBack={pop}>
        <BigValue value={coin(output.valueSats)} />
        {output.address && copyRow('Address', output.address)}
        {output.scriptType === 'nulldata' && copyRow('OP_RETURN', opReturnText(output.scriptPubkeyHex))}
        {output.isMine && <ValueRow label="Owner" value={output.isChange ? 'Your change' : 'Your wallet'} />}
        <ValueRow label="Type" value={output.scriptType} />
      </Panel>
    );
  }
  if (tx && step?.kind === 'inputs') {
    return (
      <Panel title="Inputs" onClose={onClose} onBack={pop}>
        {tx.inputs.length === 0 && <Empty>No inputs</Empty>}
        {tx.inputs.map((input) => (
          <Row
            key={input.index}
            icon="arrowDown"
            title={input.isCoinbase ? 'Coinbase' : input.address ? middleEllipsis(input.address, 8) : 'Unknown'}
            subtitle={input.isCoinbase ? 'New coins' : shortOutput(`${input.prevTxid}:${input.prevVout}`)}
            trailing={
              input.isCoinbase || (input.valueSats === 0n && input.address === '') ? (
                <Amount value={inputAmountText(input, coin)} />
              ) : (
                <CoinAmount sats={input.valueSats} />
              )
            }
            chevron
            onClick={() => push({ kind: 'input', input })}
          />
        ))}
      </Panel>
    );
  }
  if (tx && step?.kind === 'outputs') {
    return (
      <Panel title="Outputs" onClose={onClose} onBack={pop}>
        {tx.outputs.length === 0 && <Empty>No outputs</Empty>}
        {tx.outputs.map((output) => (
          <Row
            key={output.index}
            icon="arrowUp"
            title={outputTitle(output)}
            subtitle={[output.isMine ? (output.isChange ? 'Your change' : 'Your wallet') : null, output.scriptType]
              .filter(Boolean)
              .join(' · ')}
            trailing={<CoinAmount sats={output.valueSats} />}
            chevron
            onClick={() => push({ kind: 'output', output })}
          />
        ))}
      </Panel>
    );
  }
  if (tx && step?.kind === 'diagram') {
    return (
      <Panel title="Diagram" onClose={onClose} onBack={pop}>
        <TransactionDiagram tx={tx} />
      </Panel>
    );
  }
  if (tx && step?.kind === 'bytes') {
    return <BytesPanel hex={tx.raw} onBack={pop} onClose={onClose} />;
  }

  const unit = `${ticker.subunitSingular}/vB`;
  return (
    <Panel
      title="Transaction"
      onClose={onClose}
      onBack={onBack}
      footer={decoded.error ? <Button label="Retry" onClick={() => void decoded.refetch()} /> : undefined}
    >
      {decoded.error ? (
        <FormError error={decodeErrorText(errorText(decoded.error))} />
      ) : !tx ? (
        <SkeletonRows label="Loading the transaction" />
      ) : (
        <>
          <BigValue value={coin(tx.totalOutputSats)} detail="Total Output" />
          {tx.warningMessage.trim() && <FormError error={tx.warningMessage.trim()} />}
          <TxidRow txid={tx.txid} />
          {blockHash && copyRowShort('Block Hash', blockHash)}
          {tx.isPsbt && <ValueRow label="Signed" value={signedInputsText(tx)} />}
          <ValueRow label="Fee" value={decodedFeeText(tx, coin)} />
          <ValueRow label="Fee Rate" value={decodedFeeRateText(tx, unit)} />
          <ValueRow label="Total Input" value={decodedTotalInputText(tx, coin)} />
          {decodedSizeLines(tx).map(([label, value]) => (
            <ValueRow key={label} label={label} value={value} />
          ))}
          <ValueRow label="Version" value={`${tx.version}`} />
          <ValueRow label="Lock Time" value={`${tx.locktime}`} />
          <GroupTitle>Contents</GroupTitle>
          <Row icon="arrowDown" title={`Inputs (${tx.inputs.length})`} onClick={() => push({ kind: 'inputs' })} />
          <Row icon="arrowUp" title={`Outputs (${tx.outputs.length})`} onClick={() => push({ kind: 'outputs' })} />
          <Row icon="split" title="Diagram" onClick={() => push({ kind: 'diagram' })} />
          <Row icon="fileText" title="Bytes" onClick={() => push({ kind: 'bytes' })} />
        </>
      )}
    </Panel>
  );
}

function outputTitle(output: TransactionOutput): string {
  if (output.address) {
    return middleEllipsis(output.address, 8);
  }
  return output.scriptType === 'nulldata' ? `OP_RETURN: ${opReturnText(output.scriptPubkeyHex)}` : 'Unknown';
}

function copyRowShort(label: string, value: string) {
  return <ValueRow label={label} value={shortId(value)} title={value} onClick={() => void copyText(value)} />;
}

/** The fields of a raw transaction, or the reason why it has none. */
function BytesPanel({ hex, onBack, onClose }: { hex: string; onBack: () => void; onClose: () => void }) {
  let parsed: ParsedTransaction | null = null;
  let error: string | null = null;
  try {
    parsed = parseTransactionHex(hex);
  } catch (err) {
    error = err instanceof TxParseError ? err.message : String(err);
  }
  return (
    <Panel title="Bytes" onClose={onClose} onBack={onBack}>
      {hex === '' ? (
        <Empty>No raw data available</Empty>
      ) : (
        <>
          <div className="flex items-center gap-3 py-2">
            <span className="min-w-0 flex-1 text-[14px] text-ink-2">
              {parsed
                ? `${parsed.isSegwit ? 'SegWit' : 'Legacy'} · ${parsed.inputCount} in · ${parsed.outputCount} out · ${fieldBytes(parsed.fields)} bytes`
                : 'Raw Hex'}
            </span>
            <CopyLink text={hex} label="Copy Hex" />
          </div>
          {error && <CardError error={`Could not decode the fields (${error}).`} />}
          {parsed ? (
            parsed.fields.map((field) => (
              <div key={`${field.offset}:${field.label}`} className="flex flex-col gap-1 py-2.5">
                <div className="flex items-baseline gap-3">
                  <span className="min-w-0 flex-1 truncate text-[16px]">{field.label}</span>
                  <span className="shrink-0 text-[14px] text-ink-2">
                    {`Byte ${field.offset} · ${field.hex.length / 2} byte${field.hex.length === 2 ? '' : 's'}`}
                  </span>
                </div>
                {field.value !== undefined && <span className="text-[14px] break-all text-ink-2">{field.value}</span>}
                <span className="font-mono text-[12px] break-all select-text">{field.hex}</span>
              </div>
            ))
          ) : (
            <span className="font-mono text-[12px] break-all select-text">{hex}</span>
          )}
        </>
      )}
    </Panel>
  );
}
