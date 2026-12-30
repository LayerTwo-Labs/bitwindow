'use client';

import { useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { CopyRow, copyIcon, copyLabel, Mono, useCopy } from '@/components/modern/copy';
import { Field, Fields } from '@/components/modern/field';
import { MenuButton, Panel, ToolPage } from '@/components/modern/page';
import { Card, CardError, GroupTitle, PillTabs, RoundButton, Row, Toggle } from '@/components/modern/parts';
import { shortId } from '@/lib/format';
import { flipBytes, type HashRow, hashRows, hmacRows, inputError } from '@/lib/hash-calculator';

const help = [
  "SHA256D: 256 bit output from Bitcoin's SHA-256D [sha256(sha256())] hash function. Outputs in little-endian byte order.",
  "Hash160: 160 bit output from Bitcoin's Hash160 [RIPEMD160(sha256())] hash function. Outputs in little-endian byte order.",
  'RIPEMD160: 160 bit RIPE Message Digest.',
  'SHA256: 256 bit output from the Secure Hash Algorithm 2 hash function.',
  'SHA512: 512 bit output from the Secure Hash Algorithm 2 hash function.',
  'Decode: Shows the input text or decoded hex bytes as text.',
  'Hex: The hexadecimal (base 16) representation.',
  'Bin: The binary (base 2) representation.',
  'HMAC: Hash-based Message Authentication Code using SHA256 or SHA512 with a provided key.',
];

const modes = [
  { id: 'text', label: 'Text' },
  { id: 'hex', label: 'Hex' },
] as const;

/** The name of a result, such as "Hash160" for "Hash160 - RIPEMD160(SHA256)". */
const nameOf = (label: string) => label.split(' - ')[0];

/** Hashes text or hex with SHA256D, Hash160, RIPEMD160, SHA256, SHA512 and HMAC, in the browser. */
export function HashCalculator() {
  const [input, setInput] = useState('');
  const [key, setKey] = useState('');
  const [hex, setHex] = useState(false);
  const [useHmac, setUseHmac] = useState(false);
  const [panel, setPanel] = useState<string | null>(null);
  const [pasteError, setPasteError] = useState<string | null>(null);

  const error = inputError(input, key, hex, useHmac);
  const rows = useHmac ? hmacRows(input, key, hex) : hashRows(input, key, hex, useHmac);
  const open = panel === 'help' ? null : (rows.find((r) => r.label === panel) ?? null);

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
    { label: 'Paste', onSelect: () => void paste() },
    ...(hex ? [{ label: 'Flip Bytes', onSelect: () => setInput(flipBytes(input) ?? input) }] : []),
  ];

  const side =
    panel === 'help' ? (
      <Panel title="Hash Calculator Help" onClose={() => setPanel(null)}>
        {help.map((line) => {
          const [name, ...text] = line.split(': ');
          return (
            <div key={name}>
              <GroupTitle>{name}</GroupTitle>
              <p className="line-clamp-8 text-[14px] leading-[1.25]">{text.join(': ')}</p>
            </div>
          );
        })}
      </Panel>
    ) : open ? (
      <HashPanel key={open.label} row={open} onClose={() => setPanel(null)} />
    ) : undefined;

  return (
    <ToolPage
      title="Hash Calculator"
      panel={side}
      phonePage
      actions={
        <>
          <RoundButton icon="info" label="Help" onClick={() => setPanel('help')} />
          <MenuButton label="More Actions" items={menu} />
        </>
      }
    >
      <Card title="Input">
        <Fields>
          <PillTabs tabs={modes} selected={hex ? 'hex' : 'text'} onChange={(id) => setHex(id === 'hex')} />
          <Field
            id="hash-input"
            value={input}
            onChange={setInput}
            placeholder={hex ? 'Enter hex without spaces or 0x prefix' : 'Enter text to hash'}
          />
          <button
            type="button"
            role="switch"
            aria-checked={useHmac}
            aria-label="HMAC"
            onClick={() => setUseHmac(!useHmac)}
            className="flex items-center gap-3 rounded-[12px] py-1 text-left text-[16px] leading-[1.25]"
          >
            <span className="flex-1">HMAC</span>
            <Toggle on={useHmac} />
          </button>
          {useHmac && <Field value={key} onChange={setKey} placeholder={hex ? 'Enter key hex' : 'Enter key text'} />}
          <CardError error={error || pasteError} />
        </Fields>
      </Card>
      <Card title="Hashes">
        <ul aria-label="Hashes">
          {rows.map((row) => (
            <li key={row.label}>
              <CopyRow
                label={nameOf(row.label)}
                value={row.value}
                short={row.label === 'Decode' ? undefined : shortId(row.value ?? '', 12)}
                onClick={() => setPanel(row.label)}
              />
            </li>
          ))}
        </ul>
      </Card>
    </ToolPage>
  );
}

/** The whole value of one result, and its binary. */
function HashPanel({ row, onClose }: { row: HashRow; onClose: () => void }) {
  const name = nameOf(row.label);
  const value = row.value ?? '';
  const { copy, error, copied } = useCopy();
  return (
    <Panel title={name} onClose={onClose}>
      <GroupTitle>Value</GroupTitle>
      <Mono>{value}</Mono>
      {row.binary && (
        <>
          <GroupTitle>Bin</GroupTitle>
          <Mono>{row.binary}</Mono>
        </>
      )}
      <GroupTitle>Other Actions</GroupTitle>
      <Row icon={copyIcon(copied === value)} title={copyLabel(copied === value, 'Copy')} onClick={() => copy(value)} />
      <CardError error={error} />
    </Panel>
  );
}
