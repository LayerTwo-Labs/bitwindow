'use client';

import { Fragment, type ReactNode, useState } from 'react';
import { NicknameGuide, useNicknameDeposit } from '@/components/bitnames';
import { useHomePanels } from '@/components/home-panels';
import { FieldButton } from '@/components/modern/field';
import { SectionHead, StatCard } from '@/components/modern/parts';
import { MovePanel } from '@/components/sidechain-move';
import { useAppRouter } from '@/lib/app-router';
import { bitnamesPath, closeGettingStartedCard, type GettingStartedCard, shownGettingStartedCards } from '@/lib/bitnames';
import { bitnamesSlot, type NicknameDeposit, nicknameCardDetail } from '@/lib/bitnames-pay';
import { sidechainShown } from '@/lib/mode';
import { useYourNames } from '@/lib/bitnames-queries';

const thunderSlot = 9;
const startersPath = '/sidechains?view=starters';

/** The first steps of a new wallet on Home. It shows until the user has a nickname or closes each card. */
export function GettingStarted() {
  return sidechainShown('bitnames') ? <GettingStartedWithNickname /> : <GettingStartedCards hasNickname={false} deposit={null} />;
}

function GettingStartedWithNickname() {
  const yours = useYourNames();
  const deposit = useNicknameDeposit();
  const hasNickname = yours.data?.names.some((n) => n.state.kind !== 'lost') ?? true;
  return <GettingStartedCards hasNickname={hasNickname} deposit={deposit} />;
}

function GettingStartedCards({ hasNickname, deposit }: { hasNickname: boolean; deposit: NicknameDeposit | null }) {
  const router = useAppRouter();
  const panels = useHomePanels();
  const [, setClosed] = useState(0);
  const shown = shownGettingStartedCards(localStorage, hasNickname);
  if (shown.length === 0) {
    return null;
  }
  const close = (card: GettingStartedCard) => (
    <FieldButton
      icon="x"
      label="Close"
      onClick={() => {
        closeGettingStartedCard(localStorage, card);
        setClosed((n) => n + 1);
      }}
    />
  );
  const cards: Record<GettingStartedCard, ReactNode> = {
    nickname: deposit && (
      <StatCard
        title="Claim your nickname"
        icon="atSign"
        detail={nicknameCardDetail(deposit)}
        corner={close('nickname')}
        onClick={() =>
          panels.show((closePanel) => (
            <NicknameGuide
              onClose={closePanel}
              onFind={() => {
                closePanel();
                router.push(bitnamesPath({ kind: 'home', find: true }));
              }}
              onDeposit={() => panels.show((closeMove) => <MovePanel slot={bitnamesSlot} withdraw={false} onClose={closeMove} />, true)}
            />
          ))
        }
      />
    ),
    deposit: (
      <StatCard
        title="Deposit to Thunder"
        icon="arrowRightLeft"
        detail="Move coins to a sidechain"
        corner={close('deposit')}
        onClick={() => panels.show((closePanel) => <MovePanel slot={thunderSlot} withdraw={false} onClose={closePanel} />, true)}
      />
    ),
    recovery: (
      <StatCard
        title="Save recovery words"
        icon="shield"
        detail="Back up your seed phrase to never lose your coins."
        corner={close('recovery')}
        onClick={() => router.push(startersPath)}
      />
    ),
  };
  return (
    <section aria-label="Getting started" className="flex flex-col gap-4 text-left">
      <SectionHead title="Getting started" />
      <div className="grid grid-cols-2 gap-4 sm:grid-cols-3">
        {shown.map((card) => (
          <Fragment key={card}>{cards[card]}</Fragment>
        ))}
      </div>
    </section>
  );
}
