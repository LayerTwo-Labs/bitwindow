import { useQueries, useQuery } from '@tanstack/react-query';
import { useEffect, useState } from 'react';
import { ChainIcon } from '@/components/chain-icon';
import { sendLimits } from '@/components/chain-transfer';
import { errorText } from '@/components/l1-overview';
import { EditRow } from '@/components/modern/edit-row';
import { FieldRow } from '@/components/modern/field';
import { MoveEnd, MoveEnds, SpeedCard } from '@/components/modern/move';
import { DonePanel, Panel } from '@/components/modern/page';
import { Button, Done, FormError, Link, SumRow, ValueRow } from '@/components/modern/parts';
import { CoinAmountField } from '@/components/modern/unit';
import { ChainTile } from '@/components/modern-shell';
import { TxidRow } from '@/components/txid-row';
import { Menu } from '@/components/ui';
import { OrchestratorService } from '@/gen/orchestrator/v1/orchestrator_pb';
import { WalletService } from '@/gen/wallet/v1/wallet_pb';
import { WalletManagerService } from '@/gen/walletmanager/v1/walletmanager_pb';
import { bitnamesSlot, type PayTarget, payDepositAddress } from '@/lib/bitnames-pay';
import { useChainApi } from '@/lib/chain-api';
import { slotIconName } from '@/lib/chain-icons';
import { depositFeeSats, depositTxVBytes } from '@/lib/deposit';
import { coinInputText, parseCoin, shortId } from '@/lib/format';
import { slotInMode } from '@/lib/mode';
import { slowWithdrawalTime } from '@/lib/moves';
import { keys, useBalance, useBinaries, useFeeRate, useNetwork, useSlots, useWallets } from '@/lib/queries';
import { useBitwindowdClient, useClient } from '@/lib/rpc';
import {
  binaryTypeOf,
  chainColor,
  chainOfSlot,
  depositAddressError,
  depositAmountError,
  formatDepositAddress,
  fundingWalletId,
  fundingWallets,
  sidechainBinaries,
} from '@/lib/sidechains';
import { useMoney } from '@/lib/unit';
import { bitnamesAddressText } from '@/lib/wallet/browser-bitnames';
import {
  useDepositToSidechain,
  useReceiveAddress,
  useWalletBalance,
  useWithdrawFromSidechain,
} from '@/lib/wallet-hooks';
import { slotLabel } from '@/lib/withdrawal-admin';

const depositFeeTargets = [1, 3, 6, 24];
const defaultPayoutFee = '0.0001';

/** "Next Block (1)" or "3 Blocks". */
export function depositFeeTargetLabel(target: number): string {
  return target === 1 ? 'Next Block (1)' : `${target} Blocks`;
}

type Moved = { txid: string; sats: bigint; to: string; arrives: string };

/**
 * Moves coins between L1 and a sidechain. A move goes out of the sidechain while withdraw is true. With nickname, the
 * move is a deposit to the BitNames owner address of the nickname. To and amount fill the form of a deposit.
 */
export function MovePanel({
  slot,
  withdraw,
  nickname,
  to: givenTo,
  amount: givenAmount = '',
  onClose,
}: {
  slot: number | null;
  withdraw: boolean;
  nickname?: PayTarget;
  to?: string;
  amount?: string;
  onClose: () => void;
}) {
  const network = useNetwork();
  const ticker = network.ticker;
  const money = useMoney();
  const coin = money.coin;
  const l1 = ticker.name;
  const slots = useSlots();
  const binaries = useBinaries();
  const wallets = useWallets();
  const l1Balance = useBalance();
  const manager = useClient(WalletManagerService);
  const bitwindow = useBitwindowdClient(WalletService);
  const orchestrator = useClient(OrchestratorService);
  const sendDeposit = useDepositToSidechain();
  const sendWithdrawal = useWithdrawFromSidechain();
  const active = [...(slots.data?.values() ?? [])].filter((c) => slotInMode(c.slot)).sort((a, b) => a.slot - b.slot);
  const [picked, setPicked] = useState<number | null>(nickname ? bitnamesSlot : slot);
  const [deposit, setDeposit] = useState(!withdraw);
  const [amount, setAmount] = useState(givenAmount);
  const [address, setAddress] = useState(givenTo ?? '');
  const [filled, setFilled] = useState<string | null>(givenTo ?? null);
  const [addressOpen, setAddressOpen] = useState(false);
  const [target, setTarget] = useState(1);
  const [depositFee, setDepositFee] = useState<string | null>(null);
  const [payoutFee, setPayoutFee] = useState(defaultPayoutFee);
  const [pickedWallet, setPickedWallet] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [moved, setMoved] = useState<Moved | null>(null);

  const info = active.find((c) => c.slot === picked) ?? (picked === null ? active[0] : slots.data?.get(picked));
  const chainSlot = info?.slot ?? picked;
  const binary = sidechainBinaries(binaries.data ?? []).find((b) => b.slot === chainSlot);
  const known = chainSlot !== null && chainOfSlot(chainSlot) !== '';
  const label = chainSlot === null ? 'No sidechain' : slotLabel(chainSlot, info?.title);
  const name = known && chainSlot !== null ? slotLabel(chainSlot, undefined) : (info?.title ?? 'The sidechain');
  const api = useChainApi(binary?.name ?? '');
  const running = binary?.connected === true && api !== null;
  const thunder = binary?.name === 'thunder';
  const type = binary ? binaryTypeOf(binary.name) : null;

  const thunderBalance = useWalletBalance('thunder');
  const nodeBalance = useQuery({
    queryKey: [...keys.chain(binary?.name ?? ''), 'balance'],
    queryFn: () => orchestrator.getSidechainBalance({ sidechain: type ?? undefined }),
    enabled: running && !thunder && type !== null,
  });
  const chainSats = !running
    ? null
    : thunder
      ? (thunderBalance.data?.confirmedSats ?? null)
      : (nodeBalance.data?.confirmedSats ?? null);

  const activeId = wallets.data?.activeWalletId ?? '';
  const funding = fundingWallets(wallets.data?.wallets ?? []);
  const walletId = fundingWalletId(funding, pickedWallet, activeId);
  const fundingBalances = useQueries({
    queries: funding.map((w) => ({
      queryKey: [...keys.l1, 'fundingBalance', w.id],
      queryFn: async () => BigInt(Math.round((await manager.getBalance({ walletId: w.id })).confirmedSats)),
    })),
  });
  const activeSats = l1Balance.data?.balance ? BigInt(Math.round(l1Balance.data.balance.confirmedSats)) : null;
  const balanceOf = (id: string) =>
    id === activeId ? activeSats : (fundingBalances[funding.findIndex((w) => w.id === id)]?.data ?? null);
  const l1Sats = deposit ? balanceOf(walletId) : activeSats;
  const wallet = funding.find((w) => w.id === walletId);

  const feeRate = useFeeRate(target);
  const depositFeeText = depositFee ?? (feeRate.isPending ? '' : coinInputText(depositFeeSats(feeRate.rate)));
  const mainFeeSats = parseCoin(deposit ? depositFeeText : payoutFee);
  const withdrawFee = api?.withdrawFee ?? null;
  const sideRate = !deposit && withdrawFee?.kind === 'rate' ? `${withdrawFee.satPerByte} sat/byte` : null;
  const limits = chainSats !== null && withdrawFee ? sendLimits(chainSats, withdrawFee) : null;
  const sideFeeSats = deposit ? null : (limits?.feeSats ?? (withdrawFee?.kind === 'fixed' ? withdrawFee.sats : null));
  const maxSats = (() => {
    if (mainFeeSats === null) {
      return null;
    }
    if (deposit) {
      return l1Sats === null ? null : l1Sats > mainFeeSats ? l1Sats - mainFeeSats : 0n;
    }
    return limits === null ? null : limits.maxSats > mainFeeSats ? limits.maxSats - mainFeeSats : 0n;
  })();
  const amountSats = parseCoin(amount);
  const overBalance = maxSats !== null && (amountSats ?? 0n) > maxSats;
  const canWithdraw = thunder || api?.withdraw !== undefined;

  const l1Address = useReceiveAddress('l1');
  const [reading, setReading] = useState(false);
  const [addressError, setAddressError] = useState<string | null>(null);
  const fill = (next: string) => {
    setAddress(next);
    setFilled(next);
  };
  const readAddress = async () => {
    setAddressError(null);
    if (chainSlot === null) {
      return;
    }
    if (!running || !api) {
      setAddressError(`${name} is not running. Paste a deposit address.`);
      return;
    }
    setReading(true);
    try {
      fill(formatDepositAddress(await api.newAddress(), chainSlot));
    } catch (e) {
      setAddressError(errorText(e));
    } finally {
      setReading(false);
    }
  };
  // biome-ignore lint/correctness/useExhaustiveDependencies: one read for each chain, direction and node start.
  useEffect(() => {
    if (nickname) {
      fill(payDepositAddress(bitnamesAddressText(nickname.owner)));
    } else if (deposit && address !== givenTo) {
      void readAddress();
    }
  }, [chainSlot, deposit, running]);
  useEffect(() => {
    if (!deposit && l1Address.data && address === '') {
      setAddress(l1Address.data);
      setFilled(l1Address.data);
    }
  }, [deposit, l1Address.data, address]);

  const reset = () => {
    setAmount('');
    setAddress('');
    setFilled(null);
    setAddressOpen(false);
    setError(null);
    setAddressError(null);
  };

  const blocker = (() => {
    if (chainSlot === null) {
      return slots.error ? errorText(slots.error) : 'No sidechain is active.';
    }
    if (!deposit && !running) {
      return `${name} must run before you can move coins out of it.`;
    }
    if (deposit && walletId === '') {
      return 'No wallet can pay for the move.';
    }
    if (overBalance && maxSats !== null) {
      return `You can move ${coin(maxSats)} at most.`;
    }
    return null;
  })();
  const to = address.trim();
  const canMove =
    !busy &&
    blocker === null &&
    (amountSats ?? 0n) > 0n &&
    to !== '' &&
    (deposit ? depositFeeText !== '' : sideFeeSats !== null && canWithdraw);

  const move = async () => {
    if (chainSlot === null || amountSats === null) {
      return;
    }
    if (deposit) {
      const fieldError =
        depositAddressError({ address: to, slot: chainSlot, name }) ??
        depositAmountError({ amountSats, feeSats: mainFeeSats, symbol: ticker.symbol });
      if (fieldError) {
        setError(fieldError);
        return;
      }
    } else if (mainFeeSats === null || mainFeeSats <= 0n) {
      setError('Enter a mainchain fee');
      return;
    }
    setBusy(true);
    setError(null);
    try {
      let txid: string;
      if (deposit) {
        const feeSats = mainFeeSats ?? 0n;
        txid =
          walletId === activeId
            ? await sendDeposit.mutateAsync({
                slot: chainSlot,
                address: to,
                amountSats,
                feeRateSatVb: Number(feeSats) / depositTxVBytes,
              })
            : (
                await bitwindow.createSidechainDeposit({
                  walletId,
                  slot: BigInt(chainSlot),
                  destination: to,
                  amount: Number(amountSats) / 1e8,
                  fee: Number(feeSats) / 1e8,
                })
              ).txid;
      } else if (thunder) {
        txid = await sendWithdrawal.mutateAsync({
          chain: 'thunder',
          l1Address: to,
          amountSats,
          feeSats: sideFeeSats ?? 0n,
          mainchainFeeSats: mainFeeSats ?? 0n,
        });
      } else if (api?.withdraw) {
        txid = await api.withdraw({ address: to, amountSats, mainFeeSats: mainFeeSats ?? 0n });
      } else {
        return;
      }
      setMoved({
        txid,
        sats: amountSats,
        to: nickname ? nickname.name : deposit ? name : l1,
        arrives: nickname
          ? `After 50 ${l1} blocks (about 8 hours)`
          : !deposit
            ? slowWithdrawalTime(network.id)
            : known
              ? 'After about 2 blocks'
              : 'At once, later, or never',
      });
    } catch (e) {
      setError(errorText(e));
    } finally {
      setBusy(false);
    }
  };

  if (moved) {
    return (
      <DonePanel onDone={onClose}>
        <Done title={nickname ? `Sent ${coin(moved.sats)} to ${moved.to}` : `${coin(moved.sats)} is on the way to ${moved.to}`}>
          <ValueRow label="Arrives" value={moved.arrives} />
          <TxidRow txid={moved.txid} layer={deposit ? 'l1' : 'sidechain'} />
        </Done>
      </DonePanel>
    );
  }

  const sats = (value: bigint | null) => (value === null ? '—' : coin(value));
  const chainEnd = nickname ? (
    <MoveEnd icon="atSign" iconClassName={chainColor('bitnames').icon} title={label} subtitle={`@${nickname.name}`} menu={null} />
  ) : (
    <MoveEnd
      icon={chainSlot === null ? 'layers' : slotIconName(chainSlot)}
      iconClassName={chainColor(chainOfSlot(chainSlot ?? -1)).icon}
      title={label}
      subtitle={sats(chainSats)}
      menu={active.map((c) => ({
        label: slotLabel(c.slot, c.title),
        icon: <ChainTile framed size={32} icon={<ChainIcon name={chainOfSlot(c.slot)} size={14} />} />,
        checked: c.slot === chainSlot,
        onSelect: () => {
          if (c.slot !== chainSlot) {
            setPicked(c.slot);
            reset();
          }
        },
      }))}
    />
  );
  const l1End = (
    <MoveEnd
      icon="layers"
      title={deposit && funding.length > 1 && wallet ? `${l1} · ${wallet.name}` : l1}
      subtitle={sats(l1Sats)}
      menu={
        deposit && funding.length > 1
          ? funding.map((w) => {
              const balance = balanceOf(w.id);
              return {
                label: balance === null ? w.name : `${w.name} · ${coin(balance)}`,
                checked: w.id === walletId,
                onSelect: () => {
                  setPickedWallet(w.id);
                  setError(null);
                },
              };
            })
          : null
      }
    />
  );
  const note = nickname
    ? null
    : deposit && chainSlot !== null && !known
      ? `${name} runs its own software, which BitWindow does not control. Your coins may show up there at once, later, or never.`
      : deposit
        ? `Your deposit is credited to ${name} after 2 blocks.`
        : 'You cannot cancel a slow withdrawal.';
  const shownError = (overBalance ? blocker : null) ?? error ?? blocker;
  const fees = sideFeeSats !== null && mainFeeSats !== null ? sideFeeSats + mainFeeSats : null;

  return (
    <Panel
      title="Peg"
      onClose={onClose}
      busy={busy}
      footer={
        <>
          {note && <div className="line-clamp-5 pb-3 text-center text-[14px] leading-[1.25]">{note}</div>}
          <FormError error={shownError} />
          <Button label={nickname ? `Send ${l1}` : 'Peg'} loading={busy} onClick={canMove ? () => void move() : null} />
        </>
      }
    >
      <CoinAmountField
        value={amount}
        onChange={(v) => {
          setAmount(v);
          setError(null);
        }}
        ticker={ticker}
        onMax={maxSats === null ? null : () => setAmount(coinInputText(maxSats))}
      />
      <MoveEnds
        first={deposit ? l1End : chainEnd}
        second={deposit ? chainEnd : l1End}
        onTurn={
          nickname
            ? null
            : () => {
                setDeposit(!deposit);
                reset();
              }
        }
      />
      <div className="h-4 shrink-0" />
      {!deposit && (
        <>
          <div className="flex gap-2">
            <SpeedCard title="Fast" time="In minutes" detail={`Not for ${name}`} selected={false} onClick={null} />
            <SpeedCard
              title="Slow"
              time={slowWithdrawalTime(network.id)}
              detail={`Fee ${sideRate === null ? sats(fees) : sats(mainFeeSats)}`}
              selected
              onClick={() => {}}
            />
          </div>
          <div className="h-4 shrink-0" />
          <SumRow label="Sidechain Fee" value={sideRate ?? sats(sideFeeSats)} />
        </>
      )}
      <EditRow
        label="Mainchain Fee"
        value={deposit ? depositFeeText : payoutFee}
        onChange={(v) => {
          if (deposit) {
            setDepositFee(v);
          } else {
            setPayoutFee(v);
          }
          setError(null);
        }}
        shown={mainFeeSats === null ? null : money.fixedCoin(mainFeeSats)}
      />
      {deposit && (
        <Menu
          align="right"
          items={depositFeeTargets.map((t) => ({
            label: depositFeeTargetLabel(t),
            checked: t === target,
            onSelect: () => {
              setTarget(t);
              setDepositFee(null);
            },
          }))}
          trigger={(toggle) => <SumRow label="Fee Target" value={depositFeeTargetLabel(target)} onClick={toggle} />}
        />
      )}
      {nickname ? (
        <SumRow label="Owner Address" value={shortId(bitnamesAddressText(nickname.owner), 6)} />
      ) : !addressOpen && to !== '' && to === filled ? (
        <SumRow label="To Address" value={shortId(to, 6)} onClick={() => setAddressOpen(true)} />
      ) : (
        <FieldRow
          icon="arrowDown"
          label="To Address"
          placeholder={deposit ? `s${chainSlot ?? 0}_…` : `Enter an ${l1} address`}
          value={address}
          onChange={(v) => {
            setAddress(v);
            setError(null);
          }}
          detail={reading ? 'Waiting for an address' : undefined}
          error={addressError ?? (deposit ? null : l1Address.error ? errorText(l1Address.error) : null)}
          trailing={
            address === '' && deposit && running ? (
              <span className="flex shrink-0 gap-3">
                <Link
                  label="Paste"
                  onClick={() =>
                    void navigator.clipboard
                      .readText()
                      .then((text) => setAddress(text.trim()))
                      .catch((e: unknown) => setError(`Could not paste: ${errorText(e)}`))
                  }
                />
                <Link label="New" onClick={() => void readAddress()} />
              </span>
            ) : undefined
          }
        />
      )}
    </Panel>
  );
}
