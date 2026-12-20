'use client';

import { useQueries, useQuery, useQueryClient } from '@tanstack/react-query';
import { useState } from 'react';
import { Dialog } from '@/components/dialog';
import { CaretDownIcon, QuestionIcon } from '@/components/icons';
import { errorText } from '@/components/l1-overview';
import { useNotifyTx } from '@/components/notifications';
import { feeTargetLabel, feeTargets, formatRate, useFeeRate } from '@/components/send';
import {
  Button,
  DetailGroup,
  DetailLine,
  FieldLabel,
  InlineError,
  MaxButton,
  Menu,
  TextInput,
  copyText,
  cx,
} from '@/components/ui';
import { WalletAvatar } from '@/components/settings-wallet';
import { useWalletPassword } from '@/components/wallet-password';
import { WalletService } from '@/gen/wallet/v1/wallet_pb';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import type { BinaryStatusMsg } from '@/gen/orchestrator/v1/orchestrator_pb';
import { useChainApi } from '@/lib/chain-api';
import { depositFeeSats, depositTxVBytes } from '@/lib/deposit';
import { coinInputText, formatCoin, parseCoin, shortId } from '@/lib/format';
import { usePhone } from '@/lib/phone';
import { keys, useBalance, useNetwork, useWallets } from '@/lib/queries';
import { useBitwindowdClient, useClient } from '@/lib/rpc';
import {
  depositAddressError,
  depositAmountError,
  depositVisibleText,
  formatDepositAddress,
  fundingWalletId,
  fundingWallets,
} from '@/lib/sidechains';

const satsPerCoin = 100_000_000;

/** A deposit to one sidechain slot: address, amount, fee, and the recent deposits to the slot. */
export function DepositForm({
  slot,
  name,
  binary,
  compact = false,
}: {
  slot: number;
  name: string;
  binary?: BinaryStatusMsg;
  compact?: boolean;
}) {
  const network = useNetwork();
  const symbol = network.ticker.symbol;
  const wallet = useBitwindowdClient(WalletService);
  const api = useChainApi(binary?.name ?? '');
  const queryClient = useQueryClient();
  const wallets = useWallets();
  const balance = useBalance();
  const walletPassword = useWalletPassword(`deposit-password-${slot}`);
  const [address, setAddress] = useState('');
  const [amount, setAmount] = useState('');
  const [followMax, setFollowMax] = useState(false);
  const [target, setTarget] = useState(1);
  const [feeEdit, setFeeEdit] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [sent, setSent] = useState<string | null>(null);
  const notifyTx = useNotifyTx();
  const fee = useFeeRate(target);
  const manager = useClient(WalletManagerService);
  const [pickedWallet, setPickedWallet] = useState<string | null>(null);

  const activeId = wallets.data?.activeWalletId ?? '';
  const funding = fundingWallets(wallets.data?.wallets ?? []);
  const walletId = fundingWalletId(funding, pickedWallet, activeId);
  const fundingBalances = useQueries({
    queries: funding.map((w) => ({
      queryKey: [...keys.l1, 'fundingBalance', w.id],
      queryFn: async () => BigInt(Math.round((await manager.getBalance({ walletId: w.id })).confirmedSats)),
    })),
  });
  const balanceOf = (id: string) => fundingBalances[funding.findIndex((w) => w.id === id)]?.data ?? null;
  const activeBalance = balance.data?.balance ? BigInt(Math.round(balance.data.balance.confirmedSats)) : null;
  const connected = binary?.connected === true && api !== null;
  const estimateSats = depositFeeSats(fee.rate);
  const feeText = feeEdit ?? (fee.isPending ? '' : coinInputText(estimateSats));
  const feeSats = parseCoin(feeText);
  const available = walletId === activeId ? activeBalance : balanceOf(walletId);
  const maxSats = available !== null && feeSats !== null && available > feeSats ? available - feeSats : null;
  const amountText = followMax && maxSats !== null ? coinInputText(maxSats) : amount;
  const amountSats = parseCoin(amountText);
  const overBalance = available !== null && amountSats !== null && amountSats + (feeSats ?? 0n) > available;
  const ready =
    (address !== '' || connected) && walletId !== '' && amountText !== '' && feeText !== '' && !overBalance;
  const canPaste = typeof navigator !== 'undefined' && typeof navigator.clipboard?.readText === 'function';

  const edit = <T,>(set: (value: T) => void) => (value: T) => {
    set(value);
    setError(null);
  };

  const paste = async () => {
    const text = (await navigator.clipboard.readText()).trim();
    if (text) {
      edit(setAddress)(text);
    }
  };

  const deposit = async () => {
    const fieldError =
      (address !== '' || !connected ? depositAddressError({ address, slot, name }) : null) ??
      depositAmountError({ amountSats, feeSats, symbol });
    if (fieldError) {
      setError(fieldError);
      return;
    }
    if (amountSats === null || feeSats === null) {
      return;
    }
    const passwordOptions = walletPassword.take();
    setBusy(true);
    setError(null);
    setSent(null);
    try {
      let destination = address;
      if (destination === '' && api) {
        destination = formatDepositAddress(await api.newAddress(passwordOptions), slot);
        setAddress(destination);
      }
      const res = await wallet.createSidechainDeposit(
        {
          walletId,
          slot: BigInt(slot),
          destination,
          amount: Number(amountSats) / satsPerCoin,
          fee: Number(feeSats) / satsPerCoin,
        },
        passwordOptions,
      );
      setSent(res.txid);
      notifyTx(`Deposit sent to ${name}`, res.txid);
      setFollowMax(false);
      setAmount('');
      await queryClient.invalidateQueries({ queryKey: keys.l1 });
      await queryClient.invalidateQueries({ queryKey: keys.chains });
    } catch (err) {
      setError(`Could not create deposit: ${errorText(err)}`);
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className="flex flex-col gap-4">
      <div>
        <FieldLabel htmlFor={`deposit-address-${slot}`}>An address you own on the sidechain you are depositing to:</FieldLabel>
        <div className="flex gap-2">
          <TextInput
            id={`deposit-address-${slot}`}
            className="min-w-0 flex-1 font-mono"
            value={address}
            placeholder={`s${slot}_xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx_xxxxxx`}
            onChange={(e) => edit(setAddress)(e.target.value.trim())}
          />
          {canPaste && (
            <Button variant="secondary" className="h-10 px-3" onClick={() => void paste().catch((err) => setError(errorText(err)))}>
              Paste
            </Button>
          )}
          <Button variant="secondary" className="h-10 px-3" onClick={() => edit(setAddress)('')}>
            Clear
          </Button>
        </div>
        {!connected && <div className="mt-1 text-[12px] text-ink-2">{name} is not running. Paste a deposit address.</div>}
      </div>
      <div>
        <FieldLabel htmlFor={`deposit-amount-${slot}`}>Deposit Amount ({symbol})</FieldLabel>
        <TextInput
          id={`deposit-amount-${slot}`}
          inputMode="decimal"
          placeholder="0.00"
          value={amountText}
          onChange={(e) => {
            setFollowMax(false);
            edit(setAmount)(e.target.value);
          }}
          trailing={
            maxSats !== null ? (
              <MaxButton
                onClick={() => {
                  setFollowMax(true);
                  setError(null);
                }}
              />
            ) : undefined
          }
        />
      </div>
      {funding.length > 0 && (
        <div>
          <FieldLabel>From Wallet</FieldLabel>
          <Menu
            align="left"
            items={funding.map((w) => {
              const sats = w.id === activeId ? activeBalance : balanceOf(w.id);
              return {
                label: sats !== null ? `${w.name} · ${formatCoin(sats, symbol)}` : w.name,
                checked: w.id === walletId,
                onSelect: () => {
                  setPickedWallet(w.id);
                  setFollowMax(false);
                  setError(null);
                },
              };
            })}
            trigger={(toggle) => {
              const from = funding.find((w) => w.id === walletId);
              return (
                <button
                  type="button"
                  aria-label="From Wallet"
                  onClick={toggle}
                  className="flex h-10 w-full items-center gap-2 rounded-control bg-sunken px-4 text-[14px]"
                >
                  {from && <WalletAvatar wallet={from} size={20} />}
                  <span className="min-w-0 flex-1 truncate text-left">{from?.name ?? 'Select a wallet'}</span>
                  <CaretDownIcon size={12} className="shrink-0 text-ink-2" />
                </button>
              );
            }}
          />
        </div>
      )}
      <DetailGroup>
        <DetailLine label="Available" value={available !== null ? formatCoin(available, symbol) : '-'} />
      </DetailGroup>
      {overBalance && <InlineError>The amount and the fee are more than the available balance</InlineError>}
      <div className="flex flex-col gap-4 sm:flex-row">
        <div className="min-w-0 flex-1">
          <FieldLabel htmlFor={`deposit-fee-${slot}`}>Fee ({symbol})</FieldLabel>
          <TextInput
            id={`deposit-fee-${slot}`}
            inputMode="decimal"
            placeholder="0.00000000"
            value={feeText}
            onChange={(e) => edit(setFeeEdit)(e.target.value)}
          />
        </div>
        <div className="min-w-0 flex-1">
          <FieldLabel>Fee target</FieldLabel>
          <Menu
            align="left"
            items={feeTargets.map((t) => ({
              label: feeTargetLabel(t),
              checked: t === target,
              onSelect: () => {
                setTarget(t);
                setFeeEdit(null);
              },
            }))}
            trigger={(toggle) => (
              <button
                type="button"
                onClick={toggle}
                className="flex h-10 w-full items-center justify-between rounded-control bg-sunken px-4 text-[14px]"
              >
                {feeTargetLabel(target)}
                <CaretDownIcon size={12} className="text-ink-2" />
              </button>
            )}
          />
        </div>
      </div>
      <div className="-mt-2 text-[12px] text-ink-2">
        {fee.estimated
          ? `${estimateSats} sats at ${formatRate(fee.rate)} sat/vB, for a ${depositTxVBytes} vB deposit.`
          : 'No fee estimate yet. Paying the 1 sat/vB minimum.'}
      </div>
      {fee.error && <InlineError>{errorText(fee.error)}</InlineError>}
      {amountSats !== null && feeSats !== null && (
        <DetailGroup>
          <DetailLine label="Leaves your wallet" value={formatCoin(amountSats + feeSats, symbol)} />
        </DetailGroup>
      )}
      <div className="text-[12px] text-ink-2">The sidechain may also deduct a fee from your deposit.</div>
      {walletPassword.field}
      <Button className="w-full" busy={busy} disabled={!ready} onClick={() => void deposit()}>
        Deposit
      </Button>
      <InlineError>{error}</InlineError>
      {sent && (
        <div className="text-[13px] text-ink-2">
          Deposited in txid: <span className="font-semibold break-all text-ink">{sent}</span>
        </div>
      )}
      <div className="h-px bg-line" />
      <RecentDeposits slot={slot} walletId={activeId} compact={compact} />
    </div>
  );
}

/** The deposits of the active wallet to one slot, fewest confirmations first. */
function RecentDeposits({ slot, walletId, compact }: { slot: number; walletId: string; compact: boolean }) {
  const wallet = useBitwindowdClient(WalletService);
  const network = useNetwork();
  const phone = usePhone() || compact;
  const [help, setHelp] = useState(false);
  const deposits = useQuery({
    queryKey: keys.slotDeposits(walletId, slot),
    queryFn: async () => (await wallet.listSidechainDeposits({ walletId, slot })).deposits,
    enabled: walletId !== '',
  });
  const rows = [...(deposits.data ?? [])].sort((a, b) => a.confirmations - b.confirmations);
  const columns = phone ? 'grid-cols-[88px_1fr_1fr]' : 'grid-cols-[100px_1fr_1fr_56px_1.4fr]';
  return (
    <div className="flex flex-col gap-2">
      <h3 className="text-[13px] font-semibold">Your Recent Deposits</h3>
      <div role="table" aria-label="Your Recent Deposits" className="flex flex-col text-[13px]">
        <div role="row" className={cx('grid h-[30px] items-center gap-2 border-b border-sunken text-[12px] text-ink-2', columns)}>
          <span>Txid</span>
          <span>Amount</span>
          {!phone && <span>Fee</span>}
          {!phone && <span>Conf</span>}
          <span>Visible on sidechain?</span>
        </div>
        {deposits.error ? (
          <div className="py-3">
            <InlineError>{errorText(deposits.error)}</InlineError>
          </div>
        ) : rows.length === 0 ? (
          <div className="py-3 text-ink-2">{deposits.isPending && walletId !== '' ? 'Loading deposits' : 'No deposits yet'}</div>
        ) : (
          rows.map((d) => (
            <div key={d.txid} role="row" className={cx('grid min-h-[36px] items-center gap-2 border-b border-sunken py-1', columns)}>
              <button
                type="button"
                title={d.txid}
                className="truncate text-left font-mono hover:text-accent"
                onClick={() => void copyText(d.txid)}
              >
                {shortId(d.txid, 4)}
              </button>
              <span className="truncate">{formatCoin(d.amount, network.ticker.symbol)}</span>
              {!phone && <span className="truncate">{formatCoin(d.fee)}</span>}
              {!phone && <span>{d.confirmations}</span>}
              <span className="min-w-0 break-words">{depositVisibleText(d)}</span>
            </div>
          ))
        )}
      </div>
      <div className="flex items-start gap-2 text-[12px] text-ink-2">
        <span className="min-w-0 flex-1">We have no way of knowing when, or if, your deposit will show up on the sidechain.</span>
        <button
          type="button"
          aria-label="When does a deposit show up?"
          className="flex h-6 w-6 shrink-0 items-center justify-center rounded-control hover:bg-sunken hover:text-ink"
          onClick={() => setHelp(true)}
        >
          <QuestionIcon size={16} />
        </button>
      </div>
      {help && (
        <Dialog title="When does a deposit show up?" className="w-[480px]" onClose={() => setHelp(false)} onSubmit={() => setHelp(false)}>
          <p className="text-[13px] text-ink-2">
            The sidechain runs its own software, which BitWindow does not control. Your coins may show up on the sidechain
            at once, later, or never.
          </p>
          <p className="text-[13px] text-ink-2">
            Most sidechains credit a deposit after one mainchain and one sidechain confirmation, which takes about two
            mainchain blocks.
          </p>
        </Dialog>
      )}
    </div>
  );
}
