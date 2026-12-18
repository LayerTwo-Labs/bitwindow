'use client';

import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useRouter } from 'next/navigation';
import { useEffect, useRef, useState, type ReactNode, type UIEvent } from 'react';
import { MnemonicKind, NodeMode, WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { Dialog } from '@/components/dialog';
import { EntropyKeyboard, shuffledKeys } from '@/components/entropy-keyboard';
import { CaretDownIcon, CheckIcon } from '@/components/icons';
import { errorText } from '@/components/l1-overview';
import { MnemonicGrid } from '@/components/mnemonic-grid';
import { Button, Card, FieldLabel, InlineError, Menu, TextInput, copyText, cx } from '@/components/ui';
import { useWalletPassword } from '@/components/wallet-password';
import { useNodeMode, useWalletStatus, useWallets } from '@/lib/queries';
import { useClient } from '@/lib/rpc';
import {
  bip39WordCounts,
  createWalletFromSeed,
  enteredCount,
  filledWords,
  firstWrongWord,
  reenterMatches,
  resizeFields,
  spreadImport,
  spreadReentered,
  type SeedBackup,
} from '@/lib/wallet-setup';

export type SeedEntryMode = 'generate' | 'import';

type Stage = 'entropy' | 'reenter' | 'import';

const sampleTarget = 256;

function plural(n: number, word: string): string {
  return n === 1 ? `1 ${word}` : `${n} ${word}s`;
}

function Heading({ title, subtitle }: { title: string; subtitle: string }) {
  return (
    <div className="mb-6 flex flex-col items-center gap-2 text-center sm:mb-10">
      <h1 className="text-[20px] font-semibold sm:text-[24px]">{title}</h1>
      <p className="text-[13px] text-ink-2">{subtitle}</p>
    </div>
  );
}

function ValidChecksum() {
  return (
    <span className="flex items-center gap-1.5 text-[13px] text-positive">
      <CheckIcon size={12} />
      Valid checksum
    </span>
  );
}

function WordCountMenu({ value, counts, onChange }: { value: number; counts: number[]; onChange: (n: number) => void }) {
  return (
    <Menu
      items={counts.map((n) => ({ label: `Use ${n} Words`, checked: n === value, onSelect: () => onChange(n) }))}
      trigger={(toggle) => (
        <button
          type="button"
          onClick={toggle}
          className="flex h-8 items-center gap-1.5 rounded-control bg-sunken px-[10px] text-[13px] font-semibold whitespace-nowrap"
        >
          {`Use ${value} Words`}
          <CaretDownIcon size={12} className="text-ink-2" />
        </button>
      )}
    />
  );
}

/** Draws the OS entropy in the text color and every character after it in the accent color. */
function EntropyField({
  value,
  osEntropy,
  onChange,
}: {
  value: string;
  osEntropy: string;
  onChange: (value: string) => void;
}) {
  const mirror = useRef<HTMLDivElement>(null);
  const os = osEntropy && value.startsWith(osEntropy) ? osEntropy : '';
  const scroll = (e: UIEvent<HTMLInputElement>) => {
    if (mirror.current) {
      mirror.current.scrollLeft = e.currentTarget.scrollLeft;
    }
  };
  return (
    <div className="relative h-9 min-w-0 flex-1 rounded-control bg-sunken font-mono text-[16px] sm:text-[13px]">
      <div
        ref={mirror}
        aria-hidden="true"
        className="pointer-events-none absolute inset-0 flex items-center overflow-hidden px-3 whitespace-pre"
      >
        <span>{os}</span>
        <span className="text-accent">{value.slice(os.length)}</span>
      </div>
      <input
        aria-label="Entropy"
        className="absolute inset-0 h-full w-full bg-transparent px-3 text-transparent caret-ink outline-none focus:outline-2 focus:outline-offset-1 focus:outline-accent/60"
        autoComplete="off"
        autoCapitalize="none"
        autoCorrect="off"
        spellCheck={false}
        value={value}
        onChange={(e) => onChange(e.target.value)}
        onScroll={scroll}
        onKeyUp={scroll}
      />
    </div>
  );
}

function Legend() {
  const entry = (label: string, color: string) => (
    <span className="flex items-center gap-1.5 font-mono text-[12px] text-ink-2">
      <span className={cx('h-2 w-2 rounded-[2px]', color)} />
      {label}
    </span>
  );
  return (
    <>
      {entry('OS entropy', 'bg-ink')}
      {entry('Your entropy', 'bg-accent')}
    </>
  );
}

/**
 * Makes a seed from the entropy field, which starts with OS entropy and grows
 * with each key the pointer types, then asks the user to type the words back.
 * In import mode the user types or pastes the words of a seed.
 */
export function WalletBackupPage({
  mode,
  onSeed,
  onBack,
}: {
  mode: SeedEntryMode;
  /** Takes the seed instead of a new wallet. It throws to show an error. */
  onSeed?: (seed: SeedBackup, callOptions: { headers?: Record<string, string> }) => Promise<void>;
  onBack?: () => void;
}) {
  const wallet = useClient(WalletManagerService);
  const queryClient = useQueryClient();
  const router = useRouter();
  const status = useWalletStatus();
  const wallets = useWallets();
  const nodeMode = useNodeMode();
  const walletPassword = useWalletPassword('backup-password');

  const [stage, setStage] = useState<Stage>(mode === 'import' ? 'import' : 'entropy');
  const [wordCount, setWordCount] = useState(12);
  const [entropy, setEntropy] = useState('');
  const [osEntropy, setOsEntropy] = useState('');
  const [osPending, setOsPending] = useState(mode === 'generate');
  const earlySamples = useRef('');
  const [samples, setSamples] = useState(0);
  const [words, setWords] = useState<string[]>([]);
  const deriveId = useRef(0);
  const [landedId, setLandedId] = useState(0);
  const [currentId, setCurrentId] = useState(0);
  const [layout, setLayout] = useState<string[]>([]);
  const [reentered, setReentered] = useState<string[]>([]);
  const [imported, setImported] = useState<string[]>(() => Array(12).fill(''));
  const [pasteError, setPasteError] = useState<string | null>(null);
  const [wantPassphrase, setWantPassphrase] = useState(false);
  const [passphrase, setPassphrase] = useState('');
  const [askPassphrase, setAskPassphrase] = useState(false);
  const [askSkip, setAskSkip] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const nextId = () => {
    deriveId.current += 1;
    setCurrentId(deriveId.current);
    return deriveId.current;
  };

  const derive = async (text: string, count = wordCount) => {
    const id = nextId();
    if (text === '') {
      setWords([]);
      setError(null);
      setLandedId(id);
      return;
    }
    try {
      const res = await wallet.previewWalletFromEntropy({ sourceText: text, wordCount: count });
      if (id !== deriveId.current) {
        return;
      }
      setWords(res.mnemonic.split(/\s+/).filter(Boolean));
      setError(res.mnemonic === '' ? 'Failed to derive a seed from that entropy' : null);
      setLandedId(id);
    } catch (err) {
      if (id !== deriveId.current) {
        return;
      }
      setWords([]);
      setError(`Error deriving seed: ${errorText(err)}`);
      setLandedId(id);
    }
  };

  const randomEntropy = async (count = wordCount) => {
    const id = nextId();
    setOsPending(true);
    try {
      const res = await wallet.previewWalletFromEntropy({ wordCount: count });
      if (id !== deriveId.current) {
        return;
      }
      const text = res.entropyHex + earlySamples.current;
      setOsEntropy(res.entropyHex);
      setEntropy(text);
      setSamples(earlySamples.current.length);
      earlySamples.current = '';
      setOsPending(false);
      await derive(text, count);
    } catch (err) {
      setError(`Error generating entropy: ${errorText(err)}`);
    }
  };

  // biome-ignore lint/correctness/useExhaustiveDependencies: the OS entropy loads one time, when the page opens.
  useEffect(() => {
    setLayout(shuffledKeys());
    if (mode === 'generate') {
      void randomEntropy();
    }
  }, []);

  const entropyRef = useRef(entropy);
  entropyRef.current = entropy;
  const osPendingRef = useRef(osPending);
  osPendingRef.current = osPending;

  const type = (char: string) => {
    setSamples((n) => n + 1);
    if (osPendingRef.current) {
      earlySamples.current += char;
      return;
    }
    const text = entropyRef.current + char;
    entropyRef.current = text;
    setEntropy(text);
    void derive(text);
  };

  const setCount = (count: number) => {
    if (stage === 'import') {
      setPasteError(null);
      setImported((f) => resizeFields(f, count));
      return;
    }
    setWordCount(count);
    void (osPending ? randomEntropy(count) : derive(entropy, count));
  };

  const wordsCurrent = words.length > 0 && landedId === currentId && !osPending;
  const importedWords = filledWords(imported);
  const complete = importedWords.length === imported.length;
  const phrase = importedWords.join(' ');
  const check = useQuery({
    queryKey: ['validateMnemonic', phrase],
    queryFn: () => wallet.validateMnemonic({ mnemonic: phrase }),
    enabled: stage === 'import' && complete,
    retry: false,
    staleTime: Infinity,
    gcTime: 0,
  });
  const importKind = complete ? check.data?.kind : undefined;
  const importValid = importKind === MnemonicKind.BIP39;
  const entered = enteredCount(reentered);
  const matches = reenterMatches(reentered, words);
  const wrong = firstWrongWord(reentered, words);

  const create = async (seed: SeedBackup) => {
    const callOptions = walletPassword.take();
    setBusy(true);
    setError(null);
    if (onSeed) {
      try {
        await onSeed(seed, callOptions);
      } catch (err) {
        setError(errorText(err));
      }
      setBusy(false);
      return;
    }
    try {
      await createWalletFromSeed(wallet, seed, {
        mode: nodeMode.data?.mode ?? NodeMode.UNSPECIFIED,
        taken: (wallets.data?.wallets ?? []).map((w) => w.name),
        callOptions,
      });
    } catch (err) {
      setBusy(false);
      setError(`Failed to create wallet: ${errorText(err)}`);
      return;
    }
    await queryClient.invalidateQueries();
    router.push('/');
  };

  const finish = () => create({ mnemonic: words.join(' '), passphrase: '' });

  const back = () => {
    if (stage === 'reenter') {
      setStage('entropy');
      return;
    }
    if (onBack) {
      onBack();
      return;
    }
    router.push('/');
  };

  const ready = stage === 'entropy' ? wordsCurrent : stage === 'reenter' ? entered === 0 || matches : importValid;
  const label =
    stage === 'entropy' ? 'Continue' : stage === 'reenter' && entered === 0 ? 'Skip and create wallet' : 'Create Wallet';

  const next = () => {
    if (stage === 'entropy') {
      setReentered(Array(words.length).fill(''));
      setStage('reenter');
      return;
    }
    if (stage === 'reenter' && entered === 0) {
      setAskSkip(true);
      return;
    }
    if (stage === 'reenter') {
      void finish();
      return;
    }
    void create({ mnemonic: importedWords.join(' '), passphrase: wantPassphrase ? passphrase : '' });
  };

  const paste = async () => {
    let text: string;
    try {
      text = (await navigator.clipboard.readText()).trim();
    } catch (err) {
      setError(err instanceof Error ? err.message : String(err));
      return;
    }
    if (text === '') {
      setError('Clipboard is empty');
      return;
    }
    setError(null);
    const res = spreadImport(imported, 0, text);
    setImported(res.fields);
    setPasteError(res.error);
  };

  const needsPassword = status.data?.encrypted === true && stage !== 'entropy';

  let body: ReactNode;
  if (stage === 'entropy') {
    body = (
      <>
        <Heading
          title="Add mouse entropy"
          subtitle="Move your mouse in a random pattern inside the box below. We mix your movements into the randomness your computer supplies. When you are ready, press Continue to get your words."
        />
        <Card className="flex flex-col gap-4 p-4">
          <div className="flex items-center gap-2">
            <h2 className="min-w-0 flex-1 truncate text-[15px] font-semibold sm:text-[16px]">Mnemonic Words (BIP39)</h2>
            <WordCountMenu value={wordCount} counts={[12, 24]} onChange={setCount} />
          </div>
          <div className="flex flex-col gap-1.5">
            <div className="flex gap-2">
              <EntropyField
                value={entropy}
                osEntropy={osEntropy}
                onChange={(v) => {
                  setOsPending(false);
                  earlySamples.current = '';
                  setEntropy(v);
                  void derive(v);
                }}
              />
              <Button variant="secondary" onClick={() => void randomEntropy()}>
                Generate Random
              </Button>
            </div>
            <span className="text-[12px] text-ink-2">{plural(Array.from(entropy).length, 'character')}</span>
            <div className="flex flex-wrap items-center gap-x-4 gap-y-1">
              <Legend />
              <span className="font-mono text-[12px] text-ink-2">
                Remove the OS entropy if you don&apos;t want it mixed in.
              </span>
              <Button
                variant="secondary"
                className="ml-auto h-7 px-3 text-[12px] lg:hidden"
                onClick={() => setLayout(shuffledKeys())}
              >
                Shuffle
              </Button>
            </div>
          </div>
          <EntropyKeyboard
            layout={layout}
            onType={type}
            onShuffle={() => setLayout(shuffledKeys())}
            caption="Move your mouse as randomly as you can across this grid. The more the better."
          />
          <div className="flex items-center gap-3">
            <div className="h-2 flex-1 overflow-hidden rounded-small bg-line">
              <div
                className="h-full rounded-small bg-ink"
                style={{ width: `${Math.min(samples / sampleTarget, 1) * 100}%` }}
              />
            </div>
            <span className="text-[12px] text-ink-2">{plural(samples, 'sample')}</span>
          </div>
          <MnemonicGrid words={words} />
          <div className="flex flex-wrap items-center justify-between gap-2">
            {words.length > 0 ? <ValidChecksum /> : <span />}
            <Button variant="secondary" disabled={!wordsCurrent} onClick={() => void copyText(words.join(' '))}>
              Copy Mnemonic for backup
            </Button>
          </div>
        </Card>
      </>
    );
  } else if (stage === 'reenter') {
    body = (
      <>
        <Heading
          title="Re-enter your words"
          subtitle={`Type the ${words.length} words back in, in the same order, to confirm your backup is correct.`}
        />
        <Card className="flex flex-col gap-4 p-4">
          <div>
            <h2 className="text-[16px] font-semibold">Re-enter Mnemonic Words</h2>
            <p className="text-[13px] text-ink-2">Paste the whole phrase into the first box, or type them one by one.</p>
          </div>
          <MnemonicGrid fields={reentered} onChange={(i, v) => setReentered((f) => spreadReentered(f, i, v))} />
          {wrong !== null ? (
            <span className="text-[12px] text-negative">Word {wrong} does not match your backup</span>
          ) : (
            <span className={cx('text-[12px]', matches ? 'text-positive' : 'text-ink-2')}>
              {entered} of {words.length} entered
            </span>
          )}
        </Card>
      </>
    );
  } else {
    let line: ReactNode;
    if (pasteError) {
      line = <span className="text-[13px] text-negative">{pasteError}</span>;
    } else if (importValid) {
      line = <ValidChecksum />;
    } else if (!complete || importKind === undefined) {
      line = (
        <span className="text-[13px] text-ink-2">
          {importedWords.length} of {imported.length} words entered
        </span>
      );
    } else {
      line = (
        <span className="text-[13px] text-negative">
          {importKind === MnemonicKind.ELECTRUM
            ? 'These words are an Electrum seed, not a BIP39 phrase — restore them in Electrum'
            : 'These words are not a valid BIP39 phrase — check for a typo'}
        </span>
      );
    }
    body = (
      <>
        <Heading
          title="Enter your seed phrase"
          subtitle="Paste the words from your backup, or type them into the numbered boxes. They rebuild the same keys, so any coins on them come back with the wallet."
        />
        <Card className="flex flex-col gap-4 p-4">
          <div className="flex flex-col gap-3 sm:flex-row sm:items-start">
            <div className="min-w-0 flex-1">
              <h2 className="text-[16px] font-semibold">Mnemonic Words (BIP39)</h2>
              <p className="text-[13px] text-ink-2">Paste the whole phrase into the first box, or fill them one by one.</p>
            </div>
            <WordCountMenu value={imported.length} counts={bip39WordCounts} onChange={setCount} />
          </div>
          <MnemonicGrid
            fields={imported}
            onChange={(i, v) => {
              const res = spreadImport(imported, i, v);
              setImported(res.fields);
              setPasteError(res.error);
            }}
          />
          <div>
            <Button
              variant="ghost"
              className="h-7 px-2 text-[12px]"
              disabled={wantPassphrase}
              onClick={() => setAskPassphrase(true)}
            >
              Add passphrase
            </Button>
          </div>
          {wantPassphrase && (
            <div className="w-full sm:w-[300px]">
              <FieldLabel htmlFor="seed-passphrase">Passphrase</FieldLabel>
              <TextInput id="seed-passphrase" value={passphrase} onChange={(e) => setPassphrase(e.target.value)} />
            </div>
          )}
          {check.error && <InlineError>Could not check the phrase: {errorText(check.error)}</InlineError>}
          <div className="flex flex-wrap items-center justify-between gap-3">
            {line}
            <Button variant="secondary" onClick={() => void paste()}>
              Paste from clipboard
            </Button>
          </div>
        </Card>
      </>
    );
  }

  return (
    <div className="-m-3 flex min-h-0 flex-1 flex-col">
      <div className="flex-1 overflow-y-auto px-4 py-6 sm:px-8 sm:py-10">
        <div className="mx-auto flex w-full max-w-[900px] flex-col">
          {body}
          {needsPassword && <div className="mt-4 w-full sm:w-[300px]">{walletPassword.field}</div>}
          {error && (
            <div className="mt-3">
              <InlineError>{error}</InlineError>
            </div>
          )}
        </div>
      </div>
      <div className="shrink-0 border-t border-line px-4 py-3 sm:px-8">
        <div className="mx-auto flex max-w-[900px] items-center justify-between gap-3">
          <Button variant="secondary" onClick={back}>
            ← Back
          </Button>
          <Button busy={busy} disabled={!ready} onClick={next}>
            {label}
          </Button>
        </div>
      </div>
      {askPassphrase && (
        <Dialog
          title="Add a passphrase?"
          onClose={() => setAskPassphrase(false)}
          onSubmit={() => {
            setWantPassphrase(true);
            setAskPassphrase(false);
          }}
        >
          <p className="text-[13px] leading-5 text-ink-2">
            A passphrase is not a password. Any variation you enter later still loads a valid wallet, just with
            different addresses — and there is no way to tell which one was yours. Optional added security for advanced
            users. Are you sure?
          </p>
          <div className="flex justify-end gap-2">
            <Button variant="ghost" onClick={() => setAskPassphrase(false)}>
              No
            </Button>
            <Button type="submit">Yes, add one</Button>
          </div>
        </Dialog>
      )}
      {askSkip && (
        <Dialog
          title="Create wallet without a backup?"
          onClose={() => setAskSkip(false)}
          onSubmit={() => {
            setAskSkip(false);
            void finish();
          }}
        >
          <p className="text-[13px] leading-5 text-ink-2">
            If you lose the {words.length} words, you lose the coins in this wallet.
          </p>
          <div className="flex flex-wrap justify-end gap-2">
            <Button type="submit" variant="danger">
              Create without backup
            </Button>
            <Button variant="secondary" onClick={() => setAskSkip(false)}>
              Re-enter words
            </Button>
          </div>
        </Dialog>
      )}
    </div>
  );
}
