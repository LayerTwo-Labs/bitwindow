'use client';

import { useEffect, useRef, useState } from 'react';
import { errorText } from '@/components/l1-overview';
import { copyIcon, copyLabel, Mono, useCopy } from '@/components/modern/copy';
import { Field, FieldButton, Fields } from '@/components/modern/field';
import { Columns, Panel } from '@/components/modern/page';
import { Button, Card, CardError, GroupTitle, PageHead, RoundButton, SwitchRow, ValueRow } from '@/components/modern/parts';
import { cx } from '@/components/ui';
import { UtilsService } from '@/gen/utils/v1/utils_pb';
import { merkleTxids } from '@/lib/explorer';
import { shortId } from '@/lib/format';
import { useBitwindowdClient } from '@/lib/rpc';

/** The hashes of each level, from the txids to the root, and the tree as text. */
type Tree = { levels: string[][]; text: string };

const help: [string, string][] = [
  [
    'How to Use the Merkle Tree Visualizer',
    `This window allows you to audit the "hashMerkleRoot" field. You can see each step of the process yourself.

         MerkleRoot = hashZ

                hashZ
               /    \\
              /      \\
           hashX       hashY |
           /   \\         \\
          /     \\         \\
         /       \\         \\
     hashF       hashG  |   hashH
    /   \\       /     \\      \\
hashA  hashB | hashC  hashD | hashE

Notes:
1. hashF = Sha256D ( hashA, hashB )
   Each node in the tree is the hash of the two nodes beneath it.

2. hashY = Sha256D ( hashH, hashH )
   If there is an odd number of nodes at that level, the final node is hashed with itself.

3. Hashes A through E are TxIDs -- the hashes of each transaction.

Use the Hash Calculator to check that the Sha256D hash of the first two TxIDs is the value one level above it. And so on ad infinitum.`,
  ],
  [
    'What Is RCB?',
    `Computers sometimes have a crazy way of reading from their computer memory, related to something called "endianness".

For whatever reason, Bitcoin merkle root hash calculations run like this:

Hashes:          ... | hash01 hash02 | ...
Reversed Bytes:  ... | 01shha 02shha | ...
Next Level:      ... | Sha256D("01shha02shha") | ...

For convenience, we provide both the "original bytes" and the "Reversed Concatenated" bytes (RCB).
You can just paste the latter into our Sha256D Hash Calculator.

If you want to do everything yourself, copy one TxID, reverse the hex using our hash calculator "flip hex" button and do the same to the second TxID. Concatenate the reversed hashes and then paste that into the Sha256D section of the hash calculator to calculate one hash for the next level of the tree.`,
  ],
  [
    'Further Reading',
    `• https://en.bitcoinwiki.org/wiki/Merkle_tree
• https://www.investopedia.com/terms/m/merkle-tree.asp
• https://www.geeksforgeeks.org/introduction-to-merkle-tree/`,
  ],
];

const hint =
  'bd3a498beaca2b118b90f372c03ddf926cf167c3d97db260f4be32e3973a4ac1\n7c1a4b6f9a2e3d8c5b4a3f2e1d9c8b7a6f5e4d3c2b1a0f9e8d7c6b5a4f3e2d1c';

/** tree with each hash of an indented line on its own line, at the same indent, so a wrap moves no hash out of line. */
export function treeLines(tree: string): string {
  return tree
    .split('\n')
    .map((line) => {
      const indent = /^\s+/.exec(line)?.[0];
      return indent === undefined
        ? line
        : line
            .trim()
            .split(/\s+/)
            .map((hash) => `${indent}${hash}`)
            .join('\n');
    })
    .join('\n');
}

/** The Merkle Tree page: the txids, the root with its levels, and the whole tree. It checks the root against expectedRoot. */
export function MerkleTree({ txids, expectedRoot, onBack }: { txids: string[]; expectedRoot?: string; onBack: () => void }) {
  const utils = useBitwindowdClient(UtilsService);
  const [input, setInput] = useState(txids.join('\n'));
  const [rcb, setRcb] = useState(true);
  const [tree, setTree] = useState<Tree | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [showHelp, setShowHelp] = useState(false);
  const { copy, error: copyError, copied } = useCopy();
  const reads = useRef(0);

  const calculate = async (text: string, showRcb: boolean) => {
    const parsed = merkleTxids(text);
    if ('error' in parsed) {
      setError(parsed.error);
      return;
    }
    const read = ++reads.current;
    setError(null);
    setTree(null);
    try {
      const res = await utils.calculateMerkleTree({ txids: parsed.txids, showRcb });
      if (read !== reads.current) {
        return;
      }
      if (res.levels.at(-1)?.hashes[0] === undefined) {
        setError('Failed to calculate Merkle tree: the answer has no root');
        return;
      }
      setTree({ levels: res.levels.map((l) => l.hashes), text: res.formattedText });
    } catch (err) {
      if (read === reads.current) {
        setError(`Failed to calculate Merkle tree: ${errorText(err)}`);
      }
    }
  };

  const calculateRef = useRef(calculate);
  calculateRef.current = calculate;
  useEffect(() => {
    if (txids.length > 0) {
      void calculateRef.current(txids.join('\n'), true);
    }
  }, [txids]);

  const levels = tree?.levels ?? null;
  const root = levels?.at(-1)?.[0] ?? null;
  const matches = root !== null && expectedRoot !== undefined && root.toLowerCase() === expectedRoot.toLowerCase();
  const hashRow = (label: string, hash: string) => (
    <ValueRow label={label} value={shortId(hash, 8)} title={hash} onClick={() => copy(hash)} />
  );

  return (
    <Columns
      phonePage
      panel={
        showHelp && (
          <Panel title="Help" onClose={() => setShowHelp(false)}>
            {help.map(([title, text]) => (
              <div key={title}>
                <GroupTitle>{title}</GroupTitle>
                <Mono>{text}</Mono>
              </div>
            ))}
          </Panel>
        )
      }
    >
      <PageHead
        title="Merkle Tree"
        onBack={onBack}
        actions={<RoundButton icon="info" label="Help" onClick={() => setShowHelp(true)} />}
      />
      <div className="flex flex-col gap-4">
        <Card title="Transaction IDs">
          <Fields>
            <Field
              value={input}
              onChange={(text) => {
                setInput(text);
                setTree(null);
                setError(null);
              }}
              lines={4}
              placeholder={hint}
              detail="Enter transaction IDs (TxIDs) one per line - 64 hex characters each"
            />
            {error && (
              <div className="whitespace-pre-line">
                <CardError error={error} />
              </div>
            )}
            <Button label="Calculate Merkle Tree" onClick={() => void calculate(input, rcb)} />
          </Fields>
        </Card>
        <Card title="Merkle Root">
          {root !== null && expectedRoot !== undefined && (
            <div className={cx('py-1 text-[14px] leading-[1.25]', matches ? 'text-positive' : 'text-negative')}>
              {matches ? 'Merkle root matches block header' : 'Merkle root mismatch'}
            </div>
          )}
          {root === null ? <ValueRow label="Calculated" value="—" /> : hashRow('Calculated', root)}
          {expectedRoot !== undefined && hashRow('Expected', expectedRoot)}
          {levels
            ?.slice(0, -1)
            .map((hashes, i) => ({ hashes, i }))
            .reverse()
            .map(({ hashes, i }) => (
              <ValueRow
                key={i}
                label={`Level ${i}`}
                value={hashes.length > 2 ? `${hashes.length} hashes` : hashes.map((h) => shortId(h)).join(' + ')}
              />
            ))}
          <SwitchRow
            icon="arrowRightLeft"
            title="Display RCB"
            subtitle="Reversed and concatenated bytes"
            value={rcb}
            onChange={(next) => {
              setRcb(next);
              if (tree) {
                void calculate(input, next);
              }
            }}
          />
          <CardError error={copyError} />
        </Card>
        {tree && (
          <Card title="Tree" trailing={<FieldButton
                  icon={copyIcon(copied === tree.text)}
                  label={copyLabel(copied === tree.text, 'Copy Merkle tree')}
                  onClick={() => copy(tree.text)}
                />}>
            <Mono>{treeLines(tree.text)}</Mono>
          </Card>
        )}
      </div>
    </Columns>
  );
}
