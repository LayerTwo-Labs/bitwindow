'use client';

import { useEffect, useRef, useState } from 'react';
import { CopyIcon } from '@/components/icons';
import { errorText } from '@/components/l1-overview';
import { Select, TextArea } from '@/components/news-parts';
import { Card, copyText, IconButton, LabeledCheckbox, TextInput } from '@/components/ui';
import { ConvertFormat, UtilsService } from '@/gen/utils/v1/utils_pb';
import { type ConverterResult, converterFormats, converterResult, emptyResult, formatLabel } from '@/lib/converter';
import { useNetwork } from '@/lib/queries';
import { useBitwindowdClient } from '@/lib/rpc';

const debounceMs = 120;

/** One input and every representation of it. bitwindowd converts it on the network of the node. */
export function Converter() {
  const utils = useBitwindowdClient(UtilsService);
  const network = useNetwork().id;
  const [input, setInput] = useState('');
  const [format, setFormat] = useState<ConvertFormat>(ConvertFormat.AUTO);
  const [reveal, setReveal] = useState(false);
  const [result, setResult] = useState<ConverterResult>(emptyResult);
  const run = useRef(0);
  const passphrase = format === ConvertFormat.PASSPHRASE;

  // biome-ignore lint/correctness/useExhaustiveDependencies: a new network converts again
  useEffect(() => {
    const id = ++run.current;
    if (input.trim() === '') {
      setResult(emptyResult);
      return;
    }
    const timer = setTimeout(() => {
      utils
        .convert({ input, format })
        .then((res) => id === run.current && setResult(converterResult(res)))
        .catch((err) => id === run.current && setResult({ detected: format, error: errorText(err), groups: [] }));
    }, debounceMs);
    return () => clearTimeout(timer);
  }, [utils, input, format, network]);

  return (
    <div className="flex flex-col gap-3">
      <Card className="flex shrink-0 flex-col gap-3 p-4">
        <div className="flex flex-col gap-0.5">
          <h2 className="text-[16px] font-semibold">Input</h2>
          <p className="text-[13px] text-ink-2">Anything Bitcoin-shaped: an address, a key, a hash, or plain text.</p>
        </div>
        <div className="flex flex-wrap items-center gap-x-3 gap-y-1">
          <Select label="Format" value={format} options={converterFormats} onChange={setFormat} className="w-full sm:w-[240px]" />
          {format === ConvertFormat.AUTO && input !== '' && (
            <span className="text-[12px] text-ink-2">read as {formatLabel(result.detected)}</span>
          )}
        </div>
        {passphrase ? (
          <TextInput
            aria-label="Input"
            type={reveal ? 'text' : 'password'}
            placeholder="Paste an address, key, hash or text"
            value={input}
            onChange={(e) => setInput(e.target.value)}
          />
        ) : (
          <TextArea id="converter-input" label="Input" value={input} onChange={setInput} placeholder="Paste an address, key, hash or text" rows={3} />
        )}
        {passphrase && (
          <div className="flex flex-col gap-1">
            <LabeledCheckbox label="Show passphrase" checked={reveal} onChange={setReveal} />
            <p className="text-[12px] text-ink-2">
              Passphrase-derived keys are swept within seconds of funding. This mode is for inspecting keys that are already compromised.
            </p>
          </div>
        )}
        {result.error && <p className="text-[13px] break-words text-ink-2">{result.error}</p>}
      </Card>
      {result.groups.length > 0 && (
        <Card className="flex shrink-0 flex-col gap-3 p-4">
          {result.groups.map((group) => (
            <section key={group.title} className="flex flex-col gap-2">
              <h2 className="text-[13px] font-semibold">{group.title}</h2>
              <ul aria-label={group.title} className="flex flex-col rounded-control bg-canvas px-3">
                {group.rows.map((row) => (
                  <li key={row.label} className="flex items-center gap-3 border-b border-sunken py-[10px] text-[13px] last:border-b-0">
                    <span className="w-[120px] shrink-0 text-ink-2 sm:w-[180px]">{row.label}</span>
                    <span className="min-w-0 flex-1 font-semibold break-all">{row.value}</span>
                    <IconButton label={`Copy ${row.label}`} className="h-8 w-8 shrink-0" onClick={() => void copyText(row.value)}>
                      <CopyIcon size={12} />
                    </IconButton>
                  </li>
                ))}
              </ul>
            </section>
          ))}
        </Card>
      )}
    </div>
  );
}
