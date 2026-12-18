'use client';

import { useEffect, useRef, useState } from 'react';
import { DataTable } from '@/components/data-table';
import { Dialog } from '@/components/dialog';
import { CopyValue, monoClass, Tabs, WarningAlert } from '@/components/explorer-parts';
import { errorText } from '@/components/l1-overview';
import { useMoney } from '@/components/news-parts';
import { Button, copyText, cx, DetailGroup, DetailLine, InlineError, TextInput } from '@/components/ui';
import { type DecodeTransactionResponse, WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import {
  decodedFeeRateText,
  decodedFeeText,
  decodedFormLabel,
  decodedSizeLines,
  decodedTotalInputText,
  decodeErrorText,
  inputAddressText,
  inputAmountText,
  previousOutputText,
  signedInputsText,
} from '@/lib/explorer';
import { usePhone } from '@/lib/phone';
import { useClient } from '@/lib/rpc';
import { fieldBytes, type ParsedTransaction, parseTransactionHex, TxParseError } from '@/lib/tx-bytes';

/**
 * With a txid, it opens on that transaction, owned by the wallet or not. blockHash names its block
 * when the caller knows it. With no txid, the user pastes a txid, a raw transaction or a PSBT.
 */
export function TransactionDialog({ txid, blockHash = '', onClose }: { txid?: string; blockHash?: string; onClose: () => void }) {
  const wallet = useClient(WalletManagerService);
  const phone = usePhone();
  const fixed = txid !== undefined;
  const [input, setInput] = useState(txid ?? '');
  const [decoded, setDecoded] = useState<DecodeTransactionResponse | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const reads = useRef(0);

  const decode = async (text: string) => {
    const trimmed = text.trim();
    if (trimmed === '') {
      return;
    }
    const read = ++reads.current;
    setBusy(true);
    setError(null);
    try {
      const res = await wallet.decodeTransaction({ input: trimmed, blockHash });
      if (read === reads.current) {
        setDecoded(res);
      }
    } catch (err) {
      if (read === reads.current) {
        setDecoded(null);
        setError(decodeErrorText(errorText(err)));
      }
    } finally {
      if (read === reads.current) {
        setBusy(false);
      }
    }
  };

  const decodeRef = useRef(decode);
  decodeRef.current = decode;
  useEffect(() => {
    if (txid !== undefined) {
      void decodeRef.current(txid);
    }
  }, [txid]);

  return (
    <Dialog
      title={fixed ? 'Transaction' : 'Load Transaction'}
      subtitle={fixed ? txid : 'Paste a txid, raw transaction hex, or base64 PSBT'}
      onClose={onClose}
      onSubmit={() => void decode(input)}
      className="w-[900px] [&>div:first-child_p]:break-all"
    >
      {!fixed && (
        <div className="flex flex-col gap-2 sm:flex-row">
          {phone ? (
            <textarea
              aria-label="txid / transaction hex / base64 PSBT"
              value={input}
              onChange={(e) => setInput(e.target.value)}
              placeholder="txid / transaction hex / base64 PSBT"
              rows={3}
              spellCheck={false}
              className="w-full resize-none rounded-control bg-sunken px-4 py-[10px] text-[16px] break-all text-ink outline-none placeholder:text-ink-2 focus:outline-2 focus:outline-offset-1 focus:outline-accent/60"
            />
          ) : (
            <TextInput
              aria-label="txid / transaction hex / base64 PSBT"
              placeholder="txid / transaction hex / base64 PSBT"
              value={input}
              onChange={(e) => setInput(e.target.value)}
              className="flex-1"
            />
          )}
          <Button type="submit" busy={busy} className="self-end sm:self-auto">
            Decode
          </Button>
        </div>
      )}
      <InlineError>{error}</InlineError>
      {fixed && busy && !decoded && <div className="py-4 text-center text-[13px] text-ink-2">Loading…</div>}
      {decoded && <DecodedView decoded={decoded} />}
    </Dialog>
  );
}

function DecodedView({ decoded }: { decoded: DecodeTransactionResponse }) {
  const head = (
    <div className="flex min-w-0 items-center gap-2 py-1">
      <span className="truncate text-[15px] font-semibold">{decodedFormLabel(decoded.form)}</span>
      {decoded.isPsbt && (
        <span className="inline-flex h-6 shrink-0 items-center gap-1.5 rounded-control bg-sunken px-2 text-[12px] font-semibold">
          <span
            className={cx(
              'h-[7px] w-[7px] rounded-full',
              decoded.signedInputs >= decoded.inputs.length ? 'bg-positive' : 'bg-accent',
            )}
          />
          {signedInputsText(decoded)}
        </span>
      )}
    </div>
  );
  return (
    <div className="flex min-h-0 flex-col gap-2">
      {decoded.warningMessage.trim() !== '' && <WarningAlert>{decoded.warningMessage}</WarningAlert>}
      <Tabs
        leading={head}
        className="h-[480px] max-h-[60dvh]"
        tabs={[
          { label: 'Overview', content: <Overview tx={decoded} /> },
          { label: `Inputs (${decoded.inputs.length})`, content: <InputsTable tx={decoded} /> },
          { label: `Outputs (${decoded.outputs.length})`, content: <OutputsTable tx={decoded} /> },
          { label: 'Bytes', content: <ByteView rawHex={decoded.raw} /> },
        ]}
      />
    </div>
  );
}

function Overview({ tx }: { tx: DecodeTransactionResponse }) {
  const { ticker, coin } = useMoney();
  const unit = `${ticker.subunitSingular}/vB`;
  return (
    <div className="grid min-h-0 grid-cols-1 content-start gap-3 overflow-y-auto sm:grid-cols-2">
      <div className="flex min-w-0 flex-col gap-3">
        <DetailGroup title="Transaction Info">
          <DetailLine label="TXID" value={<span className="break-all">{tx.txid}</span>} />
          <DetailLine label="Version" value={`${tx.version}`} />
          <DetailLine label="Lock Time" value={`${tx.locktime}`} />
        </DetailGroup>
        <DetailGroup title="Size">
          {decodedSizeLines(tx).map(([label, value]) => (
            <DetailLine key={label} label={label} value={value} />
          ))}
        </DetailGroup>
      </div>
      <div className="flex min-w-0 flex-col gap-3">
        <DetailGroup title="Fee">
          <DetailLine label="Fee" value={decodedFeeText(tx, coin)} />
          <DetailLine label="Fee Rate" value={decodedFeeRateText(tx, unit)} />
        </DetailGroup>
        <DetailGroup title="Totals">
          <DetailLine label="Total Input" value={decodedTotalInputText(tx, coin)} />
          <DetailLine label="Total Output" value={coin(tx.totalOutputSats)} />
        </DetailGroup>
      </div>
    </div>
  );
}

function InputsTable({ tx }: { tx: DecodeTransactionResponse }) {
  const { coin } = useMoney();
  return (
    <DataTable
      label="Inputs"
      rows={tx.inputs}
      rowId={(input) => `${input.prevTxid}:${input.prevVout}:${input.index}`}
      empty="No inputs"
      columns={[
        { key: 'n', label: '#', width: '36px', cell: (input) => `${input.index}` },
        { key: 'amount', label: 'Amount', width: '170px', cell: (input) => inputAmountText(input, coin) },
        {
          key: 'address',
          label: 'Address',
          width: 'minmax(220px,1fr)',
          cell: (input) =>
            input.address === '' ? inputAddressText(input) : <CopyValue text={input.address} value={input.address} />,
        },
        {
          key: 'prev',
          label: 'Previous Output',
          width: '170px',
          cell: (input) =>
            input.isCoinbase ? (
              previousOutputText(input)
            ) : (
              <CopyValue text={previousOutputText(input)} value={`${input.prevTxid}:${input.prevVout}`} />
            ),
        },
        { key: 'sequence', label: 'Sequence', width: '100px', cell: (input) => `${input.sequence}` },
      ]}
    />
  );
}

function OutputsTable({ tx }: { tx: DecodeTransactionResponse }) {
  const { coin } = useMoney();
  return (
    <DataTable
      label="Outputs"
      rows={tx.outputs}
      rowId={(output) => `${output.index}`}
      empty="No outputs"
      columns={[
        { key: 'n', label: '#', width: '36px', cell: (output) => `${output.index}` },
        { key: 'amount', label: 'Amount', width: '170px', cell: (output) => coin(output.valueSats) },
        {
          key: 'address',
          label: 'Address',
          width: 'minmax(220px,1fr)',
          cell: (output) => (output.address === '' ? 'Unknown' : <CopyValue text={output.address} value={output.address} />),
        },
        { key: 'type', label: 'Type', width: '110px', cell: (output) => output.scriptType },
      ]}
    />
  );
}

/** The raw transaction as labeled byte fields. Input that does not parse shows as plain hex. */
export function ByteView({ rawHex }: { rawHex: string }) {
  const [copied, setCopied] = useState(false);
  const [copyError, setCopyError] = useState<string | null>(null);
  let parsed: ParsedTransaction | null = null;
  let parseError: string | null = null;
  try {
    parsed = parseTransactionHex(rawHex);
  } catch (err) {
    parseError = err instanceof TxParseError ? err.message : 'could not parse transaction';
  }
  const box = 'rounded-control border border-line bg-chip';
  return (
    <div className="flex min-h-0 flex-col gap-2 overflow-y-auto">
      <div className="flex items-center justify-between gap-2">
        <span className="text-[13px]">Byte-level view</span>
        <Button
          variant="secondary"
          className="h-7 px-3 text-[12px]"
          onClick={async () => {
            try {
              await copyText(rawHex);
              setCopyError(null);
              setCopied(true);
            } catch (err) {
              setCopyError(err instanceof Error ? err.message : String(err));
            }
          }}
        >
          {copied ? 'Copied to clipboard' : 'Copy hex'}
        </Button>
      </div>
      <InlineError>{copyError}</InlineError>
      {parsed ? (
        <>
          <div className="flex flex-wrap gap-2">
            {[parsed.isSegwit ? 'SegWit' : 'Legacy', `${parsed.inputCount} in`, `${parsed.outputCount} out`, `${fieldBytes(parsed.fields)} bytes`].map(
              (badge) => (
                <span key={badge} className={cx(box, 'px-2 text-[12px] text-ink-2')}>
                  {badge}
                </span>
              ),
            )}
          </div>
          {parsed.fields.map((field) => (
            <div key={`${field.offset}:${field.label}`} className={cx(box, 'flex flex-col gap-1 p-2')}>
              <div className="flex min-w-0 items-center gap-2 text-[12px]">
                <span className={cx(monoClass, 'w-16 shrink-0 text-ink-2')}>{`@${field.offset}`}</span>
                <span className="min-w-0 flex-1 truncate font-semibold">{field.label}</span>
                {field.value !== undefined && (
                  <span className={cx(monoClass, 'min-w-0 shrink truncate text-ink-2')} title={field.value}>
                    {field.value}
                  </span>
                )}
              </div>
              <div className={cx(monoClass, 'text-[12px] break-all select-text')}>{field.hex}</div>
            </div>
          ))}
        </>
      ) : (
        <>
          {parseError && <div className="text-[12px] text-ink-2">{`Could not decode fields (${parseError}). Showing raw hex.`}</div>}
          <div className={cx(box, monoClass, 'p-3 text-[12px] break-all select-text')}>
            {rawHex === '' ? 'No raw data available' : rawHex}
          </div>
        </>
      )}
    </div>
  );
}
