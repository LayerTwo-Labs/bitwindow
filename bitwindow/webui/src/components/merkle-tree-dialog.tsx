'use client';

import { useEffect, useRef, useState } from 'react';
import { Dialog } from '@/components/dialog';
import { monoClass, Tabs } from '@/components/explorer-parts';
import { CopyIcon, QuestionIcon } from '@/components/icons';
import { errorText } from '@/components/l1-overview';
import { Checkbox } from '@/components/settings-ui';
import { Button, copyText, cx, DetailGroup, DetailLine, InlineError } from '@/components/ui';
import { UtilsService } from '@/gen/utils/v1/utils_pb';
import { merkleTxids } from '@/lib/explorer';
import { useBitwindowdClient } from '@/lib/rpc';

type Tree = { root: string; text: string };

const help = `This window allows you to audit the "hashMerkleRoot" field. You can see each step of the process yourself.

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

Use the Hash Calculator to check that the Sha256D hash of the first two TxIDs is the value one level above it. And so on ad infinitum.`;

const rcbHelp = `Computers sometimes have a crazy way of reading from their computer memory, related to something called "endianness".

For whatever reason, Bitcoin merkle root hash calculations run like this:

Hashes:          ... | hash01 hash02 | ...
Reversed Bytes:  ... | 01shha 02shha | ...
Next Level:      ... | Sha256D("01shha02shha") | ...

For convenience, we provide both the "original bytes" and the "Reversed Concatenated" bytes (RCB).
You can just paste the latter into our Sha256D Hash Calculator.

If you want to do everything yourself, copy one TxID, reverse the hex using our hash calculator "flip hex" button and do the same to the second TxID. Concatenate the reversed hashes and then paste that into the Sha256D section of the hash calculator to calculate one hash for the next level of the tree.`;

const reading = `• https://en.bitcoinwiki.org/wiki/Merkle_tree
• https://www.investopedia.com/terms/m/merkle-tree.asp
• https://www.geeksforgeeks.org/introduction-to-merkle-tree/`;

/** Calculates the Merkle tree of the txids, and checks its root against the block header. */
export function MerkleTreeDialog({ txids, expectedRoot, onClose }: { txids: string[]; expectedRoot?: string; onClose: () => void }) {
  const utils = useBitwindowdClient(UtilsService);
  const [input, setInput] = useState(txids.join('\n'));
  const [rcb, setRcb] = useState(true);
  const [tree, setTree] = useState<Tree | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [copied, setCopied] = useState<string | null>(null);
  const [rcbInfo, setRcbInfo] = useState(false);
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
      const root = res.levels.at(-1)?.hashes[0];
      if (read !== reads.current) {
        return;
      }
      if (root === undefined) {
        setError('Failed to calculate Merkle tree: the answer has no root');
        return;
      }
      setTree({ root, text: res.formattedText });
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

  const matches = tree !== null && expectedRoot !== undefined && tree.root.toLowerCase() === expectedRoot.toLowerCase();
  const pre = cx(monoClass, 'overflow-x-auto rounded-control bg-canvas p-3 text-[11px] leading-[1.5] whitespace-pre select-text');

  const treeTab = (
    <div className="flex min-h-0 flex-col gap-3 overflow-y-auto pt-1">
      <div className="flex flex-col gap-1">
        <span className="text-[13px] font-semibold">Transaction IDs</span>
        <span className="text-[12px] text-ink-2">Enter transaction IDs (TxIDs) one per line - 64 hex characters each</span>
      </div>
      <textarea
        aria-label="Transaction IDs"
        value={input}
        onChange={(e) => {
          setInput(e.target.value);
          setTree(null);
          setError(null);
        }}
        placeholder={'bd3a498beaca2b118b90f372c03ddf926cf167c3d97db260f4be32e3973a4ac1\n7c1a4b6f9a2e3d8c5b4a3f2e1d9c8b7a6f5e4d3c2b1a0f9e8d7c6b5a4f3e2d1c'}
        rows={4}
        spellCheck={false}
        className={cx(
          monoClass,
          'w-full shrink-0 resize-y rounded-control bg-sunken px-4 py-[10px] text-[16px] text-ink outline-none placeholder:text-ink-2 focus:outline-2 focus:outline-offset-1 focus:outline-accent/60 sm:text-[12px]',
        )}
      />
      <Button type="submit" variant="secondary" className="shrink-0 self-start">
        Calculate Merkle Tree
      </Button>
      <InlineError>
        {error && <span className="whitespace-pre-line">{error}</span>}
      </InlineError>
      {tree && (
        <>
          <div className="flex items-center gap-2">
            <span className="text-[13px] font-semibold">Merkle Tree</span>
            <button
              type="button"
              aria-label="Copy Merkle tree"
              className="flex text-ink-2 hover:text-ink"
              onClick={async () => {
                try {
                  await copyText(tree.text);
                  setCopied('Merkle tree copied to clipboard');
                } catch (err) {
                  setCopied(err instanceof Error ? err.message : String(err));
                }
              }}
            >
              <CopyIcon size={14} />
            </button>
            {copied && <span className="text-[12px] text-ink-2">{copied}</span>}
          </div>
          <pre className={cx(pre, 'shrink-0')}>{tree.text}</pre>
          <div className="flex flex-col gap-1 text-[13px] sm:flex-row sm:gap-2">
            <span className="shrink-0 font-semibold">Merkle Root:</span>
            <span className={cx(monoClass, 'break-all select-text')}>{tree.root}</span>
          </div>
          {expectedRoot !== undefined && (
            <>
              <div className={cx('text-[13px]', matches ? 'text-positive' : 'text-negative')}>
                {matches ? 'Merkle root matches block header ✓' : 'Merkle root MISMATCH ✗'}
              </div>
              <DetailGroup>
                <DetailLine label="Expected:" value={<span className="break-all">{expectedRoot}</span>} />
                <DetailLine label="Calculated:" value={<span className="break-all">{tree.root}</span>} />
              </DetailGroup>
            </>
          )}
        </>
      )}
    </div>
  );

  const helpTab = (
    <div className="flex min-h-0 flex-col gap-3 overflow-y-auto rounded-card border border-line bg-chip p-4 text-[13px]">
      <span className="font-semibold">How to Use the Merkle Tree Visualizer</span>
      <pre className={cx(monoClass, 'overflow-x-auto text-[13px] leading-[1.5] whitespace-pre-wrap select-text')}>{help}</pre>
      <span className="font-semibold">What is RCB?</span>
      <pre className={cx(monoClass, 'overflow-x-auto text-[13px] leading-[1.5] whitespace-pre-wrap select-text')}>{rcbHelp}</pre>
      <span className="font-semibold">Further Reading</span>
      <pre className={cx(monoClass, 'overflow-x-auto text-[13px] leading-[1.5] whitespace-pre-wrap select-text')}>{reading}</pre>
    </div>
  );

  return (
    <Dialog title="Merkle Tree" onClose={onClose} onSubmit={() => void calculate(input, rcb)} className="w-[900px]">
      <Tabs
        className="h-[560px] max-h-[65dvh]"
        tabs={[
          { label: 'Merkle Tree', content: treeTab },
          { label: 'Help', content: helpTab },
        ]}
      />
      <div className="flex items-center gap-2 text-[13px]">
        <Checkbox
          label="Display RCB"
          checked={rcb}
          onChange={(next) => {
            setRcb(next);
            if (tree) {
              void calculate(input, next);
            }
          }}
        />
        <span>Display RCB</span>
        <button
          type="button"
          aria-label="About RCB"
          aria-expanded={rcbInfo}
          className="flex text-ink-2 hover:text-ink"
          onClick={() => setRcbInfo(!rcbInfo)}
        >
          <QuestionIcon size={16} />
        </button>
      </div>
      {rcbInfo && (
        <div className="-mt-2 text-[12px] whitespace-pre-line text-ink-2">
          {'Reversed & Concatenated Bytes\nUsed for manual verification with hash calculators'}
        </div>
      )}
    </Dialog>
  );
}
