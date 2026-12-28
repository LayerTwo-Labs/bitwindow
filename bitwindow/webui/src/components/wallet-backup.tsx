'use client';

import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useRouter } from 'next/navigation';
import { useEffect, useRef, useState, type ReactNode, type UIEvent } from 'react';
import { MnemonicKind, NodeMode, WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { EntropyKeyboard, shuffledKeys } from '@/components/entropy-keyboard';
import { errorText } from '@/components/l1-overview';
import { MnemonicGrid } from '@/components/mnemonic-grid';
import { Field, Select } from '@/components/modern/field';
import { Panel, useBack } from '@/components/modern/page';
import { Button, RoundButton, Row } from '@/components/modern/parts';
import { Step } from '@/components/modern/step';
import { copyText, cx } from '@/components/ui';
import { usePhone } from '@/lib/phone';
import { usePhoneBack } from '@/lib/phone-back';
import { useNodeMode, useWallets } from '@/lib/queries';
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

type SubStep = 'ownEntropy' | 'passphrase';

const sampleTarget = 256;

function plural(n: number, word: string): string {
  return n === 1 ? `1 ${word}` : `${n} ${word}s`;
}

/** A grey or coloured line under a grid of words. */
function Status({ tone, children }: { tone: 'grey' | 'good' | 'bad'; children: ReactNode }) {
  return (
    <div
      className={cx(
        'text-[14px] leading-[1.25] break-words',
        tone === 'good' ? 'text-positive' : tone === 'bad' ? 'text-negative' : 'text-ink-2',
      )}
    >
      {children}
    </div>
  );
}

/** Draws the OS entropy in the text colour and every character after it in the accent colour. */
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
  const scroll = (e: UIEvent<HTMLTextAreaElement>) => {
    if (mirror.current) {
      mirror.current.scrollTop = e.currentTarget.scrollTop;
    }
  };
  const text = 'px-4 py-3.5 text-[16px] leading-[1.35] break-all whitespace-pre-wrap';
  return (
    <div className="relative h-[94px] rounded-[14px] bg-canvas focus-within:outline-2 focus-within:outline-offset-1 focus-within:outline-accent/60">
      <div ref={mirror} aria-hidden="true" className={cx('pointer-events-none absolute inset-0 overflow-hidden', text)}>
        <span>{os}</span>
        <span className="text-accent">{value.slice(os.length)}</span>
      </div>
      <textarea
        aria-label="Entropy"
        placeholder="A sentence, dice rolls, hex, whatever you like"
        className={cx(
          'absolute inset-0 h-full w-full resize-none bg-transparent text-transparent caret-ink outline-none placeholder:text-ink-2',
          text,
        )}
        autoComplete="off"
        autoCapitalize="none"
        autoCorrect="off"
        spellCheck={false}
        value={value}
        onChange={(e) => onChange(e.target.value)}
        onScroll={scroll}
      />
    </div>
  );
}

function LegendEntry({ label, color }: { label: string; color: string }) {
  return (
    <span className="flex items-center gap-1.5 text-[14px] text-ink-2">
      <span className={cx('size-2 rounded-[2px]', color)} />
      {label}
    </span>
  );
}

/** Asks for the BIP39 passphrase of the phrase that the user pastes. */
function PassphraseStep({ initial, onBack, onDone }: { initial: string; onBack: () => void; onDone: (passphrase: string) => void }) {
  const [text, setText] = useState(initial);
  return (
    <Step
      title="Add a Passphrase?"
      text="A passphrase is not a password. Any variation you enter later still loads a valid wallet, just with different addresses — and there is no way to tell which one was yours. Optional added security for advanced users."
      onBack={onBack}
      buttons={<Button label={text === '' ? 'No Passphrase' : 'Yes, Add One'} onClick={() => onDone(text)} />}
    >
      <Field label="Passphrase" placeholder="Passphrase" value={text} onChange={setText} autoFocus />
    </Step>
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
  onSeed?: (seed: SeedBackup) => Promise<void>;
  onBack?: () => void;
}) {
  const wallet = useClient(WalletManagerService);
  const queryClient = useQueryClient();
  const router = useRouter();
  const wallets = useWallets();
  const nodeMode = useNodeMode();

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
  const [sub, setSub] = useState<SubStep | null>(null);
  const [askSkip, setAskSkip] = useState(false);
  const goBack = useBack();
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
    setBusy(true);
    setError(null);
    if (onSeed) {
      try {
        await onSeed(seed);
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
    if (sub !== null) {
      setSub(null);
      return;
    }
    if (stage === 'reenter') {
      setStage('entropy');
      return;
    }
    if (onBack) {
      onBack();
      return;
    }
    goBack();
  };
  usePhoneBack(usePhone(), null, back);

  const startReenter = () => {
    setAskSkip(false);
    setReentered(Array(words.length).fill(''));
    setStage('reenter');
  };

  const finishLabel = onSeed ? 'Continue' : 'Create Wallet';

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

  if (sub === 'passphrase') {
    return (
      <PassphraseStep
        initial={passphrase}
        onBack={back}
        onDone={(text) => {
          setPassphrase(text);
          setWantPassphrase(text !== '');
          setSub(null);
        }}
      />
    );
  }

  if (sub === 'ownEntropy') {
    const count = Array.from(entropy).length;
    return (
      <Step
        title="Your Entropy"
        text="Type anything, or move your mouse over the keys. We mix it into the randomness your computer supplies."
        onBack={back}
        error={error}
        actions={<RoundButton icon="shuffle" label="Shuffle" onCard onClick={() => setLayout(shuffledKeys())} />}
        buttons={<Button label="Use These Words" onClick={wordsCurrent ? back : null} />}
      >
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
        <div className="mt-2 flex flex-wrap items-center gap-x-4 gap-y-1">
          <LegendEntry label="OS Entropy" color="bg-ink" />
          <LegendEntry label="Your Entropy" color="bg-accent" />
          <span className="ml-auto text-[14px] text-ink-2">{plural(count, 'character')}</span>
        </div>
        <div className="mt-1 text-[14px] leading-[1.25] text-ink-2">Remove the OS entropy if you don&apos;t want it mixed in.</div>
        <div className="mt-4">
          <EntropyKeyboard
            layout={layout}
            onType={type}
            caption="Move your mouse as randomly as you can across this grid. The more the better."
          />
        </div>
        <div className="mt-4 flex items-center gap-3">
          <div className="h-2 flex-1 overflow-hidden rounded-[4px] bg-line">
            <div className="h-full rounded-[4px] bg-ink" style={{ width: `${Math.min(samples / sampleTarget, 1) * 100}%` }} />
          </div>
          <span className="text-[14px] text-ink-2">{plural(samples, 'sample')}</span>
        </div>
        <div className="mt-2 min-h-[18px]">{words.length > 0 && <Status tone="good">Valid checksum</Status>}</div>
      </Step>
    );
  }

  if (stage === 'reenter') {
    return (
      <Step
        title="Re-enter Your Words"
        text="Paste the whole phrase into the first box, or type them one by one."
        onBack={back}
        busy={busy}
        error={error}
        buttons={
          <Button label={finishLabel} loading={busy} onClick={entered > 0 && matches ? () => void finish() : null} />
        }
      >
        <MnemonicGrid fields={reentered} onChange={(i, v) => setReentered((f) => spreadReentered(f, i, v))} />
        <div className="mt-3">
          {wrong !== null ? (
            <Status tone="bad">Word {wrong} does not match your backup</Status>
          ) : (
            <Status tone={matches ? 'good' : 'grey'}>
              {entered} of {words.length} entered
            </Status>
          )}
        </div>
      </Step>
    );
  }

  if (stage === 'import') {
    let line: ReactNode;
    if (pasteError) {
      line = <Status tone="bad">{pasteError}</Status>;
    } else if (importValid) {
      line = <Status tone="good">Valid checksum</Status>;
    } else if (!complete || importKind === undefined) {
      line = (
        <Status tone="grey">
          {importedWords.length} of {imported.length} words entered
        </Status>
      );
    } else {
      line = (
        <Status tone="bad">
          {importKind === MnemonicKind.ELECTRUM
            ? 'These words are an Electrum seed, not a BIP39 phrase — restore them in Electrum'
            : 'These words are not a valid BIP39 phrase — check for a typo'}
        </Status>
      );
    }
    return (
      <Step
        title="Enter Your Seed Phrase"
        text="Paste the whole phrase into the first box, or fill them one by one."
        onBack={back}
        busy={busy}
        error={error ?? (check.error ? `Could not check the phrase: ${errorText(check.error)}` : null)}
        buttons={
          <Button
            label={finishLabel}
            loading={busy}
            onClick={
              importValid
                ? () => void create({ mnemonic: importedWords.join(' '), passphrase: wantPassphrase ? passphrase : '' })
                : null
            }
          />
        }
      >
        <Select
          options={bip39WordCounts.map((n) => ({ value: n, label: `${n} Words` }))}
          selected={imported.length}
          onChange={setCount}
        />
        <div className="mt-2">
          <MnemonicGrid
            fields={imported}
            onChange={(i, v) => {
              const res = spreadImport(imported, i, v);
              setImported(res.fields);
              setPasteError(res.error);
            }}
          />
        </div>
        <div className="mt-3 mb-1">{line}</div>
        <Row icon="clipboardPaste" title="Paste from Clipboard" onClick={() => void paste()} />
        <Row
          icon="shield"
          title="Add Passphrase"
          subtitle={wantPassphrase ? passphrase : 'Optional added security'}
          onClick={() => setSub('passphrase')}
        />
      </Step>
    );
  }

  const other = wordCount === 12 ? 24 : 12;
  return (
    <Step
      title="Write Down Your Seed Phrase"
      onBack={back}
      busy={busy}
      error={error}
      actions={
        <RoundButton
          icon="copy"
          label="Copy Mnemonic for Backup"
          onCard
          onClick={wordsCurrent && !busy ? () => void copyText(words.join(' ')) : null}
        />
      }
      buttons={
        <>
          <Button label="Re-enter Words" onClick={wordsCurrent && !busy ? startReenter : null} />
          <Button
            label={onSeed ? 'Continue Without Backup' : 'Create Without Backup'}
            secondary
            loading={busy}
            onClick={wordsCurrent ? () => setAskSkip(true) : null}
          />
        </>
      }
      panel={
        askSkip && (
          <Panel
            title="Create Wallet Without a Backup?"
            onClose={() => setAskSkip(false)}
            footer={
              <div className="flex flex-col gap-2">
                <Button label="Re-enter Words" onClick={startReenter} />
                <Button
                  label="Create Without Backup"
                  destructive
                  onClick={() => {
                    setAskSkip(false);
                    void finish();
                  }}
                />
              </div>
            }
          >
            <p className="text-[16px] leading-[1.25]">If you lose the {words.length} words, you lose the coins in this wallet.</p>
          </Panel>
        )
      }
    >
      <MnemonicGrid words={words.length > 0 ? words : Array(wordCount).fill('')} />
      <div className="mt-2">
        <Row icon="refreshCw" title="Generate Random" subtitle="New words from this device" onClick={() => void randomEntropy()} />
        <Row icon="iconPen" title="Your Entropy" subtitle="A sentence, dice rolls or hex" onClick={() => setSub('ownEntropy')} />
        <Row icon="layers" title={`Use ${other} Words`} onClick={() => setCount(other)} />
      </div>
    </Step>
  );
}
