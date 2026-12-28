'use client';

import { useEffect, useRef, useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { CopyRow } from '@/components/modern/copy-row';
import { Field, FieldButton, Fields, Select } from '@/components/modern/field';
import { ToolPage } from '@/components/modern/page';
import { Card, CardError } from '@/components/modern/parts';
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
    <ToolPage title="Converter">
      <Card
        title="Input"
        trailing={
          format === ConvertFormat.AUTO && input !== '' ? (
            <span className="shrink-0 text-[14px] text-ink-2">Read as {formatLabel(result.detected)}</span>
          ) : undefined
        }
      >
        <Fields>
          <Select options={converterFormats} selected={format} onChange={setFormat} />
          <Field
            value={input}
            onChange={setInput}
            placeholder="Paste an address, key, hash or text"
            type={passphrase && !reveal ? 'password' : 'text'}
            lines={passphrase ? 1 : 3}
            detail={
              passphrase
                ? 'Passphrase-derived keys are swept within seconds of funding. This mode is for inspecting keys that are already compromised.'
                : 'Anything Bitcoin-shaped: an address, a key, a hash, or plain text.'
            }
            trailing={
              passphrase ? (
                <FieldButton
                  icon={reveal ? 'eyeOff' : 'eye'}
                  label={reveal ? 'Hide passphrase' : 'Show passphrase'}
                  onClick={() => setReveal(!reveal)}
                />
              ) : undefined
            }
          />
          <CardError error={result.error} />
        </Fields>
      </Card>
      {result.groups.map((group) => (
        <Card key={group.title} title={group.title}>
          <ul aria-label={group.title}>
            {group.rows.map((row) => (
              <li key={row.label}>
                <CopyRow label={row.label} value={row.value} lines={8} />
              </li>
            ))}
          </ul>
        </Card>
      ))}
    </ToolPage>
  );
}
