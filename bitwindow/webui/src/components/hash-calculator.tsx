'use client';

import { useState } from 'react';
import { Dialog } from '@/components/dialog';
import { CopyIcon, QuestionIcon } from '@/components/icons';
import { errorText } from '@/components/l1-overview';
import { Button, Card, copyText, DotsMenu, IconButton, InlineError, LabeledCheckbox, TextInput } from '@/components/ui';
import { flipBytes, type HashRow, hashRows, hmacRows, inputError } from '@/lib/hash-calculator';

const help = [
  "SHA256D: 256 bit output from Bitcoin's SHA-256D [sha256(sha256())] hash function. Outputs in Little-Endian byte order.",
  "Hash160: 160 bit output from Bitcoin's Hash160 [RIPEMD160(sha256())] hash function. Outputs in Little-Endian byte order.",
  'RIPEMD160: 160 bit RIPE Message Digest.',
  'SHA256: 256 bit output from the Secure Hash Algorithm 2 hash function.',
  'SHA512: 512 bit output from the Secure Hash Algorithm 2 hash function.',
  'Decode: Shows the input text or decoded hex bytes as text.',
  'Hex: The hexadecimal (base 16) representation.',
  'Bin: The binary (base 2) representation.',
  'HMAC: Hash-based Message Authentication Code using SHA256 or SHA512 with a provided key.',
];

/** Hashes text or hex with SHA256D, Hash160, RIPEMD160, SHA256, SHA512 and HMAC, in the browser. */
export function HashCalculator() {
  const [input, setInput] = useState('');
  const [key, setKey] = useState('');
  const [hex, setHex] = useState(false);
  const [useHmac, setUseHmac] = useState(false);
  const [showHelp, setShowHelp] = useState(false);
  const [pasteError, setPasteError] = useState<string | null>(null);

  const error = inputError(input, key, hex, useHmac);
  const rows = useHmac ? hmacRows(input, key, hex) : hashRows(input, key, hex, useHmac);
  const canPaste = typeof navigator !== 'undefined' && navigator.clipboard?.readText !== undefined;

  const paste = async () => {
    setPasteError(null);
    try {
      setInput(await navigator.clipboard.readText());
    } catch (err) {
      setPasteError(`Could not paste: ${errorText(err)}`);
    }
  };

  const menu = [
    {
      label: 'Clear',
      onSelect: () => {
        setInput('');
        setKey('');
      },
    },
    ...(canPaste ? [{ label: 'Paste', onSelect: () => void paste() }] : []),
    ...(hex ? [{ label: 'Flip Bytes', onSelect: () => setInput(flipBytes(input) ?? input) }] : []),
  ];

  return (
    <div className="flex flex-col gap-3">
      <Card className="flex shrink-0 flex-col gap-3 p-4">
        <div className="flex flex-wrap items-center gap-x-3 gap-y-1">
          <h2 className="min-w-0 flex-1 text-[16px] font-semibold">Input</h2>
          <LabeledCheckbox label="Hex" checked={hex} onChange={setHex} />
          <LabeledCheckbox label="HMAC" checked={useHmac} onChange={setUseHmac} />
          <DotsMenu label="More actions" items={menu} />
          <IconButton label="Help" className="text-ink-2" onClick={() => setShowHelp(true)}>
            <QuestionIcon size={14} />
          </IconButton>
        </div>
        <TextInput
          aria-label="Input"
          placeholder={hex ? 'Enter hex without spaces or 0x prefix' : 'Enter text to hash'}
          value={input}
          onChange={(e) => setInput(e.target.value)}
        />
        {useHmac && (
          <TextInput
            aria-label="Key"
            placeholder={hex ? 'Enter key hex' : 'Enter key text'}
            value={key}
            onChange={(e) => setKey(e.target.value)}
          />
        )}
        <InlineError>{error || pasteError}</InlineError>
      </Card>
      <Card className="flex shrink-0 flex-col px-4">
        <ul aria-label="Hash results">
          {rows.map((row) => (
            <ResultRow key={row.label} row={row} />
          ))}
        </ul>
      </Card>
      {showHelp && (
        <Dialog title="Hash Calculator Help" onClose={() => setShowHelp(false)} onSubmit={() => setShowHelp(false)}>
          <div className="flex flex-col gap-2 text-[13px]">
            {help.map((line) => (
              <p key={line}>{line}</p>
            ))}
          </div>
          <Button type="submit" className="self-end">
            Close
          </Button>
        </Dialog>
      )}
    </div>
  );
}

function ResultRow({ row }: { row: HashRow }) {
  const value = row.value;
  return (
    <li className="flex items-start gap-2 border-b border-sunken py-3 last:border-b-0">
      <div className="flex min-w-0 flex-1 flex-col gap-1">
        <div className="text-[12px] text-ink-2">{row.label}:</div>
        {value && <div className="text-[13px] break-all whitespace-pre-wrap">{value}</div>}
        {row.binary && <div className="text-[10px] break-all text-ink-2">{row.binary}</div>}
      </div>
      {value && (
        <IconButton label={`Copy ${row.label}`} className="h-8 w-8 shrink-0" onClick={() => void copyText(value)}>
          <CopyIcon size={12} />
        </IconButton>
      )}
    </li>
  );
}
